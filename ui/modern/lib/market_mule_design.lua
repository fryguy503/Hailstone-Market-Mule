-- SPDX-License-Identifier: MIT
local D = {}

local tokens = {
  window = 0x0d0f15, title = 0x161b25, mode = 0x10151e, footer = 0x121720,
  panel = 0x11151d, inset = 0x0b0e14, frame = 0x1b202a, hover = 0x222d3b,
  edge = 0x292f3b, hairline = 0x202632, outline = 0x3a4a5d, control = 0x343d4b,
  text = 0xedf2fa, muted = 0xa8b8cc, quiet = 0x91a0b4, heading = 0x9ed6ff,
  accent = 0x7ac7ff, green = 0x71d89a, gold = 0xffcc5c, plat = 0xd8e0f0,
  selected = 0x182b3b, selectedBorder = 0x3d607f, tab = 0x233b50, tabEdge = 0x3c607d,
  primary = 0x274861, primaryHover = 0x325b78, primaryEdge = 0x446e8a,
  tableHead = 0x1b222d, stripe = 0x10141d, rowHover = 0x161f2b, rowSelected = 0x1a2d40,
  tag = 0x1a222d, tagEdge = 0x323e4f, live = 0x142822, liveEdge = 0x2c5b47,
  away = 0x30271c, awayEdge = 0x5c492b, icon = 0x090c13, iconEdge = 0x343f50,
}
D.colors = {}
for name, rgb in pairs(tokens) do
  D.colors[name] = { (rgb >> 16) / 255, ((rgb >> 8) & 255) / 255, (rgb & 255) / 255, 1 }
end

local empty = {}
local function rgba(color, alpha)
  local v = type(color) == "string" and D.colors[color] or color
  v = v or D.colors.text
  return v[1], v[2], v[3], (v[4] or 1) * (alpha or 1)
end

function D.box(x, y, w, h, fill, border, radius)
  if w <= 0 or h <= 0 then return end
  if fill then
    local r, g, b, a = rgba(fill)
    ui.DrawRectFilled(x, y, x + w, y + h, r, g, b, a, radius or 0)
  end
  if border then
    local r, g, b, a = rgba(border)
    ui.DrawRect(x, y, x + w, y + h, r, g, b, a, radius or 0, 1)
  end
end

function D.line(x1, y1, x2, y2, color, thickness)
  local r, g, b, a = rgba(color)
  ui.DrawLine(x1, y1, x2, y2, r, g, b, a, thickness or 1)
end

function D.measure(value, size)
  local width, base = ui.CalcTextSize(tostring(value or ""))
  return size and width * size / math.max(1, base) or width
end

function D.text(x, y, value, color, size, align, emphasized)
  local text = tostring(value or "")
  if text == "" then return end
  if align then x = x - D.measure(text, size) * (align == "center" and 0.5 or 1) end
  local r, g, b, a = rgba(color)
  if emphasized or color == "heading" or color == "plat" then
    ui.DrawText(x + 1, y, r, g, b, a * 0.42, text, size)
  end
  ui.DrawText(x, y, r, g, b, a, text, size)
end

function D.hit(id, x, y, w, h)
  if w <= 0 or h <= 0 then return false, false end
  ui.SetCursorScreenPos(x, y)
  local clicked = ui.InvisibleButton(id:sub(1, 2) == "##" and id or "##" .. id, w, h)
  return clicked, ui.IsItemHovered()
end

local strokes = {
  bag = { {3,6,12,6,13,13,2,13,3,6}, {5,6,5,4,6,2,9,2,10,4,10,6} },
  exchange = { {2,4,13,4}, {10,1,13,4,10,7}, {13,11,2,11}, {5,8,2,11,5,14} },
  history = { {3,6,1,6,1,2}, {1,6,3,3,6,1,10,2,13,5,14,8,13,11,10,14,6,14,3,12}, {7,4,7,8,10,9} },
  arrow = { {2,7.5,13,7.5}, {9,3.5,13,7.5,9,11.5} },
  chevron = { {4,6,7.5,10,11,6} },
  plus = { {3,7.5,12,7.5}, {7.5,3,7.5,12} },
  close = { {4,4,11,11}, {11,4,4,11} },
  disconnect = { {6,2,12,2,12,13,6,13}, {2,7.5,9,7.5}, {5.5,4,2,7.5,5.5,11} },
  stall = { {2,6,3.5,3,11.5,3,13,6,12,8,10,8,9.5,7,8.5,8,6.5,8,5.5,7,5,8,3,8,2,6},
    {3,8,3,13,12,13,12,8}, {6,13,6,10,9,10,9,13} },
}

