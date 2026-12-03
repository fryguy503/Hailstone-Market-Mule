-- SPDX-License-Identifier: MIT
local TRADER, BUYER, QUANTITY = "BazaarWnd", "BarterWnd", "QuantityWnd"
local TRADER_COINS = { "BZW_Money0", "BZW_Money1", "BZW_Money2", "BZW_Money3" }
local BUYER_COINS = { "CompensationPlat", "CompensationGold", "CompensationSilver", "CompensationCopper" }
local WEIGHTS = { 1000, 100, 10, 1 }
local MAX_TRADER, MAX_BUYER = 4294967295, 1000000999
local STOCK_SATCHEL = 51
local STOCK_WARES, AUTO_REFRESH = "BZW_WaresList", "quotes.auto_refresh"

local function draftText(copper)
  if copper == 0 then return "" end
  local whole, change = copper // 1000, copper % 1000
  return change == 0 and tostring(whole) or (string.format("%d.%03d", whole, change):gsub("0+$", ""))
end

local function parseDraft(raw, maximum)
  raw = raw:match("^%s*(.-)%s*$")
  if raw == "" then return 0 end
  local whole, change = raw:match("^(%d*)%.(%d*)$")
  if not whole then whole, change = raw:match("^(%d+)$"), "" end
  if not whole or #change > 3 or whole == "" and change == "" then return nil end
  local integral = tonumber(whole) or 0
  if integral > maximum // 1000 then return nil end
  local amount = integral * 1000 + tonumber((change .. "000"):sub(1, 3))
  if amount >= 0 and amount <= maximum then return math.floor(amount) end
end

local function matchingItem(a, b)
  return a and b and a.id == b.id and a.name == b.name and a.count == b.count and a.charges == b.charges
end

