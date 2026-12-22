local _, ns = ...

ns.RollingMarketValue = {}

---@class ArbitrageMarketValueResult : ArbitragePriceInfo
---@field value number
---@field scanCount number
---@field dayCount number
---@field latestAgeDays number
---@field latest number timestamp of the newest scan that saw the item
---@field volatility number
---@field usedFallback boolean
---@field reasons string[]
---@field isUncertain boolean

local DAY = 24 * 60 * 60
local WINDOW_DAYS = 14
local HALF_LIFE_DAYS = 2
local MIN_CONFIDENT_DAYS = 3
local MIN_CONFIDENT_SCANS = 3
local STALE_DAYS = 3
local VOLATILE_RATIO = 0.30

local function ScanDay(timestamp)
  return math.floor(timestamp / DAY)
end

local function AddReason(reasons, reason)
  reasons[#reasons + 1] = reason
end

-- The Database tab prices tens of thousands of items in a row, so each day's weight is computed
-- once per age, and the days' values and weights reuse the same two lists.
---@type table<number, number>
local weightsByAge = {}
---@type number[]
local dayValues = {}
---@type number[]
local dayWeights = {}

---@param age number whole days before the latest scan
---@return number
local function DayWeight(age)
  local weight = weightsByAge[age]
  if weight == nil then
    weight = 0.5 ^ (age / HALF_LIFE_DAYS)
    weightsByAge[age] = weight
  end
  return weight
end

-- Each day's average counts once, with recent days weighing more. The window covers whole days,
-- from the one fourteen days ago through today. Returns no table, for the Database tab's sake.
---@param history ArbitrageItemHistory
---@param now number
---@return number? value nil without scans in the window
---@return number dayCount
---@return number scanCount
---@return number volatility
local function CalculateRollingValue(history, now)
  local layout = ns.Database.History
  local stride, marketValue = layout.stride, layout.marketValue
  local firstDay = ScanDay(now - WINDOW_DAYS * DAY)
  -- A common decay factor cancels out of the average. Anchor weights to the latest scan
  -- so time alone cannot introduce rounding noise while the same days are in the window.
  local latestDay = ScanDay(history[layout.latest])
  local dayCount = 0
  local weightedTotal = 0
  local totalWeight = 0
  local scanCount = 0

  for index = layout.firstDay, #history, stride do
    local day, packed = history[index], history[index + marketValue]
    -- Quick scans and some synced days record a Buyout but no market value.
    if day >= firstDay and packed > 0 then
      local total, count = ns.Database.UnpackDay(packed)
      local dayValue = total / count
      local weight = DayWeight(latestDay - day)

      dayCount = dayCount + 1
      dayValues[dayCount], dayWeights[dayCount] = dayValue, weight
      weightedTotal = weightedTotal + dayValue * weight
      totalWeight = totalWeight + weight
      scanCount = scanCount + count
    end
  end

  if totalWeight == 0 then
    return nil, 0, 0, 0
  end

  local value = weightedTotal / totalWeight
  local variance = 0

  for index = 1, dayCount do
    local distance = dayValues[index] - value
    variance = variance + distance * distance * dayWeights[index]
  end

  return math.floor(value + 0.5), dayCount, scanCount, math.sqrt(variance / totalWeight) / value
end

---@param history ArbitrageItemHistory
---@param now number
---@return number
local function LatestAgeDays(history, now)
  return math.floor((now - history[ns.Database.History.latest]) / DAY)
end

-- What Get would say of a history, less the reasons, for the Database tab, which prices every item it
-- holds and keeps only these. Get's tables came to 46 MB over 57,000 items.
---@param history ArbitrageItemHistory
---@param now number
---@return number? value, boolean isUncertain
function ns.RollingMarketValue.ValueOf(history, now)
  local value, dayCount, scanCount, volatility = CalculateRollingValue(history, now)
  if value == nil then
    return nil, false
  end
  return value,
    dayCount < MIN_CONFIDENT_DAYS
      or scanCount < MIN_CONFIDENT_SCANS
      or LatestAgeDays(history, now) > STALE_DAYS
      or volatility > VOLATILE_RATIO
end

---@param dbKeys string[]
---@return ArbitrageMarketValueResult?
function ns.RollingMarketValue.Get(dbKeys)
  local now = time()
  ---@type ArbitrageMarketValueResult?
  local result

  for index, dbKey in ipairs(dbKeys) do
    local item = ns.Database.Get(dbKey)
    if item then
      local value, dayCount, scanCount, volatility = CalculateRollingValue(item, now)
      if value then
        result = {
          value = value,
          scanCount = scanCount,
          dayCount = dayCount,
          latestAgeDays = LatestAgeDays(item, now),
          latest = item[ns.Database.History.latest],
          volatility = volatility,
          usedFallback = index > 1,
        }
        break
      end
    end
  end

  if result == nil then
    return nil
  end

  -- Players read these joined with commas after "Estimate: ", so each explains itself briefly.
  result.reasons = {}

  if result.dayCount < MIN_CONFIDENT_DAYS then
    AddReason(result.reasons, "fewer than " .. MIN_CONFIDENT_DAYS .. " days of scans")
  end

  if result.scanCount < MIN_CONFIDENT_SCANS then
    AddReason(result.reasons, "fewer than " .. MIN_CONFIDENT_SCANS .. " scans")
  end

  if result.latestAgeDays > STALE_DAYS then
    AddReason(result.reasons, "last seen over " .. STALE_DAYS .. " days ago")
  end

  if result.usedFallback then
    AddReason(result.reasons, "priced from the base item")
  end

  if result.volatility > VOLATILE_RATIO then
    AddReason(result.reasons, "prices swing a lot")
  end

  result.isUncertain = #result.reasons > 0

  return result
end
