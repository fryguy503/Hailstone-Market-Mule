-- SPDX-License-Identifier: MIT
local API = hs.UI
local windows = API.windows
local hud = dofile("lib/hud.lua")
local W = dofile("lib/widgets.lua")
local M = dofile("lib/markets.lua")
local Stml = dofile("lib/stml.lua")
local Prices = dofile("lib/market_mule_prices.lua")
local D = dofile("lib/market_mule_design.lua")
local Research = dofile("lib/market_mule_research.lua")
local ModeStart = dofile("lib/market_mule_mode_start.lua")
local TRADER, BUYER = "BazaarWnd", "BarterWnd"
local BARTER = "BarterSearchWnd"

local view, prepared = "trader", {}
local plugin, state
local focus, wasOpen, inGame = false, false, false
local pendingStart, pendingSwitch, modePrompt
local activityRefresh, receipts, activityCache = 0, {}, {}
local sessionMessages = {}
local notice
local market, manage
local selectedQuoteItem, research
local ownBuyer, buyerWasOpen, buyerClosed, retryAt = false, false, false, {}
local activityFilter, offlineOnly = "", false
local filteredActivity, previousRows, previousFilter, previousOffline
local lastScope, lastCharacter

local function stockOpen(screen)
  if plugin then return plugin.stock_open(screen) end
end

local function shown(screen)
  return stockOpen(screen) == true or prepared[screen] == true
end

local function characterKey()
  return API.character and API.character.Name and API.character.Name() or nil
end

local function readMode()
  if windows.ChildState(TRADER, "BZW_OfflineMode_Button") == true then return "trader" end
  if windows.ChildState(BUYER, "OfflineModeButton") == true then return "barter" end
end

local function openModel(screen, quiet)
  local before = stockOpen(screen)
  if before == nil then return false end
  if before or prepared[screen] then return true end
  if retryAt[screen] and ui.GetTime() < retryAt[screen] then return false end
  if screen == TRADER and readMode() == "trader" then return true end
  if screen == BUYER and readMode() == "barter" then return true end
  windows.Show(screen, true)
  if stockOpen(screen) ~= true then
    retryAt[screen] = ui.GetTime() + 2
    return false
  end
  retryAt[screen] = nil
  if not quiet then focus = true end
  -- Closing Barter saves all Buy Lines and ends active Buyer mode. Keep the
  -- stock model open while editing. Barter Search also needs to stay open for replies.
  if screen == BUYER then
    ownBuyer, buyerWasOpen, buyerClosed = true, true, false
  elseif screen ~= BARTER then
    windows.Show(screen, false)
    prepared[screen] = true
  end
  return true
end

local function canRefreshTrader(native)
  if readMode() == "trader" then return false, "End Trader to reload your satchels. Sales still update the active list." end
  if pendingStart or pendingSwitch then return false, "Wait for the market mode to finish changing." end
  if native then
    if windows.ChildState(TRADER, "BZW_RefreshWares_Button") == true then return true end
    return false, "Satchel refresh is available in the Bazaar while Trader is inactive."
  end
  local legacyOpen = stockOpen(TRADER)
  if legacyOpen == false then return true end
  return false, legacyOpen and "Close the legacy Trader window before refreshing." or "Enable Window access to refresh safely."
end

local function refreshTraderModel(native)
  if not canRefreshTrader(native) then return false end
  if native then return windows.ClickChild(TRADER, "BZW_RefreshWares_Button", "left") end
  prepared[TRADER] = nil
  return openModel(TRADER, true)
end

local function selectView(tab)
  if tab == "trader" and view ~= tab and readMode() ~= "trader" and not manage.hasExactWares() then
    prepared[TRADER] = nil
  end
  view = tab
  if tab == "trader" then openModel(TRADER)
  elseif tab == "barter" then openModel(BUYER)
  elseif tab == "activity" then activityRefresh = 0 end
end

