-- DESource - Core
-- On-demand AH search: when user selects a material,
-- query the AH for disenchantable items matching each DE source range.

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGOUT")

f:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == "DESource" then
        DESource:InitDB()
        DESource:Print("v" .. DESource.version .. " " .. DESource:T("loaded"))
        if not DESource:IsAuctionatorLoaded() then
            DESource:Print(DESource:T("noAuctionator"))
        end
    elseif event == "PLAYER_LOGOUT" then
        DESource:Save()
    end
end)

-- === Helpers (defined first so they exist when called) ===

function DESource:GetItemName(itemID)
    local name = C_Item.GetItemInfo(itemID)
    if name then return name end
    if Auctionator and Auctionator.Constants and Auctionator.Constants.DisenchantingItemName then
        name = Auctionator.Constants.DisenchantingItemName[itemID]
        if name then return name end
    end
    return "Item #" .. itemID
end

function DESource:GetBestPrice(itemID)
    local price = self:GetAHDBPrice(itemID)
    if price then return price end
    return self:GetAuctionPrice(itemID)
end

function DESource:GetAHDBPrice(itemID)
    if not AuctionDB then return nil end
    local houses = {"Alliance", "Horde", "Neutral"}
    for _, house in ipairs(houses) do
        local p = AuctionDB:LastPrice(itemID, house)
        if p and p[2] and p[2] > 0 then
            return p[2]
        end
    end
    return nil
end

function DESource:GetQualityName(quality)
    local uncommonQuality = Enum.ItemQuality.Good or Enum.ItemQuality.Uncommon
    if quality == uncommonQuality then
        return DESource:T("uncommon"), "|cFF1EFF00"
    elseif quality == Enum.ItemQuality.Rare then
        return DESource:T("rare"), "|cFF0070DD"
    elseif quality == Enum.ItemQuality.Epic then
        return DESource:T("epic"), "|cFFA335EE"
    end
    return tostring(quality), "|cFFFFFFFF"
end

function DESource:GetClassName(classID)
    if classID == Enum.ItemClass.Armor then
        return DESource:T("armor")
    elseif classID == Enum.ItemClass.Weapon then
        return DESource:T("weapon")
    end
    return tostring(classID)
end

-- === Reverse DE Table ===

function DESource:BuildReverseTable()
    if DESource.reverseTable ~= nil then return end
    if not Auctionator or not Auctionator.Constants or not Auctionator.Constants.DisenchantingProbability then
        return
    end
    DESource.reverseTable = {}
    local probTable = Auctionator.Constants.DisenchantingProbability
    for classID, qualityTable in pairs(probTable) do
        for quality, entries in pairs(qualityTable) do
            for _, entry in ipairs(entries) do
                local ilvlMin = entry[1]
                local ilvlMax = entry[2]
                for i = 3, #entry, 3 do
                    local chance = entry[i]
                    local quantity = entry[i + 1]
                    local matItemID = entry[i + 2]
                    if matItemID then
                        if not DESource.reverseTable[matItemID] then
                            DESource.reverseTable[matItemID] = {}
                        end
                        table.insert(DESource.reverseTable[matItemID], {
                            classID = classID,
                            quality = quality,
                            itemLevelMin = ilvlMin,
                            itemLevelMax = ilvlMax,
                            chance = chance,
                            quantity = quantity,
                        })
                    end
                end
            end
        end
    end
end

-- === Material list ===

function DESource:GetMaterialList()
    DESource:BuildReverseTable()
    if not DESource.reverseTable then return {} end
    local mats = {}
    local seen = {}
    for matItemID, sources in pairs(DESource.reverseTable) do
        if not seen[matItemID] then
            seen[matItemID] = true
            local name = DESource:GetItemName(matItemID)
            table.insert(mats, {
                itemID = matItemID,
                name = name,
                sourceCount = #sources,
            })
        end
    end
    table.sort(mats, function(a, b)
        return a.name:lower() < b.name:lower()
    end)
    return mats
end

-- === AH Search ===

local searchState = {
    running = false,
    currentSources = nil,
    currentIndex = 0,
    results = {},
    matItemID = nil,
    matPrice = nil,
}

local resultsFrame = CreateFrame("Frame")
resultsFrame:Hide()

-- Register AH event only when search starts (event may not exist at load time)
-- Use pcall to avoid errors if the event is not available
local function RegisterAHEvent()
    pcall(function()
        resultsFrame:RegisterEvent("AUCTION_ITEM_LIST_UPDATE")
    end)
end

resultsFrame:SetScript("OnEvent", function(self, event)
    if not searchState.running then return end
    local numItems = GetNumAuctionItems("list")
    for index = 1, numItems do
        local name, _, stackCount, _, _, _, _, minBid, _, buyoutPrice, _, _, _, quality, _ = GetAuctionItemInfo("list", index)
        local link = GetAuctionItemLink("list", index)
        if link then
            table.insert(searchState.results, {
                name = name,
                link = link,
                stackCount = stackCount,
                buyoutPrice = buyoutPrice,
                quality = quality,
            })
        end
    end
    local onLastPage = numItems < 50
    if onLastPage then
        searchState.currentIndex = searchState.currentIndex + 1
        if searchState.currentIndex <= #searchState.currentSources then
            DESource:StartNextSearch()
        else
            searchState.running = false
            self:Hide()
            DESource:DisplaySearchResults()
        end
    else
        DESource:StartNextSearchPage()
    end
end)

