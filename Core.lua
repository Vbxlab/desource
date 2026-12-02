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
--
-- We build: DESource.reverseTable[matItemID] = array of {
--   classID, quality, itemLevelMin, itemLevelMax, chance, quantity
-- }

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
                -- entry format: {ilvlMin, ilvlMax, chance1, qty1, matID1, chance2, qty2, matID2, ...}
                local ilvlMin = entry[1]
                local ilvlMax = entry[2]
                -- Iterate over material groups (starting at index 3, groups of 3)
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

-- Count unique materials in reverse table
function DESource:CountMaterials()
    if not self.reverseTable then return 0 end
    local count = 0
    for _ in pairs(self.reverseTable) do
        count = count + 1
    end
    return count
end

-- Get sorted list of material itemIDs with names
function DESource:GetMaterialList()
    self:BuildReverseTable()
    if not self.reverseTable then return {} end

    local mats = {}
    local seen = {}
    for matItemID, sources in pairs(self.reverseTable) do
        if not seen[matItemID] then
            seen[matItemID] = true
            -- Get name from Auctionator's DisenchantingItemName or from item API
            local name = nil
            if Auctionator.Constants.DisenchantingItemName then
                name = Auctionator.Constants.DisenchantingItemName[matItemID]
            end
            if not name then
                -- Try C_Item.GetItemInfo (returns name as first value)
                name = C_Item.GetItemInfo(matItemID)
            end
            if not name then
                name = "Item #" .. matItemID
            end
            table.insert(mats, {
                itemID = matItemID,
                name = name,
                sourceCount = #sources,
            })
        end
    end

    -- Sort by name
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
        -- Calculate expected value per disenchant
        -- expectedMatValue = chance% * quantity * matPrice / 100
        local expectedValue = nil
        if matPrice then
            expectedValue = math.floor(source.chance * source.quantity * matPrice / 100)
        end

        -- For items, we can't know the exact item price without a specific item,
        -- but we can show the expected material value per DE attempt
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

    -- Sort by expected value (descending) by default
    table.sort(results, function(a, b)
        return (a.expectedValue or 0) > (b.expectedValue or 0)
    end)

    return results
end

-- Quality name mapping
function DESource:GetQualityName(quality)
    -- On vanilla/Forever, Enum.ItemQuality.Good may not exist; Uncommon is the green quality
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
