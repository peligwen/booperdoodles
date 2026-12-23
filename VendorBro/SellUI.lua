-- SellUI.lua: at a vendor, Alt-click a bag slot and then another, or
-- Alt-drag from one to another, to sell everything between them.
--
-- "Between" is the order the slots read on screen, left to right and top
-- to bottom, within a bag window; across separate bag windows it is bag
-- order, the backpack first. With the bags combined into one window the
-- two agree, which is why combined bags suit this best.
--
-- While a pick is under way the slots are marked: red for what would be
-- sold, green "keep" for what a safeguard holds back, gold for the first
-- slot of an Alt-click pick. Then a box says what the pick comes to and
-- what is kept, with Sell, Cancel and the Safeguards panel. A pick worth
-- less than the quick amount (/vb sell quick, off to start) sells at
-- once without the box, if it is 12 slots or fewer, so all of it can be
-- bought back. A plain click on a bag slot lets go of a half-made pick.
--
-- Blizzard's bag buttons are hooked, never replaced: VendorBro's scripts
-- run after theirs, and nothing of theirs is written or run. One thing
-- is changed while it is needed: a bag button picks its item up when
-- dragged, so with Alt held at a vendor that drag is switched off, and
-- switched back on the moment Alt is let go or the vendor's window
-- closes. Should an item reach the cursor anyway during a pick, it is
-- put straight back. The marks are VendorBro's own frames set on the
-- buttons, as Auction Hound's figures are, and take no clicks.
local ADDON, B = ...

local S = B.Sell
local UI = B.UI
local D = {
  overlays = setmetatable({}, { __mode = "k" }),   -- button -> its mark
  hooked = setmetatable({}, { __mode = "k" }),
  dragOff = setmetatable({}, { __mode = "k" }),    -- buttons whose drag is switched off
}
B.SellUI = D

local function inCombat()
  return type(InCombatLockdown) == "function" and InCombatLockdown() == true
end

local function altOnly()
  if type(IsAltKeyDown) ~= "function" or not IsAltKeyDown() then return false end
  if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then return false end
  if type(IsControlKeyDown) == "function" and IsControlKeyDown() then return false end
  return true
end

local function cursorHasItem()
  return type(CursorHasItem) == "function" and CursorHasItem() and true or false
end

