-- SPDX-License-Identifier: MIT
-- Exercise the actual Find Buyers body with a stock list whose middle rows
-- can change before Modern's incremental M.Rows cache notices.
local root = "ui/modern/lib/"
local create = dofile(root .. "market_mule_market_view.lua")
local Prices = dofile(root .. "market_mule_prices.lua")
local frame, revision, selected, field, busy, visible = 0, 0, -1, "", false, false
local allowed, ignored, setAllowed, shown, scope = true, false, true, false, 0
local live, rows, details = {}, {}, {}
local click, popup, labels, enabled, keys, count = nil, nil, {}, {}, {}, 0
local queried, sells, picks, refreshes, actions = 0, {}, 0, 0, {}
local function noop() end
local function text(value) labels[#labels + 1] = value end
local function has(value) return table.concat(labels, "\n"):find(value, 1, true) ~= nil end
local function order(index, name, qty, offer, buyer)
  return { index = index, texts = { "", name, tostring(qty), offer, buyer, "Sell" } }
end
local function results()
  rows = {
    order(0, "Ruby", 2, "1p ", "Asha"), order(1, "Ruby", 1, "3p + items", "Merle"),
    order(2, "Ruby", 1, "4p ", "Me"),
  }
  live, selected, revision = { rows[1], rows[2], rows[3] }, -1, revision + 1
  details = { { "", "Linen", "3" }, { "", "Thread", "1" } }
end
local windows = {
  ChildState = function(_, id)
    if id == "SearchButton" then return not busy end
    return selected >= 0
  end,
  SetText = function(_, _, value)
    if setAllowed then field = value:sub(1, 63) end
    return setAllowed
  end,
  ClickChild = function(_, id)
    if id == "SearchButton" then
      if not ignored then
        queried, busy, selected, revision = queried + 1, true, -1, revision + 1
        rows, live = {}, {}
      end
    else
      actions[#actions + 1] = id
    end
    return true
  end,
  ComboInfo = function() return { "All Barterers", "Local Barterers" }, scope end,
  ListInfo = function(_, id)
    if id == "DetailsList" then return #details, 3, -1 end
    return #live, 6, selected
  end,
  ListRow = function(_, id, index)
    if id == "DetailsList" then return details[index + 1] end
    local row = live[index + 1]
    return row and row.texts
  end,
  ListClick = function(_, id, index, button, column)
    assert(id == "BuyLineList" and button == "left" and live[index + 1])
    if column == 1 then
      picks, selected = picks + 1, index
    else
      assert(column == 5 and selected == index)
      sells[#sells + 1] = index
    end
    return true
  end,
}
local D = {
  colors = { frame = {}, edge = {} }, drawCoins = noop, box = noop, line = noop, item = noop,
  measure = function(value) return #value * 6 end, text = function(_, _, value) text(value) end,
  scroll = function() return false end, coins = function(value) return tostring(value // 1000) .. " pp" end,
  input = function(_, current)
    if click == "edit" then return "Sapphire", true, false end
    return current, false, click == "enter"
  end,
  button = function(id, _, _, _, _, _, _, opts)
    enabled[id] = not opts.disabled
    return click == id and enabled[id]
  end,
  table = function(_, _, _, _, _, _, _, entries, opts)
    count = #entries
    if click == "tooltip" then text(opts.tooltip(entries[2])) end
    if type(click) == "number" then return entries[click] end
  end,
}
ui = {
  MemoFrame = function() return frame end, GetIO = function() return keys end,
  Col = {}, StyleVar = {}, ComboFlags = {},
  PushStyleColor = noop, PopStyleColor = noop, PushStyleVar = noop, PopStyleVar = noop,
  PushClipRect = noop, PopClipRect = noop, SetCursorScreenPos = noop, SetNextItemWidth = noop,
  BeginCombo = function() return false end, EndChild = noop,
  BeginPopup = function(id) return popup == id end, OpenPopup = function(id) popup = id end,
  CloseCurrentPopup = function() popup = nil end, EndPopup = noop, Text = text, SameLine = noop,
  PushTextWrapPos = noop, PopTextWrapPos = noop, BeginDisabled = noop, EndDisabled = noop,
  Button = function(label) return click and label:find("##" .. click, 1, true) end,
}
local ctx = {
  D = D, windows = windows, Prices = Prices, W = { Text = function() return field end },
  M = {
    ParseCoins = function(offer) return tonumber(offer:match("(%d+)p")) * 1000 end,
    Rows = function() return rows, selected, {}, revision end,
    Refresh = function() refreshes = refreshes + 1 end, Tip = noop,
  },
  characterKey = function() return "me" end,
  stockOpen = function(id) if id == "QuantityWnd" then return shown end return visible end,
  openModel = function() visible = allowed; return visible end,
}
local page = create(ctx)
local function draw(action)
  click, frame, labels, enabled, count = action, frame + 1, {}, {}, 0
  page.draw(0, 0, 1100, 500, 1)
end
draw()
assert(count == 0 and has("Search by item name"))
assert(page.compare("Ruby") and queried == 1)
draw()
assert(count == 0 and has("Waiting for buyers"))
results()
draw()
assert(count == 3 and not enabled.sellBuyer and page.quote("Ruby", "me").high == 3000)
draw("sellBuyer")
assert(not popup and #sells == 0, "the highest row is not an implicit sale target")
draw(3)
assert(not enabled.sellBuyer and has("own order"))
draw(2)
assert(enabled.sellBuyer and selected == 1)
draw("tooltip")
assert(has("3 × Linen + 1 × Thread"))
draw("BuyLineInspectButton")
draw("FindButton")
assert(actions[1] == "BuyLineInspectButton" and actions[2] == "FindButton")
draw("sellBuyer")
assert(popup and has("Sell Ruby to Merle?") and has("3 pp") and has("3 × Linen") and has("immediately"))
draw("cancel-buyer-sale")
assert(not popup and #sells == 0)
draw("sellBuyer")
keys.shift = true
draw("confirm-buyer-sale")
assert(popup and #sells == 0 and has("modifier keys"))
keys = { ctrl = true }
draw("confirm-buyer-sale")
assert(popup and #sells == 0)
keys, shown = {}, true
draw("confirm-buyer-sale")
assert(popup and #sells == 0 and has("quantity dialog"))
shown = false
details[1][3] = "1"
draw("confirm-buyer-sale")
assert(not popup and #sells == 0, "goods changed after review")
draw(2)
draw("sellBuyer")
local before = refreshes
live[2] = order(1, "Ruby", 1, "3p + items", "Different")
draw("confirm-buyer-sale")
assert(not popup and #sells == 0 and refreshes > before, "same count and endpoints, different middle buyer")
local previous = picks
draw(2)
assert(picks == previous and not enabled.sellBuyer and has("Offer changed"))
results()
draw(2)
draw("sellBuyer")
draw("confirm-buyer-sale")
assert(#sells == 1 and sells[1] == 1 and not popup)
draw(1)
draw("sellBuyer")
assert(has("quantity dialog"))
selected = 1
draw("confirm-buyer-sale")
assert(not popup and #sells == 1, "a different stock selection stops the sale")

assert(not page.compare("Sapphire"), "cooldown")
draw()
assert(has("busy") and count == 0 and not page.quote("Ruby", "me"))
busy, allowed = false, false
draw("enter")
assert(has("Could not open") and count == 0)
allowed, setAllowed = true, false
draw("enter")
assert(has("Could not set") and count == 0)
setAllowed, ignored = true, true
draw("enter")
assert(has("did not start") and count == 0)
assert(not page.compare(("x"):rep(64)) and queried == 1)
ignored = false
shown = true
assert(not page.compare("Ruby") and queried == 1, "a stock quantity dialog retains its original order list")
shown = false
assert(page.compare("Ruby") and queried == 2)
results()
draw(2)
live[2] = order(1, "Ruby", 1, "1p + items", "Merle")
draw("sellBuyer")
assert(not popup and #sells == 1, "price changed before review")
results()
details = {}
draw(2)
assert(not enabled.sellBuyer and has("unavailable"), "incomplete goods disable sales")
draw("edit")
assert(count == 0 and has("update offers"), "a changed draft must not imply old results match")
busy = false
assert(page.compare("Ruby"))
results()
scope = 1
draw()
assert(count == 0 and has("changed or closed"))
busy = false
assert(page.compare("Rub"))
results()
draw()
assert(has("No exact match") and not enabled.sellBuyer)
visible = false
draw()
assert(count == 0 and has("closed"), "closing the stock search invalidates remaining offers")

-- Current Hailstone can distinguish orders whose visible cells and compensation names match.
local token, disabled, deny, activations = 9007199254740993, false, false, 0
local clickOrder = windows.ListClick
windows.ListClick = function() error("Never retry an unchecked click") end
windows.Shown = function() error("A quantity check must not claim the window") end
windows.PeekShown = function(name) assert(name == "QuantityWnd"); return shown end
windows.ListRange = function(name, id, index, size)
  assert(name == "BarterSearchWnd" and id == "BuyLineList" and size == 1)
  if not token then return nil end
  local row = {table.unpack(live[index + 1].texts)}
  row.token, row.index, row.disabled = token, index, disabled
  return revision, {row}, #live
end
windows.ListActivate = function(name, id, index, value, button, column)
  activations = activations + 1
  assert(value == token, "the reviewed token must retain its full integer value")
  if deny then return false end
  return clickOrder(name, id, index, button, column)
end
ctx.API = {Supports = function(module, member) return module == "windows" and windows[member] ~= nil end}
ctx.stockOpen = function(id) if id ~= "QuantityWnd" then return visible end end
page = create(ctx)
shown, busy = true, false
assert(not page.compare("Ruby"), "the stock quantity dialog stays visible")
shown = false
assert(page.compare("Ruby"))
results()
draw(2)
draw("sellBuyer")
assert(popup and activations == 1)
token = token + 1
draw("confirm-buyer-sale")
assert(not popup and #sells == 1 and activations == 1, "a lookalike replacement cannot be sold")
disabled = true
draw(2)
assert(not enabled.sellBuyer and activations == 1)
disabled, token = false, nil
draw(2)
assert(not enabled.sellBuyer and activations == 1)
token = 42
draw(2)
draw("sellBuyer")
deny = true
draw("confirm-buyer-sale")
assert(not popup and #sells == 1 and activations == 3, "the host may refuse the final activation")
deny = false
draw(2)
draw("sellBuyer")
draw("confirm-buyer-sale")
assert(not popup and #sells == 2 and activations == 5)
print("Market Mule buyer queries, order identity, compensation and sale review passed.")
