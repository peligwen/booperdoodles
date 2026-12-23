-- Cozy Invite: the placement dialog (with quick settings) and the status box.

local ADDON, ns = ...
local UI = {}
ns.UI = UI

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
local FALLBACK_ICON = "Interface\\Icons\\Spell_Nature_Sleep"

local DIALOG_BACKDROP = {
  bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
  edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
  tile = true, tileSize = 32, edgeSize = 32,
  insets = { left = 11, right = 12, top = 12, bottom = 11 },
}

local TOAST_BACKDROP = {
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true, tileSize = 16, edgeSize = 16,
  insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

local function BagIcon()
  local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(ns.ITEM_ID)
  if not icon and GetItemIcon then icon = GetItemIcon(ns.ITEM_ID) end
  return icon or FALLBACK_ICON
end

local function SavePosition(frame, key)
  local point, _, relPoint, x, y = frame:GetPoint()
  ns.db[key] = { point, relPoint, x, y }
end

local function RestorePosition(frame, key, point, relPoint, x, y)
  frame:ClearAllPoints()
  local pos = ns.db[key]
  if type(pos) == "table" and pos[1] then
    frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
  else
    frame:SetPoint(point, UIParent, relPoint, x, y)
  end
end

local function MakeMovable(frame, key)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:SetClampedToScreen(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    SavePosition(self, key)
  end)
end

local function Button(parent, width, text, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

local function CheckBox(parent, label, key, onChange)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  local builtIn = cb.Text or cb.text
  if type(builtIn) == "table" and builtIn.SetText then builtIn:SetText("") end
  cb.label = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 1)
  cb.label:SetText(label)
  cb.key = key
  cb:SetScript("OnClick", function(self)
    ns.db[key] = self:GetChecked() and true or false
    if onChange then onChange(self) end
    UI.RefreshText()
  end)
  return cb
end

local function Label(parent, text)
  local fs = parent:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
  fs:SetText(text)
  return fs
end

local function SaveEdit(eb, final)
  local value = eb:GetText()
  if eb.numeric then
    local n = tonumber(value)
    if n then ns.db[eb.key] = math.max(1, math.min(60, math.floor(n))) end
    if final then
      eb:SetText(tostring(ns.db[eb.key]))
      -- Only once typing is done: "1" on the way to "15" must not close a running window.
      if eb.key == "minutes" then ns.ApplyMinutes() end
    end
  elseif strtrim(value) ~= "" then
    ns.db[eb.key] = value
  elseif final then
    eb:SetText(ns.db[eb.key] or "")
  end
  UI.RefreshText()
end

local function EditBox(parent, width, key, numeric)
  local eb = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  eb:SetSize(width, 20)
  eb:SetAutoFocus(false)
  eb.key, eb.numeric = key, numeric
  if numeric then
    eb:SetNumeric(true)
    eb:SetMaxLetters(2)
  else
    eb:SetMaxLetters(250)
  end
  eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  eb:SetScript("OnTextChanged", function(self, userInput)
    if userInput then SaveEdit(self, false) end
  end)
  eb:SetScript("OnEditFocusLost", function(self)
    self:HighlightText(0, 0)
    SaveEdit(self, true)
  end)
  return eb
end

---------------------------------------------------------------------------
-- Placement dialog
---------------------------------------------------------------------------

local WIDTH = 410

function UI.CreateDialog()
  local f = CreateFrame("Frame", "CozyInviteDialog", UIParent, BACKDROP_TEMPLATE)
  f:SetSize(WIDTH, 360)
  f:SetFrameStrata("DIALOG")
  f:SetToplevel(true)
  if f.SetBackdrop then f:SetBackdrop(DIALOG_BACKDROP) end
  MakeMovable(f, "dialogPos")
  f:Hide()
  tinsert(UISpecialFrames, "CozyInviteDialog") -- Escape closes it (= "Not this time", see OnHide)

  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(32, 32)
  f.icon:SetPoint("TOPLEFT", 22, -22)

  f.title = f:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  f.title:SetPoint("LEFT", f.icon, "RIGHT", 10, 0)
  f.title:SetPoint("RIGHT", f, "RIGHT", -40, 0)
  f.title:SetJustifyH("LEFT")

  f.closeButton = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  f.closeButton:SetPoint("TOPRIGHT", -6, -6)

  f.body = f:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  f.body:SetWidth(WIDTH - 50)
  f.body:SetJustifyH("LEFT")
  f.body:SetJustifyV("TOP")
  f.body:SetSpacing(2)

  f.header = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  f.header:SetText("Quick settings")

  f.cbAnnounce = CheckBox(f, "Announce in /say once the bag is down", "announce")
  f.ebMessage = EditBox(f, WIDTH - 66, "message")
  f.hint = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  f.hint:SetText("{kw} = first keyword, {min} = minutes")

  f.lblKeywords = Label(f, "Whisper keywords (comma separated)")
  f.ebKeywords = EditBox(f, 220, "keywords")
  f.lblMinutes = Label(f, "Minutes open")
  f.ebMinutes = EditBox(f, 36, "minutes", true)

  f.cbNearby = CheckBox(f, "Also invite people who ask for the bag in /say or /yell", "listenSay")
  f.lblBagWords = Label(f, "Bag words:")
  f.ebBagWords = EditBox(f, WIDTH - 140, "bagWords")
  f.hintNearby = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  f.hintNearby:SetText("They need a bag word plus inv / invite / group / join")

  f.cbRaid = CheckBox(f, "Convert to raid when the party is full", "convertToRaid")
  f.cbReply = CheckBox(f, "Whisper back when the group is full", "replyWhenFull")
  f.cbAway = CheckBox(f, "Turn off when I walk away from the bag", "stopWhenAway",
    function() ns.CheckWindow() end)
  f.cbEnabled = CheckBox(f, "Addon enabled (offer auto-invite when I place my bag)", "enabled",
    function(self)
      if not self:GetChecked() then ns.Deactivate("addon disabled", true) end
    end)

  f.btn1 = Button(f, 120, "OK", function() UI.OnButton(1) end)
  f.btn2 = Button(f, 120, "Cancel", function() UI.OnButton(2) end)
  f.btn3 = Button(f, 120, "Off this session", function() UI.OnButton(3) end)
  f.btn1:SetPoint("BOTTOMLEFT", 20, 18)
  f.btn2:SetPoint("BOTTOM", 0, 18)
  f.btn3:SetPoint("BOTTOMRIGHT", -20, 18)

  f:SetScript("OnHide", function(self)
    self.ebMessage:ClearFocus()
    self.ebKeywords:ClearFocus()
    self.ebMinutes:ClearFocus()
    self.ebBagWords:ClearFocus()
    -- Closed by the player (X or Escape), not by a button or the addon itself.
    if not self.closingByCode and not self.preview and (self.mode == "solo" or self.mode == "leader") then
      ns.Dismissed()
    end
  end)

  UI.dialog = f
  return f
end

-- Lay the controls out top to bottom; the body text height varies.
local function Layout(f)
  local x, y = 24, -64
  local function place(widget, dx, height, gapAfter)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", f, "TOPLEFT", x + (dx or 0), y)
    y = y - height - (gapAfter or 0)
  end

  local bodyHeight = math.max(14, f.body:GetStringHeight() or 14)
  place(f.body, 0, bodyHeight, 12)
  place(f.header, 0, 14, 4)
  place(f.cbAnnounce, -4, 24, 2)
  place(f.ebMessage, 6, 20, 2)
  place(f.hint, 2, 12, 10)

  f.lblMinutes:ClearAllPoints()
  f.lblMinutes:SetPoint("TOPLEFT", f, "TOPLEFT", x + 250, y)
  place(f.lblKeywords, 0, 12, 4)
  f.ebMinutes:ClearAllPoints()
  f.ebMinutes:SetPoint("TOPLEFT", f, "TOPLEFT", x + 256, y)
  place(f.ebKeywords, 6, 20, 10)

  place(f.cbNearby, -4, 24, 2)
  f.lblBagWords:ClearAllPoints()
  f.lblBagWords:SetPoint("TOPLEFT", f, "TOPLEFT", x + 24, y - 4)
  place(f.ebBagWords, 90, 20, 2)
  place(f.hintNearby, 24, 12, 10)

  place(f.cbRaid, -4, 24, 2)
  place(f.cbReply, -4, 24, 2)
  place(f.cbAway, -4, 24, 2)
  if f.cbEnabled:IsShown() then place(f.cbEnabled, -4, 24, 2) end

  f:SetHeight(-y + 22 + 18 + 14)
end

local function SetButton(btn, text)
  if text then
    btn:SetText(text)
    btn:Show()
  else
    btn:Hide()
  end
end

-- Title, body and button labels (safe to call while the user is typing).
function UI.RefreshText()
  local f = UI.dialog
  if not f or not f:IsShown() then return end
  local db, st = ns.db, ns.state
  local kw = ns.KeywordList()[1]
  local title, body, b1, b2, b3

  if f.mode == "solo" then
    title = "Auto-invite is about to turn on"
    body = ("Once your sleeping bag is down, anyone who whispers you |cffffd200%s|r gets a group invite for the next %d min so they can share the bag.")
      :format(kw, db.minutes)
    if db.listenSay then body = body .. " So does anyone nearby who asks for it in /say." end
    if db.stopWhenAway then body = body .. " It turns off early if you walk away from the bag." end
    if db.announce then body = body .. " You'll also /say your announcement." end
    body = body .. "\n|cffaaaaaaClosing this box skips auto-invite for this bag.|r"
    b1, b2, b3 = "Sounds good", "Not this time", "Off this session"
  elseif f.mode == "leader" then
    title = "Open your group to the bag?"
    body = ("You're leading a group. Turn on auto-invite %s? For %d min, anyone who whispers you |cffffd200%s|r%s gets an invite.")
      :format(f.placed and "now that your bag is down" or "for this bag", db.minutes, kw,
        db.listenSay and " or asks for the bag in /say" or "")
    if db.announce then body = body .. " Your announcement will go out in /say." end
    b1, b2, b3 = "Turn on", "No thanks", "Off this session"
  else
    title = "Cozy Invite settings"
    local status
    if st.active then
      status = "|cff7fff7fAuto-invite is running.|r"
    elseif not db.enabled then
      status = "|cffff7f7fThe addon is disabled.|r"
    elseif st.sessionOptOut then
      status = "|cffffd200Off for this session|r (/cozy on to re-enable)."
    else
      status = "Ready: auto-invite is offered when you place your bag."
    end
    body = status .. "\nSolo you're opted in by default; as a group leader you're asked first; in someone else's group it stays off."
    b1, b2, b3 = "Done", "Preview /say", st.active and "Stop auto-invite" or nil
  end

  if f.preview then
    title = title .. " |cff999999(preview)|r"
  end

  f.title:SetText(title)
  f.body:SetText(body)
  SetButton(f.btn1, b1)
  SetButton(f.btn2, b2)
  SetButton(f.btn3, b3)
  Layout(f)
end

-- Load saved values into the controls (only when the dialog opens).
local function LoadValues(f)
  local db = ns.db
  f.cbAnnounce:SetChecked(db.announce)
  f.cbRaid:SetChecked(db.convertToRaid)
  f.cbReply:SetChecked(db.replyWhenFull)
  f.cbAway:SetChecked(db.stopWhenAway)
  f.cbEnabled:SetChecked(db.enabled)
  f.ebMessage:SetText(db.message or "")
  f.ebKeywords:SetText(db.keywords or "")
  f.ebMinutes:SetText(tostring(db.minutes))
  f.cbNearby:SetChecked(db.listenSay)
  f.ebBagWords:SetText(db.bagWords or "")
  f.ebMessage:SetCursorPosition(0)
  f.ebKeywords:SetCursorPosition(0)
  f.ebBagWords:SetCursorPosition(0)
end

-- mode: "solo", "leader" or "settings". placed: the bag is already down.
-- preview: buttons only close the dialog.
function UI.ShowDialog(mode, placed, preview)
  local f = UI.dialog or UI.CreateDialog()
  local wasShown = f:IsShown()
  f.mode, f.placed, f.preview = mode, placed, preview
  f.icon:SetTexture(BagIcon())
  f.cbEnabled:SetShown(mode == "settings")
  if not wasShown then
    RestorePosition(f, "dialogPos", "TOP", "TOP", 0, -140)
    LoadValues(f)
  end
  f:Show()
  UI.RefreshText()
  if not wasShown and PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPEN then
    PlaySound(SOUNDKIT.IG_MAINMENU_OPEN)
  end
end

function UI.HideDialog()
  local f = UI.dialog
  if f and f:IsShown() then
    f.closingByCode = true
    f:Hide()
    f.closingByCode = false
  end
end

function UI.OnButton(which)
  local f = UI.dialog
  if f.preview then
    f:Hide()
    return
  end
  if f.mode == "settings" then
    if which == 1 then
      f:Hide()
    elseif which == 2 then
      ns.Print("your announcement: %s", ns.FormatMessage())
    else
      ns.Deactivate("stopped")
      UI.RefreshText()
    end
    return
  end
  if which == 1 then
    ns.Choose("on")
  elseif which == 2 then
    ns.Choose("off")
  else
    ns.Choose("session")
  end
end

---------------------------------------------------------------------------
-- Status box (shown while auto-invite is on)
---------------------------------------------------------------------------

function UI.CreateToast()
  local t = CreateFrame("Frame", "CozyInviteStatus", UIParent, BACKDROP_TEMPLATE)
  t:SetSize(330, 74)
  t:SetFrameStrata("MEDIUM")
  if t.SetBackdrop then
    t:SetBackdrop(TOAST_BACKDROP)
    t:SetBackdropColor(0, 0, 0, 0.85)
  end
  MakeMovable(t, "toastPos")
  t:Hide()

  t.icon = t:CreateTexture(nil, "ARTWORK")
  t.icon:SetSize(30, 30)
  t.icon:SetPoint("TOPLEFT", 10, -10)

  t.line1 = t:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  t.line1:SetPoint("TOPLEFT", t.icon, "TOPRIGHT", 8, -1)
  t.line1:SetPoint("RIGHT", t, "RIGHT", -10, 0)
  t.line1:SetJustifyH("LEFT")

  t.line2 = t:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  t.line2:SetPoint("TOPLEFT", t.line1, "BOTTOMLEFT", 0, -4)
  t.line2:SetPoint("RIGHT", t, "RIGHT", -10, 0)
  t.line2:SetJustifyH("LEFT")

  t.btnStop = Button(t, 64, "Stop", function() ns.Deactivate("stopped") end)
  t.btnStop:SetPoint("BOTTOMRIGHT", -8, 8)
  t.btnAnnounce = Button(t, 96, "Announce", function() ns.SendAnnounce() end)
  t.btnAnnounce:SetPoint("RIGHT", t.btnStop, "LEFT", -4, 0)
  t.btnSettings = Button(t, 72, "Settings", function() UI.ShowDialog("settings") end)
  t.btnSettings:SetPoint("RIGHT", t.btnAnnounce, "LEFT", -4, 0)

  UI.toast = t
  return t
end

function UI.ShowToast()
  local t = UI.toast or UI.CreateToast()
  t.icon:SetTexture(BagIcon())
  RestorePosition(t, "toastPos", "TOP", "TOP", 0, -90)
  t:Show()
  UI.UpdateToast()
end

function UI.HideToast()
  if UI.toast then UI.toast:Hide() end
  UI.RefreshText()
end

function UI.UpdateToast()
  local t = UI.toast
  if not t or not t:IsShown() then return end
  local st = ns.state
  local left = math.max(0, st.endsAt - GetTime())
  t.line1:SetText(("|cff7fff7fAuto-invite ON|r   %d:%02d left   %d invited")
    :format(math.floor(left / 60), math.floor(left % 60), st.invited))

  local kw = ns.KeywordList()[1]
  if st.announcePending then
    t.line2:SetText("Your /say goes out on your next key press.")
  elseif st.announced then
    t.line2:SetText(("Announced. Whisper keyword: |cffffd200%s|r"):format(kw))
  else
    t.line2:SetText(("Whisper keyword: |cffffd200%s|r"):format(kw))
  end
  t.btnAnnounce:SetText(st.announced and "Say again" or "Announce")
end