local function guard(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok and not D.errSaid then
    D.errSaid = true
    B.Print("bag selling hit an error: " .. tostring(err))
  end
end

------------------------------------------------------------------------
-- Blizzard's bag windows and their buttons, read. A modern button knows
-- its bag; an older one is numbered within a window whose ID is the bag.
------------------------------------------------------------------------
local function combinedFrame()
  return type(ContainerFrameCombinedBags) == "table" and ContainerFrameCombinedBags or nil
end

function D.BagFrames()
  local out = {}
  local c = combinedFrame()
  if c then table.insert(out, c) end
  for i = 1, NUM_CONTAINER_FRAMES or 13 do
    local f = _G["ContainerFrame" .. i]
    if type(f) == "table" then table.insert(out, f) end
  end
  return out
end

function D.ButtonsOf(frame)
  local out, seen = {}, {}
  local function add(b)
    if type(b) == "table" and not seen[b] and type(b.GetID) == "function" then
      seen[b] = true
      table.insert(out, b)
    end
  end
  if type(frame.Items) == "table" then
    for _, b in ipairs(frame.Items) do add(b) end
  end
  if #out == 0 then
    local name = frame.GetName and frame:GetName()
    if name then
      for i = 1, 40 do add(_G[name .. "Item" .. i]) end
    end
  end
  if #out == 0 and frame.GetChildren then
    for _, c in ipairs({ frame:GetChildren() }) do
      if type(c) == "table" and type(c.GetBagID) == "function" then add(c) end
    end
  end
  return out
end

function D.SlotOf(frame, button)
  local bag
  if type(button.GetBagID) == "function" then
    local ok, b = pcall(button.GetBagID, button)
    if ok then bag = b end
  end
  if bag == nil and frame ~= combinedFrame() and frame.GetID then bag = frame:GetID() end
  local slot = button:GetID()
  if S.ValidSlot(bag, slot) then return bag, slot end
  return nil
end

-- Left to right, top to bottom, by where each button sits; slot order
-- where the buttons have no place yet.
local function readingOrder(group)
  for _, e in ipairs(group) do
    local top, left = e.button:GetTop(), e.button:GetLeft()
    if type(top) ~= "number" or type(left) ~= "number" then
      table.sort(group, function(a, b) return a.key < b.key end)
      return
    end
    e.top, e.left = top, left
  end
  local h = group[1] and group[1].button:GetHeight()
  if type(h) ~= "number" or h <= 0 then h = 30 end
  table.sort(group, function(a, b)
    if a.top ~= b.top then return a.top > b.top end
    return a.left < b.left
  end)
  local row, rowTop = 0, nil
  for _, e in ipairs(group) do
    if not rowTop or rowTop - e.top > h / 2 then
      row = row + 1
      rowTop = e.top
    end
    e.row = row
  end
  table.sort(group, function(a, b)
    if a.row ~= b.row then return a.row < b.row end
    if a.left ~= b.left then return a.left < b.left end
    return a.key < b.key
  end)
end

-- Every bag slot on screen, in order.
--
--   list      { bag, slot, key, button, frame } in order
--   index     key -> place in list
--   byKey     key -> entry; byButton, button -> entry
function D.Layout()
  local byKey, byButton, groups, order = {}, {}, {}, {}
  for _, frame in ipairs(D.BagFrames()) do
    if frame:IsShown() and (not frame.IsVisible or frame:IsVisible()) then
      for _, button in ipairs(D.ButtonsOf(frame)) do
        if button:IsVisible() then
          local bag, slot = D.SlotOf(frame, button)
          if bag then
            local key = S.Key(bag, slot)
            if not byKey[key] then
              local e = { bag = bag, slot = slot, key = key, button = button, frame = frame }
              byKey[key] = e
              byButton[button] = e
              local g = groups[frame]
              if not g then
                g = { min = key }
                groups[frame] = g
                table.insert(order, frame)
              end
              table.insert(g, e)
              if key < g.min then g.min = key end
            end
          end
        end
      end
    end
  end
  table.sort(order, function(a, b) return groups[a].min < groups[b].min end)
  local list, index = {}, {}
  for _, frame in ipairs(order) do
    local g = groups[frame]
    readingOrder(g)
    for _, e in ipairs(g) do
      table.insert(list, e)
      index[e.key] = #list
    end
  end
  return { list = list, index = index, byKey = byKey, byButton = byButton }
end

-- The slots from one key to another, both ends in, either way round; nil
-- when either is not on screen.
function D.Range(layout, a, b)
  local ia, ib = layout.index[a], layout.index[b]
  if not ia or not ib then return nil end
  if ia > ib then ia, ib = ib, ia end
  local out = {}
  for i = ia, ib do
    local e = layout.list[i]
    table.insert(out, { bag = e.bag, slot = e.slot, key = e.key })
  end
  return out
end

function D.HitTest(layout)
  for _, e in ipairs(layout.list) do
    local b = e.button
    if b:IsVisible() and b:IsMouseOver() then return e end
  end
  return nil
end

------------------------------------------------------------------------
-- The hooks, and the drag switched off while Alt is held.
------------------------------------------------------------------------
function D.Hook(button)
  if D.hooked[button] or type(button.HookScript) ~= "function" then return end
  D.hooked[button] = true
  button:HookScript("OnMouseDown", function(self, mb) guard(D.MouseDown, self, mb) end)
  button:HookScript("OnMouseUp", function(self, mb) guard(D.MouseUp, self, mb) end)
  button:HookScript("OnClick", function(self, mb) guard(D.AfterClick, self, mb) end)
  button:HookScript("OnDragStart", function(self) guard(D.AfterDragStart, self) end)
  button:HookScript("OnReceiveDrag", function(self) guard(D.AfterDragStart, self) end)
end

function D.HookAll()
  for _, frame in ipairs(D.BagFrames()) do
    for _, b in ipairs(D.ButtonsOf(frame)) do D.Hook(b) end
  end
end

function D.DragOff(button)
  if D.dragOff[button] or inCombat() or type(button.RegisterForDrag) ~= "function" then return end
  if pcall(button.RegisterForDrag, button) then D.dragOff[button] = true end
end

function D.DragOn()
  for button in pairs(D.dragOff) do
    if inCombat() then return end
    if pcall(button.RegisterForDrag, button, "LeftButton") then D.dragOff[button] = nil end
  end
end

------------------------------------------------------------------------
-- The pick.
--
--   D.pending   the first slot of an Alt-click pick, waiting for the last
--   D.press     an Alt-press under way: down, the slot pressed; hover,
--               the slot under the cursor now; layout
--   D.sel       the pick made, as Sell.lua reads it, shown in the box
------------------------------------------------------------------------
function D.MouseDown(button, mb)
  if mb ~= "LeftButton" then return end
  D.putBack = nil
  if not altOnly() then
    -- a plain click lets go of a half-made pick
    if D.pending and not D.press then
      D.pending = nil
      D.Paint()
    end
    return
  end
  if not S.Active() or S.run or cursorHasItem() then return end
  local layout = D.Layout()
  local e = layout.byButton[button]
  if not e then return end
  D.DragOff(button)
  if D.sel then D.CloseBox() end
  D.press = { down = e.key, hover = e.key, layout = layout }
  D.putBack = button
  D.Paint()
end

function D.MouseUp(_, mb)
  if D.press and mb == "LeftButton" then D.Release() end
end

-- After Blizzard's own click: an Alt-click of a pick that put the item
-- on the cursor, as an older client's would, puts it straight back. Only
-- that click: the cursor was empty when it was pressed.
function D.AfterClick(button, mb)
  if mb ~= "LeftButton" or not D.putBack then return end
  local mine = D.putBack == button and altOnly()
  D.putBack = nil
  if mine and cursorHasItem() and type(ClearCursor) == "function" then ClearCursor() end
end

-- A drag that got going during a pick, the drag being switched off too
-- late or not at all: what it picked up, at the start or where it was
-- let go, goes straight back.
function D.AfterDragStart()
  local justPicked = D.releasedAt and B.Now() - D.releasedAt < 0.25
  if (D.press or justPicked or (altOnly() and S.Active())) and cursorHasItem() and type(ClearCursor) == "function" then
    ClearCursor()
  end
end

function D.Release()
  local p = D.press
  if not p then return end
  D.press = nil
  D.releasedAt = B.Now()
  local e = D.HitTest(p.layout)
  if e then p.hover = e.key end
  if p.hover ~= p.down then
    D.pending = nil
    D.Pick(p.down, p.hover)
  elseif D.pending then
    local a = D.pending
    D.pending = nil
    D.Pick(a, p.down)
  else
    D.pending = p.down
    D.Paint()
    if not D.hinted then
      D.hinted = true
      B.Print("now Alt-click the last slot to sell, or Alt-drag across them; a plain click lets go")
    end
  end
end

function D.NoteSets(sel)
  if B.Settings().sellSets and not sel.setsReadable and not D.setsSaid then
    D.setsSaid = true
    B.Print("this client has no equipment sets VendorBro can read, so that safeguard has nothing to check")
  end
end

function D.Pick(a, b)
  local keys = D.Range(D.Layout(), a, b)
  if not keys then
    D.pending = b
    D.Paint()
    return
  end
  local sel = S.Preview(keys)
  D.NoteSets(sel)
  if #sel.sell == 0 then
    D.Paint()
    if #sel.keep > 0 then
      B.Printf("nothing to sell there; keeping %d: %s", #sel.keep, S.Reasons(sel.keep))
    else
      B.Print("nothing to sell there: those slots are empty")
    end
    return
  end
  D.sel = sel
  if S.QuickOK(sel) then
    local ok, why = S.Start(sel)
    if not ok then
      D.sel = nil
      if why then B.Print(why) end
    end
    D.Paint()
    return
  end
  D.OpenBox()
end

------------------------------------------------------------------------
-- The marks on the slots.
------------------------------------------------------------------------
D.STYLES = {
  sell = { fill = { 0.85, 0.1, 0.05, 0.35 }, edge = { 1, 0.25, 0.1, 0.95 } },
  keep = { edge = { 0.25, 1, 0.35, 0.95 }, label = "keep", labelColor = { 0.4, 1, 0.5 } },
  anchor = { fill = { 1, 0.82, 0, 0.15 }, edge = { 1, 0.82, 0, 1 } },
  range = { edge = { 0.8, 0.8, 0.8, 0.45 } },
}

local function color(t, c)
  if t.SetColorTexture then
    t:SetColorTexture(c[1], c[2], c[3], c[4])
  else
    t:SetTexture(c[1], c[2], c[3], c[4])
  end
end

function D.Overlay(button)
  local o = D.overlays[button]
  if not o then
    o = CreateFrame("Frame", nil, button)
    o:EnableMouse(false)
    o.fill = o:CreateTexture(nil, "OVERLAY")
    o.fill:SetAllPoints(o)
    local top = o:CreateTexture(nil, "OVERLAY")
    top:SetPoint("TOPLEFT", o, "TOPLEFT")
    top:SetPoint("TOPRIGHT", o, "TOPRIGHT")
    top:SetHeight(2)
    local bottom = o:CreateTexture(nil, "OVERLAY")
    bottom:SetPoint("BOTTOMLEFT", o, "BOTTOMLEFT")
    bottom:SetPoint("BOTTOMRIGHT", o, "BOTTOMRIGHT")
    bottom:SetHeight(2)
    local left = o:CreateTexture(nil, "OVERLAY")
    left:SetPoint("TOPLEFT", o, "TOPLEFT")
    left:SetPoint("BOTTOMLEFT", o, "BOTTOMLEFT")
    left:SetWidth(2)
    local right = o:CreateTexture(nil, "OVERLAY")
    right:SetPoint("TOPRIGHT", o, "TOPRIGHT")
    right:SetPoint("BOTTOMRIGHT", o, "BOTTOMRIGHT")
    right:SetWidth(2)
    o.edges = { top, bottom, left, right }
    o.label = o:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    o.label:SetPoint("BOTTOM", o, "BOTTOM", 0, 3)
    D.overlays[button] = o
  end
  if o:GetParent() ~= button then o:SetParent(button) end
  o:ClearAllPoints()
  o:SetAllPoints(button)
  local strata = button.GetFrameStrata and button:GetFrameStrata()
  if strata then o:SetFrameStrata(strata) end
  o:SetFrameLevel((button.GetFrameLevel and button:GetFrameLevel() or 0) + 6)
  return o
end

function D.Style(o, style)
  local s = D.STYLES[style]
  if s.fill then
    color(o.fill, s.fill)
    o.fill:Show()
  else
    o.fill:Hide()
  end
  for _, t in ipairs(o.edges) do
    color(t, s.edge)
    t:Show()
  end
  if s.label then
    o.label:SetText(s.label)
    o.label:SetTextColor(s.labelColor[1], s.labelColor[2], s.labelColor[3])
    o.label:Show()
  else
    o.label:Hide()
  end
  o.style = style
  o:Show()
end

-- What each slot on screen shows now, from the run, the pick, the press
-- or the first slot of an Alt-click pick.
function D.Marks()
  local want = {}
  if S.run then
    for _, e in ipairs(S.run.items) do
      if e.state == "wait" or e.state == "sent" then want[e.it.key] = "sell" end
    end
    for _, it in ipairs(S.run.sel.keep) do want[it.key] = "keep" end
  elseif D.sel then
    for _, it in ipairs(D.sel.sell) do want[it.key] = "sell" end
    for _, it in ipairs(D.sel.keep) do want[it.key] = "keep" end
  elseif D.press then
    local p = D.press
    local from = (p.hover ~= p.down) and p.down or (D.pending or p.down)
    p.sets = p.sets or S.SetItems()
    for _, k in ipairs(D.Range(p.layout, from, p.hover) or {}) do
      local it = S.Read(k.bag, k.slot)
      if it then
        want[k.key] = S.Judge(it, p.sets) and "keep" or "sell"
      else
        want[k.key] = "range"
      end
    end
  elseif D.pending then
    want[D.pending] = "anchor"
  end
  return want
end

function D.Paint()
  local want = D.Marks()
  local used = {}
  if next(want) then
    local layout = (D.press and D.press.layout) or D.Layout()
    for key, style in pairs(want) do
      local e = layout.byKey[key]
      if e then
        local o = D.Overlay(e.button)
        D.Style(o, style)
        used[o] = true
      end
    end
  end
  for _, o in pairs(D.overlays) do
    if not used[o] and o:IsShown() then o:Hide() end
  end
end

------------------------------------------------------------------------
-- The box.
------------------------------------------------------------------------
local AMBER = { 1, 0.75, 0.2 }
local GREEN = { 0.4, 1, 0.5 }

function D.BoxText()
  local f = D.box
  if not f or not f:IsShown() then return end
  local run = S.run
  if run then
    local c = S.Counts(run)
    f.title:SetText(string.format("Selling %d of %d", c.sold, #run.items))
    f.total:SetText("for " .. B.Money(c.value))
    f.sell:SetText("Selling")
    f.sell:Disable()
    f.cancel:SetText("Stop")
    f.opts:Disable()
    return
  end
  local sel = D.sel
  if not sel then return end
  local n = #sel.sell
  f.title:SetText(string.format("Sell %d item%s", n, n == 1 and "" or "s"))
  f.total:SetText(n > 0 and ("for " .. B.Money(sel.total)) or "")
  if #sel.keep > 0 then
    f.note:SetText(string.format("keeping %d: %s", #sel.keep, S.Reasons(sel.keep)))
  else
    f.note:SetText("nothing held back")
  end
  f.note:SetTextColor(GREEN[1], GREEN[2], GREEN[3])
  f.warn:SetText(n > S.BUYBACK
    and string.format("only the last %d sold can be bought back", S.BUYBACK) or "")
  f.sell:SetText("Sell")
  f.cancel:SetText("Cancel")
  f.opts:Enable()
  if n > 0 then f.sell:Enable() else f.sell:Disable() end
end

function D.SellNow()
  if S.run or not D.sel then return false end
  S.Refresh(D.sel)
  if #D.sel.sell == 0 then
    D.BoxText()
    D.Paint()
    return false
  end
  local ok, why = S.Start(D.sel)
  if not ok then
    if why then B.Print(why) end
    return false
  end
  D.BoxText()
  D.Paint()
  return true
end

-- Cancel, Escape or the box hidden: a run stops after the sales on their
-- way; a pick not yet sold is let go.
function D.CloseBox()
  if S.run then
    S.Stop("you stopped it")
    return
  end
  D.sel = nil
  if D.box and D.box:IsShown() then D.box:Hide() end
  D.Paint()
end

local function buildBox()
  local f = UI.Create("Frame", "VendorBroSellBox", UIParent, "BackdropTemplate")
  f:SetSize(320, 150)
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
  f.total = UI.Text(f, "GameFontHighlight", "", "CENTER")
  f.total:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -6)
  f.total:SetPoint("TOPRIGHT", f.title, "BOTTOMRIGHT", 0, -6)
  f.note = UI.Text(f, "GameFontNormalSmall", "", "CENTER")
  f.note:SetPoint("TOPLEFT", f.total, "BOTTOMLEFT", 0, -6)
  f.note:SetPoint("TOPRIGHT", f.total, "BOTTOMRIGHT", 0, -6)
  f.note:SetWordWrap(true)
  f.warn = UI.Text(f, "GameFontNormalSmall", "", "CENTER")
  f.warn:SetPoint("TOPLEFT", f.note, "BOTTOMLEFT", 0, -4)
  f.warn:SetPoint("TOPRIGHT", f.note, "BOTTOMRIGHT", 0, -4)
  f.warn:SetTextColor(AMBER[1], AMBER[2], AMBER[3])
  f.sell = UI.Button(f, "Sell", 84, 22, function() D.SellNow() end)
  f.sell:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 14)
  f.cancel = UI.Button(f, "Cancel", 84, 22, function() D.CloseBox() end)
  f.cancel:SetPoint("RIGHT", f.sell, "LEFT", -6, 0)
  f.opts = UI.Button(f, "Safeguards", 96, 22, function() D.ToggleOptions() end)
  f.opts:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 14)
  f:Hide()
  UI.WatchEscape(f, function() D.SellNow() end)
  f:HookScript("OnHide", function() if D.sel or S.run then D.CloseBox() end end)
  return f
end

function D.OpenBox()
  D.box = D.box or buildBox()
  D.box:Show()
  D.BoxText()
  UI.CenterOnCursor(D.box)
  D.Paint()
end

------------------------------------------------------------------------
-- The safeguards panel: /vb sell options, or Safeguards in the box. A
-- change is saved at once and the pick on screen is judged again.
------------------------------------------------------------------------
function D.SettingsChanged()
  if D.sel and not S.run then
    S.Refresh(D.sel)
    D.BoxText()
  end
  D.Paint()
  D.OptionsText()
end

local function moneyBox(f, key)
  local e = UI.EditBox(f, 70)
  local function commit(self)
    local text = self:GetText() or ""
    local c = B.ParseMoney(text)
    local st = B.Settings()
    if c == nil then
      B.Printf("could not read %q as gold; try 5, 2g50s or off", text)
    elseif c ~= st[key] then
      st[key] = c
      D.SettingsChanged()
    end
    self:SetText(st[key] > 0 and B.ShortMoney(st[key]) or "")
  end
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEditFocusLost", commit)
  e.commit = commit
  return e
end

local function label(f, text, y)
  local fs = UI.Text(f, "GameFontHighlightSmall", text, "LEFT")
  fs:SetPoint("TOPLEFT", f, "TOPLEFT", 20, y)
  return fs
end

local function buildOptions()
  local f = UI.Create("Frame", "VendorBroSellOptions", UIParent, "BackdropTemplate")
  f:SetSize(330, 310)
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  if f.SetBackdrop then
    f:SetBackdrop({
      bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
      edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
      tile = true, tileSize = 32, edgeSize = 32,
      insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
  end
  f.title = UI.Text(f, "GameFontNormal", "VendorBro: selling safeguards", "CENTER")
  f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -16)
  f.title:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -16)

  label(f, "Sell up to quality", -44)
  f.quality = UI.Button(f, "", 110, 20)
  f.quality:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, -40)
  if f.quality.RegisterForClicks then f.quality:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
  f.quality:SetScript("OnClick", function(_, mb)
    local st = B.Settings()
    local q = (tonumber(st.sellQuality) or 3) + (mb == "RightButton" and -1 or 1)
    if q > S.QUALITY_MAX then q = 0 elseif q < 0 then q = S.QUALITY_MAX end
    st.sellQuality = q
    D.SettingsChanged()
  end)

  label(f, "Keep gear above item level", -70)
  f.ilvl = UI.EditBox(f, 70)
  f.ilvl:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, -66)
  local function commitIlvl(self)
    local text = self:GetText() or ""
    local st = B.Settings()
    local n = (text == "" or string.lower(text) == "off") and 0 or tonumber(text)
    if not n or n < 0 then
      B.Printf("could not read %q as an item level; try 40 or off", text)
    elseif math.floor(n) ~= st.sellIlvl then
      st.sellIlvl = math.floor(n)
      D.SettingsChanged()
    end
    self:SetText(st.sellIlvl > 0 and tostring(st.sellIlvl) or "")
  end
  f.ilvl:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  f.ilvl:SetScript("OnEditFocusLost", commitIlvl)
  f.ilvl.commit = commitIlvl

  label(f, "Keep any slot worth over", -96)
  f.maxEach = moneyBox(f, "sellMaxEach")
  f.maxEach:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, -92)

  label(f, "Sell without the box under", -122)
  f.quick = moneyBox(f, "sellQuick")
  f.quick:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, -118)

  f.hint = UI.Text(f, "GameFontDisableSmall", "Blank is off; gold as 5, 2g50s or 75c. Without the box only for 12 slots or fewer, so all can be bought back. Right-click the quality to step down.", "LEFT")
  f.hint:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -142)
  f.hint:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, -142)
  f.hint:SetWordWrap(true)

  f.sets = UI.Check(f, "Keep anything in an equipment set", function(on)
    B.Settings().sellSets = on
    D.SettingsChanged()
  end)
  f.sets:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -186)
  f.boe = UI.Check(f, "Keep unbound Bind on Equip gear", function(on)
    B.Settings().sellKeepBoE = on
    D.SettingsChanged()
  end)
  f.boe:SetPoint("TOPLEFT", f.sets, "BOTTOMLEFT", 0, -2)
  f.on = UI.Check(f, "Alt-click or Alt-drag bag slots to sell", function(on)
    B.Settings().sellOn = on
    if not on then D.LetGo() end
    D.SettingsChanged()
  end)
  f.on:SetPoint("TOPLEFT", f.boe, "BOTTOMLEFT", 0, -2)

  f.done = UI.Button(f, "Done", 84, 22, function() f:Hide() end)
  f.done:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 14)
  f:Hide()
  UI.WatchEscape(f)
  f:HookScript("OnShow", function() D.OptionsText() end)
  return f
