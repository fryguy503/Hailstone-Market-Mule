-- SPDX-License-Identifier: MIT
-- Serializes untagged stock Bazaar queries. A user selection supersedes queued
-- work, while an in-flight query still belongs to its original item.
local Research = {}
Research.ttl = 5 * 60

local function key(item)
  if not item or type(item.name) ~= "string" then return nil end
  return item.name:match("^%s*(.-)%s*$"):lower()
end

local function describe(entry, wall)
  if not entry then return "missing" end
  local age = wall - entry.when
  return age >= 0 and age < Research.ttl and "fresh" or "stale"
end

local function summarize(entry, player)
  if not entry then return nil end
  local amounts, rows, sum, units, unknown = {}, {}, 0, 0, 0
  for _, row in ipairs(entry.rows) do
    if row.seller == "" or row.seller:lower() ~= player then
      amounts[#amounts + 1], rows[#rows + 1] = row.cost, row
      sum = sum + row.cost
      units = units + row.qty
      if row.seller == "" then unknown = unknown + 1 end
    end
  end
  table.sort(amounts)
  local n = #amounts
  if n == 0 then return { count = 0, units = 0, rows = rows, unknown = unknown } end
  return { count = n, units = units, rows = rows, unknown = unknown, low = amounts[1], high = amounts[n],
    mean = math.floor(sum / n + 0.5),
    median = math.floor((amounts[(n + 1) // 2] + amounts[(n + 2) // 2]) / 2 + 0.5),
  }
end

function Research.new(transport)
  local cache, failures, order, rowCount = {}, {}, {}, 0
  local current, queued, active
  local nextStart = 0
  local scope, player
  local self = {}

  -- Mirror the script's listing budget. Allow room for all 200 satchel
  -- slots, including negative lookups, without retaining every past ware.
  local function remember(k, entry)
    local previous = cache[k]
    if previous ~= nil then
      if previous then rowCount = rowCount - #previous.entry.rows end
      for i, name in ipairs(order) do
        if name == k then table.remove(order, i); break end
      end
    end
    cache[k] = entry and { entry = entry, stats = summarize(entry, player) } or false
    order[#order + 1] = k
    if entry then rowCount = rowCount + #entry.rows end
    while #order > 256 or rowCount > 4096 do
      local oldest = table.remove(order, 1)
      if cache[oldest] then rowCount = rowCount - #cache[oldest].entry.rows end
      cache[oldest], failures[oldest] = nil, nil
    end
  end

  local function lookup(item, k)
    if scope and cache[k] == nil then remember(k, transport.load(item)) end
    return cache[k] or nil
  end

  local function failure(k, message)
    failures[k] = { message = message, untilTime = transport.now() + 30 }
  end

  function self.reset()
    cache, failures, order, rowCount = {}, {}, {}, 0
    current, queued, active = nil, nil, nil
    scope, player, nextStart = nil, nil, 0
  end

  function self.setScope(nextScope, nextPlayer)
    nextPlayer = (nextPlayer or ""):lower()
    if scope ~= nextScope or player ~= nextPlayer then
      self.reset()
      scope, player = nextScope, nextPlayer
    end
  end

  function self.snapshot(item)
    local k = key(item)
    if not k or k == "" then return {} end
    if not scope then return { state = "missing", error = "Could not identify this Bazaar server." } end
    local known = lookup(item, k)
    local entry = known and known.entry
    return {
      entry = entry, stats = known and known.stats, state = describe(entry, transport.wall()),
      searching = (active and active.k == k and not active.expired and not active.abandoned)
        or (queued and queued.k == k) or false,
      error = failures[k] and failures[k].message,
    }
  end

  local function request(item, delay)
    local k = key(item)
    if not scope or not k or k == "" then return end
    if active and active.k == k and not active.expired and not active.abandoned then return end
    failures[k] = nil
    queued = { item = item, k = k, at = transport.now() + delay }
  end

  function self.select(item)
    local k = key(item)
    if current == k then return end
    current, queued = k, nil
    if not scope or not k or k == "" then return end
    local known = lookup(item, k)
    if describe(known and known.entry, transport.wall()) ~= "fresh" then request(item, 0.30) end
  end

  function self.refresh(item)
    if item then request(item, 0) end
  end

  function self.pending()
    return active ~= nil
  end

  function self.tick(item, auto, canStart)
    if not active and not canStart then current, queued = nil, nil; return end
    local now = transport.now()
    if active then
      if not active.abandoned and transport.legacyOpen() ~= false then
        failure(active.k, "The legacy Bazaar Search window became available during this lookup. Refresh with it closed.")
        active.abandoned = true
      end
      if transport.ready() then
        if not active.expired and not active.abandoned then
          local rows, partial, problem = transport.results(active.item, active.query)
          if rows then
            local entry, saveProblem = transport.save(active.item, rows, partial)
            if entry then
              remember(active.k, entry)
              failures[active.k] = nil
              if saveProblem then failure(active.k, "The quote is available for this session. Could not save it.") end
            else
              failure(active.k, saveProblem or "Could not record this Bazaar reply.")
            end
          else
            failure(active.k, problem or "Could not verify this Bazaar reply.")
          end
        end
        active = nil
      elseif not active.abandoned and not active.expired and now >= active.deadline then
        active.expired = true
        failure(active.k, "The Bazaar did not finish this lookup. Waiting for the stock search to become available.")
      end
    end
    if not canStart or not scope then current, queued = nil, nil; return end

    local k = key(item)
    if auto and k and k ~= "" and not queued and not active then
      local known = lookup(item, k)
      local due = describe(known and known.entry, transport.wall()) ~= "fresh"
      if due and (not failures[k] or now >= failures[k].untilTime) then request(item, 0) end
    end

    if active and (active.expired or active.abandoned) and queued and now - queued.at >= 12 then
      failure(queued.k, "The previous search has not ended. Wait for the Bazaar and refresh.")
      queued = nil
    end
    if active or not queued or now < queued.at or now < nextStart then return end
    local legacyOpen = transport.legacyOpen()
    if legacyOpen ~= false then
      failure(queued.k, legacyOpen and "Close legacy Bazaar Search before refreshing."
        or "Market Mule needs Window access to refresh safely.")
      queued = nil
      return
    end
    if not transport.ready() then
      if now - queued.at >= 12 then
        failure(queued.k, "The stock Bazaar search is busy. Try again when it is available.")
        queued = nil
      end
      return
    end
    local job = queued
    queued = nil
    local query, problem = transport.start(job.item)
    if not query then
      failure(job.k, problem or "Could not start this Bazaar search.")
      return
    end
    nextStart = now + 3
    job.query, job.deadline = query, now + 12
    active = job
  end

  return self
end

return Research
