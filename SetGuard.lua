-- Asks before a protected item is sold, traded, disenchanted or deleted: items from equipment sets, plus the player's own list (List.lua).
-- Items are matched by item ID or name, so every copy asks.
-- Blizzard's and Bagnon's code isn't changed or replaced (no taint): frames of ours catch the clicks first.
--   Sell, right-click: an invisible button over the bag item under the mouse takes only the right-click.
--   Sell, drop: while a protected item is on the cursor, an invisible button covers the merchant window.
--   Delete: the game's own delete dialog turns invisible (alpha 0) under our question, and a frame of ours takes its
--     clicks; Continue shows it again, so the game still does the delete.
--   Trade: an invisible button over the Trade button, while a protected item is in the trade.
--   Disenchant: while Disenchant waits for its item, an invisible button over the protected bag or worn item under the
--     mouse; also over other addons' disenchant buttons. Addons can't pick a spell's target, so Accept only takes the
--     button away: the player clicks again. Macros and keys can't be caught: a warning when the cast starts.
-- Not covered: items other addons sell or delete by themselves.

local _, ns = ...
local L = ns.L

-- Saved per character (the saved table replaces this one after the files load).
--   items: [item ID] = true (added) or false (in a set, but taken off the list); [lower case name] = name as typed
--   double: also type DELETE; on unless it's false (nil: never changed)
SetGuardDB = { items = {} }

local function typedDelete(box)
  return strupper(strtrim(box:GetText() or "")) == strupper(DELETE_ITEM_CONFIRM_STRING)
end

-- Look: flat and dark, thin border, like TUF (List.lua uses these too) ----------------------------------------------
-- Only when TUF will load (installed and enabled); otherwise Blizzard's templates and borders. TUF may load after
-- SetGuard, so this asks the addon list, not IsAddOnLoaded.

local WHITE = "Interface\\Buttons\\WHITE8x8"
local tufFound, _, _, _, tufLoadable = pcall((C_AddOns or _G).GetAddOnInfo, "TUF")
ns.tuf = tufFound and tufLoadable and true or false
ns.DIALOG = { bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
  edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 32,
  insets = { left = 11, right = 12, top = 12, bottom = 11 } }

function ns.flat(f, r)
  f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
  f:SetBackdropColor(r, r, r + 0.01, 1)
  f:SetBackdropBorderColor(0.3, 0.3, 0.33, 1)
end

-- Single-line text box: flat with TUF, Blizzard's input box without it.
function ns.editBox(parent)
  local e = CreateFrame("EditBox", nil, parent, ns.tuf and "BackdropTemplate" or "InputBoxTemplate")
  if ns.tuf then ns.flat(e, 0) end
  return e
end

function ns.button(parent, label, width, onClick)
  if not ns.tuf then
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(label)
    b:SetScript("OnClick", function() onClick() end)
    return b
  end
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(width, 22)
  ns.flat(b, 0.12)
  b:SetNormalFontObject(GameFontHighlight)
  b:SetDisabledFontObject(GameFontDisable)
  b:SetHighlightTexture(WHITE)
  b:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)
  b:SetText(label)
  b:SetScript("OnClick", function() onClick() end)
  return b
end

-- Our dialogs: text, a box to type DELETE in, OK and Cancel
local function newDialog(name, okLabel, onOK, onCancel)
  local d = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
  d:Hide()
  d:SetFrameStrata("FULLSCREEN_DIALOG")
  d:SetToplevel(true)
  d:EnableMouse(true)
  d:SetWidth(340)
  if ns.tuf then ns.flat(d, 0.04) else d:SetBackdrop(ns.DIALOG) end
  d.text = d:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  d.box = ns.editBox(d)
  d.box:SetSize(130, 22)
  d.box:SetFontObject(ChatFontNormal)
  d.box:SetTextInsets(6, 6, 0, 0)
  d.box:SetJustifyH("CENTER")
  d.box:SetPoint("TOP", d.text, "BOTTOM", 0, -12)
  d.box:SetAutoFocus(false)
  d.box:SetMaxLetters(32)
  d.ok = ns.button(d, okLabel, 110, onOK)
  d.cancel = ns.button(d, CANCEL, 110, onCancel)
  d.box:SetScript("OnTextChanged", function(self) d.ok:SetEnabled(not d.typing or typedDelete(self)) end)
  d.box:SetScript("OnEnterPressed", onOK)
  d.box:SetScript("OnEscapePressed", onCancel)
  return d
