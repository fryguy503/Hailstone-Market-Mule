local registered_command, menu_entry
local functions = {}
local activity_rows = {
  { when = 1796325900, source = 'offline-barter', text = 'You bought 1 Blue Diamond from Sablefox for No Money.' },
  { when = 1796325800, source = 'offline-trader', text = 'You sold 2 Velium Bars to Fenwick for 200p .' },
}
local host = {
  menu = function(label, command) menu_entry = { label, command } end,
  ui_function = function(name, callback) functions[name] = callback end,
}
package.loaded.hailstone = host
local stock = { BazaarWnd = true, BarterWnd = false }
package.loaded.mq = {
  TLO = { Window = function(name)
    assert(stock[name] ~= nil, 'unexpected stock window query')
    return { Open = function() return stock[name] end }
  end },
  bind = function(command, callback)
    assert(command == '/marketmule')
    registered_command = callback
  end,
}

dofile('init.lua')
assert(menu_entry[1] == 'Market Mule' and menu_entry[2] == '/marketmule')
assert(functions.state().open == false)
assert(functions.state(true) == false, 'hidden idle polling needs no state table')
registered_command()
assert(functions.state().open == true and functions.state(true).open == true)
functions.close()
assert(functions.state().open == false)

assert(functions.state().activityAvailable == false)
assert(#functions.activity() == 0)
host.market_activity = function() return activity_rows end
assert(functions.state().activityAvailable == true)
assert(functions.activity() == activity_rows)
host.market_activity = function() error('read denied') end
assert(#functions.activity() == 0)
assert(functions.stock_open('BazaarWnd') == true)
assert(functions.stock_open('BarterWnd') == false)
assert(functions.stock_open('UnrelatedWnd') == false)
package.loaded.mq.TLO.Window = function() error('read denied') end
assert(functions.stock_open('BazaarWnd') == nil)
package.loaded.mq.TLO.Window = nil
assert(functions.stock_open('BazaarWnd') == nil)

assert(functions.state().quoteScope == nil)
local peer = { host = 'login.example.net', port = 5999, world = 'Test Bazaar' }
host.server = function() return peer end
local scope = functions.state().quoteScope
assert(type(scope) == 'string' and scope ~= '')
local rows = { { name = 'Ruby', cost = 1000, qty = 4, seller = 'Gemhand' } }
assert(functions.quote_put('Ruby', rows, false).entry.scope == scope)
assert(functions.quote_get('ruby').rows[1].cost == 1000)
peer.world = 'Other Bazaar'
assert(functions.quote_get('Ruby') == nil)
assert(functions.quote_put('Ruby', {}, false).entry.scope ~= scope)
peer.world = 'Test Bazaar'
assert(#functions.quote_get('Ruby').rows == 1)

-- Exercise the actual registration and time-sliced persistence loop. Keep the
-- files in memory and resume explicitly to avoid depending on a wall clock.
local mq, writes, warnings = package.loaded.mq, 0, 0
mq.configDir = 'mock-config'
mq.delay = coroutine.yield
mq.pickle = function(_, data)
  writes = writes + 1
  if writes < 3 then error('write failed') end
  assert(data.content.version == 2 and data.content.entries[1].rows == 'Ruby\tGemhand\t4\t1000\n')
end
host.chat = function(text)
  warnings = warnings + 1
  assert(text:find('Retrying'))
end
local run = coroutine.create(assert(loadfile('init.lua')))
local oldDofile = dofile
dofile = function() error('no stored quotes') end
local function pulse(wait)
  local ok, delay = coroutine.resume(run)
  assert(ok, delay)
  assert(delay == wait)
end
pulse(100)
assert(functions.quote_put('Ruby', rows, false).entry)
assert(functions.quote_get('Ruby').rows[1].cost == 1000 and writes == 0)
pulse(30000)
pulse(30000)
assert(warnings == 1 and writes == 2)
pulse(100)
pulse(100)
assert(writes == 3 and warnings == 1)
dofile = oldDofile
print('Market Mule activity, command registration, and server-scoped quote forwarding passed.')
