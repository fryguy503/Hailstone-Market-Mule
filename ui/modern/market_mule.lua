-- SPDX-License-Identifier: MIT
-- All market actions go through Hailstone's stock window models.
local API = hs.UI
local windows = API.windows
local hud = dofile("lib/hud.lua")
local W = dofile("lib/widgets.lua")
local M = dofile("lib/markets.lua")
local Prices = dofile("lib/market_mule_prices.lua")
local T = hud.T
local C = T.color

local TRADER, BUYER = "BazaarWnd", "BarterWnd"
local BAZAAR, BARTER = "BazaarSearchWnd", "BarterSearchWnd"
local market = {
  sales = { screen = BAZAAR, list = "BZR_ItemList", field = "BZR_ItemNameInput", button = "BZR_QueryButton",
    price = Prices.listing },
  orders = { screen = BARTER, list = "BuyLineList", field = "ItemSearchEdit", button = "SearchButton",
    price = function(row) return M.ParseCoins(row.texts[4]) or 0 end },
}
local stock = {
  { "Bazaar Trader", TRADER, "trader" },
  { "Barter Buyer", BUYER, "barter" },
  { "Bazaar Search", BAZAAR, "market", "sales" },
  { "Barter Search", BARTER, "market", "orders" },
}
local view, side = "market", "sales"
local seen, visibleFromStock = {}, false
local startUntil = 0
local currentPlugin, currentState
local activityRows, activityRefresh = {}, 0

local function owner()
  return API.plugins.Get("script:market-mule")
end

local function shown(screen)
  return windows.Shown(screen) == true
end

local function openModel(screen)
  if not shown(screen) then windows.Show(screen, true) end
  seen[screen] = shown(screen)
  return seen[screen]
end

local function readMode()
  if windows.ChildState(TRADER, "BZW_OfflineMode_Button") == true then return "trader" end
  if windows.ChildState(BUYER, "OfflineModeButton") == true then return "barter" end
end

local function selectView(tab, newSide)
  view = tab
  if newSide then side = newSide end
  if tab == "market" then openModel(market[side].screen)
  elseif tab == "trader" then openModel(TRADER)
  elseif tab == "barter" then openModel(BUYER)
  else activityRefresh = 0 end
end

local function close()
  visibleFromStock = false
  if currentPlugin then currentPlugin.close() end
  local mode = readMode()
  for _, entry in ipairs(stock) do
    local screen, tab = entry[2], entry[3]
    if shown(screen) and tab ~= mode then windows.Show(screen, false) end
    seen[screen] = shown(screen)
  end
end

local function button(label, selected, disabled, width)
  if selected then ui.PushStyleColor(ui.Col.Button, C.accent[1], C.accent[2], C.accent[3], 0.28) end
  ui.BeginDisabled(disabled == true)
  local clicked = ui.Button(label, width or 0, 0)
  ui.EndDisabled()
  if selected then ui.PopStyleColor(1) end
  return clicked
end

local function editSearch(model, hint, reserved, onSearch)
  W.Edit(model.screen, model.field, { hint = hint, width = math.max(90, ui.GetContentRegionAvail() - reserved) })
  local active = ui.IsItemActive()
  local enter = model.inputActive and not active and ui.IsKeyPressed(ui.Key.Enter)
  model.inputActive = active
  ui.SameLine()
  local clicked = W.Button(model.screen, model.button, "Search", { primary = true })
  if enter and not clicked and W.State(model.screen, model.button) then
    clicked = windows.ClickChild(model.screen, model.button, "left")
  end
  if clicked then
    M.Refresh(model.screen, model.list)
    if onSearch then onSearch() end
  end
end

