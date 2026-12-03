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
registered_command()
assert(functions.state().open == true)
functions.close()
assert(functions.state().open == false)

assert(functions.state().activityAvailable == false)
assert(#functions.activity() == 0)
host.market_activity = function() return activity_rows end
assert(functions.state().activityAvailable == true)
assert(functions.activity() == activity_rows)
assert(functions.stock_open('BazaarWnd') == true)
assert(functions.stock_open('BarterWnd') == false)
assert(functions.stock_open('UnrelatedWnd') == false)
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
print('Market Mule activity, command registration, and server-scoped quote forwarding passed.')
