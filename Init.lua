-- DESource - Initialization
-- Namespace, saved variables, defaults, localization, Auctionator detection

DESource = DESource or {}
DESource.version = "0.2.0"

-- Default settings
DESource.defaults = {
    sortBy = "profit",      -- default sort: profit (DESC)
    selectedMaterial = nil,  -- last selected material itemID
    windowHeight = 500,
    windowWidth = 700,
}

-- In-memory state
DESource.db = nil
DESource.mainFrame = nil
DESource.reverseTable = nil  -- cached reverse DE table

-- === Localization ===

function DESource:T(key)
    local lang = self:GetCurrentLanguage()
    local L = self.L
    -- Support nested keys (sortBy.xxx)
    local parts = {}
    for part in string.gmatch(key, "[^.]+") do
        table.insert(parts, part)
    end
    local node = L[lang]
    for _, part in ipairs(parts) do
        if type(node) == "table" and node[part] then
            node = node[part]
        else
            break
        end
    end
    if type(node) == "string" then
        return node
    end
    -- Fallback to English
    node = L.enUS
    for _, part in ipairs(parts) do
        if type(node) == "table" and node[part] then
            node = node[part]
        else
            break
        end
    end
    if type(node) == "string" then
        return node
    end
    return key
end

function DESource:GetCurrentLanguage()
    if self.db and self.db.language then
        return self.db.language
    end
    local locale = GetLocale()
    if self.L[locale] then
        return locale
    end
    return "enUS"
end

-- Deep merge helper
local function mergeDefaults(saved, defaults)
    if type(saved) ~= "table" then saved = {} end
    if type(defaults) ~= "table" then return saved end
    for k, v in pairs(defaults) do
        if type(v) == "table" then
            saved[k] = mergeDefaults(saved[k], v)
        elseif saved[k] == nil then
            saved[k] = v
        end
    end
    return saved
end

function DESource:InitDB()
    DESourceDB = DESourceDB or {}
    self.db = mergeDefaults(DESourceDB, self.defaults)
end

function DESource:Save()
    if not self.db then return end
    DESourceDB = self.db
end

function DESource:Print(msg)
    print("|cFF66CCFF[" .. self:T("title") .. "]|r " .. tostring(msg))
end

function DESource:Debug(msg)
    -- print("|cFFFF6600[DES-DBG]|r " .. tostring(msg))
end

-- === Auctionator availability check ===

function DESource:IsAuctionatorLoaded()
    return Auctionator ~= nil and Auctionator.Database ~= nil
end

function DESource:IsAuctionatorReady()
    return self:IsAuctionatorLoaded() and Auctionator.Database:GetItemCount() > 0
end

-- Get auction price for an item ID via Auctionator API
function DESource:GetAuctionPrice(itemID)
    if not self:IsAuctionatorLoaded() then return nil end
    return Auctionator.API.v1.GetAuctionPriceByItemID("DESource", itemID)
end

-- Format money as gold/silver/copper string
function DESource:FormatMoney(copper)
    if copper == nil then return "---" end
    if copper == 0 then return "0" end
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local copperLeft = copper % 100
    local parts = {}
    if gold > 0 then
        table.insert(parts, "|cFFFFD700" .. gold .. "g|r")
    end
    if silver > 0 then
        table.insert(parts, "|cFFC0C0C0" .. silver .. "s|r")
    end
    if copperLeft > 0 then
        table.insert(parts, "|cFFB87333" .. copperLeft .. "c|r")
    end
    return table.concat(parts, " ")
end