end

function D.OptionsText()
  local f = D.options
  if not f or not f:IsShown() then return end
  local st = B.Settings()
  f.quality:SetText(S.QualityText(tonumber(st.sellQuality) or 3))
  local function fill(e, text)
    if not (e.HasFocus and e:HasFocus()) then e:SetText(text) end
  end
  fill(f.ilvl, (st.sellIlvl or 0) > 0 and tostring(st.sellIlvl) or "")
  fill(f.maxEach, (st.sellMaxEach or 0) > 0 and B.ShortMoney(st.sellMaxEach) or "")
  fill(f.quick, (st.sellQuick or 0) > 0 and B.ShortMoney(st.sellQuick) or "")
  f.sets:SetChecked(st.sellSets and true or false)
  f.boe:SetChecked(st.sellKeepBoE and true or false)
  f.on:SetChecked(st.sellOn ~= false)
end

function D.ShowOptions()
  D.options = D.options or buildOptions()
  D.options:ClearAllPoints()
  if D.box and D.box:IsShown() then
    D.options:SetPoint("TOPLEFT", D.box, "TOPRIGHT", -6, 0)
  else
    D.options:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
  end
  D.options:Show()
  D.OptionsText()
end

function D.ToggleOptions()
  if D.options and D.options:IsShown() then
    D.options:Hide()
  else
    D.ShowOptions()
  end
