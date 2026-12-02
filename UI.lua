-- DESource - UI
-- Tab integrated into the Auction House via Auctionator's tab system
-- Pattern follows Collectionator: XML template + Lua mixin + Register call

local SCROLL_LINE_HEIGHT = 24
local MAX_LINES = 25

-- === Slash command ===
SLASH_DESOURCE1 = "/desource"
SLASH_DESOURCE2 = "/des"
SlashCmdList["DESOURCE"] = function()
    if AuctionFrame and AuctionFrame:IsShown() then
        if _G["AuctionatorTabs_DESource"] then
            _G["AuctionatorTabs_DESource"]:Click()
        end
    else
        DESource:Print("Open the Auction House to access DESource tab.")
    end
end

-- === Tab frame mixin ===

DESourceTabFrameMixin = {}

function DESourceTabFrameMixin:OnLoad()
    local self = self

    -- Set localized labels
    self.Title:SetText("|cFF66CCFF" .. DESource:T("title") .. "|r — " .. DESource:T("subtitle"))
    self.MatLabel:SetText(DESource:T("selectMaterial") .. ":")
    self.SortLabel:SetText(DESource:T("sort") .. ":")

    DESource.mainFrame = self
    DESource.tabFrame = self

    -- Setup scroll child
    self.ScrollFrame:SetScrollChild(self.ScrollFrame.Content)
    self.ScrollFrame.Content:SetSize(640, 1)

    -- Build column headers
    local function CreateHeader(text, x, width)
        local header = self:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        header:SetPoint("TOPLEFT", self, "TOPLEFT", x, -72)
        header:SetWidth(width)
        header:SetText(text)
        header:SetJustifyH("LEFT")
        return header
    end

    self.headers = {}
    self.headers.type     = CreateHeader(DESource:T("colItemClass"), 14, 80)
    self.headers.quality  = CreateHeader(DESource:T("colQuality"), 94, 80)
    self.headers.ilvl     = CreateHeader(DESource:T("colItemLevel"), 174, 60)
    self.headers.chance   = CreateHeader(DESource:T("colChance"), 234, 70)
    self.headers.quantity = CreateHeader(DESource:T("colQuantity"), 304, 50)
    self.headers.matPrice = CreateHeader(DESource:T("colMatPrice"), 354, 90)
    self.headers.expected = CreateHeader(DESource:T("colProfit"), 444, 80)
    self.headers.search   = CreateHeader(DESource:T("search"), 524, 80)

    -- Build result lines pool
    self.lines = {}
    for i = 1, MAX_LINES do
        local line = DESource:CreateResultLine(self.ScrollFrame.Content, i)
        line:SetPoint("TOPLEFT", self.ScrollFrame.Content, "TOPLEFT", 4, -((i - 1) * SCROLL_LINE_HEIGHT))
        self.lines[i] = line
    end

    DESource:PopulateMaterialDropdown()
    DESource:PopulateSortDropdown()
end

function DESourceTabFrameMixin:OnShow()
    DESource:PopulateMaterialDropdown()
    DESource:PopulateSortDropdown()
    DESource:RefreshResults()
end

function DESourceTabFrameMixin:Refresh()
    DESource:RefreshResults()
end

-- === Register tab with Auctionator ===

function DESource:RegisterAuctionatorTab()
    if Auctionator and Auctionator.Tabs and Auctionator.Tabs.Register then
        Auctionator.Tabs.Register({
            name = "DESource",
            textLabel = "DESource",
            tabTemplate = "DESourceTabFrameTemplate",
            tabHeader = "DESource",
            tabFrameName = "DESourceTabFrame",
            tabOrder = 10,
        })
        self:Debug("Registered DESource tab with Auctionator")
    else
        self:Print(self:T("noAuctionator"))
    end
end

DESource:RegisterAuctionatorTab()

-- === Result line creation ===