local function close()
  if ownBuyer and not pendingStart and not pendingSwitch and stockOpen(BUYER) == true
      and windows.ChildState(BUYER, "OfflineModeButton") == false then
    windows.Show(BUYER, false)
  end
  ownBuyer, buyerWasOpen, buyerClosed = false, false, false
  if plugin then plugin.close() end
  if state then state.open = false end
  wasOpen, modePrompt, pendingSwitch = false, nil, nil
end

local ctx = {
  API = API, D = D, W = W, M = M, Prices = Prices, windows = windows, stockOpen = stockOpen,
  openModel = openModel, shown = shown, readMode = readMode, characterKey = characterKey,
  canRefreshTrader = canRefreshTrader, refreshTraderModel = refreshTraderModel,
  compare = function(name) view = "buyers"; market.compare(name) end,
  marketStats = function(name) return market.quote(name, characterKey()) end,
}
local transport = dofile("lib/market_mule_bazaar_query.lua")(ctx)
transport.now, transport.wall = ui.GetTime, os.time
transport.load = function(item) return plugin.quote_get(item.name) end
transport.save = function(item, rows, partial)
  local saved = plugin.quote_put(item.name, rows, partial)
  return saved and saved.entry, saved and saved.problem
end
research = Research.new(transport)
ctx.research = {
  select = function(item)
    selectedQuoteItem = item
    research.select(item)
  end,
  refresh = research.refresh,
  snapshot = research.snapshot,
}
market = dofile("lib/market_mule_market_view.lua")(ctx)
manage = dofile("lib/market_mule_manage_view.lua")(ctx)

local modes = {
  trader = { title = "Trader", screen = TRADER, start = "BZW_Start_Button", stop = "BZW_End_Button",
    offline = "BZW_OfflineMode_Button", about = "Your priced listings are visible to buyers." },
  barter = { title = "Barter", screen = BUYER, start = "StartStopButton", stop = "StartStopButton",
    offline = "OfflineModeButton", about = "Your funded Buy Lines are visible to sellers." },
}

