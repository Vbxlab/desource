-- DESource - UI
-- Tab in AH via Auctionator's tab system
-- Displays DE source ranges with material price, chance, and expected value.
-- No realtime AH search (not available in Forever).

local SCROLL_LINE_HEIGHT = 24
local MAX_LINES = 25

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

DESourceTabFrameMixin = {}

function DESourceTabFrameMixin:OnLoad()
    self.Title:SetText("|cFF66CCFF" .. DESource:T("title") .. "|r — " .. DESource:T("subtitle"))
    self.MatLabel:SetText(DESource:T("selectMaterial") .. ":")
    self.SortLabel:SetText(DESource:T("sort") .. ":")
    DESource.mainFrame = self

    self.ScrollFrame:SetScrollChild(self.ScrollFrame.Content)
    self.ScrollFrame.Content:SetSize(680,1)

    -- Column headers
    local function CreateHeader(text, x, width)
        local h = self:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        h:SetPoint("TOPLEFT", self, "TOPLEFT", x, -72)
        h:SetWidth(width)
        h:SetText(text)
        h:SetJustifyH("LEFT")
        return h
    end

    self.headers = {}
    self.headers.type     = CreateHeader(DESource:T("colItemClass"), 10, 80)
    self.headers.quality  = CreateHeader(DESource:T("colQuality"), 90, 80)
    self.headers.ilvl     = CreateHeader(DESource:T("colItemLevel"), 170, 60)
    self.headers.chance   = CreateHeader(DESource:T("colChance"), 230, 60)
    self.headers.quantity  = CreateHeader(DESource:T("colQuantity"), 290, 40)
    self.headers.matPrice = CreateHeader(DESource:T("colMatPrice"), 330, 90)
    self.headers.expected = CreateHeader(DESource:T("colProfit"), 420, 90)

    self.lines = {}
    for i = 1, MAX_LINES do
        local line = DESource:CreateResultLine(self.ScrollFrame.Content, i)
        line:SetPoint("TOPLEFT", self.ScrollFrame.Content, "TOPLEFT", 0, -((i -1) * SCROLL_LINE_HEIGHT))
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

-- === Register tab ===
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

-- === Result line ===
function DESource:CreateResultLine(parent, index)
    local line = CreateFrame("Frame", nil, parent)
    line:SetSize(680, SCROLL_LINE_HEIGHT)

    if index % 2 == 0 then
        line.bg = line:CreateTexture(nil, "BACKGROUND")
        line.bg:SetAllPoints()
        line.bg:SetColorTexture(0.15, 0.15, 0.15, 0.3)
    end

    local function CreateCell(x, width, justify)
        local cell = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        cell:SetPoint("TOPLEFT", line, "TOPLEFT", x, -2)
        cell:SetWidth(width)
        cell:SetJustifyH(justify or "LEFT")
        return cell
    end

    line.typeCell     = CreateCell(8, 80)
    line.qualityCell  = CreateCell(88, 80)
    line.ilvlCell     = CreateCell(168, 60, "CENTER")
    line.chanceCell   = CreateCell(228, 60, "CENTER")
    line.quantityCell  = CreateCell(288, 40, "CENTER")
    line.matPriceCell  = CreateCell(328, 90)
    line.expectedCell  = CreateCell(418, 90)

    line:Hide()
    return line
end

-- === Dropdowns ===
function DESource:PopulateMaterialDropdown()
    if not self.mainFrame or not self.mainFrame.MatDropdown then return end
    local mats = self:GetMaterialList()
    UIDropDownMenu_Initialize(self.mainFrame.MatDropdown, function(frame, level, menuList)
        local info = UIDropDownMenu_CreateInfo()
        info.func = function(button)
            self.db.selectedMaterial = button.value.itemID
            self:Save()
            UIDropDownMenu_SetText(self.mainFrame.MatDropdown, button.value.name)
            DESource:RefreshResults()
        end
        for _, mat in ipairs(mats) do
            info.text = mat.name .. " (" .. mat.sourceCount .. ")"
            info.value = mat
            UIDropDownMenu_AddButton(info)
        end
    end)
    UIDropDownMenu_SetWidth(self.mainFrame.MatDropdown, 200)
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
            DESource:RefreshResults()
        end
        for _, key in ipairs(sortOptions) do
            info.text = self:T("sortBy." .. key)
            info.value = key
            UIDropDownMenu_AddButton(info)
        end
    end)
    UIDropDownMenu_SetWidth(self.mainFrame.SortDropdown, 140)
    local currentSort = self.db.sortBy or "profit"
    UIDropDownMenu_SetText(self.mainFrame.SortDropdown, self:T("sortBy." .. currentSort))
end

-- === Results ===
function DESource:RefreshResults()
    if not self.mainFrame then return end

    local matID = self.db.selectedMaterial
    if not matID then
        self.mainFrame.Status:SetText(self:T("selectMaterial"))
        for _, line in ipairs(self.mainFrame.lines) do line:Hide() end
        return
    end

    local results = self:GetSourcesForMaterial(matID)
    if #results == 0 then
        if not DESource.reverseTable or not next(DESource.reverseTable) then
            self.mainFrame.Status:SetText(self:T("noAuctionator"))
        else
            self.mainFrame.Status:SetText(self:T("noResults"))
        end
        for _, line in ipairs(self.mainFrame.lines) do line:Hide() end
        return
    end

    local sortBy = self.db.sortBy or "profit"
    self:SortResults(results, sortBy)

    self.mainFrame.ScrollFrame.Content:SetHeight(#results * SCROLL_LINE_HEIGHT)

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