function D.icon(name, x, y, size, color)
  local r, g, b, a = rgba(color)
  local s = size / 15
  local function line(a1, b1, a2, b2)
    ui.DrawLine(x + a1 * s, y + b1 * s, x + a2 * s, y + b2 * s, r, g, b, a, math.max(1, 1.2 * s))
  end
  if name == "search" then
    ui.DrawCircle(x + 6 * s, y + 6 * s, 4.3 * s, r, g, b, a, math.max(1, 1.2 * s))
    line(9.3, 9.3, 13.5, 13.5)
  elseif name == "coin" then
    ui.DrawCircle(x + 7.5 * s, y + 7.5 * s, 5.6 * s, r, g, b, a, math.max(1, 1.2 * s))
    line(7.5, 4.5, 7.5, 10.5)
    line(6, 6.5, 9, 6.5)
  elseif name == "dot" then
    ui.DrawCircleFilled(x + size / 2, y + size / 2, size / 2, r, g, b, a)
  else
    for _, path in ipairs(strokes[name] or {}) do
      for i = 1, #path - 2, 2 do line(path[i], path[i + 1], path[i + 2], path[i + 3]) end
    end
  end
end

function D.item(x, y, size, texture, u0, v0, u1, v1)
  D.box(x, y, size, size, "icon", "iconEdge", 4)
  if texture then ui.DrawImage(texture, x + 2, y + 2, x + size - 2, y + size - 2, u0 or 0, v0 or 0, u1 or 1, v1 or 1) end
end

function D.button(id, label, x, y, w, h, s, opts)
  opts = opts or empty
  local font = (opts.font or 13) * s
  local icon = opts.icon and 15 * s or 0
  local gap = icon > 0 and 7 * s or 0
  local labelW = D.measure(label, font)
  w = w or (labelW + icon + gap + 24 * s)
  local clicked, hovered = D.hit(id, x, y, w, h)
  local foreground = opts.disabled and "quiet" or (opts.plain and not opts.selected and "muted" or "text")
  local fill, border
  if opts.primary then
    fill, border = hovered and not opts.disabled and "primaryHover" or "primary", "primaryEdge"
  elseif opts.selected then
    fill, border = "tab", "tabEdge"
  elseif not opts.plain then
    fill, border = hovered and not opts.disabled and "hover" or "frame", "control"
  elseif hovered and not opts.disabled then
    fill = "hover"
  end
  if opts.disabled then fill, border = opts.plain and nil or "inset", opts.plain and nil or "edge" end
  D.box(x, y, w, h, fill, border, 4 * s)
  local at = x + (w - labelW - icon - gap) / 2
  if icon > 0 then
    D.icon(opts.icon, opts.iconRight and at + labelW + gap or at, y + (h - icon) / 2, icon,
      opts.disabled and "quiet" or "accent")
  end
  D.text(opts.iconRight and at or at + icon + gap, y + (h - font) / 2, label, foreground, font, nil, true)
  return clicked and not opts.disabled, w
end

function D.tag(x, y, label, s, kind, dot)
  local h = 23 * s
  local color = kind == "live" and "green" or kind == "away" and "gold" or "muted"
  local fill = kind == "live" and "live" or kind == "away" and "away" or "tag"
  local edge = kind == "live" and "liveEdge" or kind == "away" and "awayEdge" or "tagEdge"
  local dotWidth = dot and 12 * s or 0
  local w = D.measure(label, 12 * s) + 16 * s + dotWidth
  D.box(x, y, w, h, fill, edge, 4 * s)
  if dot then D.icon("dot", x + 8 * s, y + 8.5 * s, 6 * s, color) end
  D.text(x + 8 * s + dotWidth, y + 5.5 * s, label, color, 12 * s, nil, dot)
  return w
end

