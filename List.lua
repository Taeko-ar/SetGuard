-- The /setguard window: unprotected bag items on the left, protected items on the right, > and < to move the selected
-- one, a text box to add items by name or ID, and the "type DELETE" option.

local _, ns = ...
local L = ns.L

local ROW = 22

local INSET = { bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 16,
  insets = { left = 4, right = 4, top = 4, bottom = 4 } }

-- Flat with TUF; without it, Blizzard's dialog border (the window, alpha < 1) or a tooltip border (the lists).
local function backdrop(f, alpha)
  if not ns.tuf then
    f:SetBackdrop(alpha < 1 and ns.DIALOG or INSET)
    if alpha == 1 then
      f:SetBackdropColor(0, 0, 0, 0.6)
      f:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    end
    return
  end
  f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
  f:SetBackdropColor(0.04, 0.04, 0.05, alpha)
  f:SetBackdropBorderColor(0.25, 0.25, 0.28, 1)
end

local f = CreateFrame("Frame", "SetGuardFrame", UIParent, "BackdropTemplate")
f:Hide()
f:SetSize(580, 470)
f:SetPoint("CENTER")
f:SetFrameStrata("HIGH")
f:SetToplevel(true)
f:SetMovable(true)
f:SetClampedToScreen(true)
f:EnableMouse(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", f.StartMoving)
f:SetScript("OnDragStop", f.StopMovingOrSizing)
backdrop(f, 0.95)
tinsert(UISpecialFrames, "SetGuardFrame") -- Esc closes it

local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOP", 0, ns.tuf and -8 or -14) -- below the dialog border
title:SetText("SetGuard")
-- Close: flat square with a thin X, like the window (Blizzard's close button without TUF)
local close = CreateFrame("Button", nil, f, ns.tuf and "BackdropTemplate" or "UIPanelCloseButton")
close:SetSize(ns.tuf and 20 or 24, ns.tuf and 20 or 24)
close:SetPoint("TOPRIGHT", -6, -6)
if ns.tuf then
  backdrop(close, 1)
  for _, angle in ipairs({ 45, -45 }) do
    local line = close:CreateTexture(nil, "ARTWORK")
    line:SetSize(14, 1.5)
    line:SetPoint("CENTER")
    line:SetColorTexture(0.9, 0.9, 0.9, 1)
    line:SetRotation(math.rad(angle))
  end
  close:SetHighlightTexture("Interface\\Buttons\\WHITE8x8")
  close:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.1)
end
close:SetScript("OnClick", function() f:Hide() end)

-- Rows -----------------------------------------------------------------------------------------------------------

local requested = {} -- item IDs whose data we asked for; once each, as some never load

local function itemName(entry)
  if entry.name then return entry.name end
  local name = entry.link and entry.link:match("%[(.-)%]") or C_Item.GetItemNameByID(entry.key)
  if not name and not requested[entry.key] then
    requested[entry.key] = true
    C_Item.RequestLoadItemDataByID(entry.key) -- ITEM_DATA_LOAD_RESULT redraws
  end
  return name or L["Item %s"]:format(entry.key)
end

local function drawRow(row, entry, selected)
  local id = type(entry.key) == "number" and entry.key
  row.icon:SetTexture(id and C_Item.GetItemIconByID(id) or 134400) -- question mark
  local note = entry.set or entry.name and L["by name"]
  row.text:SetText(entry.label .. (note and " |cff888888(" .. note .. ")|r" or ""))
  local color = id and ITEM_QUALITY_COLORS[C_Item.GetItemQualityByID(id) or 1]
  if color then row.text:SetTextColor(color.r, color.g, color.b) else row.text:SetTextColor(1, 1, 1) end
  row.mark:SetShown(selected)
end

local function showTooltip(row)
  local entry = row.entry
  if type(entry.key) ~= "number" then return end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  if entry.link then GameTooltip:SetHyperlink(entry.link) else GameTooltip:SetItemByID(entry.key) end
  GameTooltip:Show()
end

-- Scrolling list (mouse wheel). read() returns its entries; move(key) runs for the selected one. Returns
-- refresh(), and moveSelected() for the arrow button.
local refreshAll
local function newList(point, x, label, read, move)
  local box = CreateFrame("Frame", nil, f, "BackdropTemplate")
  box:SetSize(250, 340)
  box:SetPoint(point, x, -84)
  backdrop(box, 1)
  local head = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  head:SetPoint("BOTTOM", box, "TOP", 0, 4)
  head:SetText(label)
  local thumb = box:CreateTexture(nil, "OVERLAY")
  thumb:SetColorTexture(0.5, 0.5, 0.55, 0.8)
  thumb:SetWidth(3)

  local entries, rows, offset, selected = {}, {}, 0, nil
  local draw

  local function moveSelected()
    if not selected then return end
    local key = selected
    selected = nil
    move(key)
    refreshAll()
  end

  local function newRow(i)
    local row = CreateFrame("Button", nil, box)
    row:SetHeight(ROW)
    row:SetPoint("TOPLEFT", 2, -2 - (i - 1) * ROW)
    row:SetPoint("TOPRIGHT", -8, -2 - (i - 1) * ROW)
    row:SetHighlightTexture("Interface\\Buttons\\WHITE8x8")
    row:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.06)
    row.mark = row:CreateTexture(nil, "BACKGROUND")
    row.mark:SetAllPoints()
    row.mark:SetColorTexture(1, 0.82, 0, 0.25)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 2, 0)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.text:SetPoint("RIGHT", -2, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row:SetScript("OnClick", function(self)
      selected = self.entry.key
      draw()
    end)
    row:SetScript("OnDoubleClick", function(self)
      selected = self.entry.key
      moveSelected()
    end)
    row:SetScript("OnEnter", showTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
  end

  function draw()
    local n = math.floor((box:GetHeight() - 4) / ROW)
    local maxOffset = math.max(0, #entries - n)
    offset = math.max(0, math.min(offset, maxOffset))
    for i = 1, n do
      rows[i] = rows[i] or newRow(i)
      local entry = entries[i + offset]
      rows[i]:SetShown(entry ~= nil)
      if entry then
        rows[i].entry = entry
        drawRow(rows[i], entry, entry.key == selected)
      end
    end
    thumb:SetShown(maxOffset > 0)
    if maxOffset > 0 then
      local h = box:GetHeight() - 4
      local size = math.max(20, h * n / #entries)
      thumb:SetHeight(size)
      thumb:SetPoint("TOPRIGHT", -2, -2 - (h - size) * offset / maxOffset)
    end
  end

  box:EnableMouseWheel(true)
  box:SetScript("OnMouseWheel", function(_, delta)
    offset = offset - delta * 3
    draw()
  end)

  local function refresh()
    entries = read()
    local found = false
    for _, entry in ipairs(entries) do
      entry.label = itemName(entry)
      if entry.key == selected then found = true end
    end
    if not found then selected = nil end -- never move an item that's no longer in the list
    table.sort(entries, function(a, b)
      if a.label ~= b.label then return a.label < b.label end
      return tostring(a.key) < tostring(b.key)
    end)
    draw()
  end
  return refresh, moveSelected
end

local refreshBags, protect = newList("TOPLEFT", 14, L["In your bags"], ns.unprotected, ns.add)
local refreshProtected, unprotect = newList("TOPRIGHT", -14, L["Protected"], ns.protected, ns.remove)

function refreshAll()
  refreshProtected() -- first: it reads the equipment sets again
  refreshBags()
end

local function arrow(label, y, onClick)
  ns.button(f, label, 36, onClick):SetPoint("TOP", 0, y)
end
arrow(">", -170, protect)
arrow("<", -310, unprotect)

-- Text box and option --------------------------------------------------------------------------------------------

local input = ns.editBox(f)
input:SetHeight(22)
input:SetPoint("TOPLEFT", 14, -32)
input:SetPoint("TOPRIGHT", -14, -32)
input:SetFontObject(ChatFontNormal)
input:SetTextInsets(6, 6, 0, 0)
input:SetAutoFocus(false)
input:SetScript("OnEscapePressed", input.ClearFocus)
local hint = input:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
hint:SetPoint("LEFT", 6, 0)
hint:SetText(L["Type item names or IDs to protect, then press Enter. Separate them with ;"])
input:SetScript("OnTextChanged", function(self) hint:SetShown(self:GetText() == "") end)
input:SetScript("OnEnterPressed", function(self)
  local bad = ns.addText(self:GetText())
  self:SetText(table.concat(bad, "; ")) -- left there to fix
  if #bad > 0 then ns.msg(L["no item with this ID: "] .. table.concat(bad, ", ")) end
  refreshAll()
end)

local double = CreateFrame("CheckButton", nil, f, ns.tuf and "BackdropTemplate" or "UICheckButtonTemplate")
if ns.tuf then
  double:SetSize(16, 16)
  double:SetPoint("BOTTOMLEFT", 18, 16)
  ns.flat(double, 0)
  double:SetCheckedTexture("Interface\\Buttons\\WHITE8x8")
  double:GetCheckedTexture():SetVertexColor(1, 0.82, 0, 1)
  double:GetCheckedTexture():ClearAllPoints()
  double:GetCheckedTexture():SetPoint("TOPLEFT", 4, -4)
  double:GetCheckedTexture():SetPoint("BOTTOMRIGHT", -4, 4)
  double:SetHighlightTexture("Interface\\Buttons\\WHITE8x8")
  double:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)
else
  double:SetSize(24, 24)
  double:SetPoint("BOTTOMLEFT", 14, 12)
end
local doubleText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
doubleText:SetPoint("LEFT", double, "RIGHT", 8, 0)
doubleText:SetText(L["Double confirmation: also ask me to type \"%s\""]:format(DELETE_ITEM_CONFIRM_STRING))
double:SetScript("OnClick", function(self) SetGuardDB.double = self:GetChecked() and true or false end)

-- Many events can arrive at once, so it waits a moment and redraws once.
local pending = false
f:SetScript("OnEvent", function()
  if pending or not f:IsShown() then return end
  pending = true
  C_Timer.After(0.1, function()
    pending = false
    if f:IsShown() then refreshAll() end
  end)
end)
for _, e in ipairs({ "BAG_UPDATE_DELAYED", "EQUIPMENT_SETS_CHANGED", "ITEM_DATA_LOAD_RESULT" }) do f:RegisterEvent(e) end

SLASH_SETGUARD1 = "/setguard"
SlashCmdList.SETGUARD = function(msg)
  msg = msg and strtrim(msg):lower()
  if msg == "check" then return ns.check() end  if f:IsShown() then return f:Hide() end
  double:SetChecked(SetGuardDB.double ~= false)
  f:Show()
  refreshAll()
end

-- Minimap button: click opens the window, drag moves it around the minimap (the angle is saved per character)
local mini = CreateFrame("Button", "SetGuardMinimapButton", Minimap)
mini:SetSize(31, 31)
mini:SetFrameStrata("MEDIUM")
mini:SetFrameLevel(8)
mini:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
local bg = mini:CreateTexture(nil, "BACKGROUND")
bg:SetSize(20, 20)
bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
bg:SetPoint("TOPLEFT", 7, -5)
local icon = mini:CreateTexture(nil, "ARTWORK")
icon:SetSize(17, 17)
icon:SetTexture("Interface\\Icons\\INV_Shield_06")
icon:SetPoint("TOPLEFT", 7, -6)
local border = mini:CreateTexture(nil, "OVERLAY")
border:SetSize(53, 53)
border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
border:SetPoint("TOPLEFT")

local function place()
  local angle = math.rad(SetGuardDB.minimap or 200)
  local r = Minimap:GetWidth() / 2 + 10
  mini:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end
mini:RegisterEvent("PLAYER_LOGIN") -- the saved angle is there by now
mini:SetScript("OnEvent", place)
mini:RegisterForClicks("LeftButtonUp")
mini:RegisterForDrag("LeftButton")
mini:SetScript("OnClick", function() SlashCmdList.SETGUARD() end)
mini:SetScript("OnDragStart", function(self)
  self:SetScript("OnUpdate", function()
    local mx, my = Minimap:GetCenter()
    local x, y = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    SetGuardDB.minimap = math.deg(math.atan2(y / scale - my, x / scale - mx))
    place()
  end)
end)
mini:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
mini:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  GameTooltip:SetText("SetGuard")
  GameTooltip:AddLine(L["Click: open the list. Drag: move this button."], 1, 1, 1)
  GameTooltip:Show()
end)
mini:SetScript("OnLeave", function() GameTooltip:Hide() end)
