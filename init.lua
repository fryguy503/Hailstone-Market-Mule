local mq = require('mq')
local hs = require('hailstone')
local Activity = require('lib.activity')
local Quotes = require('lib.quotes')

local open = false
local quotes = Quotes.open(mq, type(mq.delay) == 'function')
local function quoteScope()
  if not hs.server then return nil end
  local ok, server = pcall(hs.server)
  if not ok or type(server) ~= 'table' then return nil end
  local host = server.host
  if not host or host == '' then host = server.world_host end
  if type(host) ~= 'string' or host == '' or type(server.world) ~= 'string' or server.world == '' then return nil end
  return string.format('%d:%s:%s:%s', #host, host:lower(), server.port or '', server.world:lower())
end

mq.bind('/marketmule', function()
  open = true
end)
hs.menu('Market Mule', '/marketmule')

hs.ui_function('state', function(idle)
  if idle and not open then return false end
  return { open = open, activityAvailable = Activity.available(hs), quoteScope = quoteScope() }
end)
hs.ui_function('close', function()
  open = false
end)
local stockWindows = { BazaarWnd = true, BazaarSearchWnd = true, BarterWnd = true, BarterSearchWnd = true,
  QuantityWnd = true }
local function windowOpen(name)
  local accessor = mq.TLO and mq.TLO.Window
  if not accessor then return nil end
  local window = accessor(name)
  if not window or not window.Open then return nil end
  return window.Open()
end
hs.ui_function('stock_open', function(name)
  if not stockWindows[name] then return false end
  -- A denied read raises in the host. An unknown state must never count as closed.
  local ok, value = pcall(windowOpen, name)
  if ok and type(value) == 'boolean' then return value end
end)
hs.ui_function('activity', function()
  return Activity.rows(hs)
end)
hs.ui_function('quote_get', function(name)
  return quotes:get(quoteScope(), Quotes.key(name))
end)
hs.ui_function('quote_put', function(name, rows, partial)
  local scope, key = quoteScope(), Quotes.key(name)
  local ok, problem = quotes:put(scope, key, rows, partial)
  return { entry = ok and quotes:get(scope, key) or nil, problem = problem }
end)

-- Hailstone ends a script if a UI callback exceeds 50 ms. Save on the script's
-- time-sliced coroutine so reading and serializing a full cache can yield.
local warned = false
while quotes.deferred do
  mq.delay(warned and 30000 or 100)
  local ok, problem = quotes:flush()
  if not ok and not warned then
    hs.chat('Market Mule: ' .. problem .. ' Quotes are available in this session. Retrying in 30 seconds.')
  end
  warned = not ok
end