local function modeBar()
  local mode = readMode()
  M.Text(mode == "trader" and "Trader active" or mode == "barter" and "Barter active" or "Market modes inactive",
    mode and C.pet or C.muted)
  ui.SameLine(0, 14)
  if mode then
    local screen = mode == "trader" and TRADER or BUYER
    local offline = mode == "trader" and "BZW_OfflineMode_Button" or "OfflineModeButton"
    local stop = mode == "trader" and "BZW_End_Button" or "StartStopButton"
    if currentState and currentState.activityAvailable then
      W.Button(screen, offline, "Go to Offline Mode", {
        primary = true, tooltip = "Keep this mode active on the server after disconnecting.",
      })
    else
      button("Go to Offline Mode", false, true)
      M.Tip("Upgrade to a Hailstone build with offline market relog and Activity support.")
    end
    ui.SameLine()
    W.Button(screen, stop, mode == "trader" and "End Trader" or "Stop Barter", { danger = true })
    ui.SameLine()
    M.Caption("Stop the active mode before starting the other.")
  else
    local waiting = ui.GetTime() < startUntil
    if button("Begin Trader", false, waiting) and openModel(TRADER) then
      view = "trader"
      windows.ClickChild(TRADER, "BZW_Start_Button", "left")
      startUntil = ui.GetTime() + 3
    end
    ui.SameLine()
    if button("Start Barter", false, waiting) and openModel(BUYER) then
      view = "barter"
      windows.ClickChild(BUYER, "StartStopButton", "left")
      startUntil = ui.GetTime() + 3
    end
  end
end

local offerColumns = {
  { "Item", 0, cell = M.IconName(2), default = "asc" },
  { "Quantity", 55, cell = M.Number(3), sort = function(row) return tonumber(row.texts[3]) or 0 end },
}
local function marketColumns(model)
  local sales = model == market.sales
  return {
    { sales and "Trader" or "Buyer", 0, text = sales and 8 or 5 },
    { "Quantity", 66, cell = M.Number(3), sort = function(row) return tonumber(row.texts[3]) or 0 end },
    { sales and "Price each" or "Offer each", 135,
      cell = sales and M.PriceCell(model.price) or function(row, cell)
        local c = C.text
        ui.DrawText(cell.x, cell.y + (cell.h - cell.textH) / 2, c[1], c[2], c[3], 1, row.texts[4] or "")
      end,
      sort = model.price, default = sales and "asc" or "desc" },
  }
end
for _, model in pairs(market) do model.columns = marketColumns(model) end

local function marketGroups(model)
  local rows, _, _, revision = M.Rows(model.screen, model.list)
  if model.revision ~= revision then
    model.groups, model.byName = Prices.group(rows, model.price)
    model.revision = revision
  end
  return model.groups, model.byName
end

local function quoteMetric(label, value)
  ui.BeginGroup()
  M.Caption(label)
  M.Price(value)
  ui.EndGroup()
end

local function quoteStats(group, buying)
  quoteMetric(buying and "Lowest coin offer" or "Low ask", group.low)
  ui.SameLine(0, 20)
  quoteMetric("Average", group.mean)
  ui.SameLine(0, 20)
  quoteMetric("Median", group.median)
  ui.SameLine(0, 20)
  quoteMetric(buying and "Highest coin offer" or "High ask", group.high)
end

local function compare(itemName)
  selectView("market", "sales")
  local model = market.sales
  model.selection = itemName
  windows.SetText(model.screen, model.field, itemName)
  if W.State(model.screen, model.button) then
    windows.ClickChild(model.screen, model.button, "left")
    M.Refresh(model.screen, model.list)
    model.searched = true
  end
end

local function pickWare(name)
  if not openModel(TRADER) then return false end
  for slot = 0, 199 do
    local id = "BZR_BazaarSlot" .. slot
    local item = API.inventory.SlotItem(TRADER, id)
    if item and item.name == name then
      windows.ClickChild(TRADER, id, "left")
      view = "trader"
      return true
    end
  end
  return false
end

