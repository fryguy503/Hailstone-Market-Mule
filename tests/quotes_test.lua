local Quotes = dofile('lib/quotes.lua')
local scope = 'bastion-production'
local other = 'another-bazaar'
local item = assert(Quotes.key('  Velium Bar '))
local catalogItem = assert(Quotes.key('Velium Bar', 10500))
assert(item == Quotes.key('VELIUM BAR'))
assert(item ~= Quotes.key('Enchanted Velium Bar'))
assert(item ~= Quotes.key('Velium  Bar'))
assert(catalogItem ~= item and catalogItem == Quotes.key('Renamed Bar', 10500))
assert(Quotes.key('Velium Bar', 0) == item)
assert(not Quotes.key('Bad\000Name'))

local now, saved, writes = 1796325900, nil, 0
local cache = Quotes.new {
  clock = function() return now end,
  save = function(data) saved = data; writes = writes + 1 end,
}
local row = { name = 'Velium Bar', seller = 'Fenwick', qty = 18, cost = 118000, texture = function() end }
assert(cache:status(cache:get(scope, item), 300) == 'missing')
assert(cache:put(scope, item, { row, row }, false))
assert(writes == 1)
local quote = assert(cache:get(scope, item))
assert(quote.when == now and not quote.partial and #quote.rows == 2)
assert(quote.rows[1].cost == 118000 and quote.rows[2].seller == 'Fenwick')
assert(not quote.rows[1].texture)
row.cost = 1
assert(quote.rows[1].cost == 118000)
assert(not cache:get(other, item) and not cache:get(scope, catalogItem))
assert(cache:status(quote, 300, now + 299) == 'fresh')
assert(cache:status(quote, 300, now + 300) == 'stale')
assert(cache:status(quote, 300, now - 1) == 'stale')

-- An invalid, sparse or older completion cannot replace a good result.
assert(not cache:put(scope, item, { { name = 'Velium Bar', seller = 'Bob', qty = -1, cost = 1000 } }, false))
assert(not cache:put(scope, item, { { name = 'Ruby', seller = 'Bob', qty = 1, cost = 1000 } }, false))
assert(not cache:put(scope, item, { { name = 'Velium Bar', seller = 'Bob', qty = 1, cost = 0 } }, false))
assert(not cache:put(scope, item, { [2] = row }, false))
assert(not cache:put(scope, item, nil, false))
assert(not cache:put(scope, item, {}, false, now - 10))
assert(cache:get(scope, item) == quote and writes == 1)

-- A completed empty search is a timestamped result, separate from a miss.
now = now + 301
assert(cache:put(scope, item, {}, false))
assert(cache:put(scope, catalogItem, { row }, true))
local restored = Quotes.new { clock = function() return now end, load = function() return saved end }
assert(#restored:get(scope, item).rows == 0)
assert(restored:get(scope, item).when == now)
assert(restored:status(restored:get(scope, item), 300) == 'fresh')
assert(restored:get(scope, catalogItem).partial and not restored:get(other, item))

-- A future-dated quote is not allowed to block current prices after a clock correction.
local before = now - 900
local corrected = Quotes.new { clock = function() return before end, load = function() return saved end }
assert(not corrected:get(scope, item))
now = before
assert(restored:put(scope, item, { row }, false))
assert(restored:get(scope, item).when == now and not restored:get(scope, catalogItem))

local fails = true
local retry = Quotes.new {
  clock = function() return now end,
  save = function(data)
    if fails then error('read-only folder') end
    saved = data
  end,
}
local accepted, problem = retry:put(scope, item, { row }, false)
assert(accepted and problem and retry:get(scope, item))
assert(not retry:flush())
fails = false
assert(retry:flush() and saved.entries[1].rows[1].cost == 1)

local limited = Quotes.new { clock = function() return now end }
local many = {}
for i = 1, 1025 do many[i] = row end
assert(limited:put(scope, item, many, false))
local trimmed = assert(limited:get(scope, item))
assert(trimmed.partial and #trimmed.rows == 1024)
for i = 1, 4 do assert(limited:put(scope, Quotes.key(nil, i), many, false, now + i)) end
assert(not limited:get(scope, item) and limited:get(scope, Quotes.key(nil, 1)))
local small = Quotes.new { clock = function() return now end }
for i = 1, 193 do assert(small:put(scope, Quotes.key(nil, i), {}, false, now + i)) end
assert(not small:get(scope, Quotes.key(nil, 1)) and small:get(scope, Quotes.key(nil, 2)))

local originalDofile, originalClock = dofile, os.time
local files, written = {}, nil
function dofile(path)
  local data = files[path]
  if type(data) ~= 'table' then error(data or 'missing') end
  return data
end
os.time = function() return now end
local mq = { configDir = 'private-config', pickle = function(path, data) files[path] = data; written = path end }
local clientA, clientB = Quotes.open(mq), Quotes.open(mq)
assert(clientA:put(scope, item, { row }, false))
local firstFile = written
assert(firstFile == 'private-config/market-mule-quotes-a.lua')
now = now + 1
assert(clientB:put(other, item, {}, false))
local newerFile = written
assert(newerFile == 'private-config/market-mule-quotes-b.lua')
local merged = Quotes.open(mq)
assert(#merged:get(scope, item).rows == 1 and #merged:get(other, item).rows == 0)
files[newerFile] = 'truncated'
local recovered = Quotes.open(mq)
assert(#recovered:get(scope, item).rows == 1 and not recovered:get(other, item))

-- A quote arriving during a time-sliced save needs a second write. A failed
-- save must also leave the current snapshot pending.
local pending = Quotes.open(mq, true)
local originalPickle, attempts = mq.pickle, 0
mq.pickle = function(path, data)
  attempts = attempts + 1
  if attempts == 1 then return false end
  if attempts == 2 then assert(pending:put(other, item, { row }, true)) end
  originalPickle(path, data)
end
assert(pending:put(scope, item, {}, false))
assert(pending:get(scope, item) and attempts == 0)
assert(not pending:flush() and attempts == 1)
assert(pending:flush() and attempts == 2)
assert(not Quotes.open(mq):get(other, item))
assert(pending:flush() and attempts == 3)
assert(Quotes.open(mq):get(other, item).partial)
assert(pending:flush() and attempts == 3)

-- A second client with an older view of a same-second result must not
-- overwrite the replacement when it saves a different item.
mq.pickle = originalPickle
local stale = Quotes.open(mq)
assert(pending:put(scope, item, { row }, false) and pending:flush())
assert(stale:put(scope, catalogItem, {}, false))
local latest = Quotes.open(mq)
assert(#latest:get(scope, item).rows == 1 and latest:get(scope, catalogItem))

-- Upgrade a real v1 row table and preserve all fields through a v2 reload.
local rare = Quotes.key('Étoile "Sea"')
files = {
  [firstFile] = { generation = 42, content = { version = 1, entries = {
    { scope = scope, key = rare, when = now, partial = true, rows = {
      { name = 'Étoile "Sea"', seller = '', qty = 2, cost = 4294967295 },
      { name = 'Étoile "Sea"', seller = 'A\\B', qty = 4294967295, cost = 1 },
    } },
  } } },
}
local legacy = Quotes.open(mq)
assert(legacy:get(scope, rare).rows[1].cost == 4294967295)
assert(legacy:put(scope, item, {}, false))
assert(files[firstFile].content.version == 1 and files[newerFile].content.version == 2)
assert(files[newerFile].generation == 43)
local upgraded = Quotes.open(mq)
local retained = upgraded:get(scope, rare)
assert(retained.when == now and retained.partial and #retained.rows == 2)
assert(retained.rows[1].seller == '' and retained.rows[1].qty == 2 and retained.rows[1].cost == 4294967295)
assert(retained.rows[2].name == 'Étoile "Sea"' and retained.rows[2].seller == 'A\\B')
assert(retained.rows[2].qty == 4294967295 and retained.rows[2].cost == 1)
assert(#upgraded:get(scope, item).rows == 0)
for _, entry in ipairs(files[newerFile].content.entries) do
  if entry.key == rare then entry.rows = entry.rows:sub(1, -2) end
end
local damaged = Quotes.open(mq)
assert(not damaged:get(scope, rare) and damaged:get(scope, item))
dofile, os.time = originalDofile, originalClock

print('Market Mule quote cache tests passed')
