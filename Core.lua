-- DESource - Core
-- Event handling, DE index construction, data logic

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGOUT")
f:RegisterEvent("AUCTION_HOUSE_SHOW")

local scanListener = {}
scanListener.ReceiveEvent = function(self, eventName, ...)
    if eventName == Auctionator.AH.Events.ScanResultsUpdate then
        local results, gotAllResults = ...
        if gotAllResults then
            DESource:BuildItemIndex()
            if DESource.mainFrame and DESource.mainFrame:IsShown() then
                DESource:RefreshResults()
            end
        end
    end
end

f:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == "DESource" then
        DESource:InitDB()
        DESource:Print("v" .. DESource.version .. " " .. DESource:T("loaded"))
        if not DESource:IsAuctionatorLoaded() then
            DESource:Print(DESource:T("noAuctionator"))
        end
        if Auctionator and Auctionator.EventBus then
            Auctionator.EventBus:RegisterSource(scanListener, "DESourceScanListener")
            Auctionator.EventBus:Register(scanListener, {
                Auctionator.AH.Events.ScanResultsUpdate,
            })
        end
    elseif event == "AUCTION_HOUSE_SHOW" then
        DESource:BuildItemIndex()
    elseif event == "PLAYER_LOGOUT" then
        DESource:Save()
    end
end)

-- === Item Index ===
-- Process items in batches using OnUpdate (one batch per frame)
-- to avoid freezing the client.

