-- SPDX-License-Identifier: MIT
local TRADER, BUYER, QUANTITY = "BazaarWnd", "BarterWnd", "QuantityWnd"
local TRADER_COINS = { "BZW_Money0", "BZW_Money1", "BZW_Money2", "BZW_Money3" }
local BUYER_COINS = { "CompensationPlat", "CompensationGold", "CompensationSilver", "CompensationCopper" }
local WEIGHTS = { 1000, 100, 10, 1 }
local COIN_LABELS = { "Platinum", "Gold", "Silver", "Copper" }
local MAX_TRADER, MAX_BUYER = 4294967295, 1000000000
local STOCK_SATCHEL = 51
local STOCK_WARES, AUTO_REFRESH = "BZW_WaresList", "quotes.auto_refresh"

local function matchingItem(a, b)
  return a and b and a.id == b.id and a.name == b.name and a.count == b.count and a.charges == b.charges
end

return function(ctx)
  local API, windows, W, M, D = ctx.API, ctx.windows, ctx.W, ctx.M, ctx.D
  local Prices = ctx.Prices
  local inventory = API.inventory
  local visible = API.Supports and API.Supports("windows", "PeekShown") and windows.PeekShown or windows.Shown
  local traderDraft, barterDraft = {}, {}
  local wares, prices, wareRevision, wareRefresh = {}, {}, nil, -1
  local currentCharacter, selectedQuote, rejectedSlot, lastFocused
  local wareFilter, unpricedOnly, filtered = "", false, {}
  local resetEditor, lastComparison
  local exactWares, observedRevision, reloadDue, refreshStatus
  local findingItem, findingGoods = false, false
  local searchDraft, goodQty = "", "1"
  local pickedGood
  local media = API.assets and API.assets.ItemIcon
  local quotePreviews, nextQuotePreview = {}, -1

  local function coinDraft(copper)
    local parts = M.Split(copper)
    for i, value in ipairs(parts) do parts[i] = value == 0 and "" or tostring(value) end
    return parts
  end

  local function coinEditor(id, label, coins, x, y, w, s)
    local gap, changed = 7 * s, false
    local shares = { 0.34, 0.21, 0.21, 0.24 }
    local controls = w - 3 * gap
    D.text(x, y, label, "heading", 13 * s)
    for i, coin in ipairs(COIN_LABELS) do
      local width = controls * shares[i]
      D.text(x, y + 22 * s, coin, "muted", 12 * s)
      local value, edited = D.input(id .. "-" .. coin:lower(), coins[i], x, y + 38 * s, width, 33 * s, s,
        { hint = "0", max = 12 })
      if edited then coins[i], changed = value, true end
      x = x + width + gap
    end
    return y + 77 * s, changed
  end

  local function money(screen, fields)
    local value = 0
    for i, field in ipairs(fields) do value = value + (tonumber(W.Text(screen, field)) or 0) * WEIGHTS[i] end
    return value
  end

  local function quantityOpen()
    local stock = ctx.stockOpen and ctx.stockOpen(QUANTITY)
    if stock ~= nil then return stock == true end
    return visible(QUANTITY) == true
  end

  local function quantityProblem()
    if quantityOpen() then return "Finish the open quantity dialog first." end
    -- Ctrl and Shift make Hailstone accept 1 or the maximum immediately.
    local keys = ui.GetIO()
    if keys.ctrl or keys.shift then return "Release Ctrl and Shift first." end
  end

  local function applyQuantity(screen, child, amount, single)
    -- This edits one quantity field opened by the control just clicked. It does not accept
    -- an existing game dialog, such as a pending sale or an unrelated inventory action.
    if quantityProblem() or not windows.ClickChild(screen, child, "left") then return false end
    -- A maximum of one is accepted immediately. The goods editor checks the actual change.
    if not quantityOpen() then return single and amount == 1 end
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
    return row.serial or table.concat({ row.slot, it.id or "", it.name or "", it.charges or "" }, ":")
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
    exactWares = columns and #columns >= 8 or false
    if not columns or #columns < 7 then return nil end
    local rows = {}
    for _, from in ipairs(native) do
      local fields = from.texts
      local slotIndex, id = tonumber(fields[1]), tonumber(fields[6])
      if not slotIndex or slotIndex < 0 or slotIndex > 199 or not fields[2] or fields[2] == "" then return nil end
      local slot, qty = "BZR_BazaarSlot" .. slotIndex, math.max(1, tonumber(fields[3]) or 1)
      local serial = exactWares and fields[8] ~= "" and fields[8] or nil
      local item = inventory.SlotItem(TRADER, slot)
      rows[#rows + 1] = {
        item = { name = fields[2], id = id or (item and item.id), count = qty,
          charges = item and item.charges, icon = item and item.icon },
        name = fields[2], qty = qty, slot = slot, bag = tonumber(fields[7]),
        saved = tonumber(fields[4]), active = fields[5] == "1", tex = from.tex, uv = from.uv,
        serial = serial, nativeIndex = from.index,
      }
    end
    return rows
  end

  local function refreshWares(revision, now)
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

  local function reloadWares()
    if not ctx.refreshTraderModel(exactWares) then return false end
    invalidateWares()
    reloadDue, refreshStatus, rejectedSlot = nil, nil, nil
    if not exactWares then prices, traderDraft = {}, {} end
    return true
  end

  local function watchWares(revision, now, canReload)
    if revision ~= observedRevision then
      if observedRevision ~= nil and revision ~= nil then reloadDue = now + 0.25 end
      observedRevision = revision
    end
    if exactWares and canReload and reloadDue and now >= reloadDue and ctx.stockOpen(TRADER) == false then
      if not reloadWares() then reloadDue = now + 1 end
    end
  end

  local function focusWare()
    if lastFocused and lastFocused.rows == wares and select(2, W.State(TRADER, lastFocused.row.slot)) then
      return lastFocused.row
    end
    lastFocused = nil
    for _, row in ipairs(wares) do
      local _, selected = W.State(TRADER, row.slot)
      if selected then
        lastFocused = { rows = wares, row = row }
        return row
      end
    end
  end

  -- M.Rows may still contain a previous occupant at the same index. Check
  -- the live row before any click, even if this slot is already highlighted.
  local function currentWare(row)
    if row.nativeIndex then
      local fields = windows.ListRow(TRADER, STOCK_WARES, row.nativeIndex)
      return fields and row.slot == "BZR_BazaarSlot" .. (fields[1] or "")
        and fields[2] == row.name and tonumber(fields[6]) == row.item.id
        and tonumber(fields[3]) == row.qty and (fields[8] or "") == (row.serial or "")
    end
    return matchingItem(row.item, inventory.SlotItem(TRADER, row.slot))
  end

  local function selectWare(row)
    if not currentWare(row) then invalidateWares(); return false end
    local clicked
    if row.serial then
      clicked = windows.ListClick(TRADER, STOCK_WARES, row.nativeIndex, "left", 0)
    else
      clicked = windows.ClickChild(TRADER, row.slot, "left")
    end
    local _, selected = W.State(TRADER, row.slot)
    return clicked and selected == true
  end

  local function syncTrader(row, mode)
    if not row then
      if traderDraft.key then traderDraft = {} end
      return
    end
    local key = itemKey(row)
    local live = mode == "trader" and windows.ChildState(TRADER, "BZW_Remove_Button") == true
    local stockPrice = money(TRADER, TRADER_COINS)
    if traderDraft.key ~= key then
      resetEditor = true
      traderDraft = { key = key, coins = coinDraft(stockPrice), stock = stockPrice }
      prices[key] = { price = stockPrice, live = live }
    elseif traderDraft.stock ~= stockPrice and not traderDraft.changed then
      traderDraft.coins, traderDraft.stock = coinDraft(stockPrice), stockPrice
      prices[key] = { price = stockPrice, live = live }
    end
    if prices[key] then prices[key].live = live end
  end

  local function commitPrice(row, amount, mode)
    -- A selection inherited from /trader may target a whole group even
    -- when this client supports individual copies. Re-select by serial.
    if not selectWare(row) then
      traderDraft.problem = "This item changed. Refresh and select it again."
      return
    end
    local clearing = amount == 0
    local ok
    if clearing then
      -- Reselecting restores the saved price. A zero in the stock editor
      -- can hide the remove button even on a live listing.
      if mode == "trader" and not traderDraft.confirmClear and windows.ChildState(TRADER, "BZW_Remove_Button") then
        traderDraft.confirmClear = true
        return
      end
      ok = money(TRADER, TRADER_COINS) == 0 or windows.ClickChild(TRADER, "BZW_Clear_Button", "left")
    else
      ok = setMoney(TRADER, TRADER_COINS, amount) and windows.ClickChild(TRADER, "BZW_SetPrice_Button", "left")
    end
    -- A handled click alone does not prove Hailstone accepted a price.
    local selected = selectWare(row)
    invalidateWares()
    if not ok or not selected or money(TRADER, TRADER_COINS) ~= amount then
      traderDraft.problem = "Price not saved. Check Trader messages in Activity."
      return
    end
    traderDraft = { key = itemKey(row), coins = coinDraft(amount), stock = amount }
    prices[traderDraft.key] = { price = amount, live = mode == "trader"
      and windows.ChildState(TRADER, "BZW_Remove_Button") == true }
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
    { label = "Price each", weight = 42, align = "right", draw = function(row, x, y, w, h, s)
      D.drawCoins(x + 5 * s, y, w - 12 * s, h, row.cost, s, { align = "right" })
    end,
      sort = function(row) return row.cost end },
  }

  local function traderQuote(item, quote, x, y, w, s, toTop)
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
    local match = stats and stats.low and stats.low > 0 and stats.low <= MAX_TRADER and quote.state == "fresh"
    if D.button("match-lowest", "Match lowest", x + 203 * s, at, math.min(110 * s, w - 203 * s), 27 * s, s,
        { disabled = not match, primary = match }) and match then
      traderDraft.coins, traderDraft.changed, traderDraft.problem = coinDraft(stats.low), true, nil
      traderDraft.confirmClear, resetEditor = nil, true
    end
    M.Tip(match and "Copy the lowest ask into the price fields. Review it before saving."
      or "Refresh to get a current competing price.")
    at = at + 36 * s
    if entry then
      local stale = quote.state == "stale"
      if not lastComparison or lastComparison.when ~= entry.when then
        local ok, date = pcall(os.date, "%b %d, %Y %I:%M:%S %p", entry.when)
        lastComparison = { when = entry.when, stamp = ok and date or "—" }
      end
      local stamp = lastComparison.stamp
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

    local summary = ("%d listing%s · %d unit%s"):format(stats.count, stats.count == 1 and "" or "s",
      stats.units, stats.units == 1 and "" or "s")
    at = quoteNote(summary, x, at, w, s, "muted")
    pair("Lowest ask", D.coins(stats.low), x, at, w, s)
    pair("Average ask", D.coins(stats.mean), x, at + 19 * s, w, s)
    pair("Median ask", D.coins(stats.median), x, at + 38 * s, w, s)
    pair("Highest ask", D.coins(stats.high), x, at + 57 * s, w, s)
    at = at + 80 * s
    local rows = stats.rows or entry.rows
    if #rows > 0 then
      local height = math.min(4, #rows) * 24 + 25
      D.table("competing-listings", x, at, w, height * s + 1, s, competitionColumns, rows,
        { rowH = 24, headerH = 25, sortColumn = 3, cacheOrder = true, resetScroll = toTop, tooltip = function(row)
          return row.seller ~= "" and row.seller or "Unknown seller"
        end })
      at = at + height * s
    end
    return at
  end

  local function wareQuote(row, x, y, w, h, s)
    local low = row.quote and row.quote.stats and row.quote.stats.low
    local stale = row.quote and row.quote.state == "stale"
    local status = stale and "Stale" or (row.quote and row.quote.entry and row.quote.entry.partial and "Partial")
    if not low and row.quote and row.quote.entry then status = status or "No offers" end
    if low then status = status or "Fresh" end
    D.drawCoins(x + 4 * s, y + (status and 2 * s or 0), w - 13 * s, status and 24 * s or h, low, s,
      { align = "right", color = stale and "gold" or (low and "plat" or "quiet"), bold = low ~= nil })
    if status then D.text(x + w - 9 * s, y + 29 * s, status, stale and "gold" or "muted", 11 * s, "right") end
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
    pair("Highest coin offer", quote and D.coins(quote.high) or "—", left, at, right - left, s)
    pair("Median coin offer", quote and D.coins(quote.median) or "—", left, at + 25 * s, right - left, s)
    local controlsY = y + h - 38 * s
    D.line(left, controlsY - 5 * s, right, controlsY - 5 * s, "edge")
    local highest = quote and quote.high
    if D.button("match-orders", "Match coins", left, controlsY,
        111 * s, 28 * s, s, { disabled = not highest or highest > MAX_BUYER }) then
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
      local bottom = draw(innerX, startY + 11 * s, w - 33 * s)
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
      D.text(x + 12 * s, y + 55 * s, ctx.stockOpen(TRADER) == nil and "Enable Window access to load Trader listings."
        or "Trader listings are available in the Bazaar.", "muted", 13 * s)
      D.box(sx, y, sideW, h, "panel", "edge", 6 * s)
      return
    end
    local name = ctx.characterKey and ctx.characterKey()
    if name ~= currentCharacter then
      currentCharacter, prices, traderDraft, wareRefresh = name, {}, {}, -1
      selectedQuote, quotePreviews, nextQuotePreview = nil, {}, -1
      rejectedSlot = nil
      exactWares, observedRevision, reloadDue, refreshStatus = nil, nil, nil, nil
    end
    local now = ui.GetTime()
    local revision = inventory.ItemsRevision and inventory.ItemsRevision()
    local quantityDialog = quantityOpen()
    local canReload = not quantityDialog and ctx.canRefreshTrader(exactWares)
    watchWares(revision, now, canReload)
    refreshWares(revision, now)
    local selected = focusWare()
    local mode = ctx.readMode()
    syncTrader(selected, mode)
    if now >= nextQuotePreview then quotePreviews, nextQuotePreview = {}, now + 0.45 end
    local priced, unpriced, copies = 0, 0, 0
    for _, row in ipairs(wares) do
      if selected and selected.item.id and row.item.id == selected.item.id then copies = copies + 1 end
      row.key, row.lower = row.key or itemKey(row), row.lower or row.name:lower()
      local record = prices[row.key]
      row.price = row.saved or (record and record.price)
      if row.saved ~= nil then row.live = row.active and mode == "trader"
      else row.live = record and record.live and mode == "trader" end
      row.status = row.price and (row.price == 0 and "Unpriced" or (row.live and "Live" or "Ready"))
      if ctx.research then
        local key = row.lower
        if not quotePreviews[key] then quotePreviews[key] = ctx.research.snapshot(row.item) or {} end
        row.quote = quotePreviews[key]
      end
      if row.price then
        if row.price > 0 then priced = priced + 1 else unpriced = unpriced + 1 end
      end
    end
    local tally = #wares .. (#wares == 1 and " ware" or " wares")
    if priced + unpriced == #wares and #wares > 0 then tally = ("%d priced · %d unpriced"):format(priced, unpriced) end
    local refreshX = x + mainW - 144 * s
    D.text(refreshX - 10 * s, y + 19 * s, tally, "muted", 12 * s, "right")
    local permitted, reason = ctx.canRefreshTrader(exactWares)
    canReload = not quantityDialog and permitted
    if D.button("refresh-satchels", "Refresh satchels", refreshX, y + 9 * s, 132 * s, 30 * s, s,
        { disabled = not canReload }) and canReload then
      if reloadWares() then
        if not exactWares then selected = nil end
      else
        refreshStatus = "Could not refresh Trader’s Satchels."
      end
    end
    M.Tip(quantityDialog and "Finish the open quantity dialog to refresh."
      or reason or "Recheck the items in your Trader’s Satchels.")
    if refreshStatus then D.text(x + 12 * s, y + 36 * s, refreshStatus, "gold", 11 * s) end
    local tableY = y + 91 * s
    local value, changed = D.input("filter-wares", wareFilter, x + 10 * s, y + 50 * s, mainW - 222 * s, 31 * s, s,
      { icon = "search", hint = "Filter satchels by item name", max = 100 })
    wareFilter = value
    if D.button("unpriced-only", "Unpriced only", x + mainW - 204 * s, y + 50 * s, 116 * s, 31 * s, s,
        { selected = unpricedOnly }) then
      unpricedOnly, changed = not unpricedOnly, true
    end
    if D.button("clear-filter", "Reset", x + mainW - 80 * s, y + 50 * s, 70 * s, 31 * s, s,
        { disabled = wareFilter == "" and not unpricedOnly }) then
      wareFilter, unpricedOnly, changed = "", false, true
    end
    if changed then rejectedSlot, traderDraft.confirmClear = nil, nil end
    local term, visible = wareFilter:lower(), 0
    local selectedVisible = false
    for _, row in ipairs(wares) do
      if (not unpricedOnly or row.price == 0) and (term == "" or row.lower:find(term, 1, true)) then
        visible = visible + 1
        filtered[visible] = row
        if row == selected then selectedVisible = true end
      end
    end
    for i = #filtered, visible + 1, -1 do filtered[i] = nil end
    if not selectedVisible then selected = nil end
    local columns = {
      { label = "Item", weight = 33, draw = rowItem, sort = function(row) return row.lower end },
      { label = "Bag", weight = 9, align = "center", value = function(row) return row.bag or "—" end,
        sort = function(row) return row.bag or 0 end },
      { label = "Qty", weight = 9, align = "right", value = function(row) return row.qty end,
        sort = function(row) return row.qty end },
      { label = "My price", weight = 17, align = "right", sort = function(row) return row.price or -1 end,
        draw = function(row, tx, ty, tw, th, ts)
        local copper = row.price and row.price > 0 and row.price or nil
        D.drawCoins(tx + 4 * ts, ty, tw - 13 * ts, th, copper, ts, { align = "right", color = "text", bold = true })
      end },
      { label = "Market low", weight = 17, align = "right", draw = wareQuote,
        sort = function(row) return row.quote and row.quote.stats and row.quote.stats.low or -1 end },
      { label = "Status", weight = 15, draw = function(row, tx, ty, _, th, ts)
        badge(row.status, row.live, tx, ty, th, ts)
      end },
    }
    local rowHeight = math.min(h - 103 * s, (30 + math.max(1, visible) * 47) * s)
    local hit, inspect = D.table("ware-table", x + 10 * s, tableY, mainW - 20 * s, rowHeight, s, columns, filtered,
      { rowH = 47, headerH = 29, resetScroll = changed, tooltip = function(row) return row.name end,
        selected = function(row)
        return (rejectedSlot or (selected and selected.slot)) == row.slot
      end })
    if hit and not quantityDialog then
      rejectedSlot = nil
      if not selectWare(hit) then rejectedSlot = hit.slot end
      selected = focusWare()
      syncTrader(selected, mode)
    end
    if inspect and not quantityDialog and currentWare(inspect) then windows.ClickChild(TRADER, inspect.slot, "right") end
    local item = not rejectedSlot and selected and selected.item
    observeQuote(item)
    if visible == 0 then
      local why = #wares == 0 and "Place items in a Trader’s Satchel to list them here."
        or (unpricedOnly and priced + unpriced < #wares and "Some prices are unknown. Reset and select those items first."
        or "No matching items. Reset the filters to see all wares.")
      D.text(x + 21 * s, tableY + 41 * s, why, "muted", 13 * s)
    end
    local toTop = resetEditor
    resetEditor = false
    editorWindow("price-editor", sx, y, sideW, h, s, function(ex, ey, ew)
      if toTop and ui.SetScrollY then ui.SetScrollY(0) end
      if rejectedSlot then
        D.text(ex, ey + 4 * s, "This copy could not be selected.", "heading", 14 * s)
        D.text(ex, ey + 26 * s, "This Hailstone build may group identical wares.", "muted", 12 * s)
        return ey + 52 * s
      end
      if not selected then
        D.text(ex, ey + 4 * s, "Select a ware to set a price.", "muted", 13 * s)
        return ey + 32 * s
      end
      local subtitle = (selected.bag and ("Satchel %d · "):format(selected.bag) or "Trader’s Satchel · ")
        .. selected.qty .. " available"
      editorHead(selected, subtitle, ex, ey, ew, s)
      local bottom, changed = coinEditor("trade-price", "Price per item", traderDraft.coins, ex, ey + 55 * s, ew, s)
      if changed then traderDraft.changed, traderDraft.problem, traderDraft.confirmClear = true, nil, nil end
      local amount, problem = Prices.amount(traderDraft.coins, MAX_TRADER)
      pair("Value of " .. selected.qty,
        amount and amount > 0 and D.coins(amount * selected.qty) or "—", ex, bottom + 8 * s, ew, s)
      local nextY = bottom + 36 * s
      local active = mode == "trader" and (selected.active or windows.ChildState(TRADER, "BZW_Remove_Button") == true)
      local blocked = quantityProblem()
      local duplicate = mode == "trader" and copies > 1
      local disabled = blocked or (duplicate and active)
      if D.button("set-price", "Set price", ex, nextY, 81 * s, 33 * s, s,
          { primary = true, disabled = disabled or not amount or amount <= 0 }) then
        commitPrice(selected, amount, mode)
      end
      if not active then traderDraft.confirmClear = nil end
      local confirming = traderDraft.confirmClear
      if D.button("clear-price", confirming and "Confirm clear" or "Clear price", ex + 90 * s, nextY, 107 * s, 33 * s, s,
          { disabled = disabled or (not active and traderDraft.stock == 0 and not traderDraft.changed) }) then
        if active and not confirming then traderDraft.confirmClear = true
        else commitPrice(selected, 0, mode) end
      end
      if (confirming or traderDraft.changed) and D.button("undo-price", confirming and "Cancel" or "Undo",
          ex + 205 * s, nextY, 68 * s, 33 * s, s) then
        if confirming then traderDraft.confirmClear = nil
        else
          local stock = selected.saved or traderDraft.stock
          traderDraft = { key = itemKey(selected), stock = stock, coins = coinDraft(stock) }
        end
      end
      nextY = nextY + 42 * s
      if mode == "trader" then
        local control = active and "BZW_Remove_Button" or "BZW_Add_Button"
        if D.button("trader-listing-state", active and "Withdraw" or "List item", ex, nextY, 95 * s, 29 * s, s,
            { disabled = blocked or duplicate or not W.State(TRADER, control) or traderDraft.changed or confirming }) then
          if selectWare(selected) and W.State(TRADER, control) and windows.ClickChild(TRADER, control, "left") then
            prices[itemKey(selected)].live = windows.ChildState(TRADER, "BZW_Remove_Button") == true
            traderDraft.problem = nil
          else
            traderDraft.problem = "Listing changed. Refresh and select it again."
          end
          invalidateWares()
        end
        nextY = nextY + 37 * s
      end
      local warning = traderDraft.confirmClear and "Clearing the price also withdraws this live listing."
        or blocked or traderDraft.problem
        or (not amount and (problem == "limit" and "Price exceeds the Trader limit." or "Enter whole numbers for each coin."))
        or (duplicate and "End Trader to manage matching copies separately.")
        or (traderDraft.changed and "Unsaved draft. Set price to save or Undo to revert.")
      if warning then nextY = quoteNote(warning, ex, nextY, ew, s, "gold") end
      local quote = ctx.research and ctx.research.snapshot(item) or {}
      return traderQuote(item, quote, ex, nextY + 4 * s, ew, s, toTop) + 8 * s
    end)
  end

  -- Selection changes independently of M.Rows' content revision. Keep the
  -- displayed records immutable so sorted views can reuse their order too.
  local barterLists = {}
  local function buyerRows(id)
    local source, selected, _, revision = M.Rows(BUYER, id)
    local cached = barterLists[id]
    if not cached or not revision or cached.revision ~= revision or cached.source ~= source then
      cached = { source = source, revision = revision, rows = {}, owned = {} }
      for i, from in ipairs(source) do
        local text = from.texts
        local row = { index = from.index, tex = from.tex, uv = from.uv }
        if id == "BuyLineList" then
          local offer = text[5] or ""
          row.name, row.qty, row.price = text[3], tonumber(text[4]) or 0, M.ParseCoins(offer) or 0
          row.enabled, row.goods = text[1] == "X", offer:find("+ items", 1, true) ~= nil
        else
          row.name, row.qty = text[2], tonumber(text[3]) or 0
          if id == "InventoryList" then
            cached.owned[row.name] = cached.owned[row.name] == nil and row.qty or false
          end
        end
        cached.rows[i] = row
      end
      barterLists[id] = cached
    end
    return cached.rows, cached.rows[selected + 1], cached.owned
  end

  local function syncBarter(row, isLine)
    if not row then barterDraft = {}; return end
    local key = (isLine and "line:" or "item:") .. row.index .. ":" .. row.name
    local moneyNow = money(BUYER, BUYER_COINS)
    local quantityNow = tonumber(W.Text(BUYER, "CountEdit")) or 0
    if barterDraft.key ~= key then
      barterDraft = { key = key, coins = coinDraft(moneyNow), original = isLine and row or nil,
        qty = quantityNow > 0 and tostring(quantityNow) or "1", stock = moneyNow, stockQty = quantityNow, goodsEdits = {} }
      findingGoods, pickedGood, goodQty = false, nil, "1"
    else
      if not barterDraft.moneyChanged and barterDraft.stock ~= moneyNow then
        barterDraft.coins, barterDraft.stock = coinDraft(moneyNow), moneyNow
      end
      if not barterDraft.qtyChanged and barterDraft.stockQty ~= quantityNow then
        barterDraft.qty, barterDraft.stockQty = tostring(quantityNow), quantityNow
      end
    end
  end

  local function currentOrder(row, editing)
    local list = editing and "BuyLineList" or "ItemSearchList"
    local _, _, selected = windows.ListInfo(BUYER, list)
    local live = windows.ListRow(BUYER, list, row.index)
    if not live or selected ~= row.index then return false end
    if not editing then return live[2] == row.name end
    -- A fill can change a live line without refreshing the stock editor.
    -- Recheck the original terms so Save cannot restore a quantity already bought.
    local original, offer = barterDraft.original, live[5] or ""
    return original and live[3] == original.name and tonumber(live[4]) == original.qty
      and (live[1] == "X") == original.enabled and (M.ParseCoins(offer) or 0) == original.price
      and (offer:find("+ items", 1, true) ~= nil) == original.goods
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

  local function searchItems(x, y, w, s, occupied)
    D.box(x, y, w, 218 * s, "inset", "edge", 4 * s)
    local left = x + 10 * s
    D.text(left, y + 10 * s, "Find an item to buy", "heading", 14 * s)
    if D.button("cancel-wanted", "Cancel", x + w - 76 * s, y + 4 * s, 66 * s, 26 * s, s, { plain = true }) then
      findingItem = false
      return y + 231 * s
    end
    local value, changed, submitted = D.input("find-wanted", searchDraft, left, y + 34 * s, w - 107 * s, 33 * s, s,
      { hint = "Search item name", max = 63, icon = "search", focus = findingItem == "new" })
    findingItem = true
    if changed then searchDraft = value end
    local ready = W.State(BUYER, "ItemSearchButton")
    local eligible = not occupied and searchDraft:find("%S") and ready
    if (D.button("search-wanted", "Search", x + w - 89 * s, y + 34 * s, 79 * s, 33 * s, s,
          { primary = true, disabled = not eligible }) or submitted) and eligible
        and windows.SetText(BUYER, "ItemSearchEdit", searchDraft) then
      windows.ClickChild(BUYER, "ItemSearchButton", "left")
      M.Refresh(BUYER, "ItemSearchList")
    end
    local items = buyerRows("ItemSearchList")
    local selected, inspect = D.table("wanted-items", left, y + 77 * s, w - 20 * s, 130 * s, s,
      { { label = "Item", weight = 1, draw = rowItem } }, items, { rowH = 34, headerH = 27 })
    if selected and not occupied then
      local live = windows.ListRow(BUYER, "ItemSearchList", selected.index)
      if live and live[2] == selected.name and windows.ListClick(BUYER, "ItemSearchList", selected.index, "left", 0)
          and currentOrder(selected, false) then
        findingItem = false
      else M.Refresh(BUYER, "ItemSearchList") end
    end
    if inspect then windows.ListClick(BUYER, "ItemSearchList", inspect.index, "right", 0) end
    if #items == 0 then
      quoteNote(ready and "Search and select an item to buy." or "Wait a few seconds to search again.",
        left + 7 * s, y + 114 * s, w - 34 * s, s, "muted")
    end
    return y + 231 * s
  end

  local function offeredCount(name)
    local count = 0
    for _, row in ipairs(M.Rows(BUYER, "CompensationList")) do
      if row.texts[2] == name then count = count + (tonumber(row.texts[3]) or 0) end
    end
    return count
  end

  local function adjustGoods(list, button, index, name, quantity, delta)
    if quantityProblem() then return false end
    -- M.Rows checks only a few middle rows of a long list per frame. Verify the
    -- source before selecting it, and the offer after the stock click (which
    -- can succeed even if the item is ineligible or the offer is full).
    local live = windows.ListRow(BUYER, list, index)
    if not live or live[2] ~= name or tonumber(live[3]) ~= quantity then
      M.Refresh(BUYER, list)
      return false
    end
    local before = offeredCount(name)
    if not windows.ListClick(BUYER, list, index, "left", 0) or not W.State(BUYER, button)
        or not applyQuantity(BUYER, button, math.abs(delta), quantity == 1) then return false end
    M.Refresh(BUYER, "CompensationList")
    if offeredCount(name) ~= before + delta then return false end
    barterDraft.goodsChanged, barterDraft.problem = true, nil
    return true
  end

  local function removeGoods(row, amount)
    return adjustGoods("CompensationList", "InventoryRemoveButton", row.index, row.texts[2],
      tonumber(row.texts[3]), -amount)
  end

  local function addGoods(row, amount)
    if amount < 1 or amount > math.min(row.qty, 20) then return false end
    return adjustGoods("InventoryList", "InventoryAddButton", row.index, row.name, row.qty, amount)
  end

  local function changeGoods(row, old, wanted)
    if wanted < old then return removeGoods(row, old - wanted) end
    -- Compensation rows do not include item IDs. Only edit upward when there is
    -- exactly one inventory match; the live picker handles duplicate names safely.
    local match
    for _, item in ipairs(buyerRows("InventoryList")) do
      if item.name == row.texts[2] then
        if match then return false end
        match = item
      end
    end
    return match and addGoods(match, wanted - old)
  end

  local function goodsPicker(items, left, y, width, s, pending)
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
    local qty = goodQty:match("^%d+$") and tonumber(goodQty)
    local eligible = not pending and chosen and qty and qty >= 1 and qty <= math.min(chosen.qty, 20)
    if (D.button("add-selected-goods", "Add selected item", left + qtyW + gap, y + 122 * s, addW, 28 * s, s,
          { primary = true, disabled = not eligible }) or submitted) and eligible then
      if addGoods(chosen, qty) then findingGoods, pickedGood, goodQty = false, nil, "1"
      else barterDraft.problem = quantityProblem() or "This trade item could not be added." end
    end
    M.Tip(pending and "Apply the edited quantities first."
      or chosen and ("Add 1 to " .. math.min(chosen.qty, 20) .. " per item bought.") or "Select an inventory item first.")
    if D.button("cancel-goods-picker", "Cancel", left + width - cancelW, y + 122 * s, cancelW, 28 * s, s) then
      findingGoods, pickedGood = false, nil
    end
  end

  local function applyGoodsEdits(goods)
    -- Removing an entry shifts all following indexes. Start at the bottom so
    -- a second edit in this batch still refers to its original item.
    for i = #goods, 1, -1 do
      local row = goods[i]
      local edit = barterDraft.goodsEdits[row.index]
      if edit then
        if not changeGoods(row, edit.stock, tonumber(edit.text)) then
          barterDraft.problem = quantityProblem() or "Check inventory. Add up to 20 at once."
          return
        end
        barterDraft.goodsEdits[row.index] = nil
      end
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
    local inventoryRows, owned
    if #goods > 0 or showPicker then
      local rows, _, counts = buyerRows("InventoryList")
      inventoryRows, owned = rows, counts
    end
    local pending, invalid, submit = false, false, false
    for index in pairs(barterDraft.goodsEdits) do
      if index >= #goods then barterDraft.goodsEdits[index] = nil end
    end
    if #goods > 0 then
      D.text(left, oy, "Item", "muted", 12 * s)
      D.text(left + inside - 108 * s, oy, "Qty each", "muted", 12 * s)
      oy = oy + 17 * s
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
      local edit = barterDraft.goodsEdits[row.index]
      if edit and (edit.name ~= name or edit.stock ~= stock) then
        barterDraft.goodsEdits[row.index], edit = nil, nil
      end
      local value, changed, submitted = D.input("goods-qty-" .. key, edit and edit.text or tostring(stock),
        left + itemW + 6 * s, oy, 76 * s, 33 * s, s, { max = 5 })
      local wanted = value:match("^%d+$") and tonumber(value)
      if changed then
        edit = wanted ~= stock and { name = name, stock = stock, text = value } or nil
        barterDraft.goodsEdits[row.index], barterDraft.problem = edit, nil
      end
      if edit then
        pending, invalid, submit = true, invalid or not wanted, submit or submitted
      end
      if D.button("drop-goods-" .. key, "", left + inside - 26 * s, oy, 26 * s, 33 * s, s,
          { icon = "close", plain = true }) then
        if next(barterDraft.goodsEdits) then barterDraft.problem = "Apply quantity edits before removing goods."
        elseif not removeGoods(row, stock) then
          barterDraft.problem = quantityProblem() or "This trade item could not be removed."
        end
      end
      M.Tip("Remove " .. name .. " from the offer.")
      oy = oy + 39 * s
    end
    if D.button("find-goods", "Add trade item", left, oy, 110 * s, 28 * s, s, { disabled = pending or #goods >= 10 }) then
      findingGoods, pickedGood, goodQty = not findingGoods, nil, "1"
      if findingGoods then
        windows.ClickChild(BUYER, "InventoryRefreshButton", "left")
        M.Refresh(BUYER, "InventoryList")
      end
    end
    if pending then
      local apply = D.button("apply-goods", "Apply quantities", left + 118 * s, oy, inside - 118 * s, 28 * s, s,
        { primary = true, disabled = invalid })
      if not invalid and (apply or submit) then applyGoodsEdits(goods) end
    end
    if showPicker then goodsPicker(inventoryRows, left, oy + 34 * s, inside, s, pending) end
    return y + 5 * s + height, pending, invalid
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
    local lines, selected = buyerRows("BuyLineList")
    local row, occupied = selected, quantityOpen()
    if not row and not findingItem then
      local _, wanted = buyerRows("ItemSearchList")
      row = wanted
    end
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
    if D.button("new-buy-line", "New Buy Line", x + mainW - 125 * s, y + 10 * s, 112 * s, 33 * s, s,
        { primary = true, disabled = occupied }) and windows.ListClick(BUYER, "BuyLineList", -1, "left", 0) then
      selected, row, findingItem = nil, nil, "new"
      barterDraft, findingGoods, pickedGood = {}, false, nil
    end
    local tableHeight = math.max(64 * s, math.min(h - 122 * s, (30 + math.max(1, #lines) * 47) * s))
    local function savedGoods(line)
      if not line.goods then return nil end
      if selected == line and not barterDraft.goodsChanged and #goods > 0 then return goods end
    end
    local function drawOffer(line, cx, cy, cw, ch, scale, multiplier)
      local amount = line.price > 0 and line.price * multiplier or nil
      local hasGoods = line.goods
      if amount or not hasGoods then
        D.drawCoins(cx + 4 * scale, cy + (hasGoods and 2 * scale or 0), cw - 13 * scale,
          hasGoods and 24 * scale or ch, amount, scale, { align = "right", color = "text", bold = true })
      end
      if hasGoods then
        local known = savedGoods(line)
        local label = known and goodsText(known, multiplier) or "Trade goods"
        D.text(cx + cw - 9 * scale, cy + (amount and 29 * scale or (ch - 12 * scale) / 2), label,
          "muted", 12 * scale, "right")
      end
    end
    local columns = {
      { label = "Item", weight = 34, draw = rowItem, sort = function(line) return line.name:lower() end },
      { label = "Wanted", weight = 10, align = "right", value = function(line) return line.qty end,
        sort = function(line) return line.qty end },
      { label = "Offer each", weight = 20, align = "right", draw = function(line, cx, cy, cw, ch, scale)
        drawOffer(line, cx, cy, cw, ch, scale, 1)
      end, sort = function(line) return line.price end },
      { label = "Order total", weight = 26, align = "right", draw = function(line, cx, cy, cw, ch, scale)
        drawOffer(line, cx, cy, cw, ch, scale, line.qty)
      end, sort = function(line) return line.price * line.qty end },
      { label = "Status", weight = 10, draw = function(line, tx, ty, _, th, ts)
        local live = line.enabled and mode == "barter"
        badge(live and "Live" or (line.enabled and "Ready" or "Paused"), live, tx, ty, th, ts)
      end },
    }
    local hit = D.table("buy-lines", x + 10 * s, y + 53 * s, mainW - 20 * s, tableHeight, s, columns, lines,
      { rowH = 47, headerH = 29, cacheOrder = true, selected = function(line) return line == selected end, tooltip = function(line)
        local known = savedGoods(line)
        return offerText(line.price, line.goods, 1, known) .. " each\n"
          .. offerText(line.price, line.goods, line.qty, known) .. " total"
      end })
    if hit and not occupied and windows.ListClick(BUYER, "BuyLineList", hit.index, "left", 0) then
      selected, row, findingItem = hit, hit, false
      barterDraft = {}
      syncBarter(row, true)
      goods = M.Rows(BUYER, "CompensationList")
    end
    if #lines == 0 then D.text(x + 21 * s, y + 94 * s, "Create a Buy Line for an item you want.", "muted", 13 * s) end
    local reserveY = y + 70 * s + tableHeight
    pair(mode == "barter" and "Coin committed to orders" or "Coin needed to begin Barter",
      D.coins(orderTotal), x + 12 * s, reserveY, mainW - 24 * s, s)
    pair(mode == "barter" and "Trade goods committed to orders" or "Trade goods needed to begin Barter",
      hasTradeGoods and "See Buy Lines" or "—", x + 12 * s, reserveY + 24 * s, mainW - 24 * s, s)
    editorWindow("order-editor", sx, y, sideW, h, s, function(ex, ey, ew)
      if findingItem or not row then
        if findingItem then return searchItems(ex, ey, ew, s, occupied) end
        D.text(ex, ey + 4 * s, "Select a Buy Line to edit its quantity and offer.", "muted", 13 * s)
        return ey + 32 * s
      end
      local editing = selected ~= nil
      editorHead(row, "Buy Line", ex, ey, ew, s)
      D.text(ex, ey + 63 * s, "Quantity wanted", "muted", 12 * s)
      local q, qChanged = D.input("wanted-qty", barterDraft.qty, ex + ew - 86 * s, ey + 52 * s, 86 * s, 33 * s, s, { max = 3 })
      if qChanged then barterDraft.qty, barterDraft.qtyChanged, barterDraft.problem = q, true, nil end
      local bottom, changed = coinEditor("offer-price", "Coin offer per item", barterDraft.coins, ex, ey + 99 * s, ew, s)
      if changed then barterDraft.moneyChanged, barterDraft.problem = true, nil end
      local amount, problem = Prices.amount(barterDraft.coins, MAX_BUYER)
      if not amount then
        D.text(ex, bottom, problem == "limit" and "Offer exceeds the Barter limit." or "Enter whole numbers for each coin.",
          "gold", 12 * s)
        bottom = bottom + 21 * s
      end
      local at, pending, invalid = goodsEditor(goods, ex, bottom + 7 * s, ew, s)
      at = at + 16 * s
      local qty = tonumber(barterDraft.qty)
      local validQty = qty and barterDraft.qty:match("^%d+$") and qty >= 1 and qty <= 999
      local total = amount and validQty and not pending and offerText(amount, #goods > 0, qty, goods) or "—"
      pair("Order total", total, ex, at, ew, s)
      at = at + 28 * s
      local action = editing and "BuyLineModifyButton" or "BuyLineAddButton"
      local reason = invalid and "Use whole numbers for trade quantities."
        or pending and "Apply the edited trade quantities first."
        or not validQty and "Enter a quantity from 1 to 999."
        or amount == 0 and #goods == 0 and "Offer coins, trade goods, or both."
        or not editing and #lines >= 200 and "All 200 Buy Lines are in use."
        or occupied and "Finish the open quantity dialog first."
      local canSave = amount and not reason and not barterDraft.remove and W.State(BUYER, action)
      local gap = 8 * s
      local saveW = math.min(113 * s, ew * 0.43)
      local nextW = math.min(75 * s, (ew - saveW - 2 * gap) / 2)
      local nextX = ex + saveW + gap
      if D.button("save-buy-line", editing and "Save Buy Line" or "Create Buy Line", ex, at, saveW, 33 * s, s,
          { primary = true, disabled = not canSave }) and canSave then
        if not currentOrder(row, editing) then
          barterDraft.problem = "Order changed. Select it again."
        elseif not setMoney(BUYER, BUYER_COINS, amount) or not windows.SetText(BUYER, "CountEdit", tostring(qty))
            or tonumber(W.Text(BUYER, "CountEdit")) ~= qty then
          barterDraft.problem = quantityProblem() or "Could not set the quantity or price."
        elseif windows.ClickChild(BUYER, action, "left") and not W.State(BUYER, action) then
          -- Stock Create and Modify clear the editor only after local validation.
          -- A live buyer still needs a server response before its list changes.
          barterDraft = {}
          M.Refresh(BUYER, "BuyLineList")
          return at + 44 * s
        else barterDraft.problem = "Buy Line refused. Check Activity." end
      end
      if editing then
        if barterDraft.remove then
          if D.button("confirm-remove-line", "Confirm", nextX, at, nextW, 33 * s, s,
              { disabled = occupied }) then
            if currentOrder(row, true) and windows.ClickChild(BUYER, "BuyLineRemoveButton", "left") then
              M.Refresh(BUYER, "BuyLineList")
            else barterDraft.problem = "Check your selection before removing." end
            barterDraft.remove = false
          end
          if D.button("cancel-remove-line", "Cancel", nextX + nextW + gap, at, nextW, 33 * s, s) then
            barterDraft.remove = false
          end
        else
          if D.button("remove-buy-line", "Remove", nextX, at, nextW, 33 * s, s) then barterDraft.remove = true end
          local toggle = selected.enabled and "Pause" or "Enable"
          local unsaved = pending or barterDraft.goodsChanged or barterDraft.moneyChanged or barterDraft.qtyChanged
          if D.button("toggle-buy-line", toggle, nextX + nextW + gap, at, nextW, 33 * s, s,
              { disabled = unsaved or occupied }) then
            if currentOrder(row, true) and windows.ClickChild(BUYER, "BuyLineActiveButton", "left") then
              -- While inactive, Toggle changes the stored line but leaves the
              -- old toggle in the editor. Reselect so Modify cannot undo Pause.
              if mode ~= "barter" then windows.ListClick(BUYER, "BuyLineList", row.index, "left", 0) end
              M.Refresh(BUYER, "BuyLineList")
              barterDraft = {}
              return at + 44 * s
            else barterDraft.problem = "Order changed. Select it again." end
          end
          if unsaved then M.Tip("Save first, or click the Buy Line again to discard edits.") end
        end
      end
      at = at + 44 * s
      if barterDraft.problem or reason then
        at = quoteNote(barterDraft.problem or reason, ex, at, ew, s, "gold")
      end
      return buyerQuote(row.name, ex, at + 4 * s, ew, s, function(proposal)
        barterDraft.coins, barterDraft.moneyChanged, barterDraft.problem = coinDraft(proposal), true, nil
      end) + 12 * s
    end)
  end

  local function reset()
    wares, prices, wareRevision, wareRefresh = {}, {}, nil, -1
    traderDraft, barterDraft = {}, {}
    rejectedSlot, lastFocused, lastComparison, resetEditor = nil, nil, nil, nil
    wareFilter, unpricedOnly, filtered = "", false, {}
    exactWares, observedRevision, reloadDue, refreshStatus = nil, nil, nil, nil
    M.Refresh(TRADER, STOCK_WARES)
    observeQuote(nil)
    quotePreviews, nextQuotePreview = {}, -1
    findingItem, findingGoods, pickedGood = false, false, nil
    searchDraft, goodQty = "", "1"
    barterLists = {}
  end

  return { trader = drawTrader, barter = drawBarter, reset = reset, hasExactWares = function() return exactWares end }
end