end

-- Shows text; typing: also the box, and OK waits for DELETE. Text and buttons go in the middle, close together.
-- minHeight: the delete question covers the game's dialog, so it's at least as tall.
local function layout(d, text, typing, minHeight)
  d.typing = typing
  d.text:SetText(text)
  d.box:SetText("")
  d.box:SetShown(typing)
  if typing then d.box:SetFocus() end
  d.ok:SetEnabled(not typing)
  local below = typing and 46 or 14 -- from the text to the buttons
  local block = d.text:GetStringHeight() + below + 22
  local height = math.max(minHeight or 0, block + 24)
  d:SetHeight(height)
  local top = -(height - block) / 2
  d.text:ClearAllPoints()
  d.text:SetPoint("TOPLEFT", 12, top)
  d.text:SetPoint("TOPRIGHT", -12, top)
  d.ok:ClearAllPoints()
  d.ok:SetPoint("TOPRIGHT", d.text, "BOTTOM", -4, -below)
  d.cancel:ClearAllPoints()
  d.cancel:SetPoint("TOPLEFT", d.text, "BOTTOM", 4, -below)
end

local confirmDialog, pending -- made with the delete question, below; pending: { what, run, failed } of the open one

local sets -- item ID -> names of its sets ("Heal, Tank"); nil: read again

local function setsWith(itemID)
  if not sets then
    sets = {}
    for _, id in ipairs(C_EquipmentSet.GetEquipmentSetIDs() or {}) do
      local name = C_EquipmentSet.GetEquipmentSetInfo(id)
      local ignored = C_EquipmentSet.GetIgnoredSlots(id) or {}
      local seen = {} -- the same ring twice: one name
      for invSlot, item in pairs(C_EquipmentSet.GetItemIDs(id) or {}) do
        if not ignored[invSlot] and not seen[item] then
          seen[item] = true
          sets[item] = sets[item] and sets[item] .. ", " .. name or name
        end
      end
    end
  end
  return sets[itemID]
end

-- Why an item is protected (goes after its link in the question); nil if it isn't. link: also match its full name
-- ("... of the Bear"). A name on the list wins over a set item taken off it.
local function reason(itemID, link)
  if not itemID then return end
  local items = SetGuardDB.items
  local base, full = C_Item.GetItemNameByID(itemID), link and link:match("%[(.-)%]")
  local named = base and items[base:lower()] or full and items[full:lower()]
  if items[itemID] == false and not named then return end
  local names = setsWith(itemID)
  if names then return L["is in your equipment set: |cffffd100%s|r"]:format(names) end
  if named or items[itemID] then return L["is on your SetGuard list"] end
end

-- The list (List.lua shows it) -----------------------------------------------------------------------------------

function ns.add(itemID)
  if setsWith(itemID) then
    SetGuardDB.items[itemID] = nil -- its set protects it
  else
    SetGuardDB.items[itemID] = true
  end
end