local function separatedInteger(value)
  local digits = tostring(value)
  return (digits:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

local coinUnits = { { 1000, "pp" }, { 100, "gp" }, { 10, "sp" }, { 1, "cp" } }

-- Bound the cache even when the player pages through thousands of offers.
local formatted, formattedCount = {}, 0
function D.coins(copper)
  if copper == nil then return "—" end
  if formatted[copper] then return formatted[copper] end
  local amount = math.floor(math.abs(copper) + 0.5)
  local parts = {}
  for _, unit in ipairs(coinUnits) do
    local count = amount // unit[1]
    if count > 0 then parts[#parts + 1] = separatedInteger(count) .. " " .. unit[2] end
    amount = amount % unit[1]
  end
  local label = (copper < 0 and "−" or "") .. (#parts > 0 and table.concat(parts, " ") or "0 cp")
  if formattedCount >= 512 then formatted, formattedCount = {}, 0 end
  formatted[copper], formattedCount = label, formattedCount + 1
  return label
end

function D.drawCoins(x, y, w, h, copper, s, opts)
  if w <= 0 or h <= 0 then return end
  opts = opts or empty
  local value = D.coins(copper)
  local size = (opts.font or 13) * s
  local first, second, width = value, nil, D.measure(value, size)
  if width > w and h >= 20 * s then
    local leading, trailing = value:match("^(%S+ %S+) (.+)$")
    if leading then
      first, second = leading, trailing
      width = math.max(D.measure(first, size), D.measure(second, size))
    end
  end
  local mayClip = width > w
  if mayClip then size = math.max(9 * s, size * w / width) end
  size = math.min(size, h / (second and 2 or 1))
  local anchor = opts.align == "right" and x + w or opts.align == "center" and x + w / 2 or x
  local top = y + (h - size * (second and 2 or 1)) / 2
  local color = opts.color or "plat"
  ui.PushClipRect(x, y, x + w + 1, y + h, true)
  D.text(anchor, top, first, color, size, opts.align, opts.bold)
  if second then D.text(anchor, top + size, second, color, size, opts.align, opts.bold) end
  ui.PopClipRect()
  if mayClip and (D.measure(first, size) > w or second and D.measure(second, size) > w)
      and ui.IsMouseHoveringRect and ui.IsMouseHoveringRect(x, y, x + w, y + h) then
    ui.SetTooltip(value)
  end
end

local activeInputs = {}
function D.input(id, value, x, y, w, h, s, opts)
  opts = opts or empty
  if id:sub(1, 2) ~= "##" then id = "##" .. id end
  local focused = opts.focus or false
  local lead = opts.icon and 31 * s or 10 * s
  local _, textHeight = ui.CalcTextSize("Ag")
  local r, g, b, a = rgba("frame")
  ui.PushStyleColor(ui.Col.FrameBg, r, g, b, a)
  ui.PushStyleVar(ui.StyleVar.FramePadding, lead, math.max(0, (h - textHeight) * 0.5))
  ui.PushStyleVar(ui.StyleVar.FrameRounding, 4 * s)
  ui.SetCursorScreenPos(x, y)
  ui.SetNextItemWidth(w)
  if focused then ui.SetKeyboardFocusHere() end
  local edited, changed
  if opts.hint then
    edited, changed = ui.InputTextWithHint(id, opts.hint, value, opts.max or 128, opts.flags or 0)
  else
    edited, changed = ui.InputText(id, value, opts.max or 128, opts.flags or 0)
  end
  local active = ui.IsItemActive()
  local submitted = (active or activeInputs[id]) and ui.IsKeyPressed(ui.Key.Enter)
  activeInputs[id] = active or nil
  ui.PopStyleVar(2)
  ui.PopStyleColor(1)
  D.box(x, y, w, h, nil, active and "primaryEdge" or "control", 4 * s)
  if opts.icon then D.icon(opts.icon, x + 10 * s, y + (h - 15 * s) / 2, 15 * s, "quiet") end
  return edited, changed, submitted
end

function D.scroll(id, x, y, w, h, s, fits)
  if id:sub(1, 2) ~= "##" then id = "##" .. id end
  ui.SetCursorScreenPos(x, y)
  ui.PushStyleVar(ui.StyleVar.WindowPadding, 0, 0)
  ui.PushStyleVar(ui.StyleVar.ChildBorderSize, 0)
  ui.PushStyleColor(ui.Col.ChildBg, 0, 0, 0, 0)
  local flags = fits and (ui.WindowFlags.NoScrollbar | ui.WindowFlags.NoScrollWithMouse) or 0
  local active = ui.BeginChild(id, math.max(1, w), math.max(1, h), false, flags)
  ui.PopStyleColor(1)
  ui.PopStyleVar(2)
  return active
end

local sorts = {}
function D.reset()
  sorts, activeInputs = {}, {}
end

local function ordered(state, rows, sort, cacheOrder)
  if not sort or #rows < 2 then
    state.source, state.order = nil, nil
    return rows
  end
  -- Only immutable snapshots opt in. Stock lists can change in place.
  if cacheOrder and state.source == rows and state.sortedCol == state.col and state.sortedDesc == state.desc then
    return state.order
  end
  local order = {}
  for i, row in ipairs(rows) do order[i] = { row = row, i = i, value = sort(row) } end
  table.sort(order, function(a, b)
    if a.value == b.value then return a.i < b.i end
    if state.desc then return b.value < a.value end
    return a.value < b.value
  end)
  for i, entry in ipairs(order) do order[i] = entry.row end
  if cacheOrder then
    state.source, state.order, state.sortedCol, state.sortedDesc = rows, order, state.col, state.desc
  else
    state.source, state.order = nil, nil
  end
  return order
end

function D.table(id, x, y, w, maxH, s, cols, rows, opts)
  opts = opts or empty
  local headerH, rowH = (opts.headerH or 30) * s, (opts.rowH or 31) * s
  local fullH = headerH + #rows * rowH
  local total = math.min(maxH, fullH + 1)
  local fits = fullH <= total + 0.5
  if total < headerH or w <= 0 then return end
  local state = sorts[id]
  if not state then
    state = { col = opts.sortColumn, desc = opts.descending == true, positions = {} }
    sorts[id] = state
  end
  local positions, weights = state.positions, 0
  local resetScroll = opts.resetScroll
  for _, col in ipairs(cols) do weights = weights + (col.weight or 1) end
  local usable = w - 2 - (fits and 0 or 11 * s)
  local cursor = 0
  for i, col in ipairs(cols) do
    local width = usable * (col.weight or 1) / weights
    local p = positions[i] or {}
    p.x, p.w = cursor, width
    positions[i] = p
    cursor = cursor + width
  end
  D.box(x, y, w, total, "inset", "edge", 4 * s)
  D.box(x + 1, y + 1, w - 2, headerH - 1, "tableHead", nil, 3 * s)
  for i, col in ipairs(cols) do
    local p = positions[i]
    local left = x + 1 + p.x
    if col.sort then
      local click = D.hit(id .. "-heading-" .. i, left, y, p.w, headerH)
      if click then
        resetScroll = true
        if state.col == i then state.desc = not state.desc else state.col, state.desc = i, false end
      end
    end
    local label = col.label or ""
    if state.col == i and col.sort then label = label .. (state.desc and " ↓" or " ↑") end
    ui.PushClipRect(left + 1, y, left + p.w - 1, y + headerH, true)
    local anchor = col.align == "right" and left + p.w - 9 * s or col.align == "center" and left + p.w / 2 or left + 9 * s
    local size = 12 * s
    if col.sort and D.measure(label, size) > p.w - 12 * s then
      size = math.max(10 * s, size * (p.w - 12 * s) / D.measure(label, size))
    end
    D.text(anchor, y + (headerH - size) / 2, label, state.col == i and "accent" or "muted", size, col.align)
    ui.PopClipRect()
  end
  if #rows == 0 or total <= headerH + 1 then return end

  local sort = state.col and cols[state.col] and cols[state.col].sort
  local order = ordered(state, rows, sort, opts.cacheOrder)
  local clicked, rightClicked
  if D.scroll(id .. "-body", x + 1, y + headerH, w - 2, total - headerH - 1, s, fits) then
    if resetScroll and ui.SetScrollY then ui.SetScrollY(0) end
    local bx, by = ui.GetCursorScreenPos()
    local first, last = 1, #order
    if ui.GetScrollY then
      local top = ui.GetScrollY()
      first = math.max(1, math.floor(top / rowH) + 1)
      last = math.min(#order, first + math.ceil((total - headerH) / rowH))
    end
    for i = first, last do
      local row = order[i]
      local top = by + (i - 1) * rowH
      local hit, hovered = D.hit(id .. "-row-" .. i, bx, top, usable, rowH)
      if hit then clicked = row end
      if hovered and ui.IsMouseClicked(ui.Mouse.Right) then rightClicked = row end
      if hovered and opts.tooltip then ui.SetTooltip(opts.tooltip(row)) end
      local selected = opts.selected and opts.selected(row)
      local fill = selected and "rowSelected" or hovered and "rowHover" or (i % 2 == 0 and "stripe" or nil)
      if fill then D.box(bx, top, usable, rowH, fill) end
      if selected then D.box(bx, top, 3 * s, rowH, "accent") end
      D.line(bx, top, bx + usable, top, "hairline")
      for j, col in ipairs(cols) do
        local p = positions[j]
        local left = bx + p.x
        ui.PushClipRect(left, top, left + p.w, top + rowH, true)
        if col.draw then
          col.draw(row, left, top, p.w, rowH, s)
        elseif col.value then
          local anchor = col.align == "right" and left + p.w - 9 * s or col.align == "center" and left + p.w / 2 or left + 9 * s
          D.text(anchor, top + (rowH - 13 * s) / 2, col.value(row), col.color or "text", 13 * s, col.align, col.bold)
        end
        ui.PopClipRect()
      end
    end
    ui.SetCursorScreenPos(bx, by + #order * rowH - 1)
    ui.Dummy(1, 1)
  end
  ui.EndChild()
  return clicked, rightClicked
end

return D
