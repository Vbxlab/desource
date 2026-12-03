-- DESource - Core
-- Price database approach: scan Auctionator price DB, filter by DE source ranges.
-- Uses GetItemInfo (async, works for cached items) with string class comparison.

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

-- GetItemInfo (async but works for cached items)
-- Forever returns 16 values: pos3=quality, pos4=itemLevel, pos6=itemClass (STRING)
-- Returns {quality, itemLevel, classString, name, link} or nil if not cached
function DESource:GetItemInfoSync(itemID)
    if not C_Item.GetItemInfo then return nil end
    local info = {C_Item.GetItemInfo(itemID)}
    if #info == 0 then return nil end
    local quality = info[3]
    local itemLevel = info[4]
    local classString = info[6]
    local name = info[1]
    local link = info[2]
    if not quality or not classString then return nil end
    return {quality = quality, itemLevel = itemLevel, classString = classString, name = name, link = link}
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

DESource.indexState = {
    building = false,
    pending = {},
    indexed = {},
}

local indexFrame = CreateFrame("Frame")
indexFrame:Hide()

indexFrame:SetScript("OnUpdate", function(self, elapsed)
    if not DESource.indexState.building then return end
    self.elapsed = (self.elapsed or 0) + elapsed
    if self.elapsed >= 0.05 then
        self.elapsed = 0
        local processed = 0
        while #DESource.indexState.pending > 0 and processed < 30 do
            local itemID = table.remove(DESource.indexState.pending, 1)
            if itemID and not DESource.indexState.indexed[itemID] then
                local info = DESource:GetItemInfoSync(itemID)
                if info and info.classString then
                    local classString = info.classString
                    local quality = info.quality
                    local itemLevel = info.itemLevel or 0
                    local isArmor = (classString == "Armure" or classString == "Armor")
                    local isWeapon = (classString == "Arme" or classString == "Weapon")
                    local isDEable = isArmor or isWeapon
                    if isDEable and quality then
                        local uncommonQuality = Enum.ItemQuality.Good or Enum.ItemQuality.Uncommon
                        if quality == uncommonQuality or quality == Enum.ItemQuality.Rare or quality == Enum.ItemQuality.Epic then
                            local classID = isArmor and Enum.ItemClass.Armor or Enum.ItemClass.Weapon
                            local price = DESource:GetBestPrice(itemID)
                            DESource.indexState.indexed[itemID] = {
                                itemID = itemID,
                                name = info.name,
                                link = info.link,
                                classID = classID,
                                quality = quality,
                                itemLevel = itemLevel,
                                price = price,
                            }
                        end
                    end
                end
            end
            processed = processed + 1
        end
        if #DESource.indexState.pending == 0 then
            self:Hide()
            DESource.indexState.building = false
            print("|cFF66CCFF[DESource]|r Index complete: " .. DESource:CountIndexed() .. " items")
            if DESource.mainFrame and DESource.mainFrame:IsShown() then
                DESource:RefreshResults()
            end
        end
    end
end)

function DESource:CountIndexed()
    if not DESource.indexState.indexed then return 0 end
    local count = 0
    for _ in pairs(DESource.indexState.indexed) do
        count = count + 1
    end
    return count
end

function DESource:BuildItemIndex()
    if not DESource:IsAuctionatorLoaded() then return end
    local db = Auctionator.Database
    if not db then return end
    if db:GetItemCount() == 0 then return end

    if not DESource.indexState.collected then
        DESource.indexState.collected = true
        DESource.indexState.pending = {}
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
                table.insert(DESource.indexState.pending, itemID)
            end
        end
    end

    if #DESource.indexState.pending > 0 and not DESource.indexState.building then
        DESource.indexState.building = true
        indexFrame:Show()
    end
end

-- === Get items for a material ===

function DESource:GetSourcesForMaterial(matItemID)
    DESource:BuildReverseTable()
    DESource:BuildItemIndex()

    if not DESource.reverseTable or not DESource.reverseTable[matItemID] then
        return {}
    end
    if not DESource.indexState.indexed then
        return {}
    end

    local results = {}
    local matPrice = DESource:GetBestPrice(matItemID)

    for _, source in ipairs(DESource.reverseTable[matItemID]) do
        for itemID, itemData in pairs(DESource.indexState.indexed) do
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
                    link = itemData.link,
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
