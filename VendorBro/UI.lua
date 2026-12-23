-- UI.lua: Alt-click an item at a vendor to buy any number of it.
--
-- The box: the item, the count to buy (the last count bought of it,
-- else one stack), what that comes to, and a note when the gold or the
-- vendor's stock will not stretch to it, or the bags look too full. Max
-- fills in the most all three allow. Buy, or Enter in the count, starts
-- the purchases (Vendor.lua) and the box follows them; Stop, Escape, or
-- the vendor's window closing ends them after those on their way.
-- /vb [count] <item> opens it from chat.
--
-- Nothing of Blizzard's is written or run: the Alt-click is met by a
-- secure hook on the vendor's own handler for a modified click, which
-- Blizzard's code leaves alone for Alt, and only the button's index and
-- the window's tab are read. Escape is read on the box itself, not by a
-- line in UISpecialFrames, which would taint Blizzard's walks of it.
local ADDON, B = ...

local V = B.Vendor
local UI = {}
B.UI = UI
local D = {}
UI.Box = D

local AMBER = { 1, 0.75, 0.2 }
local RED = { 1, 0.3, 0.3 }

------------------------------------------------------------------------
-- Widgets, on plain frames so nothing hangs on templates that may move.
------------------------------------------------------------------------
function UI.Create(kind, name, parent, template)
  if template then
    local ok, f = pcall(CreateFrame, kind, name, parent, template)
    if ok and f then return f end
  end
  return CreateFrame(kind, name, parent)
end

