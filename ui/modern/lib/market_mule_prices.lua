-- SPDX-License-Identifier: MIT
local Prices = {}
local coinWeights = { 1000, 100, 10, 1 }

function Prices.amount(coins, maximum)
  local amount = 0
  for i, weight in ipairs(coinWeights) do
    local text = coins[i]:match("^%s*(.-)%s*$")
    if text ~= "" then
      if not text:match("^%d+$") then return nil, "invalid" end
      local value = math.tointeger(tonumber(text))
      if not value or value > (maximum - amount) // weight then return nil, "limit" end
      amount = amount + value * weight
    end
  end
  return amount
end

function Prices.listing(row)
  local text = row.texts
  return (tonumber(text[4]) or 0) * 1000 + (tonumber(text[5]) or 0) * 100
    + (tonumber(text[6]) or 0) * 10 + (tonumber(text[7]) or 0)
end

function Prices.group(rows, price)
  local byName, ordered = {}, {}
  for _, row in ipairs(rows) do
    local name = row.texts[2]
    if name and name ~= "" then
      local group = byName[name]
      if not group then
        group = { name = name, rows = {}, qty = 0 }
        byName[name] = group
        ordered[#ordered + 1] = group
      end
      group.rows[#group.rows + 1] = row
      group.qty = group.qty + (tonumber(row.texts[3]) or 0)
    end
  end
  table.sort(ordered, function(a, b) return a.name:lower() < b.name:lower() end)
  for _, group in ipairs(ordered) do
    local values, sum = {}, 0
    for i, row in ipairs(group.rows) do
      local amount = price(row)
      values[i] = amount
      sum = sum + amount
    end
    table.sort(values)
    local n = #values
    group.low = values[1]
    group.high = values[n]
    group.mean = math.floor(sum / n + 0.5)
    group.median = math.floor((values[(n + 1) // 2] + values[(n + 2) // 2]) / 2 + 0.5)
  end
  return ordered, byName
end

return Prices