end

------------------------------------------------------------------------
-- /vb sell
------------------------------------------------------------------------
local function onOff(v) return v and "on" or "off" end

function D.Status()
  local st = B.Settings()
  B.Printf("selling bag slots is %s: at a vendor, Alt-click the first and last slot, or Alt-drag across them", onOff(st.sellOn ~= false))
  B.Printf("  sells up to %s; keeps gear above item level: %s; keeps any slot worth over: %s",
    S.QualityText(tonumber(st.sellQuality) or 3),
    (st.sellIlvl or 0) > 0 and tostring(st.sellIlvl) or "off",
    B.ShortMoney(st.sellMaxEach))
  B.Printf("  keeps equipment set items: %s; keeps unbound BoE gear: %s; sells without the box under: %s",
    onOff(st.sellSets), onOff(st.sellKeepBoE), B.ShortMoney(st.sellQuick))
  B.Print("  /vb sell options | quality <grey..epic> | ilvl <n|off> | max <gold|off> | quick <gold|off> | sets on|off | boe on|off | on|off")
end

local function flag(arg)
  arg = string.lower(arg or "")
  if arg == "on" or arg == "yes" or arg == "true" then return true end
  if arg == "off" or arg == "no" or arg == "false" then return false end
  return nil
end

function D.Command(rest)
  local cmd, arg = string.match(rest or "", "^%s*(%S*)%s*(.-)%s*$")
  cmd = string.lower(cmd or "")
  local st = B.Settings()
  if cmd == "" then
    D.Status()
    return true
  elseif cmd == "options" or cmd == "config" or cmd == "safeguards" then
    D.ShowOptions()
    return true
  elseif cmd == "on" or cmd == "off" then
    st.sellOn = cmd == "on"
    if not st.sellOn then D.LetGo() end
    B.Printf("selling bag slots is %s", cmd)
  elseif cmd == "quality" then
    local q = S.ParseQuality(arg)
    if not q then
      B.Print("usage: /vb sell quality <grey, white, green, blue, epic, legendary, or 0-5>")
      return false
    end
    st.sellQuality = q
    B.Printf("sells up to %s; better is kept", S.QualityText(q))
  elseif cmd == "ilvl" then
    local n = (arg == "" or string.lower(arg) == "off") and 0 or tonumber(arg)
    if not n or n < 0 then
      B.Print("usage: /vb sell ilvl <item level|off>")
      return false
    end
    st.sellIlvl = math.floor(n)
    B.Printf("keeps gear above item level %s", st.sellIlvl > 0 and tostring(st.sellIlvl) or "off")
  elseif cmd == "max" or cmd == "worth" then
    local c = B.ParseMoney(arg)
    if not c or arg == "" then
      B.Print("usage: /vb sell max <gold, as 5 or 2g50s|off>")
      return false
    end
    st.sellMaxEach = c
    B.Printf("keeps any slot worth over %s", B.ShortMoney(c))
  elseif cmd == "quick" then
    local c = B.ParseMoney(arg)
    if not c or arg == "" then
      B.Print("usage: /vb sell quick <gold, as 5 or 2g50s|off>")
      return false
    end
    st.sellQuick = c
    if c > 0 then
      B.Printf("a pick worth under %s, of %d slots or fewer, sells without the box", B.ShortMoney(c), S.BUYBACK)
    else
      B.Print("every pick asks first")
    end
  elseif cmd == "sets" or cmd == "boe" then
    local v = flag(arg)
    if v == nil then
      B.Printf("usage: /vb sell %s on|off", cmd)
      return false
    end
    if cmd == "sets" then
      st.sellSets = v
      B.Printf("keeps items in equipment sets: %s", onOff(v))
    else
      st.sellKeepBoE = v
      B.Printf("keeps unbound Bind on Equip gear: %s", onOff(v))
    end
  else
    D.Status()
    return false
  end
  D.SettingsChanged()
  return true
