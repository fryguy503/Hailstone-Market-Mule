-- SPDX-License-Identifier: MIT
local BARTER, ORDERS = "BarterSearchWnd", "BuyLineList"
local FIELD, SEARCH, FILTER = "ItemSearchEdit", "SearchButton", "PlayerCombo"
local matched = { 20 / 255, 35 / 255, 50 / 255, 1 }
local matchedEdge = { 54 / 255, 81 / 255, 107 / 255, 1 }
local metricBg = { 14 / 255, 19 / 255, 28 / 255, 1 }

return function(ctx)
  local D, W, M = ctx.D, ctx.W, ctx.M
  local windows = ctx.windows
  local supports = ctx.API and ctx.API.Supports
  local checkedOrders = supports and supports("windows", "ListRange") and supports("windows", "ListActivate")
  local visible = supports and supports("windows", "PeekShown") and windows.PeekShown or windows.Shown
  local page = {}
  local model, currentName
  local frameNumber = ui.MemoFrame or ui.GetFrameCount

  local function price(row) return M.ParseCoins(row.texts[4]) or 0 end
  local function buyer(row) return row.texts[5] or "" end

  function page.reset()
    model, currentName = { groups = {}, byName = {} }, nil
  end
  page.reset()

  local function clearSelection(message)
    model.choice, model.token, model.goods, model.sale, model.notice = nil, nil, nil, nil, message
  end

  local function invalidate(message)
    clearSelection()
    model.groups, model.byName, model.otherQuotes = {}, {}, nil
    model.readFrame, model.revision, model.problem = nil, nil, message
    return false
  end

  local function filter()
    local choices, selected = windows.ComboInfo(BARTER, FILTER)
    return choices and choices[(selected or 0) + 1]
  end

  local function quantityOpen()
    local occupied = ctx.stockOpen("QuantityWnd")
    if occupied ~= nil then return occupied end
    return visible("QuantityWnd") == true
  end

  local function sortGroups(term)
    local ranks = {}
    for _, group in ipairs(model.groups) do
      local candidate = group.name:lower()
      ranks[group] = candidate == term and 0 or (candidate:sub(1, #term) == term and 1 or 2)
    end
    table.sort(model.groups, function(a, b)
      if ranks[a] ~= ranks[b] then return ranks[a] < ranks[b] end
      if a.high ~= b.high then return a.high > b.high end
      return a.name < b.name
    end)
  end

  local function refresh(visibleFilter)
    if model.problem then return end
    local frame = frameNumber and frameNumber()
    if frame and frame == model.readFrame then return model.selected end
    if model.submitted and (W.Text(BARTER, FIELD) ~= model.submitted or (visibleFilter or filter()) ~= model.filter
        or ctx.stockOpen(BARTER) == false) then
      invalidate("Barter Search changed or closed. Search again to update offers.")
      return
    end
    if not model.submitted and ctx.stockOpen(BARTER) == false then
      if #model.groups > 0 then invalidate("Barter Search closed. Search again to update offers.") end
      return
    end
    local rows, selected, _, revision = M.Rows(BARTER, ORDERS)
    local changed = model.revision ~= revision
    if changed then
      model.groups, model.byName = ctx.Prices.group(rows, price)
      model.revision = revision
      model.otherQuotes = nil
    end
    local term = model.term or W.Text(BARTER, FIELD):lower():match("^%s*(.-)%s*$")
    if changed or model.sortedTerm ~= term then
      sortGroups(term)
      model.sortedTerm = term
    end
    model.readFrame = frame
    model.selected = rows[(selected or -1) + 1]
    return model.selected
  end

  local function query(search, preferred)
    -- The stock sale dialog remembers its line index until the player answers.
    -- Do not replace that list underneath it with another query.
    if quantityOpen() then return invalidate("Finish the quantity dialog before searching again.") end
    if #search > 63 then return invalidate("Use a shorter item name. Barter Search accepts up to 63 bytes.") end
    if windows.ChildState(BARTER, SEARCH) ~= true then
      return invalidate("Barter Search is busy. Wait a moment and press Search again.")
    end
    if not ctx.openModel(BARTER) then return invalidate("Could not open Barter Search. Try again in game.") end
    if W.Text(BARTER, FIELD) ~= search and
        (not windows.SetText(BARTER, FIELD, search) or W.Text(BARTER, FIELD) ~= search) then
      return invalidate("Could not set the item name. Try a shorter search.")
    end
    -- A handled button click need not send a query. A real submission enters
    -- the stock three-second cooldown, which is independent of reply timing.
    if not windows.ClickChild(BARTER, SEARCH, "left") or windows.ChildState(BARTER, SEARCH) ~= false then
      return invalidate("Search did not start. Check Barter Search and try again.")
    end
    M.Refresh(BARTER, ORDERS)
    clearSelection()
    currentName, model.problem, model.readFrame = preferred, nil, nil
    model.resetItems, model.detailName = true, nil
    model.submitted, model.filter, model.term = search, filter(), search:lower():match("^%s*(.-)%s*$")
    return true
  end

  function page.compare(itemName)
    model.draft = itemName
    return query(itemName, itemName)
  end

  function page.quote(itemName, excludeName)
    refresh()
    local quote = model.byName[itemName]
    if not quote or not excludeName or excludeName == "" then return quote end
    local name = excludeName:lower()
    if not model.otherQuotes or model.exclusion ~= name then
      model.otherQuotes, model.exclusion = {}, name
    end
    local cached = model.otherQuotes[itemName]
    if cached ~= nil then return cached or nil end
    local rows = {}
    for _, row in ipairs(quote.rows) do
      local character = buyer(row)
      if character ~= "" and character:lower() ~= name then rows[#rows + 1] = row end
    end
    local _, byName = ctx.Prices.group(rows, price)
    local comparable = byName[itemName]
    model.otherQuotes[itemName] = comparable or false
    return comparable
  end

  local function fitText(x, y, w, text, color, size, emphasis)
    if w < 1 then return end
    ui.PushClipRect(x, y - 1, x + w, y + size + 4, true)
    D.text(x, y, text, color, size, nil, emphasis)
    ui.PopClipRect()
  end

  local function textCount(n, single, plural)
    return tostring(n) .. " " .. (n == 1 and single or plural)
  end

  local function item(x, y, size, row)
    local uv = row and row.uv or {}
    D.item(x, y, size, row and row.tex, uv[1], uv[2], uv[3], uv[4])
  end

  local function combo(x, y, w, s)
    local choices, selected = windows.ComboInfo(BARTER, FILTER)
    if not choices then return end
    local color = D.colors.frame
    local border = D.colors.edge
    ui.PushStyleColor(ui.Col.FrameBg, color[1], color[2], color[3], 1)
    ui.PushStyleColor(ui.Col.Border, border[1], border[2], border[3], 1)
    ui.PushStyleVar(ui.StyleVar.FramePadding, 10 * s, 8 * s)
    ui.PushStyleVar(ui.StyleVar.FrameBorderSize, 1)
    ui.SetCursorScreenPos(x, y)
    ui.SetNextItemWidth(w)
    selected = selected or 0
    local preview = choices[selected + 1] or ""
    if ui.BeginCombo("##marketFilterorders", preview, ui.ComboFlags.HeightLarge) then
      for i, label in ipairs(choices) do
        local chosen = i == selected + 1
        if ui.Selectable(label .. "##marketChoice" .. i, chosen) and not chosen then
          if windows.ComboSelect(BARTER, FILTER, i - 1) then
            preview = label
            invalidate("Buyer filter changed. Press Search to update offers.")
          else
            invalidate("Could not switch buyer filters. Check Barter Search.")
          end
        end
        if chosen then ui.SetItemDefaultFocus() end
      end
      ui.EndCombo()
    end
    ui.PopStyleVar(2)
    ui.PopStyleColor(2)
    return preview
  end

  local function toolbar(x, y, w, s)
    local controlHeight = 33 * s
    local buttonWidth = 96 * s
    local comboWidth = math.min(184 * s, w * 0.28)
    local fieldWidth = w - comboWidth - buttonWidth - 16 * s
    local current = model.draft or W.Text(BARTER, FIELD)
    local search, changed, submitted = D.input("marketQueryorders", current,
      x, y, fieldWidth, controlHeight, s, { hint = "Search item name", max = 64, icon = "search" })
    if changed then
      model.draft = search
      if not model.problem then
        invalidate("Press Enter or Search to update offers.")
      end
    end
    local selectedFilter = combo(x + fieldWidth + 8 * s, y, comboWidth, s)
    local disabled = windows.ChildState(BARTER, SEARCH) ~= true
    if disabled and ui.RedrawIn then ui.RedrawIn(0.25) end
    if D.button("marketSearchorders", "Search", x + w - buttonWidth, y, buttonWidth, controlHeight, s,
      { primary = true, disabled = disabled }) or submitted then
      query(search)
    end
    if disabled then M.Tip("Barter Search accepts a new search every three seconds.") end
    return selectedFilter
  end

  local function matchingItems(group, x, y, w, h, s)
    D.box(x, y, w, h, "panel", "edge", 6 * s)
    D.text(x + 12 * s, y + 17 * s, "Matching items", "heading", 14 * s, nil, true)
    D.text(x + w - 12 * s, y + 19 * s, textCount(#model.groups, "item", "items"), "muted", 12 * s, "right")
    if #model.groups == 0 then
      local prompt = model.problem and "Search again to see offers."
        or not model.submitted and "Search by item name."
        or windows.ChildState(BARTER, SEARCH) == false and "Waiting for buyers…"
        or "No orders received."
      fitText(x + 12 * s, y + 57 * s, w - 24 * s, prompt, "muted", 13 * s)
      return group
    end
    local left, top = x + 5 * s, y + 49 * s
    local visible = D.scroll("marketItemRowsorders", left, top, w - 10 * s, h - 54 * s, s)
    if visible then
      if model.resetItems and ui.SetScrollY then ui.SetScrollY(0) end
      model.resetItems = nil
      local width = math.min(w - 10 * s, ui.GetContentRegionAvail())
      local scroll, stride, cardHeight = ui.GetScrollY(), 58 * s, 55 * s
      local first = math.max(1, math.floor(scroll / stride) + 1)
      local last = math.min(#model.groups, math.ceil((scroll + h - 54 * s) / stride) + 1)
      for index = first, last do
        local entry = model.groups[index]
        local cy = top + (index - 1) * stride - scroll
        local selected = entry == group
        local picked, hovered = D.hit("marketGroup" .. index, left + 1, cy, width - 2, cardHeight)
        if picked then
          if group ~= entry then clearSelection() end
          group, currentName = entry, entry.name
          selected = true
        end
        if selected or hovered then
          D.box(left + 1, cy, width - 2, cardHeight, selected and "selected" or "hover",
            selected and "selectedBorder" or nil, 4 * s)
          if selected then
            D.box(left + 2 * s, cy + 2 * s, 2 * s, cardHeight - 4 * s, "accent", nil, 1 * s)
          end
        elseif index > 1 then
          D.line(left + 3 * s, cy - 2 * s, left + width - 3 * s, cy - 2 * s, "hairline")
        end
        item(left + 9 * s, cy + 9 * s, 36 * s, entry.rows[1])
        local textX = left + 55 * s
        local amount = D.coins(entry.high)
        local right = left + width - 8 * s
        local offerWidth = D.measure("Best offer", 12 * s)
        local nameWidth = right - textX - offerWidth - 8 * s
        local count = textCount(#entry.rows, "order", "orders")
        local available = right - textX - D.measure(count, 12 * s) - 8 * s
        local priceWidth = math.min(available, math.max(offerWidth, D.measure(amount, 14 * s)))
        if hovered and D.measure(entry.name, 14 * s) > nameWidth then
          ui.SetTooltip(entry.name)
        end
        fitText(textX, cy + 10 * s, nameWidth, entry.name, "text", 14 * s, true)
        D.text(textX, cy + 30 * s, count, "muted", 12 * s)
        D.text(right, cy + 10 * s, "Best offer", "muted", 12 * s, "right")
        D.drawCoins(right - priceWidth, cy + 25 * s, priceWidth, 28 * s,
          entry.high, s, { align = "right", font = 14 })
      end
      ui.SetCursorScreenPos(left, top + #model.groups * stride - scroll - 1)
      ui.Dummy(1, 1)
    end
    ui.EndChild()
    return group
  end

  local cards = {
    { "Best offer", "high" }, { "Average offer", "mean" },
    { "Median offer", "median" }, { "Low offer", "low" },
  }
  local function metrics(group, x, y, w, s)
    local gap = 7 * s
    local cardWidth = (w - gap * 3) / 4
    for i, card in ipairs(cards) do
      local cx = x + (i - 1) * (cardWidth + gap)
      D.box(cx, y, cardWidth, 58 * s, i == 1 and matched or metricBg, i == 1 and matchedEdge or "edge", 4 * s)
      fitText(cx + 10 * s, y + 8 * s, cardWidth - 18 * s, card[1], "muted", 12 * s)
      D.drawCoins(cx + 10 * s, y + 23 * s, cardWidth - 18 * s, 32 * s, group[card[2]], s,
        { font = 16, color = i == 1 and "heading" or "text", bold = true })
    end
  end

  local function hasGoods(row)
    return (row.texts[4] or ""):find("+ items", 1, true) ~= nil
  end

  local function goodsText(row)
    if not hasGoods(row) then return "—" end
    local count = windows.ListInfo(BARTER, "DetailsList")
    if not count or count < 1 then return nil end
    local list = {}
    for index = 0, count - 1 do
      local offer = windows.ListRow(BARTER, "DetailsList", index)
      if not offer or not offer[2] or offer[2] == "" or (tonumber(offer[3]) or 0) <= 0 then return nil end
      list[#list + 1] = offer[3] .. " × " .. offer[2]
    end
    return table.concat(list, " + ")
  end

  local function goods(row)
    if not hasGoods(row) then return "—" end
    if row ~= model.choice then return "Select to view" end
    return model.goods or "Unavailable"
  end

  local rightAligned = { align = "right" }
  local columns = {
    { label = "Buyer", weight = 3.1, value = buyer, sort = buyer },
    { label = "Wanted", weight = 1.15, align = "right",
      value = function(row) return row.texts[3] or "" end, sort = function(row) return tonumber(row.texts[3]) or 0 end },
    { label = "Offer each", weight = 2.2, align = "right", sort = price, draw = function(row, cx, cy, cw, ch, cs)
      D.drawCoins(cx + 9 * cs, cy, cw - 18 * cs, ch, price(row), cs, rightAligned)
    end },
    { label = "Trade goods each", weight = 3.55, value = goods },
  }
  local tableOptions = {
    rowH = 31, headerH = 30, sortColumn = 3, descending = true, cacheOrder = true,
    tooltip = function(row)
      return buyer(row) .. " · " .. D.coins(price(row)) .. " each"
        .. (hasGoods(row) and ("\nTrade goods each · " .. goods(row)) or "")
    end,
    selected = function(row) return row == model.choice end,
  }

  -- M.Rows samples the middle of a long list. Validate the original stock
  -- index at action time, including the selected buyer's compensation.
  local function validOrder(row, requireSelection)
    local _, _, selected = windows.ListInfo(BARTER, ORDERS)
    local live
    if checkedOrders then
      -- UI 1.27 includes the buyer, search and compensation item IDs in the
      -- token. The same visible name and price can belong to another offer.
      local _, rows = windows.ListRange(BARTER, ORDERS, row.index, 1)
      live = rows and rows[1]
      if live and (live.disabled or live.index ~= row.index or math.type(live.token) ~= "integer"
          or (requireSelection and live.token ~= model.token)) then live = nil end
    else
      live = windows.ListRow(BARTER, ORDERS, row.index)
    end
    local matches = live and (not requireSelection or selected == row.index)
    for i = 2, 5 do matches = matches and live[i] == row.texts[i] end
    if matches and (not requireSelection or goodsText(row) == model.goods) then
      if checkedOrders and not requireSelection then model.token = live.token end
      return true
    end
    M.Refresh(BARTER, ORDERS)
    clearSelection("Offer changed. Select it again.")
    return false
  end

  local function activate(row, column)
    if checkedOrders then
      return windows.ListActivate(BARTER, ORDERS, row.index, model.token, "left", column)
    end
    return windows.ListClick(BARTER, ORDERS, row.index, "left", column)
  end

  local function pick(row)
    clearSelection()
    if not validOrder(row, false) then return end
    if not activate(row, 1) then
      clearSelection("Could not select this order.")
      return
    end
    model.goods = goodsText(row)
    if not validOrder(row, true) then return end
    model.choice = row
    if not model.goods then model.notice = "Goods unavailable. Select again." end
  end

  local function saleBlock(row)
    if not row then return "Select a buyer to review their offer." end
    if not model.goods or buyer(row) == "" or (tonumber(row.texts[3]) or 0) < 1
        or (not hasGoods(row) and price(row) <= 0) then return "Incomplete offer. Search again." end
    if buyer(row):lower() == (ctx.characterKey() or ""):lower() then return "This is your own order." end
    local keys = ui.GetIO()
    if keys.shift or keys.ctrl or keys.alt then return "Release modifier keys first." end
    if quantityOpen() then return "Finish the quantity dialog first." end
  end

  local function reviewSale(s)
    if not ui.BeginPopup("##marketReviewSale") then model.sale = nil; return end
    local row = model.sale
    if not row or row ~= model.choice then
      ui.CloseCurrentPopup()
    else
      local single = tonumber(row.texts[3]) == 1
      ui.PushTextWrapPos(390 * s)
      ui.Text("Sell " .. row.texts[2] .. " to " .. buyer(row) .. "?")
      ui.Text("Coins per item · " .. D.coins(price(row)))
      if hasGoods(row) then ui.Text("Goods per item · " .. model.goods) end
      ui.Text(single and "This sends the sale immediately." or "Choose how many to sell in the quantity dialog.")
      local blocked = saleBlock(row)
      if blocked then ui.Text(blocked) end
      ui.PopTextWrapPos()
      ui.BeginDisabled(blocked ~= nil)
      local confirm = ui.Button((single and "Sell 1 item" or "Choose quantity…") .. "##confirm-buyer-sale")
      ui.EndDisabled()
      ui.SameLine()
      if ui.Button("Cancel##cancel-buyer-sale") then
        model.sale = nil
        ui.CloseCurrentPopup()
      elseif confirm and not blocked then
        if validOrder(row, true) then
          local handled = activate(row, 5)
          clearSelection()
          if not handled then model.notice = "Could not start this sale." end
        end
        ui.CloseCurrentPopup()
      end
    end
    ui.EndPopup()
  end

  local function detail(group, nativeSelected, x, y, w, h, s)
    D.box(x, y, w, h, "panel", "edge", 6 * s)
    local px, py, pw = x + 12 * s, y + 12 * s, w - 24 * s
    if not group then
      D.text(px, py + 14 * s, "Buy orders", "heading", 18 * s)
      local prompt = model.problem or (model.submitted and "Keep Barter Search open to receive buyer offers."
        or "Search for an item to compare buyer offers.")
      fitText(px, py + 69 * s, pw, prompt, model.problem and "gold" or "muted", 13 * s)
      return
    end
    item(px, py, 50 * s, group.rows[1])
    fitText(px + 60 * s, py + 3 * s, pw - 72 * s, group.name, "text", 22 * s, true)
    local related = model.term and model.term ~= "" and not model.byName[model.submitted]
      and model.groups[1].name:lower() ~= model.term
    D.text(px + 60 * s, py + 33 * s, related and "Related items · No exact match" or "Barter Buy Orders",
      related and "gold" or "muted", 12 * s)

    metrics(group, px, py + 62 * s, pw, s)
    local caption = textCount(#group.rows, "active buy order", "active buy orders") .. "  ·  " .. group.qty .. " wanted"
    local priceCaption = "Coin offers per item"
    local available = pw - D.measure(priceCaption, 12 * s) - 12 * s
    fitText(px, py + 134 * s, available, caption, "heading", 13 * s)
    D.text(px + pw, py + 135 * s, priceCaption, "muted", 12 * s, "right")

    if model.choice and (model.choice ~= nativeSelected or model.choice.texts[2] ~= group.name) then
      clearSelection("Selection changed. Select a buyer.")
    end
    local footerY = y + h - 56 * s
    local tableY = py + 156 * s
    local tableHeight = math.min((31 * #group.rows + 31) * s, footerY - 10 * s - tableY)
    if tableHeight >= 52 * s then
      tableOptions.resetScroll = model.detailName ~= group.name
      model.detailName = group.name
      local clicked, rightClicked = D.table("marketQuotesorders", px, tableY, pw, tableHeight, s,
        columns, group.rows, tableOptions)
      if clicked or rightClicked then pick(clicked or rightClicked) end
      if rightClicked and model.choice then ui.OpenPopup("##marketQuoteActions") end
      if ui.BeginPopup("##marketQuoteActions") then
        if model.choice and validOrder(model.choice, true) then
          W.Button(BARTER, "BuyLineInspectButton", "Inspect")
          W.Button(BARTER, "FindButton", "Find Buyer")
        else
          ui.CloseCurrentPopup()
        end
        ui.EndPopup()
      end
    end

    D.line(px, footerY, px + pw, footerY, "edge")
    local selected = model.choice
    local right, at = px + pw, footerY + 11 * s
    local blocked = saleBlock(selected)
    local hint = model.notice or blocked or ("Buyer · " .. buyer(selected))
    fitText(px, at + 9 * s, pw - 332 * s, hint, model.notice and "gold" or "muted", 13 * s)
    local function action(id, label, offset, width)
      local enabled = selected and windows.ChildState(BARTER, id) == true
      if D.button(id, label, right - offset * s, at, width * s, 33 * s, s, { disabled = not enabled })
          and enabled and validOrder(selected, true) then
        windows.ClickChild(BARTER, id, "left")
      end
    end
    action("BuyLineInspectButton", "Inspect", 316, 75)
    action("FindButton", "Find buyer", 233, 97)
    M.Tip("Find a buyer in your zone. Available every 15 seconds.")
    if D.button("sellBuyer", "Sell to buyer…", right - 128 * s, at, 128 * s, 33 * s, s,
        { primary = true, disabled = blocked ~= nil }) and not blocked and validOrder(selected, true) then
      model.sale = selected
      ui.OpenPopup("##marketReviewSale")
    end
    M.Tip(blocked or "Review this sale before sending it to Barter Search.")
    reviewSale(s)
  end

  function page.draw(x, y, w, h, s)
    local selectedFilter = toolbar(x, y, w, s)
    local selected = refresh(selectedFilter)
    local group = model.byName[currentName] or (selected and model.byName[selected.texts[2]]) or model.groups[1]
    if not group then clearSelection() end
    local leftW = math.min(w * 0.37, math.max(265 * s, w * 0.29))
    local panelsY, panelsH = y + 45 * s, h - 45 * s
    if panelsH < 70 * s then return end
    group = matchingItems(group, x, panelsY, leftW, panelsH, s)
    detail(group, selected, x + leftW + 12 * s, panelsY, w - leftW - 12 * s, panelsH, s)
  end

  return page
end
