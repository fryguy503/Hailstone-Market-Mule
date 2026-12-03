-- SPDX-License-Identifier: MIT
local BAZAAR, BARTER = "BazaarSearchWnd", "BarterSearchWnd"
local listSide = {
  sales = { screen = BAZAAR, list = "BZR_ItemList", field = "BZR_ItemNameInput", button = "BZR_QueryButton",
    combo = "BZR_ItemTypeCombobox", nameColumn = 8 },
  orders = { screen = BARTER, list = "BuyLineList", field = "ItemSearchEdit", button = "SearchButton",
    combo = "PlayerCombo", nameColumn = 5 },
}
local matched = { 20 / 255, 35 / 255, 50 / 255, 1 }
local matchedEdge = { 54 / 255, 81 / 255, 107 / 255, 1 }
local metricBg = { 14 / 255, 19 / 255, 28 / 255, 1 }

return function(ctx)
  local D, W, M = ctx.D, ctx.W, ctx.M
  local windows = ctx.windows
  local page, side = {}, "sales"
  local models = {}
  local currentName

  local function reset()
    for key, spec in pairs(listSide) do
      models[key] = {
        screen = spec.screen, list = spec.list, field = spec.field, button = spec.button,
        combo = spec.combo, nameColumn = spec.nameColumn,
        price = key == "sales" and ctx.Prices.listing or function(row) return M.ParseCoins(row.texts[4]) or 0 end,
        groups = {}, byName = {},
      }
    end
    currentName = nil
    side = "sales"
  end
  reset()

  local function sortGroups(model, term)
    local ranks = {}
    for _, group in ipairs(model.groups) do
      local candidate = group.name:lower()
      ranks[group] = candidate == term and 0 or (candidate:sub(1, #term) == term and 1 or 2)
    end
    local sales = model == models.sales
    table.sort(model.groups, function(a, b)
      if ranks[a] ~= ranks[b] then return ranks[a] < ranks[b] end
      if sales and a.low ~= b.low then return a.low < b.low end
      if not sales and a.high ~= b.high then return a.high > b.high end
      return a.name < b.name
    end)
  end

  local function refresh(model)
    local frame = ui.GetFrameCount and ui.GetFrameCount()
    if frame and frame == model.readFrame then return model.selected end
    local rows, selected, _, revision = M.Rows(model.screen, model.list)
    local changed = model.revision ~= revision
    if changed then
      model.groups, model.byName = ctx.Prices.group(rows, model.price)
      model.revision = revision
      model.otherQuotes = nil
    end
    local term = (model.submitted or W.Text(model.screen, model.field)):lower():match("^%s*(.-)%s*$")
    if changed or model.sortedTerm ~= term then
      sortGroups(model, term)
      model.sortedTerm = term
    end
    model.readFrame = frame
    model.selected = rows[(selected or -1) + 1]
    return model.selected
  end

  local function query(model, search)
    if W.State(model.screen, model.button) == false then return false end
    -- Opening initializes the stock lists when possible. A public client can still
    -- submit to the stock model even if its window visibility cannot be confirmed.
    ctx.openModel(model.screen)
    if W.Text(model.screen, model.field) ~= search
      and not windows.SetText(model.screen, model.field, search) then return false end
    if not windows.ClickChild(model.screen, model.button, "left") then return false end
    M.Refresh(model.screen, model.list)
    model.submitted = search
    model.contextRow = nil
    model.readFrame = nil
    return true
  end

  function page.open(nextSide)
    if listSide[nextSide] then side = nextSide end
  end

  function page.compare(itemName, marketSide)
    page.open(marketSide or "sales")
    local model = models[side]
    currentName = itemName
    model.draft = itemName
    query(model, itemName)
  end

  function page.quote(itemName, marketSide, excludeName)
    local model = models[marketSide or "sales"]
    if not model then return nil end
    refresh(model)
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
      local seller = row.texts[model.nameColumn] or ""
      if seller ~= "" and seller:lower() ~= name then rows[#rows + 1] = row end
    end
    local _, byName = ctx.Prices.group(rows, model.price)
    local comparable = byName[itemName]
    model.otherQuotes[itemName] = comparable or false
    return comparable
  end

  function page.reset()
    reset()
  end

  local function switchSide(nextSide, group)
    if nextSide == side then return end
    local from = models[side]
    if group then currentName = group.name end
    page.open(nextSide)
    models[nextSide].draft = from.draft or W.Text(from.screen, from.field)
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

  local function combo(model, x, y, w, s)
    local choices, selected = windows.ComboInfo(model.screen, model.combo)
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
    if selected == 0 and side == "sales" then preview = "All item types" end
    if ui.BeginCombo("##marketFilter" .. side, preview, ui.ComboFlags.HeightLarge) then
      for i, label in ipairs(choices) do
        if i == 1 and side == "sales" then label = "All item types" end
        local chosen = i == selected + 1
        if ui.Selectable(label .. "##marketChoice" .. i, chosen) and not chosen then
          windows.ComboSelect(model.screen, model.combo, i - 1)
        end
        if chosen then ui.SetItemDefaultFocus() end
      end
      ui.EndCombo()
    end
    ui.PopStyleVar(2)
    ui.PopStyleColor(2)
  end

  local function toolbar(model, x, y, w, s)
    local controlHeight = 33 * s
    local buttonWidth = 96 * s
    local comboWidth = math.min(184 * s, w * 0.28)
    local fieldWidth = w - comboWidth - buttonWidth - 16 * s
    local current = model.draft or W.Text(model.screen, model.field)
    local search, changed, submitted = D.input("marketQuery" .. side, current,
      x, y, fieldWidth, controlHeight, s, { hint = "Search item name", max = 64, icon = "search" })
    if changed then model.draft = search end
    combo(model, x + fieldWidth + 8 * s, y, comboWidth, s)
    local disabled = W.State(model.screen, model.button) == false
    if D.button("marketSearch" .. side, "Search", x + w - buttonWidth, y, buttonWidth, controlHeight, s,
      { primary = true, disabled = disabled }) or (submitted and not disabled) then
      query(model, search)
    end
  end

  local function matchingItems(model, group, x, y, w, h, s)
    D.box(x, y, w, h, "panel", "edge", 6 * s)
    D.text(x + 12 * s, y + 17 * s, "Matching items", "heading", 14 * s, nil, true)
    D.text(x + w - 12 * s, y + 19 * s, textCount(#model.groups, "item", "items"), "muted", 12 * s, "right")
    if #model.groups == 0 then
      local prompt = not model.submitted and "Search by item name."
        or W.State(model.screen, model.button) == false and "Searching the bazaar…"
        or "No items match your search."
      fitText(x + 12 * s, y + 57 * s, w - 24 * s, prompt, "muted", 13 * s)
      return group
    end
    local left, top = x + 5 * s, y + 49 * s
    local visible = D.scroll("marketItemRows" .. side, left, top, w - 10 * s, h - 54 * s, s)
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
        local ask = side == "sales" and entry.low or entry.high
        local amount = D.coins(ask)
        local right = left + width - 8 * s
        local priceWidth = math.max(57 * s, D.measure(amount, 14 * s) + 8 * s)
        if hovered and D.measure(entry.name, 14 * s) > right - textX - priceWidth then
          ui.SetTooltip(entry.name)
        end
        fitText(textX, cy + 10 * s, right - textX - priceWidth, entry.name, "text", 14 * s, true)
        D.text(textX, cy + 30 * s, side == "sales" and textCount(#entry.rows, "listing", "listings")
          or textCount(#entry.rows, "order", "orders"), "muted", 12 * s)
        D.text(right, cy + 10 * s, side == "sales" and "Low ask" or "Best offer", "muted", 12 * s, "right")
        D.text(right, cy + 29 * s, amount, "plat", 14 * s, "right", true)
      end
      ui.SetCursorScreenPos(left, top + #model.groups * stride - scroll - 1)
      ui.Dummy(1, 1)
    end
    ui.EndChild()
    return group
  end

  local function marketSwitcher(x, y, w, s, group)
    local salesWidth, orderWidth, gap = 66 * s, 81 * s, 3 * s
    local total = salesWidth + orderWidth + 3 * gap
    local left = x + w - total
    D.box(left, y, total, 34 * s, "inset", "edge", 5 * s)
    if D.button("marketSales", "For Sale", left + gap, y + gap, salesWidth, 28 * s, s,
      { selected = side == "sales", plain = side ~= "sales", font = 12 }) then switchSide("sales", group) end
    if D.button("marketOrders", "Buy Orders", left + salesWidth + 2 * gap, y + gap, orderWidth, 28 * s, s,
      { selected = side == "orders", plain = side ~= "orders", font = 12 }) then switchSide("orders", group) end
    return total
  end

  local function metrics(group, buying, x, y, w, s)
    local cards = buying and {
      { "Best offer", group.high }, { "Average offer", group.mean },
      { "Median offer", group.median }, { "Low offer", group.low },
    } or {
      { "Low ask", group.low }, { "Average ask", group.mean },
      { "Median ask", group.median }, { "High ask", group.high },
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
      if not best or models.orders.price(row) > models.orders.price(best) then best = row end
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

  local function rowsTable(model, group, nativeSelected, selected, x, y, w, h, s)
    local buying, knownGoods = model == models.orders, {}
    local function name(row) return row.texts[model.nameColumn] or "" end
    local function quantity(row) return tonumber(row.texts[3]) or 0 end
    local cols = {
      {
        label = buying and "Buyer" or "Trader", weight = buying and 3.1 or 5.9, sort = name,
        draw = function(row, cx, cy, cw, ch, scale)
          local username = name(row)
          local mark = not buying and model.price(row) == group.low and "Best ask"
          cx, cw = cx + 9 * scale, cw - 9 * scale
          local tw = D.measure(username, 13 * scale)
          fitText(cx, cy + (ch - 13 * scale) / 2, cw, username, "text", 13 * scale)
          if mark and tw + 62 * scale < cw then
            local bx = cx + tw + 8 * scale
            D.box(bx, cy + (ch - 17 * scale) / 2, 54 * scale, 17 * scale, "frame", "edge", 3 * scale)
            D.text(bx + 27 * scale, cy + (ch - 11 * scale) / 2, mark, "muted", 11 * scale, "center")
          end
        end,
      },
      { label = buying and "Wanted" or "Qty", weight = buying and 1.15 or 0.65, align = "right",
        value = function(row) return row.texts[3] or "" end, sort = quantity },
      { label = buying and "Offer each" or "Price each", weight = buying and 2.2 or 3.45, align = "right",
        value = function(row) return D.coins(model.price(row)) end, color = "plat", sort = model.price },
    }
    if buying then
      cols[#cols + 1] = { label = "Trade goods each", weight = 3.55, value = function(row)
        if knownGoods[row.index] == nil then knownGoods[row.index] = goodsText(nativeSelected, row) end
        return knownGoods[row.index]
      end }
    end
    return D.table("marketQuotes" .. side, x, y, w, h, s, cols, group.rows, {
      rowH = 31, headerH = 30, sortColumn = 3, descending = buying,
      selected = function(row) return selected and selected.index == row.index end,
    })
  end

  local function rowContext(model, group)
    if not ui.BeginPopup("##marketQuoteActions") then return end
    local row = model.contextRow
    if row and group and row.texts[2] == group.name then
      if model == models.sales then
        W.Button(BAZAAR, "BZR_RequestItemButton", "Inspect")
        W.Button(BAZAAR, "BZR_FindTraderButton", "Find Trader")
      else
        W.Button(BARTER, "BuyLineInspectButton", "Inspect")
        W.Button(BARTER, "FindButton", "Find Buyer")
      end
    end
    ui.EndPopup()
  end

  local function detail(model, group, nativeSelected, x, y, w, h, s)
    D.box(x, y, w, h, "panel", "edge", 6 * s)
    local buying = model == models.orders
    local px, py, pw = x + 12 * s, y + 12 * s, w - 24 * s
    local switcher = marketSwitcher(px, py + 8 * s, pw, s, group)
    -- The frame still belongs to the preceding tab in the same frame as the click.
    if model ~= models[side] then return end
    if not group then
      D.text(px, py + 14 * s, "Market details", "heading", 18 * s)
      D.text(px + 8 * s, py + 69 * s, "Search for an item to compare live prices.", "muted", 13 * s)
      return
    end
    item(px, py, 50 * s, group.rows[1])
    fitText(px + 60 * s, py + 3 * s, pw - switcher - 72 * s, group.name, "text", 22 * s, true)
    D.text(px + 60 * s, py + 33 * s, buying and "Barter Buy Orders" or "Bazaar listings", "muted", 12 * s)

    metrics(group, buying, px, py + 62 * s, pw, s)
    local listingCount = buying and textCount(#group.rows, "order", "orders") or textCount(#group.rows, "listing", "listings")
    local caption = (buying and "Active buy orders" or "Active listings") .. "  ·  " .. listingCount .. "  ·  "
      .. tostring(group.qty) .. (buying and " wanted" or " available")
    local priceCaption = buying and "Coin offers per item" or "Asking price per item"
    local available = pw - D.measure(priceCaption, 12 * s) - 12 * s
    fitText(px, py + 134 * s, available, caption, "heading", 13 * s)
    D.text(px + pw, py + 135 * s, priceCaption, "muted", 12 * s, "right")

    if nativeSelected and nativeSelected.texts[2] ~= group.name then nativeSelected = nil end
    local selected = nativeSelected or (buying and bestOrder(group) or nil)
    local footerY = y + h - 56 * s
    local tableY = py + 156 * s
    local tableHeight = math.min((31 * #group.rows + 31) * s, footerY - 10 * s - tableY)
    if tableHeight >= 52 * s then
      local clicked, rightClicked = rowsTable(model, group, nativeSelected, selected, px, tableY, pw, tableHeight, s)
      if clicked or rightClicked then
        selected = clicked or rightClicked
        -- The stock position is stable even when the visual table is sorted.
        windows.ListClick(model.screen, model.list, selected.index, "left", 1)
      end
      if rightClicked then
        model.contextRow = rightClicked
        ui.OpenPopup("##marketQuoteActions")
      end
      rowContext(model, group)
    end

    D.line(px, footerY, px + pw, footerY, "edge")
    D.icon("bag", px, footerY + 20 * s, 14 * s, "quiet")
    local stock = ctx.wareCount and ctx.wareCount(group.name)
    local note = stock and stock > 0 and ("Trader’s Satchel  ·  " .. stock .. " available")
      or (buying and "Inventory" or (stock == 0 and "Item absent from your Trader’s Satchels" or "Trader’s Satchels"))
    if model.handoffError == group.name then note = "Place this item in a Trader’s Satchel to price it." end
    local actionWidth = buying and 120 * s or 123 * s
    fitText(px + 21 * s, footerY + 20 * s, pw - actionWidth - 31 * s, note, "muted", 12 * s)
    if buying then
      if D.button("sellBuyer", "Sell to buyer…", px + pw - actionWidth, footerY + 11 * s, actionWidth, 33 * s, s,
        { primary = true, disabled = selected == nil }) then
        windows.ListClick(BARTER, model.list, selected.index, "left", 5)
      end
    elseif D.button("priceListing", "Price my listing", px + pw - actionWidth, footerY + 11 * s, actionWidth, 33 * s,
      s, { primary = true, disabled = stock == 0 }) then
      model.handoffError = not ctx.pickWare(group.name) and group.name or nil
    end
  end

  function page.draw(x, y, w, h, s)
    local model = models[side]
    toolbar(model, x, y, w, s)
    local selected = refresh(model)
    local group = model.byName[currentName] or (selected and model.byName[selected.texts[2]]) or model.groups[1]
    local leftW = math.min(w * 0.37, math.max(265 * s, w * 0.29))
    local panelsY, panelsH = y + 45 * s, h - 45 * s
    if panelsH < 70 * s then return end
    group = matchingItems(model, group, x, panelsY, leftW, panelsH, s)
    detail(model, group, selected, x + leftW + 12 * s, panelsY, w - leftW - 12 * s, panelsH, s)
  end

  return page
end
