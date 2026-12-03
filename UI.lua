-- DESource - UI
-- Tab in AH via Auctionator's tab system
-- Displays real items from Auctionator price DB filtered by DE source ranges.
-- Buy button uses PlaceAuctionBid (vanilla, may be nil — guarded).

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

    local function CreateHeader(text, x, width)
        local h = self:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        h:SetPoint("TOPLEFT", self, "TOPLEFT", x, -72)
        h:SetWidth(width)
        h:SetText(text)
        h:SetJustifyH("LEFT")
        return h
    end

    self.headers = {}
    self.headers.name     = CreateHeader(DESource:T("colItemName"), 10, 180)
    self.headers.ilvl     = CreateHeader(DESource:T("colItemLevel"), 190, 50)
    self.headers.price    = CreateHeader(DESource:T("colItemPrice"), 240, 90)
    self.headers.chance   = CreateHeader(DESource:T("colChance"), 330, 60)
    self.headers.quantity  = CreateHeader(DESource:T("colQuantity"), 390, 40)
    self.headers.copy      = CreateHeader("", 430, 60)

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
    DESource:BuildItemIndex()
    DESource:PopulateMaterialDropdown()
    DESource:PopulateSortDropdown()
    DESource:RefreshResults()
end

function DESourceTabFrameMixin:Refresh()
    DESource:RefreshResults()
end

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

function DESource:CreateResultLine(parent, index)
    local line = CreateFrame("Button", nil, parent)
    line:SetSize(680, SCROLL_LINE_HEIGHT)
    line:RegisterForClicks("AnyUp")

    if index % 2 == 0 then
        line.bg = line:CreateTexture(nil, "BACKGROUND")
        line.bg:SetAllPoints()
        line.bg:SetColorTexture(0.15, 0.15, 0.15, 0.3)
    end

    local highlight = line:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(0.3, 0.6, 1.0, 0.15)
    highlight:Hide()
    line:SetScript("OnEnter", function() highlight:Show() end)
    line:SetScript("OnLeave", function() highlight:Hide() end)

    local function CreateCell(x, width, justify)
        local cell = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        cell:SetPoint("TOPLEFT", line, "TOPLEFT", x, -2)
        cell:SetWidth(width)
        cell:SetJustifyH(justify or "LEFT")
        return cell
    end

    line.nameCell     = CreateCell(8, 200)
    line.ilvlCell     = CreateCell(200, 50, "CENTER")
    line.priceCell    = CreateCell(250, 90)
    line.chanceCell   = CreateCell(340, 60, "CENTER")
    line.quantityCell  = CreateCell(400, 40, "CENTER")
    line.copyBtn = CreateFrame("Button", nil, line)
    line.copyBtn:SetSize(60, 18)
    line.copyBtn:SetPoint("TOPLEFT", line, "TOPLEFT", 440, -3)
    line.copyBtn:SetNormalFontObject("GameFontNormalSmall")
    line.copyBtn:SetText(DESource:T("copy"))
    line.copyBtn:SetScript("OnClick", function()
        if line.itemData and line.itemData.name then
            local editBox = ChatFrame1EditBox
            if editBox then
                editBox:Insert(line.itemData.name)
                editBox:HighlightText()
                ChatFrame1:Show()
            end
        end
    end)

    line:SetScript("OnEnter", function(self)
        if line.itemData and line.itemData.link then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(line.itemData.link)
            GameTooltip:Show()
        end
    end)
    line:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    line:Hide()
    return line
end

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
    local sortOptions = {"itemPrice", "chance", "itemLevel"}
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
    local currentSort = self.db.sortBy or "itemPrice"
    UIDropDownMenu_SetText(self.mainFrame.SortDropdown, self:T("sortBy." .. currentSort))
end