end

------------------------------------------------------------------------
-- A kept slot says why in its tooltip while a pick is up.
------------------------------------------------------------------------
local function tooltipLine(tt, bag, slot)
  local list = (S.run and S.run.sel.keep) or (D.sel and D.sel.keep)
  if not list or type(bag) ~= "number" or type(slot) ~= "number" then return end
  local key = S.Key(bag, slot)
  for _, it in ipairs(list) do
    if it.key == key then
      tt:AddLine("VendorBro keeps this: " .. it.why, GREEN[1], GREEN[2], GREEN[3])
      tt:Show()
      return
    end
  end
end

if type(GameTooltip) == "table" and type(GameTooltip.SetBagItem) == "function" then
  hooksecurefunc(GameTooltip, "SetBagItem", function(tt, bag, slot) guard(tooltipLine, tt, bag, slot) end)
end

------------------------------------------------------------------------
-- The watch, while a vendor is open: follows the cursor through a press,
-- ends one whose release was missed, keeps the drag off while Alt is
-- held and back on once it is let go, and keeps the marks on the slots
-- as bags open, close or change.
------------------------------------------------------------------------
-- Lets go of everything: the press, a half-made pick, a pick not yet
-- sold, and the drag.
function D.LetGo()
  D.press = nil
  D.pending = nil
  D.putBack = nil
  if D.sel and not S.run then
    D.sel = nil
    if D.box and D.box:IsShown() then D.box:Hide() end
  end
  D.DragOn()
  D.Paint()