function DESource:CreateResultLine(parent, index)
    local line = CreateFrame("Button", nil, parent)
    line:SetSize(640, SCROLL_LINE_HEIGHT)
    line:RegisterForClicks("AnyUp")

    -- Alternate row background
    if index % 2 == 0 then
        line.bg = line:CreateTexture(nil, "BACKGROUND")
        line.bg:SetAllPoints()
        line.bg:SetColorTexture(0.15, 0.15, 0.15, 0.3)
    end

    -- Highlight on hover
    local highlight = line:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(0.3, 0.6, 1.0, 0.15)
    highlight:Hide()
    line:SetScript("OnEnter", function() highlight:Show() end)
    line:SetScript("OnLeave", function() highlight:Hide() end)

    -- Columns
    local function CreateCell(x, width, justify)
        local cell = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        cell:SetPoint("TOPLEFT", line, "TOPLEFT", x, -2)
        cell:SetWidth(width)
        cell:SetJustifyH(justify or "LEFT")
        return cell
    end

    line.typeCell     = CreateCell(10, 80)
    line.qualityCell  = CreateCell(90, 80)
    line.ilvlCell     = CreateCell(170, 60)
    line.chanceCell   = CreateCell(230, 70, "CENTER")
    line.quantityCell = CreateCell(300, 50, "CENTER")
    line.matPriceCell = CreateCell(350, 90)
    line.expectedCell = CreateCell(440, 80)

    -- Search button column
    line.searchBtn = CreateFrame("Button", nil, line)
    line.searchBtn:SetSize(70, 18)
    line.searchBtn:SetPoint("TOPLEFT", line, "TOPLEFT", 524, -3)
    line.searchBtn:SetNormalFontObject("GameFontNormalSmall")
    line.searchBtn:SetText(DESource:T("search"))
    line.searchBtn:SetScript("OnClick", function()
        if line.searchData then
            DESource:SearchForItems(line.searchData)
        end
    end)

    -- Tooltip on hover showing details
    line:SetScript("OnEnter", function(self)
        if line.tooltipData then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(line.tooltipData.title)
            for _, tipLine in ipairs(line.tooltipData.lines) do
                GameTooltip:AddLine(tipLine, 1,1,1)
            end
            GameTooltip:Show()
        end
    end)
    line:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    line:Hide()
    return line
end

-- === Dropdown population ===

function DESource:PopulateMaterialDropdown()
    if not self.mainFrame or not self.mainFrame.MatDropdown then return end

    local mats = self:GetMaterialList()

    UIDropDownMenu_Initialize(self.mainFrame.MatDropdown, function(frame, level, menuList)
        local info = UIDropDownMenu_CreateInfo()
        info.func = function(button)
            self.db.selectedMaterial = button.value.itemID
            self:Save()
            UIDropDownMenu_SetText(self.mainFrame.MatDropdown, button.value.name)
            self:RefreshResults()
        end
        for _, mat in ipairs(mats) do
            info.text = mat.name .. " (" .. mat.sourceCount .. ")"
            info.value = mat
            UIDropDownMenu_AddButton(info)
        end
    end)

    if self.db.selectedMaterial then
        for _, mat in ipairs(mats) do
            if mat.itemID == self.db.selectedMaterial then
                UIDropDownMenu_SetText(self.mainFrame.MatDropdown, mat.name)
                return
            end
        end
    end
    UIDropDownMenu_SetText(self.mainFrame.MatDropdown, self:T("selectMaterial"))
end

function DESource:PopulateSortDropdown()
    if not self.mainFrame or not self.mainFrame.SortDropdown then return end

    local sortOptions = {"profit", "chance", "itemLevel", "matPrice"}

    UIDropDownMenu_Initialize(self.mainFrame.SortDropdown, function(frame, level, menuList)
        local info = UIDropDownMenu_CreateInfo()
        info.func = function(button)
            self.db.sortBy = button.value
            self:Save()
            UIDropDownMenu_SetText(self.mainFrame.SortDropdown, self:T("sortBy." .. button.value))
            self:RefreshResults()
        end
        for _, key in ipairs(sortOptions) do
            info.text = self:T("sortBy." .. key)
            info.value = key
            UIDropDownMenu_AddButton(info)
        end
    end)

    local currentSort = self.db.sortBy or "profit"
    UIDropDownMenu_SetText(self.mainFrame.SortDropdown, self:T("sortBy." .. currentSort))
