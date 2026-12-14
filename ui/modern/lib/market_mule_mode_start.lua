-- SPDX-License-Identifier: MIT
local Start = {}

local function rejection(text)
  local lower = text:match("^%s*(.-)%s*$"):lower()
  if lower:find("^to start the bazaar feature,") then
    return "Stand on the Trader stall rug in the Bazaar."
  end
  if lower:find("^to become a merchant you must assign a price to an item in your list")
      or lower == "you must have items for sale to become a trader." then
    return "Save a price for an eligible item in your Trader’s Satchels."
  end
  if lower:find("^the world has reached the maximum number of traders%.") then
    return "The server has reached its Trader limit. Try again in a few minutes."
  end
  if lower == "bazaar trader mode *off*" then
    return "Trader start ended before going active. Check game chat for the reason."
  end
  if lower == "your attempt to become a trader has failed." then return text end
end

local function newLines(previous, current, plainLines)
  if current:sub(1, #previous) == previous then return plainLines(current:sub(#previous + 1)), 1 end
  local old, new = plainLines(previous), plainLines(current)
  -- The stock log drops its oldest lines when full. Match the longest retained
  -- suffix so an earlier refusal does not look like part of the new attempt.
  for overlap = math.min(#old, #new), 1, -1 do
    local matches = true
    for i = 1, overlap do
      if old[#old - overlap + i] ~= new[i] then matches = false; break end
    end
    if matches then return new, overlap + 1 end
  end
  -- A reset has no observable boundary between earlier and new messages.
  return new, #new + 1
end

function Start.new(mode, now, raw)
  return { mode = mode, raw = raw or "", deadline = now + (mode == "trader" and 8 or 3) }
end

function Start.check(attempt, mode, now, raw, plainLines)
  if mode == attempt.mode then return true end
  if mode then return true, "End the current mode before starting another one." end
  if attempt.mode == "trader" and type(raw) == "string" and raw ~= attempt.raw then
    local messages, first = newLines(attempt.raw, raw, plainLines)
    attempt.raw = raw
    for i = #messages, first, -1 do
      local text = rejection(messages[i])
      if text then return true, text, messages[i] end
    end
  end
  if now < attempt.deadline then return false end
  if attempt.mode == "trader" then
    return true, "Trader start unconfirmed. Check your stall and saved prices.",
      "Stand on the rug covering the Trader stall and save a price for at least one eligible item in your Trader’s Satchels. "
      .. "Check game chat for a server message."
  end
  return true, "Barter start unconfirmed. Check your Buy Lines and available funds."
end

return Start
