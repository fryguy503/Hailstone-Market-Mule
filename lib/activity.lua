local Activity = {}

function Activity.available(host)
  return type(host.market_activity) == 'function'
end

function Activity.rows(host)
  if not Activity.available(host) then return {} end
  -- The receipt API can be present while the server denies the read.
  local ok, rows = pcall(host.market_activity)
  if ok and type(rows) == 'table' then return rows end
  return {}
end

return Activity
