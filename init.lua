local mq = require('mq')
local hs = require('hailstone')
local Activity = require('lib.activity')

local open = false

mq.bind('/marketmule', function()
  open = true
end)
hs.menu('Market Mule', '/marketmule')

hs.ui_function('state', function()
  return { open = open, activityAvailable = Activity.available(hs) }
end)
hs.ui_function('close', function()
  open = false
end)
local stockWindows = { BazaarWnd = true, BazaarSearchWnd = true, BarterWnd = true, BarterSearchWnd = true,
  QuantityWnd = true }
hs.ui_function('stock_open', function(name)
  if not stockWindows[name] then return false end
  local accessor = mq.TLO and mq.TLO.Window
  if not accessor then return nil end
  local window = accessor(name)
  if not window or not window.Open then return nil end
  return window.Open()
end)
hs.ui_function('activity', function()
  return Activity.rows(hs)
end)
