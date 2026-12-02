-- DESource - Core
-- Realtime AH search + buy using vanilla Blizzard API
-- QueryAuctionItems + PlaceAuctionBid (not C_AuctionHouse Retail API)
-- Results detected via OnUpdate poll (not RegisterEvent which crashes in Forever)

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

-- === Helpers ===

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

-- === AH Search (vanilla API) ===
-- Uses QueryAuctionItems + PlaceAuctionBid (vanilla Blizzard API)
-- Results detected via OnUpdate poll on GetNumAuctionItems

local searchState = {
    running = false,
    currentSources = nil,
    currentIndex = 0,
    currentPage = 0,
    results = {},
    matItemID = nil,
    matPrice = nil,
    lastSeenCount = 0,
}

-- Poll frame: detects AH results without RegisterEvent (crashes in Forever)
local pollFrame = CreateFrame("Frame")
pollFrame:Hide()
pollFrame:SetScript("OnUpdate", function(self, elapsed)
    if not searchState.running then return end
    -- Guard: vanilla AH functions may be nil if AH not ready
    if not GetNumAuctionItems then return end
    local numItems = GetNumAuctionItems("list")
    -- Timeout: if no results after 5s, stop
    searchState.timeout = (searchState.timeout or 0) + elapsed
    if searchState.timeout > 5 and #searchState.results == 0 then
        searchState.running = false
        self:Hide()
        DESource:DisplaySearchResults()
        return
    end
    if numItems > 0 then
        searchState.timeout = 0
        -- Collect new results
        for index = 1, numItems do
            local name, _, stackCount, _, _, _, _, minBid, _, buyoutPrice, _, _, _, quality, _ = GetAuctionItemInfo("list", index)
            local link = GetAuctionItemLink("list", index)
            if link and buyoutPrice and buyoutPrice > 0 then
                -- Avoid duplicates: check if we already have this link
                local exists = false
                for _, existing in ipairs(searchState.results) do
                    if existing.link == link and existing.buyoutPrice == buyoutPrice then
                        exists = true
                        break
                    end
                end
                if not exists then
                    table.insert(searchState.results, {
                        name = name,
                        link = link,
                        stackCount = stackCount,
                        buyoutPrice = buyoutPrice,
                        quality = quality,
                    })
                end
            end
        end

        -- Check if more pages
        if numItems < 50 then
            -- Last page of this source range
            searchState.currentIndex = searchState.currentIndex + 1
            if searchState.currentIndex <= #searchState.currentSources then
                DESource:StartNextSearch()
            else
                -- All source ranges searched
                searchState.running = false
                self:Hide()
                DESource:DisplaySearchResults()
            end
        else
            -- More pages, request next
            DESource:StartNextSearchPage()
        end
    end
end)

function DESource:StartNextSearch()
    local source = searchState.currentSources[searchState.currentIndex]
    if not source then return end
    searchState.currentPage = 0
    if not QueryAuctionItems then
        if C_Timer then
            C_Timer.After(0.5, function() DESource:StartNextSearch() end)
        else
            DESource:Print("AH not available")
            searchState.running = false
        end
        return
    end
    -- QueryAuctionItems (vanilla Blizzard API)
 -- searchString, minLevel, maxLevel, page, nil, quality, isExact, itemClassFilters
    local itemClassFilters = nil
    if source.classID == Enum.ItemClass.Armor then
        itemClassFilters = {Enum.ItemClass.Armor, nil, nil}
    elseif source.classID == Enum.ItemClass.Weapon then
        itemClassFilters = {Enum.ItemClass.Weapon, nil, nil}
    end
    QueryAuctionItems("", source.itemLevelMin, source.itemLevelMax, 0, nil, source.quality, false, false, itemClassFilters)
end

function DESource:StartNextSearchPage()
    local source = searchState.currentSources[searchState.currentIndex]
    if not source then return end
    local page = (searchState.currentPage or 0) + 1
    searchState.currentPage = page
    local itemClassFilters = nil
    if source.classID == Enum.ItemClass.Armor then
        itemClassFilters = {Enum.ItemClass.Armor, nil, nil}
    elseif source.classID == Enum.ItemClass.Weapon then
        itemClassFilters = {Enum.ItemClass.Weapon, nil, nil}
    end
    QueryAuctionItems("", source.itemLevelMin, source.itemLevelMax, page, nil, source.quality, false, false, itemClassFilters)
end

function DESource:SearchForMaterial(matItemID)
    DESource:BuildReverseTable()
    if not DESource.reverseTable or not DESource.reverseTable[matItemID] then
        return
    end
    searchState.running = true
    searchState.results = {}
    searchState.matItemID = matItemID
    searchState.matPrice = DESource:GetBestPrice(matItemID)
    searchState.currentSources = DESource.reverseTable[matItemID]
    searchState.currentIndex = 1
    searchState.currentPage = 0
    searchState.timeout = 0
    pollFrame:Show()
    print("|cFF66CCFF[DESource]|r Searching AH for " .. DESource:GetItemName(matItemID) .. "...")
    -- Delay first search to ensure AH is ready
    if C_Timer then
        C_Timer.After(0.5, function() DESource:StartNextSearch() end)
    else
        DESource:StartNextSearch()
    end
end

function DESource:DisplaySearchResults()
    local uiResults = {}
    for _, raw in ipairs(searchState.results) do
        -- Find matching source range for quality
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

-- Buy an item at auction (vanilla API: PlaceAuctionBid, not C_AuctionHouse.PlaceBid)
function DESource:BuyItem(itemData)
    if not itemData then return end
    local numItems = GetNumAuctionItems("list")
    for index = 1, numItems do
        local _, _, _, _, _, _, _, _, _, _, buyoutPrice, _ = GetAuctionItemInfo("list", index)
        local link = GetAuctionItemLink("list", index)
        if link and itemData.link and link == itemData.link then
            if buyoutPrice and buyoutPrice > 0 then
                PlaceAuctionBid("list", index, buyoutPrice)
                DESource:Print("Bought: " .. (itemData.name or "?") .. " for " .. DESource:FormatMoney(buyoutPrice))
            end
            return
        end
    end
    DESource:Print("Item not found: " .. (itemData.name or "?"))
end
