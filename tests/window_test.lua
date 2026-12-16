-- SPDX-License-Identifier: MIT
-- Load the actual top-level Modern window. The stock Barter model saves all
-- Buy Lines on close, and closing an active Buyer would also end its mode.
local function noop() end
local function yes() return true end
local root, loadFile = "ui/modern/", dofile
local run, event, open, buyer, opens, closes, stock = nil, {}, false, false, 0, 0, {}
local allowed, time, player, events, scope, session = true, 0, "First", nil, "World", true
local D = { reset = noop, tag = function() return 10 end, measure = function() return 20 end,
  line = noop, text = noop, box = noop, icon = noop }
function D.button(id, _, _, _, _, _, _, options)
  return id == event.click and not (options and options.disabled)
end
function D.input(_, value) return event.filter or value end
function D.table(id, _, _, _, _, _, _, rows) if id == "activity" then events = rows end end
local plugin = {}
local states, lookups = 0, 0
function plugin.state(idle)
  if idle and not open then return false end
  states = states + 1
  return { open = open, activityAvailable = true, quoteScope = scope }
end
function plugin.stock_open(screen)
  if allowed then return stock[screen] == true end
end
function plugin.close() open = false end
function plugin.activity()
  return {
    { when = -1, text = "You bought 1 Good for Nothing for 12p.", source = "offline-barter" },
    { when = "bad", text = "You sold Silk for 30p.", source = "offline-trader" },
    { text = "Not a market notice", source = "other" },
  }
end
local windows = {}
function windows.Show(screen, value)
  if screen == "BarterWnd" then
    if value then opens = opens + 1 else closes = closes + 1; assert(not buyer) end
  end
  stock[screen] = value
end
function windows.ChildState(_, child) return child == "OfflineModeButton" and buyer end
function windows.ClickChild(_, child)
  assert(child == "StartStopButton")
  buyer = not buyer
  return true
end
hs = { UI = { session = { InGame = function() return session end }, windows = windows,
  plugins = { Get = function() return plugin end },
  character = { Name = function() lookups = lookups + 1; return player end } } }
ui = {
  window = function(_, fn) run = fn end, GetTime = function() return time end,
  SetNextWindowFocus = noop, BeginPopup = function() return false end,
  GetSetting = noop, PushClipRect = noop, PopClipRect = noop,
}
local function manager(ctx)
  return { reset = noop, hasExactWares = yes, trader = noop, barter = function()
    if not ctx.shown("BarterWnd") then assert(ctx.openModel("BarterWnd")) end
  end }
end
local modules = {
  ["lib/hud.lua"] = { Window = function(_, _, opts, body)
    if event.close then opts.onClose() else body(0, 0, 1200, 820, 1) end
  end },
  ["lib/market_mule_design.lua"] = D,
  ["lib/widgets.lua"] = { Text = function() return "Activity" end },
  ["lib/markets.lua"] = { Refresh = noop, Tip = noop, ParseCoins = function(s) return tonumber(s:match("^(%d+)p$")) end },
  ["lib/stml.lua"] = { Lines = function() return { { { "Current session" } } } end },
  ["lib/market_mule_manage_view.lua"] = manager,
  ["lib/market_mule_market_view.lua"] = function() return { reset = noop, draw = noop } end,
}
dofile = function(path) return modules[path] or loadFile(root .. path) end
assert(rawget(_G, "eq") == nil, "the current host only provides hs.UI")
dofile("market_mule.lua")
dofile = loadFile
local function frame(click, filter)
  time = time + 0.1
  event = { click = click, filter = filter, close = click == "close" }
  run()
end
frame()
assert(states == 0 and lookups == 0)
open = true
frame("tab-barter")
frame()
assert(opens == 1 and closes == 0 and stock.BarterWnd, "keep the model open while editing")
frame("close")
assert(closes == 1 and not stock.BarterWnd, "closing saves an owned inactive model")
stock.BarterWnd, open = true, true
frame("tab-barter")
frame("close")
assert(closes == 1 and stock.BarterWnd, "never close a user-opened stock window")
open, stock.BarterWnd, allowed = true, false, false
frame("tab-barter")
assert(opens == 1, "no window changes when visibility is unknown")
allowed = true
frame("tab-barter")
stock.BarterWnd = false
frame()
frame()
assert(opens == 2, "respect manual close")
frame("reopen-barter")
assert(opens == 3 and stock.BarterWnd)
frame("begin-barter")
frame("close")
assert(buyer and closes == 1 and stock.BarterWnd, "close must not stop active Barter")
open = true
frame("tab-activity")
assert(#events == 4 and events[1].amount == -12 and events[2].when == "—")
frame("offline-only")
assert(#events == 2)
frame(nil, "SILK")
assert(#events == 1 and events[1].amount == 30)
scope = "Other World"
frame()
assert(#events == 4, "do not share filters across worlds")
frame("offline-only")
player = "Second"
frame()
assert(#events == 4, "do not share filters across characters")
session = false
frame()
print("Market Mule window ownership, permissions, Activity and session reset passed.")
