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
hs.ui_function('activity', function()
  return Activity.rows(hs)
end)