end

-- === Results display ===

function DESource:RefreshResults()
    if not self.mainFrame then return end

    local matID = self.db.selectedMaterial
    if not matID then
        self.mainFrame.Status:SetText(self:T("selectMaterial"))
        for _, line in ipairs(self.mainFrame.lines) do
            line:Hide()
        end
        return
    end

    local results = self:GetSourcesForMaterial(matID)
    local sortBy = self.db.sortBy or "profit"
    self:SortResults(results, sortBy)

    if #results == 0 then
        self.mainFrame.Status:SetText(self:T("noResults"))
        for _, line in ipairs(self.mainFrame.lines) do
            line:Hide()
        end
        return
    end

    local contentHeight = #results * SCROLL_LINE_HEIGHT
    self.mainFrame.ScrollFrame.Content:SetHeight(contentHeight)

    -- Get material name for tooltip
    local matName = self:GetItemName(matID)

    for i, line in ipairs(self.mainFrame.lines) do
        local result = results[i]
        if result then
            local typeName = self:GetClassName(result.classID)
            local qualityName, qualityColor = self:GetQualityName(result.quality)
            local ilvlRange = result.itemLevelMin .. "-" .. result.itemLevelMax

            line.typeCell:SetText(typeName)
            line.qualityCell:SetText(qualityColor .. qualityName .. "|r")
            line.ilvlCell:SetText(ilvlRange)
            line.chanceCell:SetText(string.format("%.1f%%", result.chance))
            line.quantityCell:SetText(tostring(result.quantity))
            line.matPriceCell:SetText(self:FormatMoney(result.matPrice))
            line.expectedCell:SetText(self:FormatMoney(result.expectedValue))

            -- Store search data for the click handler
            line.searchData = result

            -- Tooltip with detailed info
            line.tooltipData = {
                title = qualityColor .. qualityName .. "|r " .. typeName .. " (iLvl " .. ilvlRange .. ")",
                lines = {
                    string.format("%s: %.1f%% x%d", self:T("colChance"), result.chance, result.quantity),
                    matName .. " — " .. self:FormatMoney(result.matPrice),
                    self:T("colProfit") .. ": " .. self:FormatMoney(result.expectedValue),
                }
            }

            line.searchBtn:Show()
            line:Show()
        else
            line:Hide()
        end
    end

    if not self:IsAuctionatorReady() then
        self.mainFrame.Status:SetText(self:T("noAuctionData"))
    else
        self.mainFrame.Status:SetText(#results .. " " .. self:T("results"))
    end
end

-- === Search for items to buy ===
-- When user clicks the search button on a result line, we switch to
-- Auctionator's Shopping tab and run a search filtered by class/quality/ilvl.

function DESource:SearchForItems(source)
    -- Switch to Auctionator Shopping tab
    if _G["AuctionatorTabs_Shopping"] then
        _G["AuctionatorTabs_Shopping"]:Click()
    end

    -- Build a search query for Auctionator
    -- We search for the item class name; Auctionator's shopping search
    -- will show matching items that the user can browse and buy
    local className = self:GetClassName(source.classID)
    local qualityName, qualityColor = self:GetQualityName(source.quality)

    -- Use Auctionator's search if available
    -- Auctionator.API.v1.MultiSearch expects a callerID and search terms
    if Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.MultiSearch then
        -- Search for items matching the class and quality at the right level
        -- We use the quality name + class as search term
        local searchTerm = qualityName .. " " .. className
        Auctionator.API.v1.MultiSearch("DESource", { searchTerm })
    end

    -- Also set the search box text if we can find it
    if AuctionatorShoppingFrame and AuctionatorShoppingFrame.SearchBox then
        AuctionatorShoppingFrame.SearchBox:SetText(qualityName .. " " .. className)
        if AuctionatorShoppingFrame.SearchBox:GetScript("OnEnterPressed") then
            AuctionatorShoppingFrame.SearchBox:OnEnterPressed()
        end
    end
end
