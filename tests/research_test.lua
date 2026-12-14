-- SPDX-License-Identifier: MIT
local root = "ui/modern/lib/"
local Research = dofile(root .. "market_mule_research.lua")
local Query = dofile(root .. "market_mule_bazaar_query.lua")
local Prices = dofile(root .. "market_mule_prices.lua")
local nameField, queryButton = "BZR_ItemNameInput", "BZR_QueryButton"
local text = { [nameField] = "Legacy draft", BZR_MinPriceInput = "100", BZR_MaxResultsPerTraderInput = "15" }
local choice = 4
local legacy, busy, ignoreClick = false, false, false
local now, sent, returned, writes = 0, {}, {}, {}
local transport = Query {
  W = { Text = function(_, key) return text[key] or "" end },
  Prices = Prices,
  stockOpen = function() return legacy end,
  openModel = function()
    -- AboutToShow resets the draft before the Default button is clicked.
    text[nameField], text.BZR_MinPriceInput, text.BZR_MaxResultsPerTraderInput, choice = "", "0", "200", 0
    return true
  end,
  windows = {
    ChildState = function(_, key) assert(key == queryButton); return not busy end,
    ComboInfo = function() return {}, choice end,
    ComboSelect = function(_, _, value) choice = value end,
    SetText = function(_, key, value) text[key] = value; return true end,
    ClickChild = function(_, key)
      if key == "BZR_Default" then
        text[nameField], text.BZR_MinPriceInput, text.BZR_MaxResultsPerTraderInput, choice = "", "0", "200", 0
      elseif key == queryButton and not ignoreClick then
        assert(not busy and choice == 0 and text.BZR_MinPriceInput == "0" and text.BZR_MaxResultsPerTraderInput == "200")
        sent[#sent + 1], busy = text[nameField], true
      end
      return true
    end,
    ListInfo = function() return #returned end,
    ListRow = function(_, _, index) return returned[index + 1] end,
  },
}
local function listing(name, seller, qty, plat)
  return { "", name, tostring(qty), tostring(plat), "0", "0", "0", seller }
end
local cache = {}
transport.now = function() return now end
transport.wall = function() return 1796325800 + math.floor(now) end
transport.load = function(item) return cache[item.name] end
transport.save = function(item, rows, partial)
  local entry = { when = transport.wall(), rows = rows, partial = partial }
  cache[item.name], writes[#writes + 1] = entry, item.name
  return entry
end
local research = Research.new(transport)
research.setScope("Test World", "TestTrader")
local diamond, ruby, sapphire = { name = "Blue Diamond" }, { name = "Ruby" }, { name = "Star Sapphire" }
local function tick(at, item, auto, visible)
  now = at
  research.tick(item, auto, visible ~= false)
end

research.select(diamond)
tick(0.2, diamond)
assert(#sent == 0, "selection debounce")
tick(0.4, diamond)
assert(sent[1] == "Blue Diamond" and research.snapshot(diamond).searching)
assert(text[nameField] == "Legacy draft" and text.BZR_MinPriceInput == "100"
  and text.BZR_MaxResultsPerTraderInput == "15" and choice == 4, "stock draft and filters retained")
research.select(ruby)
research.select(sapphire)
tick(1, sapphire)
assert(#sent == 1 and #writes == 0, "wait for real completion before reading rows or sending another query")
returned = {
  listing("Blue Diamond", "testtrader", 3, 1), listing("BLUE DIAMOND", "Tarn", 2, 200),
  listing("Blue Diamond", "", 5, 100), listing("Flawless Blue Diamond", "Tarn", 1, 3),
}
busy = false
tick(1.1, sapphire)
local diamondQuote = research.snapshot(diamond)
assert(writes[1] == diamond.name and diamondQuote.state == "fresh")
assert(diamondQuote.stats.count == 2 and diamondQuote.stats.units == 7 and diamondQuote.stats.unknown == 1)
assert(diamondQuote.stats.low == 100000 and diamondQuote.stats.high == 200000
  and diamondQuote.stats.mean == 150000 and diamondQuote.stats.median == 150000)
tick(3.5, sapphire)
assert(#sent == 2 and sent[2] == sapphire.name, "rapid changes supersede queued selection but keep in-flight ownership")
busy, returned = false, {}
tick(4, sapphire)
assert(research.snapshot(sapphire).stats.count == 0 and writes[2] == sapphire.name, "completed empty results are quotes")

research.select(diamond)
tick(7, diamond)
assert(#sent == 2, "fresh comparisons reuse the cache")
tick(301, diamond)
assert(research.snapshot(diamond).state == "stale" and #sent == 2, "stale comparison remains visible with auto refresh off")
tick(302, diamond, true)
assert(#sent == 3 and research.snapshot(diamond).entry == diamondQuote.entry)
tick(315, diamond, true)
assert(research.snapshot(diamond).error and not research.snapshot(diamond).searching)
research.select(ruby)
tick(316, ruby)
assert(#sent == 3 and #writes == 2, "a timeout cannot replace the previous quote or permit concurrent work")
busy = false
tick(317, ruby)
assert(#sent == 4 and sent[4] == ruby.name and #writes == 2, "late result ignored and next search waits for completion")

legacy, busy = true, false
tick(318, ruby)
assert(#writes == 2 and research.snapshot(ruby).error, "legacy takeover invalidates the outstanding reply")
research.refresh(ruby)
tick(320, ruby)
assert(#sent == 4 and research.snapshot(ruby).error:find("legacy"))
legacy = nil
research.refresh(ruby)
tick(321, ruby)
assert(#sent == 4 and research.snapshot(ruby).error:find("Window access"))

legacy = false
ignoreClick = true
research.refresh(ruby)
tick(322, ruby)
assert(#sent == 4 and research.snapshot(ruby).error:find("did not start"))
ignoreClick = false
research.refresh(ruby)
tick(323, ruby)
busy, returned = false, { listing("Unrelated", "Tarn", 1, 100) }
tick(324, ruby)
assert(#sent == 5 and #writes == 2 and research.snapshot(ruby).error:find("match the stock reply"))

research.select(sapphire)
research.refresh(sapphire)
tick(325, sapphire, false, false)
assert(#sent == 5, "closed Market Mule does not submit a queued search")
research.select(sapphire)
tick(327, sapphire)
assert(sent[6] == sapphire.name, "reopening can resume its stale comparison")
busy, returned = false, { listing("Star Sapphire", "Tarn", 1, 40) }
tick(328, sapphire, false, false)
assert(#writes == 3, "a completed lookup can be saved after the window closes")

local long = { name = ("é"):rep(14) .. "añ additional name" }
local request = assert(transport.start(long))
assert(#sent[7] == 29 and utf8.len(sent[7]) and request.partial, "legacy 30-byte field preserves a whole UTF-8 term")
returned = { listing(long.name, "Tarn", 1, 1) }
local matches, partial = transport.results(long, request)
assert(#matches == 1 and partial)
returned = {}
for i = 1, 200 do returned[i] = listing("Ruby " .. i, "Tarn", 1, 100) end
matches, partial = transport.results(ruby, { term = "ruby" })
assert(#matches == 0 and partial, "a returned catalog-name cap marks the search partial")

returned = { listing("Ruby", "Tarn", 1, 4), listing("Ruby", "Other", 3, 1) }
returned[2][4], returned[2][7] = nil, "1"
matches, partial = transport.results(ruby, { term = "ruby" })
assert(partial and #matches == 1 and matches[1].cost == 4000, "missing platinum must not become a 1 cp offer")
returned = { returned[2] }
local invalid, _, message = transport.results(ruby, { term = "ruby" })
assert(not invalid and message:find("incomplete"), "preserve the previous quote when all rows are incomplete")
busy = false
research.refresh(diamond)
tick(350, diamond)
assert(research.pending())
tick(363, diamond)
research.select(ruby)
tick(376, ruby)
assert(not research.snapshot(ruby).searching and research.snapshot(ruby).error:find("previous search"))
busy = false
tick(377, ruby)
assert(not research.pending() and #writes == 3, "do not publish the late search")

cache = {}
research.setScope("Other World", "TestTrader")
assert(research.snapshot(diamond).state == "missing")
returned = {}
for i = 1, 1024 do returned[i] = listing("Ruby", "Merchant", 1, i) end
matches, partial = transport.results(ruby, { term = "ruby" })
assert(#matches == 1024 and not partial)
returned[1025] = listing("Ruby", "Merchant", 1, 1025)
matches, partial = transport.results(ruby, { term = "ruby" })
assert(#matches == 1024 and partial and matches[1024].cost == 1024000)

local loads = 0
transport.load = function(item)
  loads = loads + 1
  if item.name:find("Full") then return { when = transport.wall(), rows = matches } end
end
for i = 1, 5 do assert(research.snapshot({ name = "Full" .. i }).stats.count == 1024) end
assert(research.snapshot({ name = "Full2" }).stats.count == 1024 and loads == 5)
assert(research.snapshot({ name = "Full1" }).stats.count == 1024 and loads == 6, "evicted quotes reload on demand")
for i = 1, 300 do research.snapshot({ name = "Empty" .. i }) end
for i = 101, 300 do research.snapshot({ name = "Empty" .. i }) end
assert(loads == 306, "a full satchel list does not repeatedly cross the bridge")
research.snapshot({ name = "Empty1" })
assert(loads == 307, "negative lookups are bounded too")
print("Market Mule Bazaar transport, pricing, freshness, and scheduling passed.")