function DESource:BuildItemIndex()
    if not DESource then return end
    if not DESource:IsAuctionatorLoaded() then return end
    local db = Auctionator.Database
    if not db then return end
    if db:GetItemCount() == 0 then return end

    if not DESource.itemIndex then
        DESource.itemIndex = {}
    end

    -- First call: collect all item IDs from price DB
    -- Items can be stored as numeric keys (simple items) or
    -- "gr:itemID:suffix" keys (gear with random suffixes)
    if not DESource.pendingQueue then
        DESource.pendingQueue = {}
        local seenIDs = {}
        for dbKey, _ in pairs(db.db) do
            local itemID = nil
            if dbKey:match("^%d+$") then
                -- Simple numeric key (item ID)
                itemID = tonumber(dbKey)
            else
                -- Gear key: "gr:itemID:suffix"
                local grMatch = dbKey:match("^gr:(%d+):")
                if grMatch then
                    itemID = tonumber(grMatch)
                end
            end
            if itemID and not DESource.itemIndex[itemID] and not seenIDs[itemID] then
                seenIDs[itemID] = true
                table.insert(DESource.pendingQueue, itemID)
            end
        end
        DESource:Debug("Queued " .. #DESource.pendingQueue .. " items")
        print("|cFF66CCFF[DESource]|r Queued " .. #DESource.pendingQueue .. " items for indexing")
    end

    -- Create OnUpdate frame for batch processing
    if not DESource.indexFrame then
        DESource.indexFrame = CreateFrame("Frame")
        DESource.indexFrame.elapsed = 0
        DESource.indexFrame:SetScript("OnUpdate", function(self, elapsed)
            self.elapsed = self.elapsed + elapsed
            if self.elapsed >= 0.1 then
                self.elapsed = 0
                local processed = 0
                -- Process up to 50 items per frame
                while #DESource.pendingQueue > 0 and processed < 20 do
                    local itemID = table.remove(DESource.pendingQueue, 1)
                    if itemID and not DESource.itemIndex[itemID] then
                        local name, link, quality, _, _, typeID, _, _, _ = C_Item.GetItemInfo(itemID)
                        if name and typeID then
                            DESource:TryIndexItem(itemID, name, link, quality, typeID)
                        else
                            local item = Item:CreateFromItemID(itemID)
                            if item and not item:IsItemEmpty() then
                                item:ContinueOnItemLoad(function()
                                    local n, l, q, _, _, t, _, _, _ = C_Item.GetItemInfo(itemID)
                                    if n and t then
                                        DESource:TryIndexItem(itemID, n, l, q, t)
                                    end
                                end)
                            else
                                DESource:Debug("Item " .. itemID .. " does not exist")
                            end
                        end
                    end
                    processed = processed + 1
                end
                -- Stop OnUpdate when queue is empty
                if #DESource.pendingQueue == 0 then
                    self:Hide()
                    DESource:Debug("Indexing complete")
                    if DESource and DESource.itemIndex then
                        local deCount = 0
                        for _, item in pairs(DESource.itemIndex) do
                            if item.classID == Enum.ItemClass.Armor or item.classID == Enum.ItemClass.Weapon then
                                deCount = deCount + 1
                            end
                        end
                        print("|cFF66CCFF[DESource]|r Indexing complete: " .. DESource:CountIndexed() .. " items (" .. deCount .. " disenchantable)")
                    else
                        print("|cFF66CCFF[DESource]|r Indexing complete but DESource not ready")
                    end
                    if DESource and DESource.mainFrame and DESource.mainFrame:IsShown() then
                        DESource:RefreshResults()
                    end
                end
            end
        end)
    end

    -- Start processing
    DESource.indexFrame:Show()
end

-- Index a single item if disenchantable
function DESource:TryIndexItem(itemID, name, link, quality, typeID)
    local uncommonQuality = Enum.ItemQuality.Good or Enum.ItemQuality.Uncommon
    local isDEable = (typeID == Enum.ItemClass.Armor or typeID == Enum.ItemClass.Weapon)
    isDEable = isDEable and (quality == uncommonQuality or quality == Enum.ItemQuality.Rare or quality == Enum.ItemQuality.Epic)
    if not isDEable then return end

    local itemLevel = 0
    if link then
        itemLevel = (C_Item.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo)(link) or 0
    end

    -- Get best price: check numeric key first, then all gr: keys for this item ID
    local price = Auctionator.Database:GetPrice(tostring(itemID))
    if not price then
        -- Check gear keys (gr:itemID:suffix) — find minimum price
        local db = Auctionator.Database.db
        local prefix = "gr:" .. itemID .. ":"
        for dbKey, _ in pairs(db) do
            if dbKey:find(prefix, 1) == 1 then
                local grPrice = Auctionator.Database:GetPrice(dbKey)
                if grPrice and (not price or grPrice < price) then
                    price = grPrice
                end
            end
        end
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

    -- Ensure material names are loaded (async if needed)
    DESource:LoadMaterialNames()

    -- Return a list built from whatever is available right now
    -- (names may be English fallback until async loads complete)
    if not DESource.matList then
        DESource.matList = {}
    end

    -- Build list synchronously from reverseTable
    -- Use English name from Auctionator if GetItemInfo not cached yet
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
    -- Sort alphabetically (most useful when prices are missing)
    table.sort(mats, function(a, b)
        return a.name:lower() < b.name:lower()
    end)
    return mats
end

-- Load material names progressively (GetItemInfo is async)
function DESource:LoadMaterialNames()
    DESource:BuildReverseTable()
    if not DESource.reverseTable then return end
    if not DESource.matList then DESource.matList = {} end
    if not DESource.matPending then DESource.matPending = {} end

    local BATCH = 100
    local processed = 0
    for matItemID, sources in pairs(DESource.reverseTable) do
        if not DESource.matList[matItemID] then
            local name = C_Item.GetItemInfo(matItemID)
            if name then
                DESource.matList[matItemID] = {
                    itemID = matItemID,
                    name = name,
                    sourceCount = #sources,
                }
            else
                -- Not cached, queue for async load
                if not DESource.matPending[matItemID] then
                    DESource.matPending[matItemID] = #sources
                    local item = Item:CreateFromItemID(matItemID)
                    if item and not item:IsItemEmpty() then
                        item:ContinueOnItemLoad(function()
                            local n = C_Item.GetItemInfo(matItemID)
                            if n then
                                DESource.matList[matItemID] = {
                                    itemID = matItemID,
                                    name = n,
                                    sourceCount = DESource.matPending[matItemID],
                                }
                                DESource.matPending[matItemID] = nil
                            end
                        end)
                    end
                end
            end
            processed = processed + 1
            if processed >= BATCH then break end
        end
    end

    -- If still pending, the async callbacks will update matList
    -- Build initial list from what we have
    for matItemID, sources in pairs(DESource.reverseTable) do
        if not DESource.matList[matItemID] then
            local name = DESource:GetItemName(matItemID)
            DESource.matList[matItemID] = {
                itemID = matItemID,
                name = name,
                sourceCount = #sources,
            }
        end
    end

    -- Sort by price descending
    table.sort(DESource.matList, function(a, b)
        local aPrice = DESource:GetBestPrice(a.itemID) or 0
        local bPrice = DESource:GetBestPrice(b.itemID) or 0
        return aPrice > bPrice
    end)
end

-- === Find items for a material ===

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
    local matPrice = DESource:GetBestPrice(matItemID)

    for _, source in ipairs(DESource.reverseTable[matItemID]) do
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

    -- Sort by item price ascending (cheapest first)
    table.sort(results, function(a, b)
        return (a.price or 0) < (b.price or 0)
    end)

    return results
end

-- === Helpers ===

-- Check if AHDB is available
function DESource:IsAHDBLoaded()
    return AuctionDB ~= nil
end

-- Get price from AHDB if available
function DESource:GetAHDBPrice(itemID)
    if not self:IsAHDBLoaded() then return nil end
    local houses = {"Alliance", "Horde", "Neutral"}
    for _, house in ipairs(houses) do
        local p = AuctionDB:LastPrice(itemID, house)
        if p and p[2] and p[2] > 0 then
            return p[2]
        end
    end
    return nil
end

-- Get best price: try AHDB first, then Auctionator
function DESource:GetBestPrice(itemID)
    local price = self:GetAHDBPrice(itemID)
    if price then return price end
    return self:GetAuctionPrice(itemID)
end

function DESource:CountMaterials()
    if not DESource.reverseTable then return 0 end
    local count = 0
    for _ in pairs(DESource.reverseTable) do
        count = count + 1
    end
    return count
end

function DESource:CountIndexed()
    if not DESource.itemIndex then return 0 end
    local count = 0
    for _ in pairs(DESource.itemIndex) do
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
    else -- "itemPrice" / default: cheapest first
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
