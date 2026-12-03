local Prices = dofile('ui/modern/lib/market_mule_prices.lua')
local D = dofile('ui/modern/lib/market_mule_design.lua')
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

local maxTrader, maxBuyer = 4294967295, 1000000000
assert(Prices.amount({ '', '1', '2', '3' }, maxTrader) == 123)
assert(Prices.amount({ '12', ' 3 ', '4', '5' }, maxBuyer) == 12345)
assert(Prices.amount({ '', '12', '0', '33' }, maxTrader) == 1233)
assert(Prices.amount({ '', '', '', '' }, maxBuyer) == 0)
assert(Prices.amount({ '4294967', '2', '9', '5' }, maxTrader) == maxTrader)
assert(Prices.amount({ '1000000', '', '', '' }, maxBuyer) == maxBuyer)
local over, why = Prices.amount({ '4294967', '2', '9', '6' }, maxTrader)
assert(over == nil and why == 'limit')
over, why = Prices.amount({ '1000000', '', '', '1' }, maxBuyer)
assert(over == nil and why == 'limit')
over, why = Prices.amount({ '18446744073709551616', '', '', '' }, maxTrader)
assert(over == nil and why == 'limit')
for _, invalid in ipairs({ '-1', '1.5', '1g', '+2', '1e2' }) do
  local value, problem = Prices.amount({ '', invalid, '', '' }, maxTrader)
  assert(value == nil and problem == 'invalid')
end
assert(D.coins(123) == '1 gp 2 sp 3 cp')
assert(D.coins(2345) == '2 pp 3 gp 4 sp 5 cp')
assert(D.coins(9) == '9 cp' and D.coins(0) == '0 cp' and D.coins(nil) == '—')
assert(D.coins(-4294967295) == '−4,294,967 pp 2 gp 9 sp 5 cp')

local barter = Prices.group(rows, function() return 0 end)
assert(barter[1].low == 0 and barter[1].mean == 0 and barter[1].high == 0)
print('Market Mule prices passed')
