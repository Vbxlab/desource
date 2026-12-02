-- DESource - Core
-- Event handling, DE index construction, data logic
--
-- The addon builds an index of disenchantable items by scanning
-- Auctionator's price database. For each item ID in the DB, we check
-- if it's disenchantable (Armor/Weapon, Uncommon+) and record its
-- class, quality, item level, and price. Then for a selected material,
-- we cross-reference with Auctionator's DisenchantingProbability table
-- to find which items can produce that material and at what chance.

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGOUT")
f:RegisterEvent("AUCTION_HOUSE_SHOW")

-- Listen to Auctionator's EventBus for scan completion
local scanListener = CreateFrame("Frame")
scanListener:Hide()

f:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == "DESource" then
        DESource:InitDB()
        DESource:Print("v" .. DESource.version .. " " .. DESource:T("loaded"))

        if not DESource:IsAuctionatorLoaded() then
            DESource:Print(DESource:T("noAuctionator"))
        end

        -- Register on Auctionator's EventBus to listen for scan completion
        if Auctionator and Auctionator.EventBus then
            Auctionator.EventBus:RegisterSource(scanListener, "DESourceScanListener")
            Auctionator.EventBus:Register(scanListener, {
                Auctionator.AH.Events.ScanResultsUpdate,
            })
            scanListener:SetScript("OnEvent", function(self, eventName, ...)
                if eventName == Auctionator.AH.Events.ScanResultsUpdate then
                    local results, gotAllResults = ...
                    if gotAllResults then
                        -- Scan is complete, build our index
                        DESource:BuildItemIndex()
                        -- Refresh UI if it's open
                        if DESource.mainFrame and DESource.mainFrame:IsShown() then
                            DESource:RefreshResults()
                        end
                    end
                end
            end)
        end

    elseif event == "AUCTION_HOUSE_SHOW" then
        -- Build/update index when AH opens
        DESource:BuildItemIndex()

    elseif event == "PLAYER_LOGOUT" then
        DESource:Save()
    end
end)

-- === Item Index ===
-- index[itemID] = { classID, quality, itemLevel, name, price, link }
-- Only contains disenchantable items (Armor/Weapon, Uncommon+)

function DESource:BuildItemIndex()
    if not DESource:IsAuctionatorLoaded() then return end

    local db = Auctionator.Database
    if not db then return end

    local count = db:GetItemCount()
    if count == 0 then
        DESource:Debug("Auctionator price DB is empty")
        return
    end

    local indexed = 0
    local scanned = 0

    for dbKey, priceData in pairs(db.db) do
        scanned = scanned + 1

        -- Only process pure numeric keys (item IDs)
        if dbKey:match("^%d+$") then
            local itemID = tonumber(dbKey)
            if itemID then
                -- Skip if already indexed
                if not (DESource.itemIndex and DESource.itemIndex[itemID]) then
                    -- Get item info (name, class, quality, link)
                    local name, link, quality, _, _, typeID, _, _, _ = C_Item.GetItemInfo(itemID)
                    if name then
                        -- Only index disenchantable items: Armor or Weapon, Uncommon+
                        local isDEable = (typeID == Enum.ItemClass.Armor or typeID == Enum.ItemClass.Weapon)
                        local uncommonQuality = Enum.ItemQuality.Good or Enum.ItemQuality.Uncommon
                        isDEable = isDEable and (quality == uncommonQuality or quality == Enum.ItemQuality.Rare or quality == Enum.ItemQuality.Epic)

                        if isDEable then
                            -- Get detailed item level
                            local itemLevel = 0
                            if link then
                                itemLevel = (C_Item.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo)(link) or 0
                            end

                            -- Get price from Auctionator
                            local price = db:GetPrice(dbKey)

                            -- Initialize index if needed
                            if not DESource.itemIndex then
                                DESource.itemIndex = {}
                            end

                            DESource.itemIndex[itemID] = {
                                itemID = itemID,
                                name = name,
                                link = link,
                                classID = typeID,
                                quality = quality,
                                itemLevel = itemLevel,
                                price = price,
                            }
                            indexed = indexed + 1
                        end
                    end
                end
            end
        end
    end

    DESource:Debug("Indexed " .. indexed .. " DE items out of " .. count .. " total in DB")
end