function UI.Text(parent, font, text, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  if text then fs:SetText(text) end
  return fs
end

function UI.Button(parent, text, width, height, onClick)
  local b = UI.Create("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width or 90, height or 22)
  b:SetText(text)
  if not b:GetFontString() then
    local fs = UI.Text(b, "GameFontNormalSmall", text, "CENTER")
    fs:SetPoint("CENTER")
    b.plainText = fs
  end
  if onClick then b:SetScript("OnClick", onClick) end
  return b
end

function UI.EditBox(parent, width, onChange)
  local e = UI.Create("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(width, 20)
  e:SetAutoFocus(false)
  e:SetScript("OnTextChanged", function(self) if onChange then onChange(self:GetText()) end end)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  return e
end

-- A tick box with its label to the right. onClick gets true or false.
function UI.Check(parent, label, onClick)
  local ok, c = pcall(CreateFrame, "CheckButton", nil, parent, "UICheckButtonTemplate")
  if not ok or not c then
    c = CreateFrame("CheckButton", nil, parent)
    c:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
    c:SetPushedTexture("Interface\\Buttons\\UI-CheckBox-Down")
    c:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight", "ADD")
    c:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
  end
  c:SetSize(24, 24)
  -- the template's own label, where it has one, is left empty for ours
  for _, k in ipairs({ "Text", "text" }) do
    if type(c[k]) == "table" and c[k].SetText then c[k]:SetText("") end
  end
  local fs = UI.Text(c, "GameFontHighlightSmall", label, "LEFT")
  fs:SetPoint("LEFT", c, "RIGHT", 2, 0)
  c.label = fs
  c:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
  return c
end

-- Centers a frame under the cursor, kept on the screen. The cursor is
-- read in screen pixels, so the sizes are taken there too, and the
-- anchor goes back into the frame's own units.
function UI.CenterOnCursor(f)
  if type(GetCursorPosition) ~= "function" or type(UIParent) ~= "table" then return false end
  local x, y = GetCursorPosition()
  local s = f.GetEffectiveScale and f:GetEffectiveScale() or 1
  local us = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
  if type(x) ~= "number" or type(y) ~= "number" or s <= 0 or us <= 0 then return false end
  local w, h = (f:GetWidth() or 0) * s, (f:GetHeight() or 0) * s
  local sw, sh = (UIParent:GetWidth() or 0) * us, (UIParent:GetHeight() or 0) * us
  if sw > w then x = math.max(w / 2, math.min(sw - w / 2, x)) end
  if sh > h then y = math.max(h / 2, math.min(sh - h / 2, y)) end
  f:ClearAllPoints()
  f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / s, y / s)
  return true
end

-- Escape closes the box; every other key is passed on. Changing what is
-- passed on is protected in combat, so the keyboard is only taken out
-- of combat: in combat Escape does nothing and Cancel does the job.
local function inCombat()
  return type(InCombatLockdown) == "function" and InCombatLockdown() == true
end

local function armEscape(w)
  if inCombat() then return end
  w:SetPropagateKeyboardInput(true)
  w:EnableKeyboard(true)
end

-- onEnter, when given, is what Enter does while the box is up; Enter
-- is then the box's, not the chat's.
function UI.WatchEscape(w, onEnter)
  w:SetScript("OnKeyDown", function(self, key)
    if inCombat() then return end
    if key == "ESCAPE" then
      self:SetPropagateKeyboardInput(false)
      self:EnableKeyboard(false)
      self:Hide()
    elseif onEnter and (key == "ENTER" or key == "NUMPADENTER") then
      self:SetPropagateKeyboardInput(false)
      onEnter()
    else
      self:SetPropagateKeyboardInput(true)
    end
  end)
  w:HookScript("OnShow", armEscape)
  B.RegisterEvent("PLAYER_REGEN_ENABLED", function()
    if w:IsShown() then armEscape(w) end
  end)
end

------------------------------------------------------------------------
-- The box
------------------------------------------------------------------------
local function setQtyText(f, n)
  local want = tostring(n or "")
  if f.units:GetText() ~= want and not (f.units.HasFocus and f.units:HasFocus()) then
    f.filling = true
    f.units:SetText(want)
    f.filling = false
  end
end

-- The price line: each unit's price, or a bundle's.
function D.EachLine(info)
  if info.bundle > 1 then
    return string.format("sold in %ds at %s", info.bundle, B.Money(info.price))
  end
  return B.Money(info.price) .. " each"
end

function D.Text()
  local f = D.frame
  if not f or not D.itemID then return end
  local job = V.job
  local info, why = V.CheckOffer(D.offer)
  if not info and not job then
    B.Print(why)
    D.Close()
    return
  end
  f.title:SetText("Buy " .. (info and info.name or B.ItemName(D.itemID)))
  if info then f.each:SetText(D.EachLine(info)) end
  if job then
    f.total:SetText(string.format("bought %d of %d", math.max(0, job.got or 0), job.want))
    f.note:SetText("")
    f.buy:SetText("Buying")
    f.buy:Disable()
    f.max:Disable()
    f.cancel:SetText("Stop")
    return
  end
  f.buy:SetText("Buy")
  f.max:Enable()
  f.cancel:SetText("Cancel")
  setQtyText(f, D.qty)
  local p = V.Plan(info, D.qty)
  D.plan = p
  if p.units > 0 then
    local line = string.format("%d for %s", p.units, B.Money(p.cost))
    if p.units ~= D.qty then line = line .. string.format(", in %ds", info.bundle) end
    f.total:SetText(line)
  else
    f.total:SetText("")
  end
  local c = p.why and RED or AMBER
  f.note:SetText(p.why or p.warn or "")
  f.note:SetTextColor(c[1], c[2], c[3])
  if p.units > 0 and not p.why then f.buy:Enable() else f.buy:Disable() end
end

function D.SetQty(text)
  D.qty = math.max(0, math.floor(tonumber(text) or 0))
  D.Text()
end

function D.Max()
  local p = D.plan
  if V.job or not p or not p.most or p.most <= 0 then return false end
  D.qty = p.most
  setQtyText(D.frame, D.qty)
  D.Text()
  return true
end

-- Starts the purchases. Returns true, or false and why.
function D.Buy()
  if V.job or not D.itemID then return false end
  local ok, why = V.Start(D.offer.index, D.qty, D.offer)
  if not ok then
    if why then B.Print(why) end
    return false, why
  end
  D.Text()
  return true
end

-- Hides the box; a run still going ends after those on their way.
function D.Close()
  D.itemID, D.offer = nil, nil
  if D.frame and D.frame:IsShown() then D.frame:Hide() end
  if V.job then V.Stop("you stopped it") end
end

local function build()
  local f = UI.Create("Frame", "VendorBroBuyBox", UIParent, "BackdropTemplate")
  f:SetSize(280, 150)
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  if f.SetBackdrop then
    f:SetBackdrop({
      bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
      edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
      tile = true, tileSize = 32, edgeSize = 32,
      insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
  end
  f.title = UI.Text(f, "GameFontNormal", "", "CENTER")
  f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -16)
  f.title:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -16)
  f.each = UI.Text(f, "GameFontHighlightSmall", "", "CENTER")
  f.each:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
  f.each:SetPoint("TOPRIGHT", f.title, "BOTTOMRIGHT", 0, -4)
  f.units = UI.EditBox(f, 60, function(text)
    if not f.filling then D.SetQty(text) end
  end)
  f.units:SetPoint("TOP", f.each, "BOTTOM", 0, -8)
  if f.units.SetNumeric then f.units:SetNumeric(true) end
  f.units:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
    D.Buy()
  end)
  f.units:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
    D.Close()
  end)
  f.unitsLabel = UI.Text(f, "GameFontHighlightSmall", "units", "RIGHT")
  f.unitsLabel:SetPoint("RIGHT", f.units, "LEFT", -8, 0)
  f.max = UI.Button(f, "Max", 50, 20, function() D.Max() end)
  f.max:SetPoint("LEFT", f.units, "RIGHT", 8, 0)
  f.total = UI.Text(f, "GameFontHighlight", "", "CENTER")
  f.total:SetPoint("TOP", f.units, "BOTTOM", 0, -6)
  f.total:SetPoint("LEFT", f, "LEFT", 16, 0)
  f.total:SetPoint("RIGHT", f, "RIGHT", -16, 0)
  f.note = UI.Text(f, "GameFontNormalSmall", "", "CENTER")
  f.note:SetPoint("TOPLEFT", f.total, "BOTTOMLEFT", 0, -2)
  f.note:SetPoint("TOPRIGHT", f.total, "BOTTOMRIGHT", 0, -2)
  f.buy = UI.Button(f, "Buy", 100, 22, function() D.Buy() end)
  f.buy:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -4, 14)
  f.cancel = UI.Button(f, "Cancel", 100, 22, function() D.Close() end)
  f.cancel:SetPoint("BOTTOMLEFT", f, "BOTTOM", 4, 14)
  f:Hide()
  UI.WatchEscape(f)
  f:HookScript("OnHide", function() if D.itemID then D.Close() end end)
  return f
