-- DESource - Core
-- Event handling, reverse DE table construction, data logic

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

        -- Build the reverse table once Auctionator constants are available
        DESource:BuildReverseTable()

    elseif event == "PLAYER_LOGOUT" then
        DESource:Save()
    end
end)

-- === Reverse DE Table ===
-- Invert Auctionator's DisenchantingProbability table to map:
--   materialItemID -> list of {classID, quality, itemLevelMin, itemLevelMax, chance, quantity}
--
-- Source structure (Auctionator.Constants.DisenchantingProbability):
--   [classID][quality] = array of entries
--   each entry: {itemLevelMin, itemLevelMax, chance%, quantity, matItemID, chance%, quantity, matItemID, ...}

function DESource:BuildReverseTable()
    if self.reverseTable ~= nil then return end
    if not Auctionator or not Auctionator.Constants or not Auctionator.Constants.DisenchantingProbability then
        self:Debug("Auctionator DE constants not available yet")
        return
    end

    self.reverseTable = {}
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
                        if not self.reverseTable[matItemID] then
                            self.reverseTable[matItemID] = {}
                        end
                        table.insert(self.reverseTable[matItemID], {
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

    self:Debug("Reverse table built with " .. self:CountMaterials() .. " materials")
end

function DESource:CountMaterials()
    if not self.reverseTable then return 0 end
    local count = 0
    for _ in pairs(self.reverseTable) do
        count = count + 1
    end
    return count
end

-- Get localized item name. Tries client API first (localized), falls back to Auctionator's English table.
function DESource:GetItemName(itemID)
    -- C_Item.GetItemInfo returns name as first value (localized to client language)
    local name = C_Item.GetItemInfo(itemID)
    if name then return name end

    -- Fallback: Auctionator's English name table
    if Auctionator and Auctionator.Constants and Auctionator.Constants.DisenchantingItemName then
        name = Auctionator.Constants.DisenchantingItemName[itemID]
        if name then return name end
    end

    return "Item #" .. itemID
end

-- Get sorted list of material itemIDs with localized names
function DESource:GetMaterialList()
    self:BuildReverseTable()
    if not self.reverseTable then return {} end

    local mats = {}
    local seen = {}
    for matItemID, sources in pairs(self.reverseTable) do
        if not seen[matItemID] then
            seen[matItemID] = true
            local name = self:GetItemName(matItemID)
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

-- Get sources for a specific material, enriched with price data
function DESource:GetSourcesForMaterial(matItemID)
    self:BuildReverseTable()
    if not self.reverseTable or not self.reverseTable[matItemID] then
        return {}
    end

    local results = {}
    local matPrice = self:GetAuctionPrice(matItemID)

    for _, source in ipairs(self.reverseTable[matItemID]) do
        local expectedValue = nil
        if matPrice then
            expectedValue = math.floor(source.chance * source.quantity * matPrice / 100)
        end

        table.insert(results, {
            classID = source.classID,
            quality = source.quality,
            itemLevelMin = source.itemLevelMin,
            itemLevelMax = source.itemLevelMax,
            chance = source.chance,
            quantity = source.quantity,
            matItemID = matItemID,
            matPrice = matPrice,
            expectedValue = expectedValue,
        })
    end

    table.sort(results, function(a, b)
        return (a.expectedValue or 0) > (b.expectedValue or 0)
    end)

    return results
end

-- Quality name mapping
function DESource:GetQualityName(quality)
    local uncommonQuality = Enum.ItemQuality.Good or Enum.ItemQuality.Uncommon
    if quality == uncommonQuality then
        return self:T("uncommon"), "|cFF1EFF00"
    elseif quality == Enum.ItemQuality.Rare then
        return self:T("rare"), "|cFF0070DD"
    elseif quality == Enum.ItemQuality.Epic then
        return self:T("epic"), "|cFFA335EE"
    end
    return tostring(quality), "|cFFFFFFFF"
end

-- Class name mapping
function DESource:GetClassName(classID)
    if classID == Enum.ItemClass.Armor then
        return self:T("armor")
    elseif classID == Enum.ItemClass.Weapon then
        return self:T("weapon")
    end
    return tostring(classID)
end

-- Build an Auctionator search string for a source
-- Returns a query string that can be used with Auctionator's shopping search
function DESource:GetSearchQuery(source)
    -- We need to search for items of a specific class, quality, and item level range
    -- Auctionator's search supports text queries, so we construct one
    -- that filters by quality color name and level range
    local className = self:GetClassName(source.classID)
    local qualityName = self:GetQualityName(source.quality)
    -- Build a search like: "Armor Uncommon 46-50" — Auctionator will match items
    -- The quality filter in Auctionator search handles quality names
    return className
end

-- Build Auctionator advanced search filters
-- Returns parameters for Auctionator.API.v1.MultiSearchAdvanced or similar
function DESource:GetSearchFilters(source)
    local className = self:GetClassName(source.classID)
    local qualityName, qualityColor = self:GetQualityName(source.quality)

    return {
        classID = source.classID,
        quality = source.quality,
        itemLevelMin = source.itemLevelMin,
        itemLevelMax = source.itemLevelMax,
        text = className,
    }
end

-- Sort results by selected criteria
function DESource:SortResults(results, sortBy)
    if sortBy == "chance" then
        table.sort(results, function(a, b) return a.chance > b.chance end)
    elseif sortBy == "itemLevel" then
        table.sort(results, function(a, b) return a.itemLevelMin > b.itemLevelMin end)
    elseif sortBy == "matPrice" then
        table.sort(results, function(a, b) return (a.matPrice or 0) > (b.matPrice or 0) end)
    else -- "profit" / default
        table.sort(results, function(a, b) return (a.expectedValue or 0) > (b.expectedValue or 0) end)
    end
end
