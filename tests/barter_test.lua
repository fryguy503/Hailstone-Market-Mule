-- SPDX-License-Identifier: MIT
-- Exercise the Barter editor through the same rows, fields and buttons as the
-- Modern window. The stock model accepts singleton quantities without a dialog.
local function noop() end
local function yes() return true end
local keys, event, disabled, messages, shown = {}, {}, {}, {}, {}
ui = {
  GetIO = function() return keys end, GetCursorScreenPos = function() return 0, 0 end,
  PushClipRect = noop, PopClipRect = noop, SetCursorScreenPos = noop, EndChild = noop, Dummy = noop,
}
local D = {
  box = noop, line = noop, item = noop, scroll = yes, measure = function(t) return #t * 6 end,
  coins = tostring, text = function(_, _, text) messages[text] = true end,
}
function D.input(id, value)
  return event[id] or value, event[id] ~= nil, event.enter == id
end
function D.button(id, _, _, _, _, _, _, options)
  disabled[id] = options and options.disabled or false
  return event.click == id and not disabled[id]
end
function D.table(id, _, _, _, _, _, _, rows)
  shown[id] = rows
  if event[id] then return rows[event[id]] end
end

local function item(index, name, qty)
  return { index = index, texts = { "", name, tostring(qty) } }
end
local line = { index = 0, texts = { "X", "", "Linen", "2", "1p + items" } }
local lists = {
  BuyLineList = { line }, ItemSearchList = { item(0, "Wool", 0) },
  CompensationList = { item(0, "Thread", 5) }, InventoryList = { item(0, "Thread", 8), item(1, "Silk", 1) },
}
local selected = { BuyLineList = 0, ItemSearchList = -1 }
local fields = { CompensationPlat = "1", CountEdit = "2" }
local dialog, qty, refuse, saves, editorToggle, savedToggle = nil, nil, false, 0, "X"
local M, W, windows = { Tip = noop }, {}, {}
local revisions = {}
function M.Rows(_, id) return lists[id], selected[id] or -1, {}, revisions[id] or 1 end
function M.Refresh(_, id) revisions[id] = (revisions[id] or 1) + 1 end
function M.Split(n) return { n // 1000, n // 100 % 10, n // 10 % 10, n % 10 } end
function M.ParseCoins(text) return tonumber(text:match("(%d+)p")) * 1000 end
function W.Text(_, id) return fields[id] or "" end
function W.State(_, id)
  if id == "BuyLineModifyButton" then return selected.BuyLineList >= 0 end
  if id == "BuyLineAddButton" then return selected.ItemSearchList >= 0 end
  return true
end
function windows.ListInfo(_, id) return #lists[id], nil, selected[id] end
function windows.ListRow(_, id, n) return lists[id][n + 1].texts end
function windows.ListClick(_, id, n)
  selected[id] = n
  if id == "BuyLineList" then editorToggle = line.texts[1] end
  return true
end
function windows.SetText(_, id, value)
  if id == "QTYW_SliderInput" then qty = tonumber(value) else fields[id] = value end
  return true
end
local function change(button, delta)
  local goods = lists.CompensationList
  if button == "InventoryRemoveButton" then
    local i = selected.CompensationList + 1
    local remaining = tonumber(goods[i].texts[3]) - delta
    if remaining == 0 then table.remove(goods, i) else goods[i].texts[3] = tostring(remaining) end
  elseif button == "InventoryAddButton" then
    local name = lists.InventoryList[selected.InventoryList + 1].texts[2]
    for _, row in ipairs(goods) do
      if row.texts[2] == name then row.texts[3] = tostring(tonumber(row.texts[3]) + delta); return end
    end
    goods[#goods + 1] = item(#goods, name, delta)
  else fields[button] = tostring(delta) end
end
function windows.ClickChild(_, id)
  if id == "QTYW_Accept_Button" then
    assert(dialog and dialog ~= "unrelated")
    change(dialog, qty)
    dialog = nil
  elseif id == "InventoryRemoveButton" or id == "InventoryAddButton" then
    local list = id == "InventoryAddButton" and "InventoryList" or "CompensationList"
    if not refuse then
      if lists[list][selected[list] + 1].texts[3] == "1" then change(id, 1) else dialog = id end
    end
  elseif id:match("^Compensation") then dialog = id
  elseif id == "BuyLineActiveButton" then line.texts[1] = ""
  elseif id == "BuyLineModifyButton" or id == "BuyLineAddButton" then
    if not refuse then
      savedToggle, saves = editorToggle, saves + 1
      selected.BuyLineList, selected.ItemSearchList = -1, -1
    end
  end
  return true
end
local bench = arg and arg[1] == "--bench"
local manage = dofile(bench and arg[2] or "ui/modern/lib/market_mule_manage_view.lua")({
  API = {}, D = D, M = M, W = W, windows = windows, shown = yes,
  stockOpen = function(id) return id == "QuantityWnd" and dialog ~= nil end,
  readMode = noop, marketStats = noop, Prices = dofile("ui/modern/lib/market_mule_prices.lua"),
})
local function draw(e)
  event, messages, disabled = e or {}, {}, {}
  manage.barter(0, 0, 1136, 600, 1)
end
local function click(id) draw({ click = id }) end
local goods = lists.CompensationList
local thread = "goods-qty-0:Thread"

-- lua tests/barter_test.lua --bench [path to another market_mule_manage_view.lua]
-- Measures only the Lua editor against the stub bridge, excluding rendering.
if bench then
  for i = 2, 200 do
    lists.BuyLineList[i] = { index = i - 1, texts = { "X", "", "Item " .. i, "2", "1p" } }
  end
  for i = 3, 300 do lists.InventoryList[i] = item(i - 1, "Good " .. i, 10) end
  for i = 1, 20 do draw() end
  assert(#shown["buy-lines"] == 200 and disabled["save-buy-line"] == false)
  collectgarbage("collect")
  collectgarbage("stop")
  local kb, start = collectgarbage("count"), os.clock()
  for i = 1, 300 do draw() end
  local us, used = (os.clock() - start) * 1000000 / 300, (collectgarbage("count") - kb) / 300
  collectgarbage("restart")
  print(("Barter editor, 200 orders and 300 inventory entries, %.1f KiB/draw, %.1f us/draw"):format(used, us))
  return
end

draw()
local first = shown["buy-lines"]
draw()
assert(shown["buy-lines"] == first, "reuse unchanged buy orders")
click("toggle-buy-line")
draw()
assert(shown["buy-lines"] ~= first and not shown["buy-lines"][1].enabled, "refresh on stock revision")
assert(editorToggle == "", "inactive Pause must also refresh the stock editor")
draw({ [thread] = "1e1" })
assert(disabled["apply-goods"] and disabled["save-buy-line"])
draw({ [thread] = "3" })
click("save-buy-line")
assert(saves == 0 and disabled["save-buy-line"], "unapplied edits must not silently save old quantities")
keys.shift = true
click("apply-goods")
assert(not dialog and goods[1].texts[3] == "5")
keys.shift = false
click("apply-goods")
assert(goods[1].texts[3] == "3" and not dialog)
draw({ [thread] = "4", enter = thread })
assert(goods[1].texts[3] == "4", "Enter adjusts an existing quantity")
click("find-goods")
draw({ ["available-goods"] = 2 })
refuse = true
click("add-selected-goods")
assert(messages["This trade item could not be added."] and #goods == 1)
refuse = false
click("add-selected-goods")
draw()
assert(#goods == 2 and not disabled["save-buy-line"] and not messages["This trade item could not be added."])
click("drop-goods-1:Silk")
assert(#goods == 1 and not messages["This trade item could not be removed."])
goods[2] = item(1, "Silk", 1)
draw({ [thread] = "3", ["goods-qty-1:Silk"] = "0" })
click("apply-goods")
assert(#goods == 1 and goods[1].texts[3] == "3", "batch can remove one item and change another")
draw({ ["offer-price-gold"] = "3", ["wanted-qty"] = "0" })
assert(disabled["save-buy-line"])
draw({ ["wanted-qty"] = "6" })
dialog = "unrelated"
click("save-buy-line")
assert(dialog == "unrelated" and saves == 0)
dialog, keys.ctrl = nil, true
click("save-buy-line")
assert(saves == 0 and not dialog)
keys.ctrl = false
line.texts[4] = "1"
M.Refresh("BarterWnd", "BuyLineList")
click("save-buy-line")
assert(messages["Order changed. Select it again."] and saves == 0, "a live fill invalidates old terms")
line.texts[4], refuse = "2", true
M.Refresh("BarterWnd", "BuyLineList")
click("save-buy-line")
assert(messages["Buy Line refused. Check Activity."] and saves == 0)
refuse = false
click("save-buy-line")
assert(savedToggle == "" and saves == 1 and fields.CountEdit == "6" and fields.CompensationGold == "3")
click("new-buy-line")
assert(#shown["wanted-items"] == 1)
click("cancel-wanted")
draw()
assert(messages["Select a Buy Line to edit its quantity and offer."])
click("new-buy-line")
draw({ ["wanted-items"] = 1 })
assert(selected.ItemSearchList == 0)
draw({ ["offer-price-platinum"] = "0", ["offer-price-gold"] = "0" })
click("save-buy-line")
assert(saves == 2 and fields.CompensationPlat == "0" and fields.CompensationGold == "0", "goods-only offer")
print("Market Mule Barter editor tests passed")
