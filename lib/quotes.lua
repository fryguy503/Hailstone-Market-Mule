-- SPDX-License-Identifier: MIT
local Quotes = {}
local Cache = {}
Cache.__index = Cache

local VERSION = 1
local MAX_ENTRIES, MAX_ROWS, MAX_QUOTE_ROWS = 192, 4096, 1024
local MAX_NAME, MAX_SELLER, MAX_SCOPE = 128, 96, 512
local UINT32_MAX = 4294967295
local MAX_TIMESTAMP = 32503680000

local function integer(value, minimum, maximum)
  if type(value) == 'number' and value >= minimum and value <= maximum then return math.tointeger(value) end
end

local function validName(value, length, empty)
  return type(value) == 'string' and #value <= length and not value:find('%c')
    and (empty or value:find('%S') ~= nil)
end

function Quotes.key(name, itemId)
  local id = integer(tonumber(itemId), 1, UINT32_MAX)
  if id then return 'id:' .. id end
  if type(name) ~= 'string' then return nil end
  local clean = name:match('^%s*(.-)%s*$')
  if validName(clean, MAX_NAME, false) then return 'name:' .. clean:lower() end
end

local function validKey(scope, key)
  if type(scope) ~= 'string' or #scope == 0 or #scope > MAX_SCOPE or type(key) ~= 'string' then return false end
  local tag, value = key:match('^(%a+):(.*)$')
  if tag == 'id' then return Quotes.key(nil, tonumber(value)) == key end
  if tag == 'name' then return Quotes.key(value) == key end
  return false
end

local function copyRows(rows)
  if type(rows) ~= 'table' then return nil end
  local size, count = #rows, 0
  for index in pairs(rows) do
    if not integer(index, 1, size) then return nil end
    count = count + 1
  end
  if count ~= size then return nil end

  local copy = {}
  for i = 1, math.min(size, MAX_QUOTE_ROWS) do
    local row = rows[i]
    if type(row) ~= 'table' or not validName(row.name, MAX_NAME, false)
        or not validName(row.seller, MAX_SELLER, true) then return nil end
    local qty, cost = integer(row.qty, 1, UINT32_MAX), integer(row.cost, 0, UINT32_MAX)
    if not qty or not cost then return nil end
    copy[i] = { name = row.name, seller = row.seller, qty = qty, cost = cost }
  end
  return copy, size > MAX_QUOTE_ROWS
end

local function makeEntry(scope, key, rows, partial, when)
  if not validKey(scope, key) or not integer(when, 1, MAX_TIMESTAMP) then return nil end
  local copy, clipped = copyRows(rows)
  if copy then return { scope = scope, key = key, rows = copy, partial = partial == true or clipped, when = when } end
end

local function snapshot(entries)
  return { version = VERSION, entries = entries }
end

local function isSnapshot(data)
  return type(data) == 'table' and data.version == VERSION and type(data.entries) == 'table'
end

local function loadEntries(data)
  local entries = {}
  if isSnapshot(data) then
    for _, row in ipairs(data.entries) do
      if type(row) == 'table' then
        local entry = makeEntry(row.scope, row.key, row.rows, row.partial, row.when)
        if entry then entries[#entries + 1] = entry end
      end
    end
  end
  return entries
end

-- Keep the newest quotes by completion time. Equal timestamps prefer the first
-- input, so a newly finished search can replace one from the same clock tick.
local function merge(recent, older)
  local ranked = {}
  for _, entries in ipairs({ recent, older }) do
    for _, entry in ipairs(entries) do ranked[#ranked + 1] = { entry = entry, rank = #ranked + 1 } end
  end
  table.sort(ranked, function(a, b)
    if a.entry.when ~= b.entry.when then return a.entry.when > b.entry.when end
    return a.rank < b.rank
  end)

  local entries, index, seen, rows = {}, {}, {}, 0
  for _, candidate in ipairs(ranked) do
    local entry = candidate.entry
    seen[entry.scope] = seen[entry.scope] or {}
    if not seen[entry.scope][entry.key] then
      seen[entry.scope][entry.key] = true
      if rows + #entry.rows <= MAX_ROWS then
        index[entry.scope] = index[entry.scope] or {}
        index[entry.scope][entry.key] = entry
        entries[#entries + 1] = entry
        rows = rows + #entry.rows
        if #entries == MAX_ENTRIES then break end
      end
    end
  end
  return entries, index
end

function Quotes.new(options)
  options = options or {}
  local self = setmetatable({ clock = options.clock or os.time, save = options.save }, Cache)
  local loaded, data
  if options.load then loaded, data = pcall(options.load) end
  self.entries, self.index = merge(loadEntries(loaded and data), {})
  return self
end

function Cache:get(scope, key)
  if not validKey(scope, key) then return nil end
  local entries = self.index[scope]
  return entries and entries[key]
end

function Cache:flush()
  if not self.dirty or not self.save then return true end
  local ok, saved = pcall(self.save, snapshot(self.entries))
  if not ok or saved == false then return false, 'The market cache could not be saved to disk.' end
  self.dirty = false
  return true
end

function Cache:put(scope, key, rows, partial, when)
  local entry = makeEntry(scope, key, rows, partial, when or self.clock())
  if not entry then return false, 'The completed quote was invalid.' end
  local current = self:get(scope, key)
  if current and current.when > entry.when then return false, 'A newer quote is already cached.' end
  self.entries, self.index = merge({ entry }, self.entries)
  self.dirty = true
  local _, problem = self:flush()
  return true, problem
end

function Cache:status(entry, ttl, now)
  if not entry or not integer(entry.when, 1, MAX_TIMESTAMP) then return 'missing' end
  local age = (now or self.clock()) - entry.when
  if age < 0 or age >= (ttl or 300) then return 'stale', age end
  return 'fresh', age
end

function Quotes.open(mq)
  if type(mq.configDir) ~= 'string' or mq.configDir == '' or type(mq.pickle) ~= 'function' then return Quotes.new() end
  local prefix = mq.configDir .. '/market-mule-quotes-'
  local paths = { prefix .. 'a.lua', prefix .. 'b.lua' }

  local function newest()
    local best, slot
    for i, path in ipairs(paths) do
      local ok, data = pcall(dofile, path)
      if ok and type(data) == 'table' and integer(data.generation, 1, math.maxinteger - 1) and isSnapshot(data.content)
          and (not best or data.generation > best.generation) then
        best, slot = data, i
      end
    end
    return best, slot
  end

  return Quotes.new {
    load = function()
      local current = newest()
      return current and current.content
    end,
    save = function(data)
      -- mq.pickle overwrites in place. Keep the newest valid snapshot untouched
      -- so a failed write or a truncated file cannot destroy the previous cache.
      local current, slot = newest()
      local entries = merge(data.entries, loadEntries(current and current.content))
      return mq.pickle(paths[slot == 1 and 2 or 1], {
        generation = (current and current.generation or 0) + 1,
        content = snapshot(entries),
      })
    end,
  }
end

return Quotes