-- === Reverse DE Table ===
-- Map: materialItemID -> list of {classID, quality, ilvlMin, ilvlMax, chance, quantity}
-- Built from Auctionator.Constants.DisenchantingProbability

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

-- === Find items for a material ===
-- Cross-reference reverse DE table with our item index to find
-- actual items currently in the AH that can produce this material.

function DESource:GetItemsForMaterial(matItemID)
    DESource:BuildReverseTable()
    DESource:BuildItemIndex()

    if not DESource.reverseTable or not DESource.reverseTable[matItemID] then
        return {}
    end

    if not DESource.itemIndex then
        return {}
    end

    local results = {}
    local matPrice = DESource:GetAuctionPrice(matItemID)

    -- For each source range (class/quality/ilvl), find matching items in our index
    for _, source in ipairs(DESource.reverseTable[matItemID]) do
        -- Find all indexed items matching this source's class/quality/ilvl range
        for itemID, itemData in pairs(DESource.itemIndex) do
            if itemData.classID == source.classID and
               itemData.quality == source.quality and
               itemData.itemLevel >= source.itemLevelMin and
               itemData.itemLevel <= source.itemLevelMax then

                local chance = source.chance
                local quantity = source.quantity
                local expectedValue = nil
                if matPrice then
                    expectedValue = math.floor(chance * quantity * matPrice / 100)
                end

                table.insert(results, {
                    itemID = itemID,
                    name = itemData.name,
                    link = itemData.link,
                    classID = source.classID,
                    quality = source.quality,
                    itemLevel = itemData.itemLevel,
                    price = itemData.price,
                    chance = chance,
                    quantity = quantity,
                    matItemID = matItemID,
                    matPrice = matPrice,
                    expectedValue = expectedValue,
                })
            end
        end
    end

    -- Sort by profit (expected value minus item price), descending
    table.sort(results, function(a, b)
        local aProfit = (a.expectedValue or 0) - (a.price or 0)
        local bProfit = (b.expectedValue or 0) - (b.price or 0)
        return aProfit > bProfit
    end)

    return results
end

-- === Helpers ===

function DESource:CountMaterials()
    if not DESource.reverseTable then return 0 end
    local count = 0
    for _ in pairs(DESource.reverseTable) do
        count = count + 1
    end
    return count
end

function DESource:GetItemName(itemID)
    local name = C_Item.GetItemInfo(itemID)
    if name then return name end
    if Auctionator and Auctionator.Constants and Auctionator.Constants.DisenchantingItemName then
        name = Auctionator.Constants.DisenchantingItemName[itemID]
        if name then return name end
    end
    return "Item #" .. itemID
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

function DESource:SortResults(results, sortBy)
    if sortBy == "chance" then
        table.sort(results, function(a, b) return a.chance > b.chance end)
    elseif sortBy == "itemLevel" then
        table.sort(results, function(a, b) return a.itemLevel > b.itemLevel end)
    elseif sortBy == "matPrice" then
        table.sort(results, function(a, b) return (a.matPrice or 0) > (b.matPrice or 0) end)
    elseif sortBy == "profit" then
        table.sort(results, function(a, b)
            local aProfit = (a.expectedValue or 0) - (a.price or 0)
            local bProfit = (b.expectedValue or 0) - (b.price or 0)
            return aProfit > bProfit
        end)
    else -- "itemPrice" / default
        table.sort(results, function(a, b) return (a.price or 0) < (b.price or 0) end)
    end
end

-- Buy an item at auction
function DESource:BuyItem(itemIndex)
    if not itemIndex then return end

    local view = "list"
    local numItems = GetNumAuctionItems(view)

    for index = 1, numItems do
        local _, _, _, _, _, _, _, _, _, _, buyoutPrice, _ = GetAuctionItemInfo(view, index)
        local link = GetAuctionItemLink(view, index)

        if link and itemIndex.link and
           Auctionator.Search and Auctionator.Search.GetCleanItemLink and
           Auctionator.Search.GetCleanItemLink(link) == Auctionator.Search.GetCleanItemLink(itemIndex.link) then
            if buyoutPrice and buyoutPrice > 0 then
                PlaceAuctionBid(view, index, buyoutPrice)
                DESource:Print("Bought: " .. (itemIndex.name or "?") .. " for " .. DESource:FormatMoney(buyoutPrice))
            end
            return
        end
    end

    DESource:Print("Item not found in current listings: " .. (itemIndex.name or "?"))
end
