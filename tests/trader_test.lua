-- SPDX-License-Identifier: MIT
-- Drive the Modern editor with an independent current stock row for each
-- displayed snapshot. A price action must resolve its exact copy again.
local root = "ui/modern/lib/"
local function noop() end
local function yes() return true end
local view, click, input, hit, labels, keys = {}, nil, {}, nil, {}, {}
local now, active, selected, group, current, dialog, units, saves, clears = 0, false, 1, true, 1000, nil, 0, 0, 0
local live = {
  { "0", "Linen", "4", "1000", "0", "31", "1", "alpha" },
  { "1", "Linen", "2", "2000", "0", "31", "2", "beta" },
  { "2", "Silk", "1", "0", "0", "32", "2", "gamma" },
}
local rows
local function snapshot()
  rows = {}
  for i, fields in ipairs(live) do rows[i] = { index = i - 1, texts = { table.unpack(fields) } } end
end
snapshot()
ui = {
  GetIO = function() return keys end, GetTime = function() return now end, GetCursorScreenPos = function() return 0, 0 end,
  GetSetting = function() return "0" end, PushClipRect = noop, PopClipRect = noop, SetCursorScreenPos = noop,
  EndChild = noop, Dummy = noop,
}
local D = {
  box = noop, line = noop, item = noop, scroll = yes, measure = function(t) return #t * 6 end,
  coins = tostring, text = function(_, _, t) labels[t] = true end,
}
function D.input(id, value)
  view[id] = input[id] or value
  return view[id], input[id] ~= nil
end
function D.button(id, label, _, _, _, _, _, options)
  view[id] = label
  return click == id and not (options and options.disabled)
end
function D.table(id, _, _, _, _, _, _, data)
  view[id] = data
  if id == "ware-table" and hit then return data[hit] end
end
local M, W, windows = { Tip = noop, Refresh = snapshot }, {}, {}
function M.Rows() return rows, selected - 1, {1,2,3,4,5,6,7,8} end
function M.Split(n) return { n // 1000, n // 100 % 10, n // 10 % 10, n % 10 } end
function W.Text(_, field) return tostring(M.Split(current)[tonumber(field:sub(-1)) + 1]) end
function W.State(_, field)
  if field == "BZW_Remove_Button" then return active and current > 0 end
  return true, field == "BZR_BazaarSlot" .. (selected - 1)
end
windows.ChildState = W.State
function windows.ListRow(_, _, index) return live[index + 1] end
function windows.ListClick(_, _, index)
  selected, group = index + 1, false
  current = tonumber(live[selected][4])
  return true
end
function windows.SetText(_, _, text) units = tonumber(text); return true end
function windows.ClickChild(_, field)
  if field:match("^BZW_Money") then
    assert(not dialog and not group)
    dialog = tonumber(field:sub(-1)) + 1
  elseif field == "QTYW_Accept_Button" then
    local weights = { 1000, 100, 10, 1 }
    current = current + weights[dialog] * (units - M.Split(current)[dialog])
    dialog = nil
  elseif field == "BZW_SetPrice_Button" then
    assert(not group, "stock group selection would overwrite other copies")
    saves = saves + 1
    live[selected][4] = tostring(current)
  elseif field == "BZW_Clear_Button" then
    assert(not group)
    clears, current, live[selected][4] = clears + 1, 0, "0"
  else error("unexpected click " .. field) end
  return true
end
local quote = { state = "fresh", entry = { when = os.time(), rows = {} },
  stats = { low = 1234, high = 1234, median = 1234, mean = 1234, count = 1, units = 1 } }
local ctx = {
  API = { inventory = { SlotItem = noop } }, M = M, W = W, D = D, windows = windows,
  Prices = dofile(root .. "market_mule_prices.lua"), shown = yes, canRefreshTrader = yes,
  readMode = function() if active then return "trader" end end,
  characterKey = function() return "Shopkeeper" end, stockOpen = function() return dialog ~= nil end,
  research = { select = noop, snapshot = function() return quote end },
}
local create = dofile(root .. "market_mule_manage_view.lua")
local manager = create(ctx)
local function draw(id, text, index)
  click, input, hit, view, labels = id, text or {}, index, {}, {}
  manager.trader(0, 0, 1168, 600, 1)
end
dialog = 1
draw(nil, nil, 2)
assert(selected == 1, "a stock quantity dialog is still editing the first item")
ctx.API.Supports = function(module, member) return module == "windows" and member == "PeekShown" end
ctx.stockOpen = noop
windows.PeekShown = function(name) assert(name == "QuantityWnd"); return dialog ~= nil end
windows.Shown = function() error("a passive quantity read cannot claim the stock window") end
manager = create(ctx)
draw(nil, nil, 2)
assert(selected == 1, "a visible stock dialog blocks switching even when the Window TLO is unavailable")
dialog = nil
draw(nil, { ["filter-wares"] = "siLK" })
assert(#view["ware-table"] == 1 and not view["set-price"], "filtered-out selections are not editable")
draw("clear-filter")
draw("unpriced-only")
assert(#view["ware-table"] == 1 and view["ware-table"][1].name == "Silk")
draw("clear-filter")
draw("match-lowest")
draw()
assert(view["trade-price-gold"] == "2" and saves == 0)
draw("undo-price")
draw()
assert(view["trade-price-gold"] == "" and saves == 0)
quote.state = "stale"
draw("match-lowest")
draw()
assert(not view["undo-price"], "stale asks cannot be matched")
draw(nil, { ["trade-price-platinum"] = "12" })
draw("set-price")
assert(saves == 1 and live[1][4] == "12000" and live[2][4] == "2000")
draw(nil, nil, 2)
draw(nil, { ["trade-price-silver"] = "9" })
keys.shift = true
draw("set-price")
keys.shift = false
assert(saves == 1 and not dialog)
live[2][8] = "replacement"
draw("set-price")
assert(saves == 1 and labels["This item changed. Refresh and select it again."])
active = true
draw("clear-price")
assert(clears == 0 and labels["End Trader to manage matching copies separately."])
live[3][4], live[3][5] = "3000", "1"
snapshot()
now = 1
draw(nil, nil, 3)
current = 0 -- unfinished stock edit hides the remove button
draw("clear-price")
assert(clears == 0 and labels["Clearing the price also withdraws this live listing."])
draw("undo-price")
live[3][5] = "0" -- a stale snapshot also hides the listing
snapshot()
now = 2
draw("clear-price", { ["trade-price-platinum"] = "2" })
assert(clears == 0 and labels["Clearing the price also withdraws this live listing."])
draw("undo-price")
draw("clear-price")
draw("clear-price")
assert(clears == 1 and live[3][4] == "0")
print("Market Mule Trader filtering, drafts, exact-copy pricing and withdrawal guards passed.")