end

local since, hookSince = 0, 0

function D.Tick(elapsed)
  if D.press then
    if type(IsMouseButtonDown) == "function" and not IsMouseButtonDown("LeftButton") then
      D.Release()
    else
      local e = D.HitTest(D.press.layout)
      if e and e.key ~= D.press.hover then
        D.press.hover = e.key
        D.Paint()
      end
    end
  end
  since = since + elapsed
  hookSince = hookSince + elapsed
  if hookSince >= 1 then
    hookSince = 0
    D.HookAll()
  end
  if since < 0.1 then return end
  since = 0
  if altOnly() and S.Active() and not S.run then
    D.HookAll()
    for _, e in ipairs(D.Layout().list) do D.DragOff(e.button) end
  elseif not D.press and next(D.dragOff) then
    D.DragOn()
  end
  if D.pending or D.sel or S.run then D.Paint() end
end

D.watch = CreateFrame("Frame")
D.watch:Hide()
D.watch:SetScript("OnUpdate", function(_, elapsed) guard(D.Tick, elapsed or 0) end)

B.RegisterEvent("MERCHANT_SHOW", function()
  D.HookAll()
  D.watch:Show()
end)

B.RegisterEvent("MERCHANT_CLOSED", function()
  D.LetGo()
  D.watch:Hide()
end)

-- Alt pressed or let go: the watch acts on its next frame.
B.RegisterEvent("MODIFIER_STATE_CHANGED", function() since = 1 end, true)

B.RegisterEvent("PLAYER_REGEN_DISABLED", function()
  D.press = nil
  D.pending = nil
  D.Paint()
end, true)
B.RegisterEvent("PLAYER_REGEN_ENABLED", function()
  if not altOnly() then D.DragOn() end
end, true)

B.RegisterEvent("BAG_UPDATE_DELAYED", function()
  if D.sel and not S.run then
    S.Refresh(D.sel)
    if #D.sel.slots == 0 then return D.CloseBox() end
    D.BoxText()
  end
  if D.sel or D.pending or S.run then D.Paint() end
end, true)

B.Events:On("SELL_PROGRESS", function()
  D.BoxText()
  D.Paint()
end)

B.Events:On("SELL_DONE", function()
  D.sel = nil
  if D.box and D.box:IsShown() then D.box:Hide() end
  D.Paint()
end)