function DESource:StartNextSearch()
    local source = searchState.currentSources[searchState.currentIndex]
    if not source then return end
    searchState.currentPage = 0
    -- Use Auctionator's wrapper instead of raw QueryAuctionItems (which may be nil)
    if Auctionator and Auctionator.AH and Auctionator.AH.QueryAuctionItems then
        Auctionator.AH.QueryAuctionItems({
            searchString = "",
            minLevel = source.itemLevelMin,
            maxLevel = source.itemLevelMax,
            quality = source.quality,
            isExact = false,
            itemClassFilters = source.classID == Enum.ItemClass.Armor and {1, nil, nil} or {2, nil, nil},
        })
    else
        -- Fallback: try raw QueryAuctionItems
        if QueryAuctionItems then
            QueryAuctionItems("", source.itemLevelMin, source.itemLevelMax, 0, nil, source.quality, false, false,
                source.classID == Enum.ItemClass.Armor and {1, nil, nil} or {2, nil, nil})
        else
            DESource:Print("AH search not available")
            searchState.running = false
        end
    end
end

function DESource:StartNextSearchPage()
    local source = searchState.currentSources[searchState.currentIndex]
    if not source then return end
    local page = (searchState.currentPage or 0) + 1
    searchState.currentPage = page
    if Auctionator and Auctionator.AH and Auctionator.AH.QueryAuctionItems then
        Auctionator.AH.QueryAuctionItems({
            searchString = "",
            minLevel = source.itemLevelMin,
            maxLevel = source.itemLevelMax,
            quality = source.quality,
            isExact = false,
            itemClassFilters = source.classID == Enum.ItemClass.Armor and {1, nil, nil} or {2, nil, nil},
        })
    elseif QueryAuctionItems then
        QueryAuctionItems("", source.itemLevelMin, source.itemLevelMax, page, nil, source.quality, false, false,
            source.classID == Enum.ItemClass.Armor and {1, nil, nil} or {2, nil, nil})
    end
end

function DESource:SearchForMaterial(matItemID)
    DESource:BuildReverseTable()
    if not DESource.reverseTable or not DESource.reverseTable[matItemID] then
        return
    end
    -- Register AH event now (not at load time)
    RegisterAHEvent()
    searchState.running = true
    searchState.results = {}
    searchState.matItemID = matItemID
    searchState.matPrice = DESource:GetBestPrice(matItemID)
    searchState.currentSources = DESource.reverseTable[matItemID]
    searchState.currentIndex = 1
    resultsFrame:Show()
    DESource:StartNextSearch()
end

function DESource:DisplaySearchResults()
    local uiResults = {}
    for _, raw in ipairs(searchState.results) do
        local source = nil
        for _, src in ipairs(DESource.reverseTable[searchState.matItemID] or {}) do
            if raw.quality == src.quality then
                source = src
                break
            end
        end
        if source then
            local expectedValue = nil
            if searchState.matPrice then
                expectedValue = math.floor(source.chance * source.quantity * searchState.matPrice / 100)
            end
            local profit = nil
            if expectedValue and raw.buyoutPrice then
                profit = expectedValue - raw.buyoutPrice
            end
            table.insert(uiResults, {
                name = raw.name,
                link = raw.link,
                buyoutPrice = raw.buyoutPrice,
                stackCount = raw.stackCount,
                quality = raw.quality,
                chance = source.chance,
                quantity = source.quantity,
                matPrice = searchState.matPrice,
                expectedValue = expectedValue,
                profit = profit,
            })
        end
    end
    table.sort(uiResults, function(a, b)
        return (a.buyoutPrice or 0) < (b.buyoutPrice or 0)
    end)
    DESource.searchResults = uiResults
    if DESource.mainFrame and DESource.mainFrame:IsShown() then
        DESource:RefreshResults()
    end
    print("|cFF66CCFF[DESource]|r Search complete: " .. #uiResults .. " items found")
end

function DESource:SortResults(results, sortBy)
    if sortBy == "chance" then
        table.sort(results, function(a, b) return a.chance > b.chance end)
    elseif sortBy == "itemLevel" then
        table.sort(results, function(a, b) return a.itemLevel > b.itemLevel end)
    elseif sortBy == "matPrice" then
        table.sort(results, function(a, b) return (a.matPrice or 0) > (b.matPrice or 0) end)
    elseif sortBy == "profit" then
        table.sort(results, function(a, b)
            local aProfit = (a.expectedValue or 0) - (a.buyoutPrice or 0)
            local bProfit = (b.expectedValue or 0) - (b.buyoutPrice or 0)
            return aProfit > bProfit
        end)
    else
        table.sort(results, function(a, b) return (a.buyoutPrice or 0) < (b.buyoutPrice or 0) end)
    end
end

function DESource:BuyItem(itemIndex)
    if not itemIndex then return end
    local numItems = GetNumAuctionItems("list")
    for index = 1, numItems do
        local _, _, _, _, _, _, _, _, _, _, buyoutPrice, _ = GetAuctionItemInfo("list", index)
        local link = GetAuctionItemLink("list", index)
        if link and itemIndex.link and
           Auctionator.Search and Auctionator.Search.GetCleanItemLink and
           Auctionator.Search.GetCleanItemLink(link) == Auctionator.Search.GetCleanItemLink(itemIndex.link) then
            if buyoutPrice and buyoutPrice > 0 then
                PlaceAuctionBid("list", index, buyoutPrice)
                DESource:Print("Bought: " .. (itemIndex.name or "?") .. " for " .. DESource:FormatMoney(buyoutPrice))
            end
            return
        end
    end
    DESource:Print("Item not found in current listings: " .. (itemIndex.name or "?"))
end
