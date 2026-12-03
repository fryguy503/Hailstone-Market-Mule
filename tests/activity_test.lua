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
package.loaded.mq = {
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
print('Market Mule activity forwarding and command registration passed.')