return function(ctx)
  local API, windows, W, M, D = ctx.API, ctx.windows, ctx.W, ctx.M, ctx.D
  local inventory = API.inventory
  local traderDraft, barterDraft = {}, {}
  local wares, prices, wareRevision, wareRefresh = {}, {}, nil, -1
  local currentCharacter, selectedQuote
  local findingItem, findingGoods = false, false
  local searchDraft, goodQty = "", "1"
  local pickedGood
  local media = API.assets and API.assets.ItemIcon
  local quotePreviews, nextQuotePreview = {}, -1

  local function money(screen, fields)
    local value = 0
    for i, field in ipairs(fields) do value = value + (tonumber(W.Text(screen, field)) or 0) * WEIGHTS[i] end
    return value
  end

  local function quantityOpen()
    local stock = ctx.stockOpen and ctx.stockOpen(QUANTITY)
    if stock ~= nil then return stock == true end
    return windows.Shown(QUANTITY) == true
  end

  local function applyQuantity(screen, child, amount)
    -- This edits one quantity field opened by the control just clicked. It does not accept
    -- an existing game dialog, such as a pending sale or an unrelated inventory action.
    if quantityOpen() then return false end
    if not windows.ClickChild(screen, child, "left") or not quantityOpen() then return false end
    if windows.SetText(QUANTITY, "QTYW_SliderInput", tostring(amount))
        and windows.ClickChild(QUANTITY, "QTYW_Accept_Button", "left") then
      return true
    end
    windows.Show(QUANTITY, false)
    return false
  end

  local function setMoney(screen, fields, amount)
    if quantityOpen() then return false end
    -- Reduce the old components before increasing any new ones so splitting a
    -- valid combined amount cannot cause an intermediate clamp at UINT32_MAX.
    local before, after = M.Split(money(screen, fields)), M.Split(amount)
    for i, field in ipairs(fields) do
      if after[i] < before[i] and not applyQuantity(screen, field, after[i]) then return false end
    end
    for i, field in ipairs(fields) do
      if after[i] > before[i] and not applyQuantity(screen, field, after[i]) then return false end
    end
    return money(screen, fields) == amount
  end

  local function itemKey(row)
    local it = row.item
    return table.concat({ row.slot, it.id or "", it.name or "", it.charges or "" }, ":")
  end

  local function quoteKey(item)
    return item.name:match("^%s*(.-)%s*$"):lower()
  end

  local function observeQuote(item)
    local key = item and quoteKey(item)
    if key == selectedQuote then return end
    selectedQuote = key
    if ctx.research then ctx.research.select(item) end
  end

  local function nativeWares()
    local native, _, columns = M.Rows(TRADER, STOCK_WARES)
    if not columns or #columns < 7 then return nil end
    local rows = {}
    for _, from in ipairs(native) do
      local fields = from.texts
      local slotIndex, id = tonumber(fields[1]), tonumber(fields[6])
      if not slotIndex or slotIndex < 0 or slotIndex > 199 or not fields[2] or fields[2] == "" then return nil end
      local slot, qty = "BZR_BazaarSlot" .. slotIndex, math.max(1, tonumber(fields[3]) or 1)
      local item = inventory.SlotItem(TRADER, slot)
      rows[#rows + 1] = {
        item = { name = fields[2], id = id or (item and item.id), count = qty,
          charges = item and item.charges, icon = item and item.icon },
        name = fields[2], qty = qty, slot = slot, bag = tonumber(fields[7]),
        saved = tonumber(fields[4]), active = fields[5] == "1", tex = from.tex, uv = from.uv,
      }
    end
    return rows
  end

  local function refreshWares()
    local revision = inventory.ItemsRevision and inventory.ItemsRevision()
    local now = ui.GetTime()
    if revision == wareRevision and now < wareRefresh then return end
    wareRevision, wareRefresh = revision, now + 0.45
    local native = nativeWares()
    if native then wares = native; return end
    local rows, bySlot = {}, {}
    for n = 0, 199 do
      local slot = "BZR_BazaarSlot" .. n
      local item = inventory.SlotItem(TRADER, slot)
      if item then
        local row = { item = item, name = item.name, qty = math.max(1, item.count or 1), slot = slot }
        rows[#rows + 1], bySlot[n + 1] = row, row
      end
    end
    -- The stock model scans Trader's Satchels in inventory order. Use the same
    -- ordering only when all live entries match, including their count and charges.
    -- A live bag edit may leave holes in the model; in that case leave Bag unknown.
    if inventory.Item and #rows > 0 then
      local mirror, ordinal = {}, 0
      for bagSlot = 23, 32 do
        local bag = inventory.Item(bagSlot)
        if bag and bag.bagType == STOCK_SATCHEL then
          ordinal = ordinal + 1
          for sub = 0, (bag.bagSlots or 0) - 1 do
            local item = inventory.Item(bagSlot, sub)
            if item then mirror[#mirror + 1] = { item = item, bag = ordinal } end
          end
        end
      end
      local agrees = #mirror == #rows
      for i, entry in ipairs(mirror) do
        local row = bySlot[i]
        if not row or not matchingItem(row.item, entry.item) then agrees = false; break end
      end
      if agrees then for i, entry in ipairs(mirror) do bySlot[i].bag = entry.bag end end
    end
    wares = rows
  end

  local function invalidateWares()
    wareRefresh = -1
    M.Refresh(TRADER, STOCK_WARES)
  end

  local function focusWare()
    for _, row in ipairs(wares) do
      local _, selected = W.State(TRADER, row.slot)
      if selected then return row end
    end
  end

  local function syncTrader(row, mode)
    if not row then traderDraft = {}; return end
    local key = itemKey(row)
    local live = mode == "trader" and windows.ChildState(TRADER, "BZW_Remove_Button") == true
    local stockPrice = money(TRADER, TRADER_COINS)
    if traderDraft.key ~= key then
      traderDraft = { key = key, value = draftText(stockPrice), stock = stockPrice }
      prices[key] = { price = stockPrice, live = live }
    elseif traderDraft.stock ~= stockPrice and not traderDraft.changed then
      traderDraft.value, traderDraft.stock = draftText(stockPrice), stockPrice
      prices[key] = { price = stockPrice, live = live }
    end
    if prices[key] then prices[key].live = live end
  end

  local function spread(width, scale)
    local gap = 12 * scale
    local right = math.floor((width - gap) * 0.323)
    right = math.max(math.min(300 * scale, width * 0.43), right)
    return width - right - gap, right, gap
  end

  local function pair(label, value, x, y, w, s)
    local labelW = math.min(D.measure(label, 12 * s), w * 0.64)
    local split = x + labelW + 8 * s
    ui.PushClipRect(x, y - s, x + labelW + s, y + 17 * s, true)
    D.text(x, y, label, "muted", 12 * s)
    ui.PopClipRect()
    ui.PushClipRect(split, y - s, x + w + 1, y + 17 * s, true)
    D.text(x + w, y - s, value, "plat", 13 * s, "right", true)
    ui.PopClipRect()
    if ui.IsMouseHoveringRect and D.measure(value, 13 * s) > x + w - split
        and ui.IsMouseHoveringRect(split, y - s, x + w, y + 17 * s) then
      ui.SetTooltip(value)
    end
  end

  local function quoteNote(value, x, y, w, s, color)
    ui.PushClipRect(x, y, x + w, y + 16 * s, true)
    D.text(x, y, value, color, 12 * s)
    ui.PopClipRect()
    if ui.IsMouseHoveringRect and D.measure(value, 12 * s) > w
        and ui.IsMouseHoveringRect(x, y, x + w, y + 16 * s) then
      ui.SetTooltip(value)
    end
    return y + 20 * s
  end

  local competitionColumns = {
    { label = "Seller", weight = 50, value = function(row)
      return row.seller ~= "" and row.seller or "Unknown seller"
    end },
    { label = "Qty", weight = 14, align = "right", value = function(row) return row.qty end },
    { label = "Price each", weight = 36, align = "right", value = function(row) return D.coins(row.cost) end,
      sort = function(row) return row.cost end },
  }

  local function traderQuote(item, quote, x, y, w, s)
    local at, right = y + 12 * s, x + w
    local entry, stats = quote.entry, quote.stats
    D.line(x, y, right, y, "edge")
    D.text(x, at, "Bazaar price comparison", "heading", 14 * s, nil, true)
    at = at + 24 * s
    local auto = ui.GetSetting and ui.GetSetting(AUTO_REFRESH) == "1"
    if D.button("refresh-quote", "Refresh", x, at, 71 * s, 27 * s, s,
        { disabled = not ctx.research or quote.searching }) then
      ctx.research.refresh(item)
    end
    if D.button("auto-refresh-quote", auto and "Auto refresh: On" or "Auto refresh: Off", x + 78 * s, at,
        118 * s, 27 * s, s, { selected = auto, disabled = not ctx.research }) then
      ui.SetSetting(AUTO_REFRESH, auto and "0" or "1")
    end
    at = at + 36 * s
    if entry then
      local stale = quote.state == "stale"
      local stamp = os.date("%b %d, %Y %I:%M:%S %p", entry.when)
      at = quoteNote((stale and "Stale · " or "") .. "Searched " .. stamp, x, at, w, s, stale and "gold" or "muted")
      if entry.partial then at = quoteNote("Partial results · coverage may be limited", x, at, w, s, "gold") end
      if stats and stats.unknown and stats.unknown > 0 then
        at = quoteNote("Some seller names were unavailable", x, at, w, s, "gold")
      end
    elseif not quote.searching and not quote.error then
      at = quoteNote(ctx.research and "Waiting for the first Bazaar quote" or "Bazaar quotes are unavailable", x, at, w, s, "muted")
    end
    if quote.searching then at = quoteNote("Searching the Bazaar…", x, at, w, s, "accent") end
    if quote.error then at = quoteNote(quote.error, x, at, w, s, "gold") end
    if not stats then return at end
    if stats.count == 0 then return quoteNote("No competing listings in this reply", x, at, w, s, "muted") end

    local summary = ("%d listings · %d units"):format(stats.count, stats.units)
    at = quoteNote(summary, x, at, w, s, "muted")
    pair("Lowest ask", D.coins(stats.low), x, at, w, s)
    pair("Average ask", D.coins(stats.mean), x, at + 19 * s, w, s)
    pair("Median ask", D.coins(stats.median), x, at + 38 * s, w, s)
    pair("Highest ask", D.coins(stats.high), x, at + 57 * s, w, s)
    at = at + 80 * s
    local match = stats.low and stats.low > 0 and stats.low <= MAX_TRADER and quote.state == "fresh"
    if D.button("match-lowest", "Match lowest", x, at, 104 * s, 27 * s, s, { disabled = not match }) and match then
      traderDraft.value, traderDraft.changed, traderDraft.problem = draftText(stats.low), true, nil
    end
    at = at + 36 * s
    local rows = stats.rows or entry.rows
    if #rows > 0 then
      local height = math.min(4, #rows) * 24 + 25
      D.table("competing-listings", x, at, w, height * s + 1, s, competitionColumns, rows,
        { rowH = 24, headerH = 25, sortColumn = 3, tooltip = function(row)
          return row.seller ~= "" and row.seller or "Unknown seller"
        end })
      at = at + height * s
    end
    return at
  end

  local function wareQuote(row, x, y, w, h, s)
    local low = row.quote and row.quote.stats and row.quote.stats.low
    local stale = row.quote and row.quote.state == "stale"
    local right = x + w - 9 * s
    local status = stale and "Stale" or (row.quote and row.quote.entry and row.quote.entry.partial and "Partial")
    if not low and row.quote and row.quote.entry then status = status or "No offers" end
    if low then status = status or "Fresh" end
    D.text(right, y + (status and 7 or (h / s - 13) / 2) * s, D.coins(low),
      stale and "gold" or (low and "plat" or "quiet"), 13 * s, "right", low ~= nil)
    if status then D.text(right, y + 25 * s, status, stale and "gold" or "muted", 11 * s, "right") end
  end

  local function buyerQuote(name, x, y, w, s, setDraft)
    local quote = ctx.marketStats(name)
    local h = 132 * s
    D.box(x, y, w, h, "inset", "edge", 4 * s)
    local left, right = x + 10 * s, x + w - 10 * s
    D.text(left, y + 12 * s, "Other buyers", "text", 14 * s, nil, true)
    local count = quote and quote.rows and #quote.rows
    D.text(right, y + 13 * s, count and (count .. " active orders") or "Search to compare", "muted", 12 * s, "right")
    local at = y + 38 * s
    pair("Highest platinum offer", quote and D.coins(quote.high) or "—", left, at, right - left, s)
    pair("Median platinum offer", quote and D.coins(quote.median) or "—", left, at + 25 * s, right - left, s)
    local controlsY = y + h - 38 * s
    D.line(left, controlsY - 5 * s, right, controlsY - 5 * s, "edge")
    local highest = quote and quote.high
    if D.button("match-orders", "Match platinum", left, controlsY,
        111 * s, 28 * s, s, { disabled = highest == nil }) then
      setDraft(highest)
    end
    if D.button("details-orders", "Find Buyers", right - 122 * s, controlsY, 122 * s, 28 * s, s,
        { icon = "arrow", iconRight = true }) then ctx.compare(name) end
    return y + h
  end

  local function badge(status, live, x, y, h, s)
    if not status then
      D.text(x + 9 * s, y + (h - 13 * s) / 2, "—", "quiet", 13 * s)
      return
    end
    local w = D.measure(status, 11 * s) + 10 * s
    local bx, by = x + 9 * s, y + (h - 18 * s) / 2
    local fill = live and { 0.078, 0.157, 0.133, 1 } or { 0.102, 0.133, 0.176, 1 }
    local border = live and { 0.173, 0.357, 0.278, 1 } or { 0.196, 0.243, 0.310, 1 }
    D.box(bx, by, w, 18 * s, fill, border, 4 * s)
    D.text(bx + w / 2, by + 2 * s, status, live and "green" or "muted", 11 * s, "center")
  end

  local function rowItem(row, x, y, w, h, s)
    local tex, u0, v0, u1, v1
    if row.item and media and row.item.icon then tex, u0, v0, u1, v1 = media(row.item.icon)
    elseif row.uv then tex, u0, v0, u1, v1 = row.tex, row.uv[1], row.uv[2], row.uv[3], row.uv[4] end
    D.item(x + 10 * s, y + (h - 31 * s) / 2, 31 * s, tex, u0, v0, u1, v1)
    local labelX = x + 49 * s
    ui.PushClipRect(labelX, y, x + w - 3 * s, y + h, true)
    D.text(labelX, y + (h - 14 * s) / 2, row.name, "text", 13 * s, nil, true)
    ui.PopClipRect()
  end

  local function editorHead(row, sub, x, y, w, s)
    local tex, u0, v0, u1, v1
    if row.item and media and row.item.icon then tex, u0, v0, u1, v1 = media(row.item.icon)
    elseif row.uv then tex, u0, v0, u1, v1 = row.tex, row.uv[1], row.uv[2], row.uv[3], row.uv[4] end
    D.item(x, y + 4 * s, 31 * s, tex, u0, v0, u1, v1)
    ui.PushClipRect(x + 42 * s, y, x + w, y + 42 * s, true)
    D.text(x + 42 * s, y, row.name, "text", 18 * s, nil, true)
    D.text(x + 42 * s, y + 25 * s, sub, "muted", 12 * s)
    ui.PopClipRect()
  end

  local function editorWindow(id, x, y, w, h, s, draw)
    D.box(x, y, w, h, "panel", "edge", 6 * s)
    if D.scroll(id, x + 2 * s, y + 2 * s, w - 4 * s, h - 4 * s, s) then
      local _, startY = ui.GetCursorScreenPos()
      local innerX = x + 13 * s
      local bottom = draw(innerX, startY + 11 * s, w - 27 * s)
      if bottom then
        ui.SetCursorScreenPos(innerX, math.max(startY, bottom))
        ui.Dummy(1, 1)
      end
    end
    ui.EndChild()
  end

  local function drawTrader(x, y, w, h, s)
    local mainW, sideW, gap = spread(w, s)
    local sx = x + mainW + gap
    D.box(x, y, mainW, h, "panel", "edge", 6 * s)
    D.text(x + 12 * s, y + 18 * s, "Trader’s Satchels", "heading", 14 * s, nil, true)
    if not ctx.shown(TRADER) and not ctx.openModel(TRADER) then
      observeQuote(nil)
      D.text(x + 12 * s, y + 55 * s, "Trader listings are available in the Bazaar.", "muted", 13 * s)
      D.box(sx, y, sideW, h, "panel", "edge", 6 * s)
      return
    end
    local name = ctx.characterKey and ctx.characterKey()
    if name ~= currentCharacter then
      currentCharacter, prices, traderDraft, wareRefresh = name, {}, {}, -1
      selectedQuote, quotePreviews, nextQuotePreview = nil, {}, -1
    end
    refreshWares()
    local selected = focusWare()
    local mode = ctx.readMode()
    syncTrader(selected, mode)
    local now = ui.GetTime()
    if now >= nextQuotePreview then quotePreviews, nextQuotePreview = {}, now + 0.45 end
    local priced, unpriced = 0, 0
    for _, row in ipairs(wares) do
      local record = prices[itemKey(row)]
      row.price = row.saved or (record and record.price)
      if row.saved ~= nil then row.live = row.active and mode == "trader"
      else row.live = record and record.live and mode == "trader" end
      row.status = row.price and (row.price == 0 and "Unpriced" or (row.live and "Live" or "Ready"))
      if ctx.research then
        local key = quoteKey(row.item)
        if not quotePreviews[key] then quotePreviews[key] = ctx.research.snapshot(row.item) or {} end
        row.quote = quotePreviews[key]
      end
      if row.price then
        if row.price > 0 then priced = priced + 1 else unpriced = unpriced + 1 end
      end
    end
    local tally = #wares .. " wares"
    if priced + unpriced == #wares and #wares > 0 then tally = ("%d priced · %d unpriced"):format(priced, unpriced) end
    D.text(x + mainW - 12 * s, y + 19 * s, tally, "muted", 12 * s, "right")
    local columns = {
      { label = "Item", weight = 34, draw = rowItem, sort = function(row) return row.name:lower() end },
      { label = "Bag", weight = 9, align = "center", value = function(row) return row.bag or "—" end },
      { label = "Qty", weight = 9, align = "right", value = function(row) return row.qty end },
      { label = "My price each", weight = 17, align = "right", bold = true, value = function(row)
        return row.price and row.price > 0 and D.coins(row.price) or "—"
      end },
      { label = "Market low", weight = 16, align = "right", draw = wareQuote },
      { label = "Status", weight = 15, draw = function(row, tx, ty, _, th, ts)
        badge(row.status, row.live, tx, ty, th, ts)
      end },
    }
    local rowHeight = math.min(math.max(62 * s, h - 62 * s), (30 + math.max(1, #wares) * 47) * s)
    local hit, inspect = D.table("ware-table", x + 10 * s, y + 50 * s, mainW - 20 * s, rowHeight, s, columns, wares,
      { rowH = 47, headerH = 29, selected = function(row) return row == selected end })
    if hit then
      windows.ClickChild(TRADER, hit.slot, "left")
      selected = focusWare()
      syncTrader(selected, mode)
    end
    if inspect then windows.ClickChild(TRADER, inspect.slot, "right") end
    local item = selected and selected.item
    observeQuote(item)
    if #wares == 0 then D.text(x + 21 * s, y + 91 * s, "Place items in a Trader’s Satchel to list them here.", "muted", 13 * s) end
    editorWindow("price-editor", sx, y, sideW, h, s, function(ex, ey, ew)
      if not selected then
        D.text(ex, ey + 4 * s, "Select a ware to set a price.", "muted", 13 * s)
        return ey + 32 * s
      end
      local subtitle = (selected.bag and ("Satchel %d · "):format(selected.bag) or "Trader’s Satchel · ")
        .. selected.qty .. " available"
      editorHead(selected, subtitle, ex, ey, ew, s)
      D.text(ex, ey + 55 * s, "Price each (pp)", "muted", 12 * s)
      local value, changed = D.input("trade-price", traderDraft.value, ex, ey + 74 * s, ew, 33 * s, s, { max = 16 })
      if changed then traderDraft.value, traderDraft.changed, traderDraft.problem = value, true, nil end
      local amount = parseDraft(traderDraft.value, MAX_TRADER)
      pair("Value of " .. selected.qty .. " at this price",
        amount and amount > 0 and D.coins(amount * selected.qty) or "—", ex, ey + 123 * s, ew, s)
      local nextY = ey + 152 * s
      if D.button("set-price", "Set price", ex, nextY, 81 * s, 33 * s, s,
          { primary = true, disabled = not amount or amount <= 0 }) and amount and amount > 0 then
        if setMoney(TRADER, TRADER_COINS, amount) and windows.ClickChild(TRADER, "BZW_SetPrice_Button", "left") then
          windows.ClickChild(TRADER, selected.slot, "left")
          traderDraft.stock, traderDraft.changed, traderDraft.problem = money(TRADER, TRADER_COINS), false, nil
          prices[itemKey(selected)] = { price = traderDraft.stock,
            live = mode == "trader" and windows.ChildState(TRADER, "BZW_Remove_Button") == true }
          invalidateWares()
          if traderDraft.stock ~= amount then
            traderDraft.changed, traderDraft.problem = true, "The Trader window could not save this price."
          end
        else traderDraft.problem = "Finish the open quantity dialog before setting the price." end
      end
      if D.button("clear-price", "Clear price", ex + 90 * s, nextY, 94 * s, 33 * s, s,
          { disabled = not W.State(TRADER, "BZW_Clear_Button") and not traderDraft.changed }) then
        if W.State(TRADER, "BZW_Clear_Button") then
          windows.ClickChild(TRADER, "BZW_Clear_Button", "left")
          invalidateWares()
        end
        traderDraft.value, traderDraft.stock, traderDraft.changed, traderDraft.problem = "", 0, false, nil
        prices[itemKey(selected)] = { price = 0, live = false }
      end
      nextY = nextY + 44 * s
      if mode == "trader" then
        local active = windows.ChildState(TRADER, "BZW_Remove_Button") == true
        local control = active and "BZW_Remove_Button" or "BZW_Add_Button"
        if D.button("trader-listing-state", active and "Withdraw" or "List item", ex, nextY, 95 * s, 29 * s, s,
            { disabled = not W.State(TRADER, control) or traderDraft.changed == true }) then
          windows.ClickChild(TRADER, control, "left")
          prices[itemKey(selected)].live = windows.ChildState(TRADER, "BZW_Remove_Button") == true
          invalidateWares()
        end
        nextY = nextY + 39 * s
      end
      if traderDraft.problem then
        D.text(ex, nextY, traderDraft.problem, "gold", 12 * s)
        nextY = nextY + 24 * s
      elseif amount == nil then
        D.text(ex, nextY, "Enter platinum with up to three decimal places.", "gold", 12 * s)
        nextY = nextY + 24 * s
      end
      local quote = ctx.research and ctx.research.snapshot(item) or {}
      return traderQuote(item, quote, ex, nextY + 4 * s, ew, s) + 8 * s
    end)
  end

  local function collectLines()
    local native, selected = M.Rows(BUYER, "BuyLineList")
    local lines, active = {}, nil
    for _, from in ipairs(native) do
      local text = from.texts
      local offer = text[5] or ""
      local row = {
        name = text[3], qty = tonumber(text[4]) or 0, price = M.ParseCoins(offer) or 0,
        enabled = text[1] == "X", goods = offer:find("+ items", 1, true) ~= nil,
        index = from.index, tex = from.tex, uv = from.uv,
      }
      lines[#lines + 1] = row
      if selected == from.index then active = row end
    end
    return lines, active
  end

  local function chosenItem()
    local items, selected = M.Rows(BUYER, "ItemSearchList")
    local row = items[selected + 1]
    return row and { name = row.texts[2], index = row.index, tex = row.tex, uv = row.uv }, items
  end

  local function syncBarter(row, isLine)
    if not row then barterDraft = {}; return end
    local key = (isLine and "line:" or "item:") .. row.index .. ":" .. row.name
    local moneyNow = money(BUYER, BUYER_COINS)
    local quantityNow = tonumber(W.Text(BUYER, "CountEdit")) or 0
    if barterDraft.key ~= key then
      barterDraft = { key = key, value = draftText(moneyNow),
        qty = quantityNow > 0 and tostring(quantityNow) or "1", stock = moneyNow, stockQty = quantityNow, goodsEdits = {} }
      findingGoods, pickedGood, goodQty = false, nil, "1"
    else
      if not barterDraft.moneyChanged and barterDraft.stock ~= moneyNow then
        barterDraft.value, barterDraft.stock = draftText(moneyNow), moneyNow
      end
      if not barterDraft.qtyChanged and barterDraft.stockQty ~= quantityNow then
        barterDraft.qty, barterDraft.stockQty = tostring(quantityNow), quantityNow
      end
    end
  end

  local function goodsText(goods, multiplier)
    local amounts = {}
    for _, row in ipairs(goods) do
      local qty = tonumber(row.texts[3]) or 0
      amounts[#amounts + 1] = (qty * multiplier) .. " × " .. (row.texts[2] or "")
    end
    return table.concat(amounts, " + ")
  end

  local function offerText(price, possibleGoods, multiplier, known)
    local coin = price > 0 and D.coins(price * multiplier) or ""
    local goods = known and goodsText(known, multiplier) or (possibleGoods and "items" or "")
    if coin == "" then return goods == "" and "—" or goods end
    return goods == "" and coin or coin .. " + " .. goods
  end

  local function searchItems(x, y, w, s)
    D.box(x, y, w, 218 * s, "inset", "edge", 4 * s)
    local left = x + 10 * s
    D.text(left, y + 10 * s, "Find an item to buy", "heading", 14 * s)
    local value, changed, submitted = D.input("find-wanted", searchDraft, left, y + 34 * s, w - 107 * s, 33 * s, s,
      { hint = "Search item name", max = 63, icon = "search" })
    if changed then searchDraft = value end
    local eligible = #searchDraft > 0 and W.State(BUYER, "ItemSearchButton")
    if (D.button("search-wanted", "Search", x + w - 89 * s, y + 34 * s, 79 * s, 33 * s, s,
          { primary = true, disabled = not eligible }) or submitted) and eligible
        and windows.SetText(BUYER, "ItemSearchEdit", searchDraft) then
      windows.ClickChild(BUYER, "ItemSearchButton", "left")
      M.Refresh(BUYER, "ItemSearchList")
    end
    local _, results = chosenItem()
    local items = {}
    for _, row in ipairs(results) do
      items[#items + 1] = { name = row.texts[2], tex = row.tex, uv = row.uv, index = row.index }
    end
    local selected, inspect = D.table("wanted-items", left, y + 77 * s, w - 20 * s, 130 * s, s,
      { { label = "Item", weight = 1, draw = rowItem } }, items, { rowH = 34, headerH = 27 })
    if selected then
      windows.ListClick(BUYER, "ItemSearchList", selected.index, "left", 0)
      findingItem = false
    end
    if inspect then windows.ListClick(BUYER, "ItemSearchList", inspect.index, "right", 0) end
    if #items == 0 then
      D.text(left + 7 * s, y + 114 * s, "Search and choose a wanted item to create a Buy Line.", "muted", 12 * s)
    end
    return y + 231 * s
  end

  local function stockGoods()
    local rows = M.Rows(BUYER, "InventoryList")
    local goods = {}
    for _, row in ipairs(rows) do
      goods[#goods + 1] = {
        name = row.texts[2], qty = tonumber(row.texts[3]) or 0, index = row.index, tex = row.tex, uv = row.uv,
      }
    end
    return goods
  end

  local function removeGoods(row, amount)
    windows.ListClick(BUYER, "CompensationList", row.index, "left", 0)
    if not W.State(BUYER, "InventoryRemoveButton") then return false end
    local ok = applyQuantity(BUYER, "InventoryRemoveButton", amount)
    if ok then barterDraft.goodsChanged = true; M.Refresh(BUYER, "CompensationList") end
    return ok
  end

  local function addGoods(row, amount)
    if amount < 1 or amount > math.min(row.qty, 20) then return false end
    windows.ListClick(BUYER, "InventoryList", row.index, "left", 0)
    if not W.State(BUYER, "InventoryAddButton") then return false end
    local ok = applyQuantity(BUYER, "InventoryAddButton", amount)
    if ok then barterDraft.goodsChanged = true; M.Refresh(BUYER, "CompensationList") end
    return ok
  end

  local function changeGoods(row, old, wanted)
    if wanted < old then return removeGoods(row, old - wanted) end
    -- Compensation rows do not include item IDs. Only edit upward when there is
    -- exactly one inventory match; the live picker handles duplicate names safely.
    local match
    for _, item in ipairs(stockGoods()) do
      if item.name == row.texts[2] then
        if match then return false end
        match = item
      end
    end
    return match and addGoods(match, wanted - old)
  end

  local function goodsPicker(left, y, width, s)
    local items = stockGoods()
    local clicked = D.table("available-goods", left, y, width, 115 * s, s, {
      { label = "Available inventory", weight = 1, draw = rowItem },
      { label = "Owned", weight = 0.28, align = "right", value = function(row) return row.qty end },
    }, items, { rowH = 33, headerH = 26, selected = function(row)
      return pickedGood and pickedGood.index == row.index and pickedGood.name == row.name
    end })
    if clicked then pickedGood = { index = clicked.index, name = clicked.name } end
    local chosen
    for _, row in ipairs(items) do
      if pickedGood and row.index == pickedGood.index and row.name == pickedGood.name then chosen = row; break end
    end
    local gap = 8 * s
    local qtyW = math.min(63 * s, width * 0.23)
    local cancelW = math.min(65 * s, width * 0.24)
    local addW = width - qtyW - cancelW - gap * 2
    local value, changed, submitted = D.input("goods-amount", goodQty, left, y + 122 * s, qtyW, 28 * s, s,
      { hint = "Qty", max = 3 })
    if changed then goodQty = value end
    local qty = tonumber(goodQty)
    local eligible = chosen and qty and qty % 1 == 0 and qty >= 1 and qty <= math.min(chosen.qty, 20)
    if (D.button("add-selected-goods", "Add selected item", left + qtyW + gap, y + 122 * s, addW, 28 * s, s,
          { primary = true, disabled = not eligible }) or submitted) and eligible then
      if addGoods(chosen, qty) then findingGoods, pickedGood, goodQty = false, nil, "1"
      else barterDraft.problem = "This trade item could not be added." end
    end
    if D.button("cancel-goods-picker", "Cancel", left + width - cancelW, y + 122 * s, cancelW, 28 * s, s) then
      findingGoods, pickedGood = false, nil
    end
  end

  local function goodsEditor(goods, x, y, w, s)
    local showPicker = findingGoods
    local rowsHeight = #goods > 0 and (17 + 39 * #goods) * s or 0
    local pickHeight = showPicker and 160 * s or 0
    local height = 85 * s + rowsHeight + pickHeight
    D.box(x, y + 5 * s, w, height, "inset", "edge", 4 * s)
    D.box(x + 11 * s, y - 3 * s, 79 * s, 15 * s, "panel", nil, 0)
    D.text(x + 14 * s, y - 3 * s, "Trade goods", "heading", 14 * s)
    local left, inside = x + 10 * s, w - 20 * s
    D.text(left, y + 25 * s, "Items offered for each unit purchased.", "muted", 12 * s)
    local oy = y + 46 * s
    local owned = {}
    if #goods > 0 then
      D.text(left, oy, "Item", "muted", 12 * s)
      D.text(left + inside - 108 * s, oy, "Qty each", "muted", 12 * s)
      oy = oy + 17 * s
      for _, row in ipairs(stockGoods()) do
        owned[row.name] = owned[row.name] == nil and row.qty or false
      end
    end
    for _, row in ipairs(goods) do
      local name, stock = row.texts[2], tonumber(row.texts[3]) or 0
      local itemW = inside - 116 * s
      D.box(left, oy, itemW, 33 * s, "frame", "edge", 4 * s)
      ui.PushClipRect(left + 8 * s, oy, left + itemW - 9 * s, oy + 33 * s, true)
      local detail = owned[name] and (" (" .. owned[name] .. " owned)") or ""
      D.text(left + 9 * s, oy + 8 * s, name .. detail, "text", 13 * s)
      ui.PopClipRect()
      local key = row.index .. ":" .. name
      local edit = barterDraft.goodsEdits[key]
      local value, changed, submitted = D.input("goods-qty-" .. key, edit and edit.stock == stock and edit.text or tostring(stock),
        left + itemW + 6 * s, oy, 76 * s, 33 * s, s, { max = 5 })
      if changed then barterDraft.goodsEdits[key] = { stock = stock, text = value } end
      local wanted = tonumber(value)
      if submitted and wanted and wanted >= 0 and wanted % 1 == 0 and wanted ~= stock then
        if not changeGoods(row, stock, wanted) then
          barterDraft.problem = "Use Add trade item to increase this offer by up to 20."
        else
          barterDraft.goodsEdits[key], barterDraft.problem = nil, nil
        end
      end
      if D.button("drop-goods-" .. key, "", left + inside - 26 * s, oy, 26 * s, 33 * s, s,
          { icon = "close", plain = true }) then
        if removeGoods(row, stock) then barterDraft.goodsEdits[key] = nil
        else barterDraft.problem = "This trade item could not be removed." end
      end
      oy = oy + 39 * s
    end
    if D.button("find-goods", "Add trade item", left, oy, 100 * s, 28 * s, s, { disabled = #goods >= 10 }) then
      findingGoods, pickedGood, goodQty = not findingGoods, nil, "1"
      if findingGoods then
        windows.ClickChild(BUYER, "InventoryRefreshButton", "left")
        M.Refresh(BUYER, "InventoryList")
      end
    end
    if showPicker then goodsPicker(left, oy + 34 * s, inside, s) end
    return y + 5 * s + height
  end

  local function drawBarter(x, y, w, h, s)
    local mainW, sideW, gap = spread(w, s)
    local sx = x + mainW + gap
    D.box(x, y, mainW, h, "panel", "edge", 6 * s)
    D.text(x + 12 * s, y + 18 * s, "My Buy Lines", "heading", 14 * s, nil, true)
    if not ctx.shown(BUYER) and not ctx.openModel(BUYER) then
      D.text(x + 12 * s, y + 55 * s, "Buy Lines are available in the Bazaar when the server allows Barter.", "muted", 13 * s)
      D.box(sx, y, sideW, h, "panel", "edge", 6 * s)
      return
    end
    local lines, selected = collectLines()
    local create = chosenItem()
    local row = selected or create
    local mode = ctx.readMode()
    syncBarter(row, selected ~= nil)
    local goods = M.Rows(BUYER, "CompensationList")
    local orderTotal, hasTradeGoods = 0, false
    for _, r in ipairs(lines) do
      if r.enabled then
        orderTotal = orderTotal + r.price * r.qty
        hasTradeGoods = hasTradeGoods or r.goods
      end
    end
    local titleW = D.measure("My Buy Lines", 14 * s)
    D.text(x + 20 * s + titleW, y + 20 * s, #lines .. (#lines == 1 and " order" or " orders"), "muted", 12 * s)
    if D.button("new-buy-line", "New Buy Line", x + mainW - 125 * s, y + 10 * s, 112 * s, 33 * s, s, { primary = true }) then
      windows.ListClick(BUYER, "BuyLineList", -1, "left", 0)
      selected, row, findingItem = nil, nil, true
      barterDraft, findingGoods, pickedGood = {}, false, nil
    end
    local tableHeight = math.max(64 * s, math.min(h - 122 * s, (30 + math.max(1, #lines) * 47) * s))
    local columns = {
      { label = "Item", weight = 34, draw = rowItem, sort = function(line) return line.name:lower() end },
      { label = "Wanted", weight = 10, align = "right", value = function(line) return line.qty end },
      { label = "Offer each", weight = 20, align = "right", bold = true, value = function(line)
        local known = selected == line and not barterDraft.goodsChanged and line.goods and #goods > 0 and goods or nil
        return offerText(line.price, line.goods, 1, known)
      end },
      { label = "Order total", weight = 26, align = "right", bold = true, value = function(line)
        local known = selected == line and not barterDraft.goodsChanged and line.goods and #goods > 0 and goods or nil
        return offerText(line.price, line.goods, line.qty, known)
      end },
      { label = "Status", weight = 10, draw = function(line, tx, ty, _, th, ts)
        local live = line.enabled and mode == "barter"
        badge(live and "Live" or (line.enabled and "Ready" or "Paused"), live, tx, ty, th, ts)
      end },
    }
    local hit = D.table("buy-lines", x + 10 * s, y + 53 * s, mainW - 20 * s, tableHeight, s, columns, lines,
      { rowH = 47, headerH = 29, selected = function(line) return line == selected end })
    if hit then
      windows.ListClick(BUYER, "BuyLineList", hit.index, "left", 0)
      selected, row, findingItem = hit, hit, false
      syncBarter(row, true)
      goods = M.Rows(BUYER, "CompensationList")
    end
    if #lines == 0 then D.text(x + 21 * s, y + 94 * s, "Create a Buy Line for an item you want.", "muted", 13 * s) end
    local reserveY = y + 70 * s + tableHeight
    pair(mode == "barter" and "Platinum committed to orders" or "Platinum needed to begin Barter",
      D.coins(orderTotal), x + 12 * s, reserveY, mainW - 24 * s, s)
    pair(mode == "barter" and "Trade goods committed to orders" or "Trade goods needed to begin Barter",
      hasTradeGoods and "See Buy Lines" or "—", x + 12 * s, reserveY + 24 * s, mainW - 24 * s, s)
    editorWindow("order-editor", sx, y, sideW, h, s, function(ex, ey, ew)
      if findingItem or not row then
        if findingItem then return searchItems(ex, ey, ew, s) end
        D.text(ex, ey + 4 * s, "Select a Buy Line to edit its quantity and offer.", "muted", 13 * s)
        return ey + 32 * s
      end
      local editing = selected ~= nil
      editorHead(row, "Buy Line", ex, ey, ew, s)
      local half = (ew - 8 * s) / 2
      D.text(ex, ey + 55 * s, "Quantity wanted", "muted", 12 * s)
      D.text(ex + half + 8 * s, ey + 55 * s, "Platinum each (pp)", "muted", 12 * s)
      local q, qChanged = D.input("wanted-qty", barterDraft.qty, ex, ey + 74 * s, half, 33 * s, s, { max = 3 })
      if qChanged then barterDraft.qty, barterDraft.qtyChanged, barterDraft.problem = q, true, nil end
      local p, pChanged = D.input("offer-price", barterDraft.value, ex + half + 8 * s, ey + 74 * s, half, 33 * s, s,
        { max = 16 })
      if pChanged then barterDraft.value, barterDraft.moneyChanged, barterDraft.problem = p, true, nil end
      local at = goodsEditor(goods, ex, ey + 128 * s, ew, s) + 18 * s
      local amount = parseDraft(barterDraft.value, MAX_BUYER)
      local qty = tonumber(barterDraft.qty)
      local validQty = qty and barterDraft.qty:match("^%d+$") and qty >= 1 and qty <= 999
      local total = amount and validQty and offerText(amount, #goods > 0, qty, goods) or "—"
      pair("Order total", total, ex, at, ew, s)
      at = buyerQuote(row.name, ex, at + 28 * s, ew, s, function(proposal)
        barterDraft.value, barterDraft.moneyChanged, barterDraft.problem = draftText(proposal), true, nil
      end) + 12 * s
      local action = editing and "BuyLineModifyButton" or "BuyLineAddButton"
      local canSave = amount and validQty and (amount > 0 or #goods > 0) and W.State(BUYER, action)
      local gap = 8 * s
      local saveW = math.min(113 * s, ew * 0.43)
      local nextW = math.min(75 * s, (ew - saveW - 2 * gap) / 2)
      local nextX = ex + saveW + gap
      if D.button("save-buy-line", editing and "Save Buy Line" or "Create Buy Line", ex, at, saveW, 33 * s, s,
          { primary = true, disabled = not canSave }) and canSave then
        if setMoney(BUYER, BUYER_COINS, amount) and windows.SetText(BUYER, "CountEdit", tostring(qty))
            and windows.ClickChild(BUYER, action, "left") then
          barterDraft.problem = nil
          M.Refresh(BUYER, "BuyLineList")
        else barterDraft.problem = "Finish the open quantity dialog before saving." end
      end
      if editing then
        if barterDraft.remove then
          if D.button("confirm-remove-line", "Confirm", nextX, at, nextW, 33 * s, s) then
            windows.ClickChild(BUYER, "BuyLineRemoveButton", "left")
            M.Refresh(BUYER, "BuyLineList")
            barterDraft.remove = false
          end
          if D.button("cancel-remove-line", "Cancel", nextX + nextW + gap, at, nextW, 33 * s, s) then
            barterDraft.remove = false
          end
        else
          if D.button("remove-buy-line", "Remove", nextX, at, nextW, 33 * s, s) then barterDraft.remove = true end
          local toggle = selected.enabled and "Pause" or "Enable"
          if D.button("toggle-buy-line", toggle, nextX + nextW + gap, at, nextW, 33 * s, s) then
            windows.ClickChild(BUYER, "BuyLineActiveButton", "left")
            M.Refresh(BUYER, "BuyLineList")
          end
        end
      end
      if barterDraft.problem then
        D.text(ex, at + 44 * s, barterDraft.problem, "gold", 12 * s)
        return at + 65 * s
      end
      return at + 44 * s
    end)
  end

  local function reset()
    wares, prices, wareRevision, wareRefresh = {}, {}, nil, -1
    traderDraft, barterDraft = {}, {}
    observeQuote(nil)
    quotePreviews, nextQuotePreview = {}, -1
    findingItem, findingGoods, pickedGood = false, false, nil
  end

  return { trader = drawTrader, barter = drawBarter, reset = reset }
end