end

-- Opens the box under the cursor for the item at the vendor's index,
-- the count set to qty or the box's own default. Returns true, or
-- false and why not.
function D.Open(index, qty)
  if V.job then return false, "still buying " .. V.job.name end
  local info = V.Info(index)
  if not info then return false, "the vendor has nothing there" end
  if not info.gold then return false, info.name .. " costs more than gold; buy it in the vendor's window" end
  D.frame = D.frame or build()
  if not info.buyable then return false, "you cannot buy " .. info.name end
  D.itemID, D.offer = info.itemID, info
  D.qty = qty and math.max(0, math.floor(qty)) or V.DefaultQty(info)
  D.Text()
  D.frame:Show()
  UI.CenterOnCursor(D.frame)
  if D.frame.units.SetFocus then
    D.frame.units:SetFocus()
    D.frame.units:HighlightText()
  end
  return true
end

------------------------------------------------------------------------
-- /vb [count] <item link, id or name>
------------------------------------------------------------------------
local LINK = "|c%x+|Hitem:[^|]+|h%[[^%]]*%]|h|r"

function D.Command(rest)
  rest = rest or ""
  if not V.IsOpen() then
    B.Print("talk to a vendor first, then Alt-click an item or /vb [count] <item>")
    return false
  end
  local link = string.match(rest, LINK)
  local tail = link and string.gsub(rest, LINK, " ", 1) or rest
  local nums, words = {}, {}
  for tok in string.gmatch(tail, "%S+") do
    local n = tonumber(tok)
    if n then table.insert(nums, n) else table.insert(words, tok) end
  end
  local qty, info
  if link then
    qty = nums[1]
    local _, found = V.Find(tonumber(string.match(link, "item:(%d+)")))
    info = found
  elseif #words > 0 then
    qty = nums[1]
    local found = V.FindByName(table.concat(words, " "))
    if #found > 1 then
      local names = {}
      for i = 1, math.min(5, #found) do table.insert(names, found[i].name) end
      B.Printf("which one: %s%s", table.concat(names, ", "), #found > 5 and ", ..." or "")
      return false
    end
    info = found[1]
  elseif #nums > 0 then
    qty = #nums > 1 and nums[1] or nil
    local _, found = V.Find(nums[#nums])
    info = found
  else
    B.Print("usage: /vb [count] <item link, id or name>, at a vendor")
    return false
  end
  if not info then
    B.Print("this vendor does not sell that")
    return false
  end
  local ok, why = D.Open(info.index, qty)
  if not ok and why then B.Print(why) end
  return ok
end

------------------------------------------------------------------------
-- Auction Hound 0.9.3 and older carry this same box on the same
-- Alt-click. With both, two boxes would open and two Buy buttons buy
-- twice, so while Hound's box is up VendorBro's steps aside, and says
-- so once. Only the name of Hound's box is read; nothing of it is
-- touched.
------------------------------------------------------------------------
local function houndBox()
  local f = _G and _G.AuctionHoundVendorBuy
  return type(f) == "table" and f.IsShown and f:IsShown() and true or false
end

local function stepAside()
  if not D.toldHound then
    D.toldHound = true
    B.Print("Auction Hound's own vendor box opened on the same Alt-click, so VendorBro stepped aside; an Auction Hound without it lets VendorBro have the click")
  end
end

------------------------------------------------------------------------
-- The Alt-click. Blizzard's vendor buttons send any modified click to
-- MerchantItemButton_OnModifiedClick, which links on Shift, dresses up
-- on Ctrl, splits on Shift, and does nothing on Alt; VendorBro's hook
-- runs after it. The buyback tab's buttons go the same way and are
-- skipped.
------------------------------------------------------------------------
local function altOnly()
  if type(IsAltKeyDown) ~= "function" or not IsAltKeyDown() then return false end
  if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then return false end
  if type(IsControlKeyDown) == "function" and IsControlKeyDown() then return false end
  return true
end

function D.OnModifiedClick(button)
  if not altOnly() then return end
  local tab = type(MerchantFrame) == "table" and MerchantFrame.selectedTab
  if tab and tab ~= 1 then return end
  local index = type(button) == "table" and button.GetID and button:GetID()
  if not index or index <= 0 then return end
  if houndBox() then return stepAside() end
  local ok, why = D.Open(index)
  if not ok and why then B.Print(why) end
  -- Hound's hook may run after this one: look once both have
  if ok and C_Timer and C_Timer.After then
    C_Timer.After(0, function()
      if houndBox() and D.frame and D.frame:IsShown() and not V.job then
        D.Close()
        stepAside()
      end
    end)
  end
end

local function install()
  if D.installed then return end
  if type(MerchantItemButton_OnModifiedClick) ~= "function" then return end
  D.installed = true
  hooksecurefunc("MerchantItemButton_OnModifiedClick", function(button)
    local ok, err = pcall(D.OnModifiedClick, button)
    if not ok then B.Print("the vendor's Alt-click stopped on an error: " .. tostring(err)) end
  end)
end

install()
B.Events:On("LOGIN", install)
B.RegisterEvent("MERCHANT_SHOW", function()
  install()
  if not D.installed and not D.said then
    D.said = true
    B.Print("this client's vendor window has no handler VendorBro knows for Alt-click; /vb [count] <item> still buys")
  end
end)

B.Events:On("VENDOR_PROGRESS", function() D.Text() end)
B.Events:On("VENDOR_DONE", function()
  if D.frame and D.frame:IsShown() then D.Close() end
end)
B.RegisterEvent("MERCHANT_CLOSED", function() if D.itemID then D.Close() end end)
B.RegisterEvent("PLAYER_MONEY", function()
  if D.frame and D.frame:IsShown() and not V.job then D.Text() end
end)
