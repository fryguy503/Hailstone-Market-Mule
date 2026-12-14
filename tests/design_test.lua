-- SPDX-License-Identifier: MIT
local D = dofile("ui/modern/lib/market_mule_design.lua")
local function noop() end
local hits, click, top, values = 0, nil, 0, {}
ui = {
  PushClipRect = noop, PopClipRect = noop, EndChild = noop, SetCursorScreenPos = noop, Dummy = noop,
  GetCursorScreenPos = function() return 0, 0 end, GetScrollY = function() return top end,
  SetScrollY = function(y) top = y end,
}
D.scroll = function() return true end
D.measure = function() return 10 end
D.hit = function(id) return id == click, false end
D.line, D.text, D.box = noop, noop, noop
local rows = {}
for i = 1, 1024 do rows[i] = { price = 1025 - i } end
local columns = { {
  label = "Price", sort = function(row) hits = hits + 1; return row.price end,
  draw = function(row) values[#values + 1] = row.price end,
} }
local function draw(cache, button)
  click, values = button, {}
  D.table("sample", 0, 0, 300, 180, 1, columns, rows, { cacheOrder = cache, sortColumn = 1 })
  assert(#values < 10, "draw only visible rows")
  return values[1]
end
assert(draw(true) == 1 and hits == 1024)
assert(draw(true) == 1 and hits == 1024, "do not sort an unchanged snapshot twice")
top = 310
assert(draw(true) == 11)
assert(draw(true, "sample-heading-1") == 1024 and hits == 2048 and top == 0)
rows = { { price = 2 }, { price = 5 } }
assert(draw(true) == 5 and hits == 2050)
rows[1].price = 12
assert(draw(false) == 12, "a mutable array must always use current values")
D.reset()
assert(draw(true) == 5, "sort state is local to this session")
print("Market Mule sorting, clipping, order reuse and invalidation passed.")