-- Item names or IDs, separated by ";" (names can have commas). Returns the IDs that don't exist.
function ns.addText(text)
  local bad = {}
  for part in text:gmatch("[^;]+") do
    part = strtrim(part)
    if part:match("^%d+$") then
      local id = #part < 10 and tonumber(part)
      if id and C_Item.DoesItemExistByID(id) then ns.add(id) else bad[#bad + 1] = part end
    elseif part ~= "" then
      SetGuardDB.items[part:lower()] = part
    end
  end
  return bad
end

-- key: item ID or lower case name
function ns.remove(key)
  local items = SetGuardDB.items
  local name = type(key) == "number" and C_Item.GetItemNameByID(key)
  if name then items[name:lower()] = nil end -- or its name would still protect it
  if setsWith(key) then
    items[key] = false
  else
    items[key] = nil
  end
end

-- Everything protected: { key, set = names of its sets, name = as typed }
function ns.protected()
  sets = nil
  setsWith() -- reads them
  local list = {}
  for id, names in pairs(sets) do
    if reason(id) then list[#list + 1] = { key = id, set = names } end
  end
  for key, value in pairs(SetGuardDB.items) do
    if value and not sets[key] then list[#list + 1] = { key = key, name = type(key) == "string" and value or nil } end
  end
  return list
end

-- Items in the bags that aren't protected, each once: { key, link }
function ns.unprotected()
  local list, seen = {}, {}
  for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS do
    for slot = 1, C_Container.GetContainerNumSlots(bag) do
      local id, link = C_Container.GetContainerItemID(bag, slot), C_Container.GetContainerItemLink(bag, slot)
      if id and not seen[id] and not reason(id, link) then
        seen[id] = true
        list[#list + 1] = { key = id, link = link }
      end
    end
  end
  return list
end

-- The game already asks before taking back an item that can be refunded (ContainerFrame_GetExtendedPriceString).
local function refundable(bag, slot, worn)
  local info = C_Container.GetContainerItemPurchaseInfo(bag, slot, worn)
  -- fields can be missing on this client: a missing one counts as 0, never as "refundable"
  return info and (info.refundSeconds or 0) > 0
    and ((info.itemCount or 0) > 0 or (info.money or 0) > 0 or (info.currencyCount or 0) > 0)
end

-- Sell -----------------------------------------------------------------------------------------------------------

function ns.msg(text)
  DEFAULT_CHAT_FRAME:AddMessage("|cff33ccffSetGuard|r: " .. text) -- print() shows nothing on this client
end

-- question: the first dialog's text; what: "sell [item]", for the "type DELETE" step; run() returns true if done
local function confirm(question, what, run, failed)
  pending = { what = what, run = run, failed = failed }
  layout(confirmDialog, question, false)
  confirmDialog:Show()
end

local function askSell(link, why, run)
  confirm(L["%s %s\n\nSell it?"]:format(link, why), L["sell %s"]:format(link), function() return MerchantFrame:IsShown() and run() end,
    L["not sold: the item moved, or the merchant's own tab isn't open."])
end

-- Why it's protected and item info for a bag slot that a right-click would sell; nil if there's nothing to ask.
local function sellable(bag, slot)
  local why = reason(C_Container.GetContainerItemID(bag, slot), C_Container.GetContainerItemLink(bag, slot))
  local info = why and C_Container.GetContainerItemInfo(bag, slot)
  if info and not info.isLocked and not info.hasNoValue and not refundable(bag, slot, false) then return why, info end
end

local over = {} -- cover -> the bag item button it's on

local cover = CreateFrame("Button", nil, UIParent)
cover:Hide()
cover:EnableMouse(true)
cover:RegisterForClicks("RightButtonUp")
cover:SetPassThroughButtons("LeftButton", "MiddleButton", "Button4", "Button5")
cover:SetPropagateMouseMotion(true) -- the item's tooltip and highlight still work
cover:SetScript("OnClick", function()
  local bag, slot = over[cover]:GetBagID(), over[cover]:GetID()
  local why, info = sellable(bag, slot)
  if not why then return end
  local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
  local guid = C_Item.GetItemGUID(loc)
  askSell(info.hyperlink, why, function()
    -- never without these checks: away from a merchant, UseContainerItem equips the item
    if MerchantFrame.selectedTab == 2 or not C_Item.DoesItemExist(loc) or C_Item.GetItemGUID(loc) ~= guid then return end
    C_Container.UseContainerItem(bag, slot)
    return true
  end)
end)

-- Blizzard's bag item button or one made from it (Bagnon), showing this character's bags (not Bagnon's saved data)
local function isBagItem(f)
  if f:IsForbidden() or not f.IsReadable or f.IsReadable ~= ContainerFrameItemButtonMixin.IsReadable then return end
  if f.IsCached and f:IsCached() then return end
  local bag = f:GetBagID()
  return bag and bag >= 0 and bag <= NUM_TOTAL_EQUIPPED_BAG_SLOTS
end

local function needsCover(f)
  return MerchantFrame.selectedTab ~= 2 and not IsModifiedClick() and isBagItem(f) and f:IsVisible()
    and sellable(f:GetBagID(), f:GetID())
end

-- Puts cover c over the bag item button under the mouse, if needs(button); hides it if there's none.
local function updateCover(c, needs, level)
  if over[c] and over[c]:IsMouseOver() and needs(over[c]) then return end
  over[c] = nil
  for _, f in ipairs(GetMouseFoci()) do
    if needs(f) then
      over[c] = f
      -- a child of the button: stays over it when Bagnon raises its window (a level of our own ended up under it)
      c:SetParent(f)
      c:ClearAllPoints()
      c:SetAllPoints(f)
      c:SetFrameLevel(f:GetFrameLevel() + level)
      break
    end
  end
  c:SetShown(over[c] ~= nil)
end

local watcher -- runs only at a merchant (made below)

-- /setguard check, with the mouse over a bag item at a merchant: why the right-click is (not) caught
function ns.check()
  local target = over[cover]
  local function t(v) return tostring(v) end -- also for no value at all
  ns.msg(("merchant %s, tab %s, modifier %s, watcher %s, cover %s on %s"):format(t(MerchantFrame:IsShown()),
    t(MerchantFrame.selectedTab), t(IsModifiedClick()), t(watcher:IsShown()), t(cover:IsShown()),
    t(target and target:GetDebugName())))
  ns.msg(("cover: mouse over %s, mouse on %s, level %s %s, item level %s %s"):format(t(cover:IsMouseOver()),
    t(cover:IsMouseEnabled()), t(cover:GetFrameStrata()), t(cover:GetFrameLevel()),
    t(target and target:GetFrameStrata()), t(target and target:GetFrameLevel())))
  for _, f in ipairs(GetMouseFoci and GetMouseFoci() or {}) do
    local line = t(f:GetDebugName()) .. ": " .. (f == cover and "SetGuard's cover" or "")
    if f ~= cover and not f:IsForbidden() then
      line = line .. ("IsReadable %s, Blizzard's %s, cached %s"):format(t(f.IsReadable ~= nil),
        t(f.IsReadable ~= nil and f.IsReadable == ContainerFrameItemButtonMixin.IsReadable), t(f.IsCached and f:IsCached()))
      local bag, slot = f.GetBagID and f:GetBagID(), f:GetID()
      line = line .. (", bag %s slot %s"):format(t(bag), t(slot))
      if bag then
        local id = C_Container.GetContainerItemID(bag, slot)
        local info = C_Container.GetContainerItemInfo(bag, slot) or {}
        local ok, refund = pcall(refundable, bag, slot, false)
        line = line .. (", item %s, why %s, locked %s, no value %s, refundable %s, sellable %s"):format(t(id),
          t(reason(id, C_Container.GetContainerItemLink(bag, slot))), t(info.isLocked), t(info.hasNoValue),
          ok and t(refund) or "error " .. t(refund), t(ok and sellable(bag, slot) ~= nil))
      end
    end
    ns.msg(line)
  end
end

-- The item on the cursor, if dropping it on the merchant needs a question: why it's protected, location
local function cursorItem()
  local loc = C_Cursor.GetCursorItem()
  if not loc or not C_Item.DoesItemExist(loc) then return end
  local why = reason(C_Item.GetItemID(loc), C_Item.GetItemLink(loc))
  if not why then return end
  local worn = loc:IsEquipmentSlot()
  local bag, slot = loc:GetBagAndSlot()
  if worn then bag, slot = 0, loc:GetEquipmentSlot() end
  if bag and not refundable(bag, slot, worn) then return why, loc end
end

local drop = CreateFrame("Button", nil, UIParent)
drop:Hide()
drop:SetFrameStrata("HIGH") -- over the merchant window, under dialogs
drop:RegisterForClicks("AnyUp")
local function onDrop()
  local why, loc = cursorItem()
  if not why then return end
  local guid = C_Item.GetItemGUID(loc)
  askSell(C_Item.GetItemLink(loc), why, function()
    local now = C_Cursor.GetCursorItem()
    if not now or not C_Item.DoesItemExist(now) or C_Item.GetItemGUID(now) ~= guid then return end
    PickupMerchantItem(0) -- sells what the cursor holds, same as dropping it on the merchant window
    return true
  end)
end
drop:SetScript("OnClick", onDrop)
drop:SetScript("OnReceiveDrag", onDrop)

local function hideCovers()
  over[cover] = nil
  cover:Hide()
  drop:Hide()
end

watcher = CreateFrame("Frame")
watcher:Hide()
watcher:SetScript("OnUpdate", function()
  if not MerchantFrame:IsShown() then return hideCovers() end
  updateCover(cover, needsCover, 10)
  local dropping = cursorItem() ~= nil
  if dropping then drop:SetAllPoints(MerchantFrame) end
  drop:SetShown(dropping)
end)

-- Disenchant -----------------------------------------------------------------------------------------------------

local DISENCHANT = 13262
local agreed -- GUID of the item the player agreed to disenchant: until Disenchant stops waiting for an item ...
local agreedUntil = 0 -- ... or, for another addon's disenchant button, until this time

local function secret(v) return issecretvalue and issecretvalue(v) end -- testing or comparing these is an error

-- Disenchant was cast and waits for its item
local function disenchanting()
  if not SpellIsTargeting() then return false end
  local current = C_Spell.IsCurrentSpell(DISENCHANT)
  return not secret(current) and current or false
end

local function knowsDisenchant()
  return IsPlayerSpell and IsPlayerSpell(DISENCHANT) or IsSpellKnown and IsSpellKnown(DISENCHANT)
end

-- Why it's protected, link and GUID of the item there; nil if there's nothing to ask.
local function breakable(loc)
  if not C_Item.DoesItemExist(loc) then return end
  local link, guid = C_Item.GetItemLink(loc), C_Item.GetItemGUID(loc)
  local why = reason(C_Item.GetItemID(loc), link)
  if why and guid ~= agreed then return why, link, guid end
end

-- The item another addon's button disenchants: its macro is "/cast Disenchant", "/use bag slot" (FojjiCore, Polestar)
local function macroItem(f)
  local text = f:GetAttribute("type") == "macro" and f:GetAttribute("macrotext")
  local spell = type(text) == "string" and C_Spell.GetSpellName(DISENCHANT)
  if not spell or not text:find(spell, 1, true) then return end
  local bag, slot = text:match("/use (%d+) (%d+)")
  if bag then return ItemLocation:CreateFromBagAndSlot(tonumber(bag), tonumber(slot)) end
end

-- The item a click on f would disenchant, if any; true: f is another addon's disenchant button
local function clickItem(f)
  if f:IsForbidden() or not f:IsVisible() then return end
  local loc = macroItem(f)
  if loc then return loc, true end
  if IsModifiedClick() or not disenchanting() then return end
  if isBagItem(f) then return ItemLocation:CreateFromBagAndSlot(f:GetBagID(), f:GetID()) end
  local name = f:GetName() -- Blizzard's character slots (TUF shows these too)
  if name and name:find("^Character.+Slot$") and not name:find("^CharacterBag") then
    return ItemLocation:CreateFromEquipmentSlot(f:GetID())
  end
end

local function needsBreakCover(f)
  local loc = clickItem(f)
  return loc and breakable(loc)
end

local breakCover = CreateFrame("Button", nil, UIParent)
breakCover:Hide()
breakCover:EnableMouse(true)
breakCover:RegisterForClicks("AnyUp")
breakCover:SetPropagateMouseMotion(true)
breakCover:SetScript("OnClick", function()
  local loc, byButton = clickItem(over[breakCover])
  if not loc then return end
  local why, link, guid = breakable(loc)
  if not why then return end
  confirm(L["%s %s\n\nDisenchant it? After you confirm, click the same way again."]:format(link, why),
    L["disenchant %s"]:format(link), function()
      if not byButton and not disenchanting() then return end
      agreed, agreedUntil = guid, byButton and GetTime() + 15 or 0
      ns.msg(L["click the same way again to disenchant %s."]:format(link))
      return true
    end, L["not disenchanted: Disenchant was cancelled."])
end)

-- Macros and keys can't be caught, and addons can't stop a cast: these only warn when the cast starts.
local used -- the last item used or picked up, if it's protected and not agreed to: { link, at = time }

local function noteItem(loc)
  local why, link = breakable(loc)
  used = why and { link = link, at = GetTime() } or nil
end
local function noteBag(bag, slot) if bag and slot then noteItem(ItemLocation:CreateFromBagAndSlot(bag, slot)) end end
local function noteWorn(slot) if slot then noteItem(ItemLocation:CreateFromEquipmentSlot(slot)) end end
local function noteName(item) -- name, link or ID
  local _, link
  if item then _, link = C_Item.GetItemInfo(item) end
  local why = link and reason(tonumber(link:match("item:(%d+)")), link)
  used = why and { link = link, at = GetTime() } or nil
end
for _, h in ipairs({ { C_Container, "UseContainerItem", noteBag }, { C_Container, "PickupContainerItem", noteBag },
  { _G, "UseInventoryItem", noteWorn }, { _G, "PickupInventoryItem", noteWorn },
  { C_Item, "UseItemByName", noteName }, { _G, "UseItemByName", noteName }, { _G, "SpellTargetItem", noteName } }) do
  if h[1][h[2]] then hooksecurefunc(h[1], h[2], h[3]) end
end

local breakWatcher = CreateFrame("Frame") -- always runs; without Disenchant it only asks about the spell
breakWatcher:SetScript("OnUpdate", function()
  local targeting = disenchanting()
  if agreed and not targeting and GetTime() > agreedUntil then agreed = nil end
  if targeting or knowsDisenchant() then return updateCover(breakCover, needsBreakCover, 11) end -- over the sell cover
  over[breakCover] = nil
  breakCover:Hide()
end)
breakWatcher:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
breakWatcher:SetScript("OnEvent", function(_, _, _, _, spellID)
  if secret(spellID) or spellID ~= DISENCHANT then return end
  agreed = nil -- one cast
  if used and GetTime() - used.at < 2 then
    local text = L["Disenchanting %s! Move to cancel."]:format(used.link)
    RaidNotice_AddMessage(RaidWarningFrame, text, { r = 1, g = 0.1, b = 0.1 })
    PlaySound(SOUNDKIT.RAID_WARNING, "Master")
    ns.msg(text)
  end
  used = nil
end)

-- Delete ---------------------------------------------------------------------------------------------------------

local DELETE = { DELETE_ITEM = true, DELETE_GOOD_ITEM = true, DELETE_QUEST_ITEM = true, DELETE_GOOD_QUEST_ITEM = true }

local ask -- over the game's dialog
local function onContinue()
  local box = ask.dialog:GetEditBox()
  local gameAsks = box and box:IsShown() -- the game (rare items) also wants DELETE typed: not twice ...
  if ask.typing then
    if not typedDelete(ask.box) then return end
  elseif SetGuardDB.double ~= false and not (gameAsks and not typedDelete(box)) then -- ... unless an addon already filled it in
    return layout(ask, L["Type \"%s\" to continue deleting %s."]:format(DELETE_ITEM_CONFIRM_STRING, ask.link), true)
  end
  ask:Hide()
  if gameAsks then box:SetFocus() end
end
-- Cancel: with nothing on the cursor, the game closes its own dialog
ask = newDialog(nil, L["Continue"], onContinue, function() ClearCursor() end)
-- The game's dialog is invisible while we ask (rare items make it taller: ours stays the same size). Its buttons
-- still take clicks, so this covers all of it, under our question.
local blocker = CreateFrame("Frame", nil, ask)
blocker:SetFrameStrata("FULLSCREEN") -- over the game's dialog (DIALOG), under ours (FULLSCREEN_DIALOG)
blocker:EnableMouse(true)
ask:SetScript("OnHide", function(self) if self.dialog then self.dialog:SetAlpha(1) end end)

-- Sell and trade: our own dialog, where the game's would be
local function onAccept()
  if confirmDialog.typing then
    if not typedDelete(confirmDialog.box) then return end
  elseif SetGuardDB.double ~= false then
    return layout(confirmDialog, L["Type \"%s\" to %s."]:format(DELETE_ITEM_CONFIRM_STRING, pending.what), true)
  end
  confirmDialog:Hide()
  if not pending.run() then ns.msg(pending.failed) end
end
confirmDialog = newDialog("SetGuardConfirm", ACCEPT, onAccept, function() confirmDialog:Hide() end)
confirmDialog:SetPoint("TOP", 0, -135)
tinsert(UISpecialFrames, "SetGuardConfirm") -- Esc closes it
ns.ask, ns.confirm = ask, confirmDialog -- for test.lua

ask:SetScript("OnUpdate", function(self)
  if not self.dialog:IsVisible() or self.dialog.which ~= self.which then self:Hide() end
end)

hooksecurefunc("StaticPopup_Show", function(which)
  if not DELETE[which] then return end
  ask:Hide()
  sets = nil
  local kind, id, link = GetCursorInfo()
  local why = kind == "item" and reason(id, link)
  local dialog = why and StaticPopup_FindVisible(which)
  if not dialog then return end
  ask.dialog, ask.which, ask.link = dialog, which, link
  ask:ClearAllPoints()
  ask:SetPoint("TOPLEFT", dialog)
  ask:SetPoint("TOPRIGHT", dialog)
  blocker:ClearAllPoints()
  blocker:SetAllPoints(dialog)
  layout(ask, L["%s %s\n\nDelete it?"]:format(link, why), false)
  dialog:SetAlpha(0)
  ask:Show()
  local box = dialog:GetEditBox()
  if box then box:ClearFocus() end -- no typing DELETE under our question
end)

-- Trade ----------------------------------------------------------------------------------------------------------

-- Protected items the player gives in the trade: "link why" lines, and how many; nil if none
local function tradeItems()
  local lines = {}
  for i = 1, 6 do -- slot 7 is "will not be traded"
    local link = GetTradePlayerItemLink(i)
    local why = link and reason(tonumber(link:match("item:(%d+)")), link)
    if why then lines[#lines + 1] = link .. " " .. why end
  end
  if #lines > 0 then return table.concat(lines, "\n"), #lines end
end

local traded -- the items the player already agreed to give, this trade

local tradeCover = CreateFrame("Button", nil, TradeFrame)
tradeCover:Hide()
tradeCover:SetAllPoints(TradeFrameTradeButton)
tradeCover:SetFrameLevel(TradeFrameTradeButton:GetFrameLevel() + 10)
tradeCover:RegisterForClicks("AnyUp")
tradeCover:SetPropagateMouseMotion(true)
tradeCover:SetScript("OnClick", function()
  local items, n = tradeItems()
  if not items then return end
  confirm(L[n > 1 and "%s\n\nTrade them?" or "%s\n\nTrade it?"]:format(items), L[n > 1 and "trade these items" or "trade it"],
    function()
      if not TradeFrame:IsShown() or tradeItems() ~= items then return end
      traded = items
      AcceptTrade() -- our dialog's button click is the hardware event it needs
      return true
    end, L["not traded: the items changed, or the trade closed."])
end)

local tradeWatcher = CreateFrame("Frame", nil, TradeFrame) -- runs only while trading
tradeWatcher:SetScript("OnShow", function() traded = nil end)
tradeWatcher:SetScript("OnUpdate", function()
  local items = tradeItems()
  tradeCover:SetShown(items ~= nil and items ~= traded)
end)

local events = CreateFrame("Frame")
for _, e in ipairs({ "MERCHANT_SHOW", "MERCHANT_CLOSED", "EQUIPMENT_SETS_CHANGED" }) do events:RegisterEvent(e) end
events:SetScript("OnEvent", function(_, event)
  sets = nil
  if event == "MERCHANT_SHOW" then
    watcher:Show()
  elseif event == "MERCHANT_CLOSED" then
    watcher:Hide()
    hideCovers()
  end
end)