local function plainLines(raw)
  local messages = {}
  for _, line in ipairs(Stml.Lines(raw)) do
    local parts = {}
    for _, segment in ipairs(line) do parts[#parts + 1] = segment[1] end
    local text = table.concat(parts)
    if text ~= "" then messages[#messages + 1] = text end
  end
  return messages
end

local function updateStart()
  if not pendingStart then return end
  local mode = readMode()
  local raw = not mode and pendingStart.mode == "trader" and W.Text(TRADER, "BZW_BazaarText")
  local finished, text, detail = ModeStart.check(pendingStart, mode, ui.GetTime(), raw, plainLines)
  if finished then
    notice = text and { mode = mode, text = text, detail = detail } or nil
    pendingStart = nil
  end
end

local function startMode(mode)
  if readMode() or pendingStart or pendingSwitch then return end
  local entry = modes[mode]
  view = mode
  if not openModel(entry.screen) then
    notice = { text = stockOpen(entry.screen) == nil and "Enable Window access to use market controls."
      or entry.title .. " window unavailable. Try again in the Bazaar." }
    return
  end
  notice = nil
  local raw = mode == "trader" and W.Text(TRADER, "BZW_BazaarText")
  local attempt = ModeStart.new(mode, ui.GetTime(), raw)
  if not windows.ClickChild(entry.screen, entry.start, "left") then
    notice = { text = "Could not use the " .. entry.title .. " start control. Check the stock window." }
    return
  end
  pendingStart = attempt
  updateStart()
end

local function updateSwitch()
  if not pendingSwitch then return end
  local mode = readMode()
  if not mode then
    local target = pendingSwitch.target
    pendingSwitch = nil
    if target then startMode(target) end
  elseif mode ~= pendingSwitch.mode then
    pendingSwitch = nil
  elseif ui.GetTime() >= pendingSwitch.deadline then
    notice = { mode = mode, text = "The current mode has not stopped. Check game chat." }
    pendingSwitch = nil
  end
end

local function confirmMode()
  if not ui.BeginPopup("##market-mule-mode") then
    modePrompt = nil
    return
  end
  if not modePrompt or readMode() ~= modePrompt.mode then
    ui.CloseCurrentPopup()
  else
    local entry, target = modes[modePrompt.mode], modes[modePrompt.target]
    local label = target and ("Switch to " .. target.title) or ("End " .. entry.title)
    local note = target and ("End " .. entry.title .. " before starting " .. target.title .. ".")
      or ("Take down your active " .. (modePrompt.mode == "trader" and "listings." or "Buy Lines."))
    ui.TextColored(D.colors.heading[1], D.colors.heading[2], D.colors.heading[3], 1, label .. "?")
    ui.Text(note)
    if ui.Button(label .. "##confirm-mode") then
      notice = nil
      if windows.ClickChild(entry.screen, entry.stop, "left") then
        pendingSwitch = { mode = modePrompt.mode, target = modePrompt.target, deadline = ui.GetTime() + 8 }
      else
        notice = { mode = modePrompt.mode, text = "Could not end " .. entry.title .. ". Check the stock window." }
      end
      ui.CloseCurrentPopup()
      modePrompt = nil
    end
    ui.SameLine()
    if ui.Button("Cancel##market-mode") then ui.CloseCurrentPopup(); modePrompt = nil end
  end
  ui.EndPopup()
end

local function modeBar(x, y, w, s)
  local mode = readMode()
  local entry = modes[mode]
  if notice and notice.mode ~= mode then notice = nil end
  D.box(x, y, w, 69 * s, "mode")
  D.line(x, y + 69 * s, x + w, y + 69 * s, "hairline")
  D.text(x + 16 * s, y + 14 * s, "Current mode", "muted", 12 * s)
  local title = entry and pendingSwitch and ("Ending " .. entry.title .. "…") or entry and (entry.title .. " active")
    or pendingStart and ("Starting " .. modes[pendingStart.mode].title .. "…") or "Inactive"
  local chip = D.tag(x + 16 * s, y + 32 * s, title, s, (pendingStart or pendingSwitch) and "away" or entry and "live", true)
  local bx, by = x + w - 16 * s, y + 18 * s
  local function action(id, label, width, opts)
    bx = bx - width * s
    local clicked = D.button(id, label, bx, by, width * s, 33 * s, s, opts)
    bx = bx - 9 * s
    return clicked
  end
  if entry then
    local target = mode == "trader" and "barter" or "trader"
    if action("switch-mode", "Switch to " .. modes[target].title, 148, { primary = true, icon = "exchange", disabled = pendingSwitch }) then
      modePrompt = { mode = mode, target = target }
      ui.OpenPopup("##market-mule-mode")
    end
    local available = state and state.activityAvailable == true
    if action("go-offline", "Offline mode", 119, { icon = "disconnect", disabled = not available or pendingSwitch }) then
      if not windows.ClickChild(entry.screen, entry.offline, "left") then
        notice = { mode = mode, text = "Offline mode unavailable. Check game chat." }
      end
    end
    M.Tip(available and "Keep this mode active after disconnecting."
      or "Offline mode requires a Hailstone build with offline relog and Activity support.")
    if action("end-mode", "End " .. entry.title, 93, { disabled = pendingSwitch }) then
      modePrompt = { mode = mode }
      ui.OpenPopup("##market-mule-mode")
    end
  else
    local waiting = pendingSwitch ~= nil or pendingStart ~= nil
    if action("begin-barter", "Begin Barter", 106, { disabled = waiting }) then startMode("barter") end
    if action("begin-trader", "Begin Trader", 108, { primary = true, disabled = waiting }) then startMode("trader") end
  end
  local messageX = x + 28 * s + chip
  local message = notice and notice.text or pendingSwitch and "Waiting for the current mode to end."
    or entry and entry.about
    or pendingStart and "Waiting for the Bazaar to confirm the mode."
    or (view == "barter" and "Save a Buy Line and check your funds before starting."
      or "Set prices and stand on a Trader stall rug to begin.")
  if bx > messageX then
    ui.PushClipRect(messageX, y, bx, y + 69 * s, true)
    D.text(messageX, y + 37 * s, message, notice and "gold" or "muted", 13 * s)
    ui.PopClipRect()
    if notice and ui.IsMouseHoveringRect and ui.IsMouseHoveringRect(messageX, y + 32 * s, bx, y + 55 * s) then
      ui.SetTooltip(notice.detail or notice.text)
    end
  end
  confirmMode()
end

local function activityRows()
  local now = ui.GetTime()
  if now < activityRefresh then return activityCache end
  receipts = state and state.activityAvailable and (plugin.activity() or {}) or {}
  activityRefresh = now + 1
  local rows = {}
  for _, entry in ipairs(receipts) do
    if type(entry) == "table" and type(entry.text) == "string"
        and (entry.source == "offline-trader" or entry.source == "offline-barter") then
      local label = entry.source == "offline-trader" and "Offline Trader" or "Offline Barter"
      local price = entry.text:match("^.* for (.-)%.$")
      local amount = price == "No Money" and 0 or M.ParseCoins(price)
      if label == "Offline Barter" and amount then amount = -amount end
      local ok, time = pcall(os.date, "%b %d, %I:%M %p", tonumber(entry.when) or -1)
      rows[#rows + 1] = {
        when = ok and tonumber(entry.when) and time or "—",
        text = entry.text, source = label, amount = amount, offline = true,
      }
    end
  end
  for _, spec in ipairs({ { TRADER, "BZW_BazaarText", "Trader" }, { BUYER, "StatusText", "Barter" } }) do
    local raw = W.Text(spec[1], spec[2]) or ""
    local cached = sessionMessages[spec[1]]
    if not cached or cached.raw ~= raw then
      local lines, parsed = plainLines(raw), {}
      for i = #lines, 1, -1 do
        parsed[#parsed + 1] = { when = "This session", text = lines[i], source = spec[3] }
      end
      cached = { raw = raw, rows = parsed }
      sessionMessages[spec[1]] = cached
    end
    for _, msg in ipairs(cached.rows) do rows[#rows + 1] = msg end
  end
  activityCache = rows
  return activityCache
end

local activityColumns = {
  { label = "When", weight = 1.6, value = function(row) return row.when end },
  { label = "Event", weight = 6, value = function(row) return row.text end },
  { label = "Source", weight = 2, draw = function(row, x, y, _, h, s)
    if row.offline then
      D.tag(x + 9 * s, y + (h - 23 * s) / 2, row.source, s, "away")
    else
      D.text(x + 9 * s, y + (h - 13 * s) / 2, row.source, "text", 13 * s)
    end
  end },
  { label = "Coins", weight = 1.45, align = "right", draw = function(row, x, y, w, h, s)
    D.drawCoins(x + 9 * s, y, w - 18 * s, h, row.amount, s, { align = "right", color = "text" })
  end },
}

local function drawActivity(x, y, w, h, s)
  local rows = activityRows()
  D.box(x, y, w, h, "panel", "edge", 6 * s)
  D.text(x + 12 * s, y + 17 * s, "Bazaar activity", "heading", 14 * s)
  local supported = state and state.activityAvailable
  local status = supported and string.format("%d offline notice%s", #receipts, #receipts == 1 and "" or "s")
    or "Offline Activity requires a Hailstone update"
  D.text(x + w - 12 * s, y + 18 * s, status, "muted", 12 * s, "right")
  local filterX = x + 170 * s
  activityFilter = D.input("activity-filter", activityFilter, filterX, y + 9 * s, 260 * s, 30 * s, s,
    { hint = "Filter item, player or message", icon = "search", max = 80 })
  if supported and D.button("offline-only", "Offline only", filterX + 270 * s, y + 9 * s, 98 * s, 30 * s, s,
      { selected = offlineOnly }) then offlineOnly = not offlineOnly end
  if not supported then offlineOnly = false end
  local changed = previousFilter ~= activityFilter or previousOffline ~= offlineOnly
  if changed or rows ~= previousRows then
    local term = activityFilter:lower()
    filteredActivity = {}
    for _, row in ipairs(rows) do
      if (not offlineOnly or row.offline) and (term == "" or row.text:lower():find(term, 1, true)
          or row.source:lower():find(term, 1, true)) then
        filteredActivity[#filteredActivity + 1] = row
      end
    end
    previousRows, previousFilter, previousOffline = rows, activityFilter, offlineOnly
  end
  D.table("activity", x + 12 * s, y + 49 * s, w - 24 * s, h - 60 * s, s, activityColumns, filteredActivity,
    { rowH = 37, resetScroll = changed, tooltip = function(row) return row.text end })
  if #filteredActivity == 0 then
    D.text(x + 22 * s, y + 96 * s, #rows == 0 and "No Bazaar activity for this character yet."
      or "No matching events. Clear the filter or turn off Offline only.", "muted", 13 * s)
  end
end

local tabs = {
  { "trader", "Trader Listings", "bag", 140 }, { "barter", "Barter Orders", "exchange", 132 },
  { "buyers", "Find Buyers", "search", 127 }, { "activity", "Activity", "history", 93 },
}
local hints = {
  trader = "Right-click to inspect an item. Match lowest fills the draft. Set price saves it.",
  barter = "Keep the stock Barter window open. Closing it ends active Barter.",
  buyers = "Choose an item, then select a buyer to review their offer.",
  activity = "Hover over an event for the full message. Offline times show when notices arrived.",
}
local function drawBarter(x, y, w, h, s)
  local open = stockOpen(BUYER)
  if open then buyerWasOpen, buyerClosed = true, false end
  if open == nil or buyerClosed then
    D.box(x, y, w, h, "panel", "edge", 6 * s)
    D.text(x + 16 * s, y + 18 * s, "Barter Orders", "heading", 15 * s)
    if open == nil then
      D.text(x + 16 * s, y + 48 * s, "Enable Window access to load your Buy Lines.", "muted", 13 * s)
    else
      D.text(x + 16 * s, y + 48 * s, "The stock Barter window closed. Reopen it to edit your orders.", "muted", 13 * s)
      if D.button("reopen-barter", "Reopen Barter", x + 16 * s, y + 78 * s, 130 * s, 32 * s, s, { primary = true }) then
        buyerClosed = false
        openModel(BUYER)
      end
    end
    return
  end
  manage.barter(x, y, w, h, s)
end

local draws = { buyers = market.draw, trader = manage.trader, barter = drawBarter, activity = drawActivity }

local function draw(x, y, w, h, scale)
  local s = math.min(scale, w / 1030, h / 760)
  D.box(x, y, w, h, "window", "outline", 8 * s)
  D.box(x + 1, y + 1, w - 2, 42 * s, "title", nil, 7 * s)
  D.box(x + 1, y + 25 * s, w - 2, 18 * s, "title")
  D.line(x + 1, y + 43 * s, x + w - 1, y + 43 * s, "edge")
  D.box(x + 16 * s, y + 9 * s, 25 * s, 25 * s, "tab", "tabEdge", 4 * s)
  D.icon("stall", x + 21 * s, y + 14 * s, 15 * s, "accent")
  local titleX = x + 52 * s
  D.text(titleX, y + 14 * s, "Market Mule", "text", 15 * s, nil, true)
  local separator = titleX + D.measure("Market Mule", 15 * s) + 12 * s
  D.line(separator, y + 13 * s, separator, y + 29 * s, "outline")
  D.text(separator + 12 * s, y + 15 * s, "Bazaar", "muted", 13 * s)

  modeBar(x + 1, y + 44 * s, w - 2, s)
  local tx = x + 16 * s
  for _, tab in ipairs(tabs) do
    if D.button("tab-" .. tab[1], tab[2], tx, y + 121 * s, tab[4] * s, 33 * s, s,
      { plain = true, selected = view == tab[1], icon = tab[3] }) then selectView(tab[1]) end
    tx = tx + (tab[4] + 6) * s
  end
  D.line(x + 1, y + 162 * s, x + w - 1, y + 162 * s, "hairline")

  local bodyY, footerY = y + 175 * s, y + h - 41 * s
  draws[view](x + 16 * s, bodyY, w - 32 * s, footerY - bodyY - 12 * s, s)
  D.box(x + 1, footerY, w - 2, 40 * s, "footer", nil, 6 * s)
  D.box(x + 1, footerY, w - 2, 15 * s, "footer")
  D.line(x + 1, footerY, x + w - 1, footerY, "edge")
  D.icon("dot", x + 16 * s, footerY + 18 * s, 6 * s, "accent")
  D.text(x + 29 * s, footerY + 15 * s, hints[view], "muted", 12 * s)
  local right = x + w - 16 * s
  local p, g, silver, c
  if API.character and API.character.Money then p, g, silver, c = API.character.Money() end
  if p then
    local value = D.coins(p * 1000 + (g or 0) * 100 + (silver or 0) * 10 + (c or 0))
    local label = "Available coins"
    D.text(right, footerY + 15 * s, value, "plat", 12 * s, "right")
    local labelX = right - D.measure(value, 12 * s) - 8 * s
    local iconX = labelX - D.measure(label, 12 * s) - 20 * s
    D.text(labelX, footerY + 15 * s, label, "muted", 12 * s, "right")
    D.icon("coin", iconX, footerY + 13 * s, 15 * s, "gold")
  end
end

local function fit(w, h, s)
  local display = ui.GetIO()
  return math.min(w, (display.width - 28) / s), math.min(h, (display.height - 24) / s)
end

local opts = {
  shown = function() return true end,
  size = function(s) return fit(1200, 820, s) end,
  grow = fit, resizable = { 820, 560 }, panel = false,
  onClose = close,
}

local function resetSession()
  prepared, retryAt, ownBuyer, buyerWasOpen, buyerClosed = {}, {}, false, false, false
  activityRefresh, receipts, activityCache, sessionMessages = 0, {}, {}, {}
  filteredActivity, previousRows, activityFilter, offlineOnly = nil, nil, "", false
  wasOpen, pendingStart, pendingSwitch, modePrompt, notice = false, nil, nil, nil, nil
  selectedQuoteItem, lastScope, lastCharacter = nil, nil, nil
  research.reset()
  -- The stock helper's middle-row sampling spans frames and sessions.
  for _, list in ipairs({ "BuyLineList", "CompensationList", "InventoryList", "ItemSearchList" }) do
    M.Refresh(BUYER, list)
  end
  M.Refresh(BARTER, "BuyLineList")
  market.reset()
  manage.reset()
  D.reset()
end

ui.window("Market Mule", function()
  if not API.session.InGame() then
    if inGame then resetSession(); inGame = false end
    return
  end
  inGame = true
  plugin = API.plugins.Get("script:market-mule")
  if not plugin then return end
  local idle = not wasOpen and not pendingStart and not pendingSwitch and not research.pending()
  state = plugin.state(idle)
  if not state then plugin = nil; return end
  local open = state.open == true
  local scope = state and state.quoteScope
  local player = characterKey()
  if scope ~= lastScope or player ~= lastCharacter then
    resetSession()
    lastScope, lastCharacter = scope, player
    research.setScope(scope, player)
  end
  updateStart()
  updateSwitch()
  if buyerWasOpen and stockOpen(BUYER) ~= true then
    -- Respect a player closing the native window instead of reopening it every frame.
    ownBuyer, buyerWasOpen, buyerClosed = false, false, true
  end
  if open then
    if not wasOpen then focus = true end
    if focus then ui.SetNextWindowFocus(); focus = false end
    hud.Window(nil, "Market Mule", opts, draw)
    open = state.open == true
  end
  local trading = open and view == "trader" and scope ~= nil
  if trading then research.select(selectedQuoteItem) end
  local auto = trading and ui.GetSetting("quotes.auto_refresh") == "1"
  research.tick(selectedQuoteItem, auto, trading)
  wasOpen = open
  plugin, state = nil, nil
end)
