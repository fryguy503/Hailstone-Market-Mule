local Activity = {}

function Activity.available(host)
  return type(host.market_activity) == 'function'
end

function Activity.rows(host)
  if not Activity.available(host) then return {} end
  return host.market_activity()
end

return Activity
