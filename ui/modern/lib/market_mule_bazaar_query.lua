-- SPDX-License-Identifier: MIT
local SCREEN, LIST = "BazaarSearchWnd", "BZR_ItemList"
local NAME, SEARCH = "BZR_ItemNameInput", "BZR_QueryButton"
local SEARCH_LIMIT, ROW_LIMIT, NAME_LIMIT = 200, 4096, 30
local edits = { NAME, "BZR_MinPriceInput", "BZR_MaxPriceInput", "BZR_MinLevelInput",
  "BZR_MaxLevelInput", "BZR_MaxResultsPerTraderInput" }
local combos = { "BZR_ItemTypeCombobox", "BZR_ClassSlotCombobox", "BZR_RaceSlotCombobox",
  "BZR_StatSlotCombobox", "BZR_ItemSlotCombobox", "BZR_ItemPrestigeCombobox",
  "BZR_ItemAugmentCombobox", "BZR_PlayersCombobox" }

local function clean(name)
  return name:match("^%s*(.-)%s*$")
end

return function(ctx)
  local W, windows = ctx.W, ctx.windows
  local function ready()
    return windows.ChildState(SCREEN, SEARCH) == true
  end
  local function legacyOpen()
    return ctx.stockOpen(SCREEN)
  end

  local function start(item)
    local name = clean(item.name)
    if name == "" or legacyOpen() ~= false or not ready() then return nil end
    local maxByte = NAME_LIMIT
    if #name > NAME_LIMIT and utf8.len(name) then
      maxByte = utf8.offset(name, 0, NAME_LIMIT + 1) - 1
    end
    local term = clean(name:sub(1, maxByte))
    -- The stock window resets all filters during AboutToShow, so take
    -- the snapshot before preparing it, including on the very first lookup.
    local text, choices = {}, {}
    for _, id in ipairs(edits) do text[id] = W.Text(SCREEN, id) end
    for _, id in ipairs(combos) do
      local _, selected = windows.ComboInfo(SCREEN, id)
      choices[id] = selected
    end

    if not ctx.openModel(SCREEN) or legacyOpen() ~= false then
      return nil, "Could not prepare the stock Bazaar search."
    end

    -- Use the player's stock transport with neutral filters, then restore their
    -- inputs before returning control to either window.
    local ok, submitted = pcall(function()
      return windows.ClickChild(SCREEN, "BZR_Default", "left")
        and windows.SetText(SCREEN, NAME, term)
        and W.Text(SCREEN, NAME) == term
        and windows.ClickChild(SCREEN, SEARCH, "left")
        and windows.ChildState(SCREEN, SEARCH) == false
    end)
    for _, id in ipairs(edits) do windows.SetText(SCREEN, id, text[id]) end
    for _, id in ipairs(combos) do
      if choices[id] ~= nil then windows.ComboSelect(SCREEN, id, choices[id]) end
    end
    if not ok or not submitted then return nil, "The stock Bazaar search did not start." end
    return { term = term:lower(), partial = #term < #name }
  end

  local function results(item, query)
    local count = windows.ListInfo(SCREEN, LIST)
    if count == nil then return nil, nil, "Could not read the Bazaar results." end
    local target = clean(item.name):lower()
    local rows, unique, matched, skipped = {}, {}, 0, false
    local literal = not query.term:find("[%%_\128-\255]")
    local compatible = false
    for index = 0, math.min(count, ROW_LIMIT) - 1 do
      local values = windows.ListRow(SCREEN, LIST, index)
      local name = values and values[2]
      if not name or name == "" then
        skipped = true
      else
        local lower = clean(name):lower()
        compatible = compatible or not literal or lower:find(query.term, 1, true) ~= nil
        if not unique[lower] then unique[lower], matched = true, matched + 1 end
        if lower == target then
          -- The script retains 1,024 rows per quote. Avoid sending the rest
          -- through the UI bridge, but flag the result as incomplete.
          if #rows == 1024 then skipped = true; break end
          local qty = math.tointeger(tonumber(values[3]) or 0)
          local cost = ctx.Prices.listing({ texts = values })
          if qty and qty > 0 and qty <= 4294967295 and cost and cost > 0 then
            rows[#rows + 1] = { name = name, seller = values[8] or "", qty = qty, cost = cost }
          else
            skipped = true
          end
        end
      end
    end
    if skipped and #rows == 0 then return nil, nil, "The Bazaar returned incomplete listing details." end
    if count > 0 and not compatible then
      return nil, nil, "Could not match the stock reply to this lookup. Refresh to try again."
    end
    return rows, query.partial or skipped or count >= ROW_LIMIT or matched >= SEARCH_LIMIT
  end

  return { ready = ready, legacyOpen = legacyOpen, start = start, results = results }
end