function DESource:RefreshResults()
    if not self.mainFrame then return end

    local matID = self.db.selectedMaterial
    if not matID then
        self.mainFrame.Status:SetText(self:T("selectMaterial"))
        for _, line in ipairs(self.mainFrame.lines) do line:Hide() end
        return
    end

    -- If index is still building, show status
    if DESource.indexState and DESource.indexState.building then
        self.mainFrame.Status:SetText(DESource:T("indexing") .. "...")
        for _, line in ipairs(self.mainFrame.lines) do line:Hide() end
        return
    end

    local results = self:GetSourcesForMaterial(matID)
    if #results == 0 then
        if not DESource.reverseTable or not next(DESource.reverseTable) then
            self.mainFrame.Status:SetText(self:T("noAuctionator"))
        elseif not DESource.indexState.indexed or not next(DESource.indexState.indexed) then
            self.mainFrame.Status:SetText(DESource:T("indexing") .. "...")
        else
            self.mainFrame.Status:SetText(self:T("noResults"))
        end
        for _, line in ipairs(self.mainFrame.lines) do line:Hide() end
        return
    end

    local sortBy = self.db.sortBy or "itemPrice"
    self:SortResults(results, sortBy)
    self.mainFrame.ScrollFrame.Content:SetHeight(#results * SCROLL_LINE_HEIGHT)

    for i, line in ipairs(self.mainFrame.lines) do
        local result = results[i]
        if result then
            local _, qualityColor = self:GetQualityName(result.quality)
            line.nameCell:SetText(qualityColor .. (result.name or "?"))
            line.ilvlCell:SetText(tostring(result.itemLevel or "?"))
            line.priceCell:SetText(self:FormatMoney(result.price))
            line.chanceCell:SetText(string.format("%.1f%%", result.chance))
            line.quantityCell:SetText(tostring(result.quantity))
            line.itemData = result
            line.copyBtn:Show()
            line.copyBtn:SetScript("OnClick", function()
                DESource:ShowCopyPopup(result.name or "?")
            end)
            line:Show()
        else
            line:Hide()
        end
    end

    self.mainFrame.Status:SetText(#results .. " " .. self:T("results"))
end

-- Buy an item at auction (vanilla API: PlaceAuctionBid, guarded)
function DESource:BuyItem(itemData)
    if not itemData then return end
    if not PlaceAuctionBid then
        DESource:Print("Buy not available (PlaceAuctionBid nil)")
        return
    end
    local numItems = GetNumAuctionItems and GetNumAuctionItems("list") or 0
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

-- === Copy Popup ===
function DESource:ShowCopyPopup(itemName)
    if not itemName then return end

    local popup = CreateFrame("Frame", "DESourceCopyPopup", UIParent, "BasicFrameTemplateWithInset")
    popup:SetSize(300, 120)
    popup:SetPoint("CENTER")
    popup:SetMovable(true)
    popup:EnableMouse(true)
    popup:SetFrameStrata("DIALOG")

    -- Title
    popup.title = popup:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    popup.title:SetPoint("TOP", popup, "TOP", 0, -10)
    popup.title:SetText(DESource:T("copy"))

    -- Item name
    popup.nameText = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    popup.nameText:SetPoint("TOP", popup, "TOP", 0, -35)
    popup.nameText:SetText(itemName)

    -- Copy button
    popup.copyBtn = CreateFrame("Button", nil, popup, "UIPanelButtonTemplate")
    popup.copyBtn:SetSize(100, 22)
    popup.copyBtn:SetPoint("BOTTOMRIGHT", popup, "BOTTOM", -10, 10)
    popup.copyBtn:SetText(DESource:T("copy"))
    popup.copyBtn:SetScript("OnClick", function()
        -- Try C_Copy first (modern API), fallback to chat insert
        if C_Copy then
            C_Copy(itemName)
        else
            local editBox = ChatFrame1EditBox
            if editBox then
                editBox:Insert(itemName)
                editBox:HighlightText()
            end
        end
        popup:Hide()
    end)

    -- Close button
    popup.closeBtn = CreateFrame("Button", nil, popup, "UIPanelButtonTemplate")
    popup.closeBtn:SetSize(80, 22)
    popup.closeBtn:SetPoint("BOTTOMLEFT", popup, "BOTTOM", 10, 10)
    popup.closeBtn:SetText(CLOSE or "Close")
    popup.closeBtn:SetScript("OnClick", function()
        popup:Hide()
    end)

    popup:Show()
end