local function drawMarket(width, height, s)
  if button("For Sale", side == "sales") then selectView("market", "sales") end
  ui.SameLine()
  if button("Buy Orders", side == "orders") then selectView("market", "orders") end
  local model = market[side]
  if not shown(model.screen) then openModel(model.screen) end
  if not shown(model.screen) then
    M.Caption("The server or this zone does not offer this market search.")
    return
  end
  local buying = side == "orders"
  local startY = select(2, ui.GetCursorScreenPos())
  editSearch(model, buying and "Item to sell" or "Item name", buying and 250 * s or 222 * s, function()
    model.searched = true
  end)
  ui.SameLine()
  if buying then
    W.Combo(model.screen, "PlayerCombo", { width = 155 * s })
  else
    W.Combo(model.screen, "BZR_ItemTypeCombobox", { width = 128 * s })
  end
  height = height - (select(2, ui.GetCursorScreenPos()) - startY)
  local groups, byName = marketGroups(model)
  local group = byName[model.selection] or groups[1]
  local left = math.min(270 * s, width * 0.30)
  M.BeginPanel("##market-mule-items", left, height, s)
  W.Heading("Matching items")
  for _, entry in ipairs(groups) do
    local summary = string.format("%s  ·  %d", entry.name, #entry.rows)
    if ui.Selectable(summary .. "##market-" .. entry.name, group == entry) then
      model.selection, group = entry.name, entry
    end
  end
  if #groups == 0 then
    M.Caption(model.searched and "No results so far." or "Search by item name.")
  end
  M.EndPanel()
  ui.SameLine(0, 8 * s)
  M.BeginPanel("##market-mule-quote", 0, height, s)
  if group then
    W.Heading(group.name)
    quoteStats(group, buying)
    M.Caption(string.format("%d %s · %s %s · Returned prices per item",
      #group.rows, buying and "orders" or "listings", T.Thousands(group.qty), buying and "wanted" or "available"))
    local detailsHeight = buying and math.min(height * 0.23, 112 * s) or 0
    local _, remain = ui.GetContentRegionAvail()
    local _, _, selected = M.Table(model.screen, model.list, 0, math.max(40 * s, remain - detailsHeight - 55 * s),
      model.columns, {
        icon = false, key = "market-mule-" .. side, filterKey = group.name,
        filter = function(row) return row.texts[2] == group.name end,
      })
    if selected and selected.texts[2] ~= group.name then selected = nil end
    if buying then
      M.Caption("Also gives, per item sold")
      if selected then
        M.Table(BARTER, "DetailsList", 0, detailsHeight, offerColumns, {
          icon = true, key = "market-mule-order-details", empty = "Coins only.",
        })
      else
        M.Caption("Select an order to see the compensation.")
      end
      if button("Sell to buyer…", true, selected == nil) then
        windows.ListClick(BARTER, model.list, selected.index, "left", 5)
      end
      ui.SameLine()
      W.Button(BARTER, "FindButton", "Find Buyer")
    else
      ui.BeginDisabled(selected == nil)
      W.Button(BAZAAR, "BZR_RequestItemButton", "Inspect")
      ui.SameLine()
      W.Button(BAZAAR, "BZR_FindTraderButton", "Find Trader")
      ui.EndDisabled()
      ui.SameLine()
      if button("Price my listing", true) then
        model.handoffError = not pickWare(group.name) and group.name or nil
      end
      if model.handoffError == group.name then
        M.Caption("Place this item in a Trader’s Satchel in the Bazaar to price it here.")
      end
    end
  end
  M.EndPanel()
end

local traderCoins = { "BZW_Money0", "BZW_Money1", "BZW_Money2", "BZW_Money3" }
local buyerCoins = { "CompensationPlat", "CompensationGold", "CompensationSilver", "CompensationCopper" }
local function coinButtons(screen, ids)
  M.Caption("Coins per item")
  for i, id in ipairs(ids) do
    if i > 1 then ui.SameLine(0, 4) end
    local color = M.COIN_COLOR[i]
    ui.PushStyleColor(ui.Col.Text, color[1], color[2], color[3], 1)
    W.Button(screen, id, T.Thousands(tonumber(W.Text(screen, id)) or 0) .. M.COIN_NAME[i]:sub(1, 1):lower(),
      { tooltip = M.COIN_NAME[i] .. " per item" })
    ui.PopStyleColor(1)
  end
end

local function drawTrader(width, height, s)
  if not seen[TRADER] and not openModel(TRADER) then
    M.Caption("Trader listings are available in the Bazaar.")
    return
  end
  local left = math.floor(width * 0.61)
  M.BeginPanel("##market-mule-satchels", left, height, s)
  W.Heading("Trader’s Satchels")
  local count, current = 0, nil
  for slot = 0, 199 do
    local id = "BZR_BazaarSlot" .. slot
    local item = API.inventory.SlotItem(TRADER, id)
    if item then
      local _, selected = W.State(TRADER, id)
      if selected then current = item end
      local qty = math.max(1, item.count or 1)
      if ui.Selectable(item.name .. "   × " .. qty .. "##" .. id, selected == true) then
        windows.ClickChild(TRADER, id, "left")
        current = item
      end
      count = count + 1
    end
  end
  if count == 0 then M.Caption("Put wares in a Trader’s Satchel.") end
  M.EndPanel()
  ui.SameLine(0, 8 * s)
  M.BeginPanel("##market-mule-listing", 0, height, s)
  W.Heading(current and current.name or "Listing price")
  if current then
    coinButtons(TRADER, traderCoins)
    W.ButtonRow(TRADER, {
      { "BZW_SetPrice_Button", "Set Price", { primary = true } }, { "BZW_Clear_Button", "Clear Price" },
    })
    if readMode() == "trader" then
      W.ButtonRow(TRADER, {
        { "BZW_Add_Button", "List Item" }, { "BZW_Remove_Button", "Withdraw" },
      })
    end
    if button("Compare in Market Search", false) then compare(current.name) end
  else
    M.Caption("Select a ware to set its price.")
  end
  W.Heading("Trader messages")
  W.Stml(TRADER, "BZW_BazaarText", 0, 0)
  M.EndPanel()
end

local lineColumns = {
  { "Wanted item", 0, cell = M.IconName(3), default = "asc" },
  { "Qty", 45, cell = M.Number(4) },
  { "Offer each", 135, text = 5 },
  { "On", 35, text = 1 },
}
local itemColumns = { { "Item to buy", 0, cell = M.IconName(2), default = "asc" } }
local buyerSearch = { screen = BUYER, field = "ItemSearchEdit", button = "ItemSearchButton", list = "ItemSearchList" }

local function drawBarter(width, height, s)
  if not seen[BUYER] and not openModel(BUYER) then
    M.Caption("Buy Lines are available in the Bazaar when the server allows Barter.")
    return
  end
  local left = math.floor(width * 0.48)
  M.BeginPanel("##market-mule-lines", left, height, s)
  W.Heading("My Buy Lines")
  M.Table(BUYER, "BuyLineList", 0, math.floor(height * 0.39), lineColumns, {
    icon = true, key = "market-mule-lines", empty = "Create a Buy Line for the item you want.",
  })
  W.ButtonRow(BUYER, {
    { "BuyLineRemoveButton", "Remove", {
      danger = true,
      ask = function()
        local rows, selected = M.Rows(BUYER, "BuyLineList")
        local row = rows[selected + 1]
        return row and ("Remove the Buy Line for " .. row.texts[3] .. "?") or ""
      end,
    } },
    { "BuyLineActiveButton", "Toggle Buy Line" },
  })
  W.Heading("Find an item to buy")
  editSearch(buyerSearch, "Item name", 75 * s)
  M.Table(BUYER, "ItemSearchList", 0, -1, itemColumns, {
    icon = true, key = "market-mule-buy-items", empty = "Search for an item, then select it.",
  })
  M.EndPanel()
  ui.SameLine(0, 8 * s)
  M.BeginPanel("##market-mule-buyline-editor", 0, height, s)
  W.Heading("Buy Line offer")
  coinButtons(BUYER, buyerCoins)
  M.Caption("Quantity wanted")
  W.Edit(BUYER, "CountEdit", { hint = "1", width = 105 * s })
  M.Caption("Items to give per item bought · Up to 10 kinds")
  local listH = math.max(44 * s, math.floor(height * 0.18))
  M.Table(BUYER, "CompensationList", 0, listH, offerColumns, {
    icon = true, key = "market-mule-compensation", empty = "No item compensation.",
  })
  W.ButtonRow(BUYER, {
    { "InventoryAddButton", "Add selected item" }, { "InventoryRemoveButton", "Remove from offer" },
  })
  M.Caption("Available inventory")
  ui.SameLine()
  if W.Button(BUYER, "InventoryRefreshButton", "Refresh") then M.Refresh(BUYER, "InventoryList") end
  M.Table(BUYER, "InventoryList", 0, listH, offerColumns, {
    icon = true, key = "market-mule-inventory", empty = "No tradeable items.",
  })
  M.Caption("Item offers can be filled only in the buyer’s zone.")
  W.ButtonRow(BUYER, {
    { "BuyLineAddButton", "Create Buy Line", { primary = true } },
    { "BuyLineModifyButton", "Save Buy Line", { primary = true } },
  })
  W.Heading("Barter messages")
  W.Stml(BUYER, "StatusText", 0, 0)
  M.EndPanel()
end

local function drawActivity(_, height, s)
  M.BeginPanel("##market-mule-activity", 0, height, s)
  W.Heading("Offline transactions")
  if not (currentState and currentState.activityAvailable) then
    M.Caption("Offline notices require a Hailstone build with Market Activity support.")
  else
    local now = ui.GetTime()
    if now >= activityRefresh then
      activityRows = currentPlugin.activity() or {}
      activityRefresh = now + 1
    end
    ui.BeginChild("##offline-transactions", 0, math.floor(height * 0.35), false)
    if #activityRows == 0 then M.Caption("No offline transaction notices for this character yet.") end
    for _, entry in ipairs(activityRows) do
      local from = entry.source == "offline-trader" and "Offline Trader" or "Offline Barter"
      local received = entry.when and os.date("%b %d, %Y %H:%M", entry.when)
      M.Caption(received and (from .. "  ·  Received " .. received) or from)
      ui.PushTextWrapPos(0)
      M.Text(entry.text)
      ui.PopTextWrapPos()
      ui.Separator()
    end
    ui.EndChild()
  end
  W.Heading("Trader messages this session")
  W.Stml(TRADER, "BZW_BazaarText", 0, math.floor(height * 0.25))
  W.Heading("Barter messages this session")
  W.Stml(BUYER, "StatusText", 0, math.floor(height * 0.25))
  M.EndPanel()
end

local draws = { market = drawMarket, trader = drawTrader, barter = drawBarter, activity = drawActivity }
local tabs = {
  { "market", "Market Search" }, { "trader", "Trader Listings" }, { "barter", "Barter Orders" }, { "activity", "Activity" },
}
local options = {
  shown = function() return true end,
  size = function() return 1000, 650 end,
  resizable = { 730, 555 },
  panelOpts = { opaque = true },
  onClose = close,
}

local function draw(x, y, width, height, s)
  local pad = 13 * s
  ui.SetCursorScreenPos(x + pad, y + 7 * s)
  W.Heading("Market Mule   ·   Bazaar")
  modeBar()
  ui.Separator()
  for i, tab in ipairs(tabs) do
    if i > 1 then ui.SameLine() end
    if button(tab[2], view == tab[1]) then selectView(tab[1]) end
  end
  ui.Separator()
  local startY = select(2, ui.GetCursorScreenPos())
  draws[view](width - 2 * pad, math.max(80 * s, height - (startY - y) - pad), s)
end

-- Claim the existing stock models; the add-on never duplicates their actions.
for _, entry in ipairs(stock) do
  ui.window(entry[1], function()
    if not owner() then return ui.base_window() end
    windows.Replace(entry[2])
  end)
end

ui.window("Market Mule", function()
  if not API.session.InGame() then
    seen, visibleFromStock, startUntil, activityRefresh = {}, false, 0, 0
    return
  end
  currentPlugin = owner()
  if not currentPlugin then return end
  for _, entry in ipairs(stock) do
    local screen = entry[2]
    local open = shown(screen)
    if open and not seen[screen] then
      view = entry[3]
      side = entry[4] or side
      visibleFromStock = true
    end
    seen[screen] = open
  end
  currentState = currentPlugin.state()
  if visibleFromStock or (currentState and currentState.open) then hud.Window(nil, "Market Mule", options, draw) end
  currentPlugin, currentState = nil, nil
end)
