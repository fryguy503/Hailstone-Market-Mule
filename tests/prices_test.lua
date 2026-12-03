local Prices = dofile('ui/modern/lib/market_mule_prices.lua')
local function listing(name, qty, pp, gp, sp, cp)
  return { texts = { '', name, tostring(qty), tostring(pp), tostring(gp), tostring(sp), tostring(cp) } }
end

local rows = {
  listing('Velium Bar', 1, 8, 0, 0, 1),
  listing('Velium Bar', 200, 20, 5, 1, 0),
  listing('Velium Bar', 5, 10, 0, 0, 0),
  listing('Enchanted Velium Bar', 3, 110, 0, 0, 0),
  listing('Enchanted Velium Bar', 1, 120, 0, 0, 0),
}
local ordered, byName = Prices.group(rows, Prices.listing)
assert(#ordered == 2 and ordered[1].name == 'Enchanted Velium Bar')
local velium = assert(byName['Velium Bar'])
assert(#velium.rows == 3 and velium.qty == 206)
assert(velium.low == 8001 and velium.high == 20510)
assert(velium.mean == 12837 and velium.median == 10000)
assert(ordered[1].mean == 115000 and ordered[1].median == 115000)
assert(Prices.listing(listing('Black Sapphire', 1, 14, 2, 3, 4)) == 14234)
assert(#Prices.group({}, Prices.listing) == 0)

local barter = Prices.group(rows, function() return 0 end)
assert(barter[1].low == 0 and barter[1].mean == 0 and barter[1].high == 0)
print('Market Mule prices passed')
