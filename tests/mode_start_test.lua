-- SPDX-License-Identifier: MIT
local Start = dofile("ui/modern/lib/market_mule_mode_start.lua")

local stall = "To start the bazaar feature, you must stand under one of the rows of trader stalls."
local price = "To become a merchant you must assign a price to an item in your list. Do this by selecting an item, "
  .. "then selecting a money amount, and then clicking set price."
local ended = "Bazaar Trader Mode *OFF*"

local function log(...)
  local rows = { ... }
  for i, row in ipairs(rows) do rows[i] = '<c "#ffffff">' .. row .. "</c><br>" end
  return table.concat(rows)
end

local function plain(raw)
  local rows = {}
  for line in raw:gmatch("(.-)<br>") do rows[#rows + 1] = line:gsub("<[^>]+>", "") end
  return rows
end

local function poll(attempt, elapsed, raw, active)
  return Start.check(attempt, active, 20 + elapsed, raw, plain)
end

local baseline = log("Welcome to your Bazaar Manager Window.", stall)
local attempt = Start.new("trader", 20, baseline)
assert(not poll(attempt, 0, baseline), "the previous stall refusal must not reject a new attempt")
local done, message, detail = poll(attempt, 0, baseline .. log(stall))
assert(done and message:find("stall rug", 1, true) and detail == stall, "point a repeated refusal to the stall rug")

attempt = Start.new("trader", 20, baseline)
done, message, detail = poll(attempt, 0, baseline .. log(price))
assert(done and message:find("Satchels", 1, true) and detail == price, "show the no-price preflight refusal")

attempt = Start.new("trader", 20, baseline)
local sale = baseline .. log("Someone purchased 1 Wasp Wing for (1p).", "Item Wasp Wing removed from bazaar list.")
assert(not poll(attempt, 3, sale), "unrelated Trader activity must not end a pending start")
assert(not poll(attempt, 7.9, sale), "the full Trader confirmation interval remains available")
done, message = poll(attempt, 8, sale)
assert(done and message:find("unconfirmed", 1, true), "a timeout must explain that no confirmation arrived")

attempt = Start.new("trader", 20, baseline)
assert(not poll(attempt, 3, sale))
done, message = poll(attempt, 4, sale .. log(stall, "A customer is browsing your wares."))
assert(done and message:find("stall", 1, true), "recognize delayed denial despite nearby unrelated lines")

local beforeEnd = baseline .. log(ended)
attempt = Start.new("trader", 20, beforeEnd)
assert(not poll(attempt, 1, beforeEnd), "a previous Trader End must not reject a new attempt")
done, message, detail = poll(attempt, 2, beforeEnd .. log(ended))
assert(done and message:find("Check game chat", 1, true) and detail == ended, "show a newly received Trader End")

attempt = Start.new("trader", 20, baseline)
local rollover = log(stall, "Stock message after the oldest line was dropped.")
assert(not poll(attempt, 1, rollover), "do not repeat the retained old refusal on log rollover")
done, message, detail = poll(attempt, 2, log("Stock message after the oldest line was dropped.", stall))
assert(done and detail == stall, "a newly repeated refusal is still new after rollover")

attempt = Start.new("trader", 20, baseline)
assert(not poll(attempt, 1, log("A different log after a reset.", stall, ended)), "a reset cannot prove a rejection")
done, message = poll(attempt, 2, log("A different log after a reset.", stall, ended, price), "trader")
assert(done and message == nil, "the authoritative stock mode wins over an error line")

attempt = Start.new("trader", 20, "")
done, message = poll(attempt, 1, "", "barter")
assert(done and message:find("current mode", 1, true), "keep Trader and Barter mutually exclusive")

attempt = Start.new("barter", 20)
assert(not poll(attempt, 1, log(stall)), "Trader status cannot reject a Barter start")
done, message = poll(attempt, 3, nil)
assert(done and message:find("Barter start unconfirmed", 1, true))

print("Market Mule mode start feedback tests passed")
