-- DESource - Core
-- Price database approach: scan Auctionator's price DB, filter items by DE source ranges.
-- Uses C_Item.GetItemInfoInstant (sync) to get item class/quality/ilvl.
-- No QueryAuctionItems (nil in Forever), no GetItemInfo (async/never caches).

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

-- Build a minimal item link from an item ID for GetItemInfoInstant
function DESource:BuildItemLink(itemID)
    return "item:" .. itemID .. ":0:0:0:0:0:0:0:0:0"
end

-- Get item info synchronously via GetItemInfoInstant
-- Returns: itemID, name, quality, itemLevel, minLevel, classID, subClassID, ...
-- or nil if item not in cache (but caches it for next call)
function DESource:GetItemInfoSync(itemID)
    local link = self:BuildItemLink(itemID)
    if not C_Item.GetItemInfoInstant then return nil end
    local info = {C_Item.GetItemInfoInstant(link)}
    if #info == 0 then return nil end
    return info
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

-- === Item Index ===
-- Scan Auctionator price DB, filter disenchantable items by DE source ranges.
-- Uses GetItemInfoInstant (sync) for class/quality/ilvl.
-- Built progressively with OnUpdate batching.

local indexState = {
    building = false,
    pending = {},
    indexed = {},
}

local indexFrame = CreateFrame("Frame")
indexFrame:Hide()

indexFrame:SetScript("OnUpdate", function(self, elapsed)
    if not indexState.building then return end
    self.elapsed = (self.elapsed or 0) + elapsed
    if self.elapsed >= 0.05 then
        self.elapsed = 0
        local processed = 0
        while #indexState.pending > 0 and processed < 30 do
            local itemID = table.remove(indexState.pending, 1)
            if itemID and not indexState.indexed[itemID] then
                -- GetItemInfoInstant is sync — returns info or nil
                local info = DESource:GetItemInfoSync(itemID)
                if info and #info > 0 then
                    local classID = info[6]  -- Enum.ItemClass
                    local quality = info[3]   -- Enum.ItemQuality
                    local itemLevel = info[4] or 0
                    local name = info[2] or ("Item #" .. itemID)
                    -- Only index disenchantable items
                    local uncommonQuality = Enum.ItemQuality.Good or Enum.ItemQuality.Uncommon
                    local isDEable = (classID == Enum.ItemClass.Armor or classID == Enum.ItemClass.Weapon)
                    isDEable = isDEable and (quality == uncommonQuality or quality == Enum.ItemQuality.Rare or quality == Enum.ItemQuality.Epic)
                    if isDEable then
                        local price = DESource:GetBestPrice(itemID)
                        indexState.indexed[itemID] = {
                            itemID = itemID,
                            name = name,
                            classID = classID,
                            quality = quality,
                            itemLevel = itemLevel,
                            price = price,
                        }
                    end
                end
            end
            processed = processed + 1
        end
        if #indexState.pending == 0 then
            self:Hide()
            indexState.building = false
            DESource:Debug("Index complete: " .. DESource:CountIndexed() .. " items")
            print("|cFF66CCFF[DESource]|r Index complete: " .. DESource:CountIndexed() .. " items")
            if DESource.mainFrame and DESource.mainFrame:IsShown() then
                DESource:RefreshResults()
            end
        end
    end
end)

function DESource:CountIndexed()
    if not indexState.indexed then return 0 end
    local count = 0
    for _ in pairs(indexState.indexed) do
        count = count + 1
    end
    return count
end

function DESource:BuildItemIndex()
    if not DESource:IsAuctionatorLoaded() then return end
    local db = Auctionator.Database
    if not db then return end
    if db:GetItemCount() == 0 then return end

    -- Collect all item IDs from price DB (numeric keys and gr: keys)
    if not indexState.collected then
        indexState.collected = true
        indexState.pending = {}
        local seen = {}
        for dbKey, _ in pairs(db.db) do
            local itemID = nil
            if dbKey:match("^%d+$") then
                itemID = tonumber(dbKey)
            else
                local grMatch = dbKey:match("^gr:(%d+):")
                if grMatch then
                    itemID = tonumber(grMatch)
                end
            end
            if itemID and not seen[itemID] then
                seen[itemID] = true
                table.insert(indexState.pending, itemID)
            end
        end
        DESource:Debug("Collected " .. #indexState.pending .. " item IDs")
    end

    -- Start or resume indexing
    if #indexState.pending > 0 and not indexState.building then
        indexState.building = true
        indexFrame:Show()
    end
end

-- === Get items for a material ===
-- Cross-reference DE source ranges with item index.

function DESource:GetSourcesForMaterial(matItemID)
    DESource:BuildReverseTable()
    DESource:BuildItemIndex()

    if not DESource.reverseTable or not DESource.reverseTable[matItemID] then
        return {}
    end
    if not indexState.indexed then
        return {}
    end

    local results = {}
    local matPrice = DESource:GetBestPrice(matItemID)

    for _, source in ipairs(DESource.reverseTable[matItemID]) do
        for itemID, itemData in pairs(indexState.indexed) do
            if itemData.classID == source.classID and
               itemData.quality == source.quality and
               itemData.itemLevel >= source.itemLevelMin and
               itemData.itemLevel <= source.itemLevelMax then
                local expectedValue = nil
                if matPrice then
                    expectedValue = math.floor(source.chance * source.quantity * matPrice / 100)
                end
                table.insert(results, {
                    itemID = itemID,
                    name = itemData.name,
                    classID = source.classID,
                    quality = source.quality,
                    itemLevel = itemData.itemLevel,
                    price = itemData.price,
                    chance = source.chance,
                    quantity = source.quantity,
                    matItemID = matItemID,
                    matPrice = matPrice,
                    expectedValue = expectedValue,
                })
            end
        end
    end

    table.sort(results, function(a, b)
        return (a.price or 0) < (b.price or 0)
    end)

    return results
end

function DESource:SortResults(results, sortBy)
    if sortBy == "chance" then
        table.sort(results, function(a, b) return a.chance > b.chance end)
    elseif sortBy == "itemLevel" then
        table.sort(results, function(a, b) return a.itemLevel > b.itemLevel end)
    elseif sortBy == "matPrice" then
        table.sort(results, function(a, b) return (a.matPrice or 0) > (b.matPrice or 0) end)
    else
        table.sort(results, function(a, b) return (a.price or 0) < (b.price or 0) end)
    end
end
