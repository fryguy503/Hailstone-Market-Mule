-- SPDX-License-Identifier: MIT
local BARTER, ORDERS = "BarterSearchWnd", "BuyLineList"
local FIELD, SEARCH, FILTER = "ItemSearchEdit", "SearchButton", "PlayerCombo"
local matched = { 20 / 255, 35 / 255, 50 / 255, 1 }
local matchedEdge = { 54 / 255, 81 / 255, 107 / 255, 1 }
local metricBg = { 14 / 255, 19 / 255, 28 / 255, 1 }

return function(ctx)
  local D, W, M = ctx.D, ctx.W, ctx.M
  local windows = ctx.windows
  local page = {}
  local model, currentName

  local function price(row) return M.ParseCoins(row.texts[4]) or 0 end
  local function buyer(row) return row.texts[5] or "" end

  function page.reset()
    model, currentName = { groups = {}, byName = {} }, nil
  end
  page.reset()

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

  local function refresh()
    local frame = ui.GetFrameCount and ui.GetFrameCount()
    if frame and frame == model.readFrame then return model.selected end
    local rows, selected, _, revision = M.Rows(BARTER, ORDERS)
    local changed = model.revision ~= revision
    if changed then
      model.groups, model.byName = ctx.Prices.group(rows, price)
      model.revision = revision
      model.otherQuotes = nil
    end
    local term = (model.submitted or W.Text(BARTER, FIELD)):lower():match("^%s*(.-)%s*$")
    if changed or model.sortedTerm ~= term then
      sortGroups(term)
      model.sortedTerm = term
    end
    model.readFrame = frame
    model.selected = rows[(selected or -1) + 1]
    return model.selected
  end

  local function query(search)
    if W.State(BARTER, SEARCH) == false then return false end
    -- Opening initializes the stock lists when possible. A public client can still
    -- submit to the stock model even if its window visibility cannot be confirmed.
    ctx.openModel(BARTER)
    if W.Text(BARTER, FIELD) ~= search and not windows.SetText(BARTER, FIELD, search) then return false end
    if not windows.ClickChild(BARTER, SEARCH, "left") then return false end
    M.Refresh(BARTER, ORDERS)
    model.submitted = search
    model.contextRow = nil
    model.readFrame = nil
    return true
  end

  function page.compare(itemName)
    currentName = itemName
    model.draft = itemName
    return query(itemName)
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
          windows.ComboSelect(BARTER, FILTER, i - 1)
        end
        if chosen then ui.SetItemDefaultFocus() end
      end
      ui.EndCombo()
    end
    ui.PopStyleVar(2)
    ui.PopStyleColor(2)
  end

  local function toolbar(x, y, w, s)
    local controlHeight = 33 * s
    local buttonWidth = 96 * s
    local comboWidth = math.min(184 * s, w * 0.28)
    local fieldWidth = w - comboWidth - buttonWidth - 16 * s
    local current = model.draft or W.Text(BARTER, FIELD)
    local search, changed, submitted = D.input("marketQueryorders", current,
      x, y, fieldWidth, controlHeight, s, { hint = "Search item name", max = 64, icon = "search" })
    if changed then model.draft = search end
    combo(x + fieldWidth + 8 * s, y, comboWidth, s)
    local disabled = W.State(BARTER, SEARCH) == false
    if D.button("marketSearchorders", "Search", x + w - buttonWidth, y, buttonWidth, controlHeight, s,
      { primary = true, disabled = disabled }) or (submitted and not disabled) then
      query(search)
    end
  end

  local function matchingItems(group, x, y, w, h, s)
    D.box(x, y, w, h, "panel", "edge", 6 * s)
    D.text(x + 12 * s, y + 17 * s, "Matching items", "heading", 14 * s, nil, true)
    D.text(x + w - 12 * s, y + 19 * s, textCount(#model.groups, "item", "items"), "muted", 12 * s, "right")
    if #model.groups == 0 then
      local prompt = not model.submitted and "Search by item name."
        or W.State(BARTER, SEARCH) == false and "Searching for buyers…"
        or "No items match your search."
      fitText(x + 12 * s, y + 57 * s, w - 24 * s, prompt, "muted", 13 * s)
      return group
    end
    local left, top = x + 5 * s, y + 49 * s
    local visible = D.scroll("marketItemRowsorders", left, top, w - 10 * s, h - 54 * s, s)
    if visible then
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
        local priceWidth = math.max(57 * s, D.measure(amount, 14 * s) + 8 * s)
        if hovered and D.measure(entry.name, 14 * s) > right - textX - priceWidth then
          ui.SetTooltip(entry.name)
        end
        fitText(textX, cy + 10 * s, right - textX - priceWidth, entry.name, "text", 14 * s, true)
        D.text(textX, cy + 30 * s, textCount(#entry.rows, "order", "orders"), "muted", 12 * s)
        D.text(right, cy + 10 * s, "Best offer", "muted", 12 * s, "right")
        D.text(right, cy + 29 * s, amount, "plat", 14 * s, "right", true)
      end
      ui.SetCursorScreenPos(left, top + #model.groups * stride - scroll - 1)
      ui.Dummy(1, 1)
    end
    ui.EndChild()
    return group
  end

  local function metrics(group, x, y, w, s)
    local cards = {
      { "Best offer", group.high }, { "Average offer", group.mean },
      { "Median offer", group.median }, { "Low offer", group.low },
    }
    local gap = 7 * s
    local cardWidth = (w - gap * 3) / 4
    for i, card in ipairs(cards) do
      local cx = x + (i - 1) * (cardWidth + gap)
      D.box(cx, y, cardWidth, 58 * s, i == 1 and matched or metricBg, i == 1 and matchedEdge or "edge", 4 * s)
      fitText(cx + 10 * s, y + 8 * s, cardWidth - 18 * s, card[1], "muted", 12 * s)
      local amount = D.coins(card[2])
      local major, unit = amount:match("^(.-)%s+(pp)$")
      if major and D.measure(amount, 18 * s) < cardWidth - 17 * s then
        D.text(cx + 10 * s, y + 28 * s, major, i == 1 and "heading" or "text", 19 * s, nil, true)
        D.text(cx + 15 * s + D.measure(major, 19 * s), y + 34 * s, unit, "quiet", 11 * s)
      else
        fitText(cx + 10 * s, y + 29 * s, cardWidth - 18 * s, amount, i == 1 and "heading" or "text", 16 * s, true)
      end
    end
  end

  local function bestOrder(group)
    local best
    for _, row in ipairs(group.rows) do
      if not best or price(row) > price(best) then best = row end
    end
    return best
  end

  local function goodsText(nativeSelected, row)
    if not (row.texts[4] or ""):find("+ items", 1, true) then return "—" end
    if not nativeSelected or row.index ~= nativeSelected.index then return "Select to view" end
    local items = M.Rows(BARTER, "DetailsList")
    local list = {}
    for _, offer in ipairs(items) do
      list[#list + 1] = (offer.texts[3] or "?") .. " × " .. (offer.texts[2] or "")
    end
    return #list == 0 and "Trade goods" or table.concat(list, " + ")
  end

  local function rowsTable(group, nativeSelected, selected, x, y, w, h, s)
    local knownGoods = {}
    local function quantity(row) return tonumber(row.texts[3]) or 0 end
    local cols = {
      { label = "Buyer", weight = 3.1, value = buyer, sort = buyer },
      { label = "Wanted", weight = 1.15, align = "right",
        value = function(row) return row.texts[3] or "" end, sort = quantity },
      { label = "Offer each", weight = 2.2, align = "right",
        value = function(row) return D.coins(price(row)) end, color = "plat", sort = price },
      { label = "Trade goods each", weight = 3.55, value = function(row)
        if knownGoods[row.index] == nil then knownGoods[row.index] = goodsText(nativeSelected, row) end
        return knownGoods[row.index]
      end },
    }
    return D.table("marketQuotesorders", x, y, w, h, s, cols, group.rows, {
      rowH = 31, headerH = 30, sortColumn = 3, descending = true,
      selected = function(row) return selected and selected.index == row.index end,
    })
  end

  local function rowContext(group)
    if not ui.BeginPopup("##marketQuoteActions") then return end
    local row = model.contextRow
    if row and group and row.texts[2] == group.name then
      W.Button(BARTER, "BuyLineInspectButton", "Inspect")
      W.Button(BARTER, "FindButton", "Find Buyer")
    end
    ui.EndPopup()
  end

  local function detail(group, nativeSelected, x, y, w, h, s)
    D.box(x, y, w, h, "panel", "edge", 6 * s)
    local px, py, pw = x + 12 * s, y + 12 * s, w - 24 * s
    if not group then
      D.text(px, py + 14 * s, "Buy orders", "heading", 18 * s)
      D.text(px + 8 * s, py + 69 * s, "Search for an item to compare buyer offers.", "muted", 13 * s)
      return
    end
    item(px, py, 50 * s, group.rows[1])
    fitText(px + 60 * s, py + 3 * s, pw - 72 * s, group.name, "text", 22 * s, true)
    D.text(px + 60 * s, py + 33 * s, "Barter Buy Orders", "muted", 12 * s)

    metrics(group, px, py + 62 * s, pw, s)
    local caption = textCount(#group.rows, "active buy order", "active buy orders") .. "  ·  " .. group.qty .. " wanted"
    local priceCaption = "Coin offers per item"
    local available = pw - D.measure(priceCaption, 12 * s) - 12 * s
    fitText(px, py + 134 * s, available, caption, "heading", 13 * s)
    D.text(px + pw, py + 135 * s, priceCaption, "muted", 12 * s, "right")

    if nativeSelected and nativeSelected.texts[2] ~= group.name then nativeSelected = nil end
    local selected = nativeSelected or bestOrder(group)
    local footerY = y + h - 56 * s
    local tableY = py + 156 * s
    local tableHeight = math.min((31 * #group.rows + 31) * s, footerY - 10 * s - tableY)
    if tableHeight >= 52 * s then
      local clicked, rightClicked = rowsTable(group, nativeSelected, selected, px, tableY, pw, tableHeight, s)
      if clicked or rightClicked then
        selected = clicked or rightClicked
        -- The stock position is stable even when the visual table is sorted.
        windows.ListClick(BARTER, ORDERS, selected.index, "left", 1)
      end
      if rightClicked then
        model.contextRow = rightClicked
        ui.OpenPopup("##marketQuoteActions")
      end
      rowContext(group)
    end

    D.line(px, footerY, px + pw, footerY, "edge")
    local actionWidth = 120 * s
    if selected and D.button("sellBuyer", "Sell to buyer…", px + pw - actionWidth, footerY + 11 * s,
        actionWidth, 33 * s, s, { primary = true }) then
      windows.ListClick(BARTER, ORDERS, selected.index, "left", 5)
    end
  end

  function page.draw(x, y, w, h, s)
    toolbar(x, y, w, s)
    local selected = refresh()
    local group = model.byName[currentName] or (selected and model.byName[selected.texts[2]]) or model.groups[1]
    local leftW = math.min(w * 0.37, math.max(265 * s, w * 0.29))
    local panelsY, panelsH = y + 45 * s, h - 45 * s
    if panelsH < 70 * s then return end
    group = matchingItems(group, x, panelsY, leftW, panelsH, s)
    detail(group, selected, x + leftW + 12 * s, panelsY, w - leftW - 12 * s, panelsH, s)
  end

  return page
end
