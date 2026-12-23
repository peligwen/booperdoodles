-- Consumeration: slots and settings window (right-click the bar's status icon, or /cons). One row per
-- slot. Also the item menu you get by right-clicking an icon on the bar or clicking a square here:
-- the only way anything goes in a slot (nothing you use fills one).

local _, ns = ...
local C = ns.C

local CELL, NAME_W, PAD, ROW_H, STATUS_W = 26, 80, 14, 30, 116
local WIDTH = 440
local TOP = 44
local BTN_W, BTN_GAP = 98, 6
local FOOTER_H = 112

local win
local rows = {}

---------------------------------------------------------------------------
-- Picking items
---------------------------------------------------------------------------

-- Items in your bags that fit a slot, by name (not ones in your other elixir or potion slots).
function C:Candidates(def)
	local taken = {}
	if def.group then
		for i = 1, self:GroupCount(def.group) do
			local k = C.GroupKey(def.group, i)
			local s = self.char.slots[k]
			if k ~= def.key and s and s.item then taken[s.item] = true end
		end
	end
	local seen, list = {}, {}
	C.EachBagItem(function(id)
		if not seen[id] then
			seen[id] = true
			-- A fishing pole takes both hands, so lures are for the Weapon slot only.
			if not taken[id] and self:ItemFits(id, def.cat) and not (def.key == "offhand" and self:IsLure(id)) then
				list[#list + 1] = id
			end
		end
	end)
	table.sort(list, function(a, b) return C.ItemName(a) < C.ItemName(b) end)
	return list
end

-- What fits in your bags, then "empty". The slot's own item stays in the list even when you've none
-- left (and still does after you pick another, until the window closes), so you can always go back to it.
local EMPTY = false
local kept = {} -- [slot key] = item that was in the slot but isn't in your bags
function C:ForgetKept() wipe(kept) end
function C:SlotRound(def)
	local list = self:Candidates(def)
	local slot = self.char.slots[def.key]
	local cur = slot and slot.item
	local function has(id)
		for _, v in ipairs(list) do
			if v == id then return true end
		end
		return false
	end
	if cur and not has(cur) then kept[def.key] = cur end
	local keep = kept[def.key]
	if keep and not has(keep) then
		local pos, name = #list + 1, C.ItemName(keep)
		for i, v in ipairs(list) do
			if name < C.ItemName(v) then
				pos = i
				break
			end
		end
		table.insert(list, pos, keep)
	end
	list[#list + 1] = EMPTY
	return list, cur
end

local function step(round, current, dir)
	local idx = #round -- empty
	for i, v in ipairs(round) do
		if current and v == current then idx = i end
	end
	return round[(idx - 1 + dir) % #round + 1]
end

-- An item held on the cursor goes in the slot.
function C:AssignFromCursor(key)
	local kind, id = GetCursorInfo()
	if kind ~= "item" or not id then return false end
	ClearCursor()
	local def = C.SLOT_BY_KEY[key]
	if not C.ItemSpell(id) then
		self:Print("%s can't be used, so it can't go in a slot.", C.ItemName(id))
		return true
	end
	if def.cat == "food" and self:IsPlainFood(id) then
		self:Print("%s gives no buff, so it can't go in the Food slot.", C.ItemName(id))
		return true
	end
	self:Assign(key, id)
	self:Print("%s: %s.", def.label, C.ItemName(id))
	return true
end

local function refresh()
	pcall(C.Evaluate, C)
	C:RefreshWindow()
end

-- The next (dir 1) or previous (dir -1) item in your bags for a slot, then empty, then round again.
function C:StepSlot(def, dir)
	local round, cur = self:SlotRound(def)
	if #round == 1 then -- only "empty", and it's empty already
		self:Print("No %s in your bags. Drop one on the square (or get some) to put it in.", C.CAT_TEXT[def.cat])
		return
	end
	self:Assign(def.key, step(round, cur, dir) or nil)
	refresh()
end

-- The game's own right-click menus (false on a client without them).
local function Menu(owner, build)
	if not (MenuUtil and MenuUtil.CreateContextMenu) then return false end
	return (pcall(MenuUtil.CreateContextMenu, owner, build))
end
local function CLOSE() return MenuResponse and MenuResponse.Close end

local function MenuIcon(id)
	return "|T" .. tostring(C.ItemIcon(id)) .. ":16:16:0:0:64:64:4:60:4:60|t "
end

-- "Buff it gives": what counts as this slot being up. Its item's own buff (by the item's use and
-- name), or one you pick from the buffs on you now: for an item whose buff goes by another name.
local function BuffMenu(self, root, key)
	local slot = self.char.slots[key]
	local sub = root:CreateButton("Buff it gives: " .. (slot.buff or "its own"))
	sub:CreateRadio("Its own (" .. (self:SlotBuffText(key, true) or "?") .. ")",
		function() return slot.buff == nil end,
		function()
			self:SetSlotBuff(key, nil)
			refresh()
			return CLOSE()
		end)
	local list = self:BuffChoices()
	if not list then
		sub:CreateTitle("|cff999999Your buffs can't be read in combat.|r")
		return
	end
	if slot.buff then -- still listed when it isn't on you now
		local has = false
		for _, n in ipairs(list) do has = has or n == slot.buff end
		if not has then table.insert(list, 1, slot.buff) end
	end
	if #list == 0 then
		sub:CreateTitle("|cff999999No buffs with a time limit on you now.|r")
		return
	end
	sub:CreateTitle("Or one of these on you now:")
	for _, name in ipairs(list) do
		sub:CreateRadio(name,
			function() return slot.buff == name end,
			function()
				self:SetSlotBuff(key, name)
				refresh()
				return CLOSE()
			end)
	end
end

-- Right-click an icon on the bar, or click a square in the window: what fits in your bags, each
-- with how many you have, to pick from; and empty. False when the game has no menus to show.
function C:OpenSlotMenu(key, owner, fromBar)
	local def = C.SLOT_BY_KEY[key]
	if not def or not self.char then return false end
	-- Ask the game for any item text it hasn't loaded, so every elixir is in the list.
	C.EachBagItem(function(id) pcall(self.StaticCategory, self, id) end)
	local list, cur = self:SlotRound(def)
	local shown = Menu(owner, function(_, root)
		root:CreateTitle(def.label)
		local any = false
		for _, id in ipairs(list) do
			if id ~= EMPTY then
				any = true
				local n = C.Count(id)
				local count = (n > 0) and (" |cff999999x" .. n .. "|r") or " |cffff6060x0|r"
				root:CreateRadio(MenuIcon(id) .. C.ItemName(id) .. count,
					function() return cur == id end,
					function()
						self:Assign(key, id)
						refresh()
						return CLOSE()
					end)
			end
		end
		if not any then
			root:CreateTitle("|cff999999No " .. C.CAT_TEXT[def.cat] .. " in your bags.|r")
		end
		root:CreateDivider()
		if cur and def.cat ~= "weapon" then BuffMenu(self, root, key) end
		if cur then
			root:CreateButton("Clear this slot", function()
				self:Assign(key, nil)
				refresh()
				return CLOSE()
			end)
		end
		if fromBar then
			root:CreateButton("Slots and settings...", function()
				self:ShowWindow()
				return CLOSE()
			end)
		end
	end)
	if not shown and fromBar then self:ShowWindow() end -- no menus: the window does it
	return shown
end

---------------------------------------------------------------------------
-- The squares
---------------------------------------------------------------------------
local onCellEnter

-- Click: pick from your bags. Right-click: clear. Mouse wheel: step through them. Shift-click while
-- typing in chat: link it. Drop an item on it: that one.
local function onCellClick(self, mouse)
	local def = self.def
	if not def or C.JustDragged() then return end
	if C:AssignFromCursor(def.key) then
		refresh()
		return
	end
	local slot = C.char.slots[def.key]
	if mouse == "RightButton" then
		C:Assign(def.key, nil)
		refresh()
	elseif C.LinkClick() and C.ChatBox() then
		C.LinkInChat(slot and slot.item)
		return
	elseif not C:OpenSlotMenu(def.key, self) then
		C:StepSlot(def, 1) -- no menus on this client: step through them instead
	end
	if self:IsMouseOver() then onCellEnter(self) end
end

local function onCellWheel(self, delta)
	if not self.def or GetCursorInfo() then return end
	C:StepSlot(self.def, (delta < 0) and 1 or -1)
	if self:IsMouseOver() then onCellEnter(self) end
end

onCellEnter = function(self)
	local def = self.def
	if not def then return end
	local slot = C.char.slots[def.key]
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	if slot and slot.item and GameTooltip.SetItemByID then
		GameTooltip:SetItemByID(slot.item)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(def.label .. " slot", 1, 0.82, 0)
	else
		GameTooltip:AddLine(def.label .. " slot")
		GameTooltip:AddLine(slot and slot.item and C.ItemName(slot.item) or "empty", 1, 1, 1)
	end
	if slot and slot.item then
		local buffs = C:SlotBuffText(def.key)
		if buffs then GameTooltip:AddLine("Counts as up with: " .. buffs, 0.8, 0.8, 0.8, true) end
		local knock = C:KnockNote(def.key)
		if knock then GameTooltip:AddLine(knock, 1, 0.6, 0.2, true) end
	end
	if def.key == "offhand" then
		GameTooltip:AddLine("Only on the bar while you hold a weapon in your off hand.", 0.7, 0.7, 0.7, true)
	end
	GameTooltip:AddLine("Click: pick from your bags. Scroll: step through them. Right-click: clear. Or drop an item here.", 0.6, 0.8, 1, true)
	GameTooltip:AddLine("Drag onto another row: change the order (top goes first).", 0.6, 0.8, 1, true)
	GameTooltip:Show()
end

local function makeCell(parent)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(CELL, CELL)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAllPoints()
	b.bg:SetColorTexture(0, 0, 0, 0.55)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetPoint("TOPLEFT", 1, -1)
	b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
	b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	b:SetScript("OnClick", onCellClick)
	b:EnableMouseWheel(true)
	b:SetScript("OnMouseWheel", onCellWheel)
	b:SetScript("OnReceiveDrag", function(self)
		if self.def and C:AssignFromCursor(self.def.key) then refresh() end
	end)
	b:SetScript("OnEnter", onCellEnter)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	-- Drag a square onto another row: change the order.
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnDragStart", function(self)
		if self.def and not GetCursorInfo() then
			C:StartSlotDrag(self.def.key, self.icon:GetTexture(), function()
				local list = {}
				for _, r in ipairs(rows) do
					if r:IsShown() and r.cell.def then list[#list + 1] = { frame = r, key = r.cell.def.key } end
				end
				return list
			end, false, function() return C:WindowDefs() end)
		end
	end)
	b:SetScript("OnDragStop", function() C:StopSlotDrag() end)
	return b
end

local function makeRow()
	local r = CreateFrame("Frame", nil, win)
	r:SetSize(WIDTH - 2 * PAD, CELL)
	r.label = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	r.label:SetPoint("LEFT", 0, 0)
	r.label:SetWidth(NAME_W - 6)
	r.label:SetJustifyH("LEFT")
	r.label:SetWordWrap(false)
	r.cell = makeCell(r)
	r.cell:SetPoint("LEFT", r, "LEFT", NAME_W, 0)
	r.item = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.item:SetPoint("LEFT", r.cell, "RIGHT", 8, 0)
	r.item:SetPoint("RIGHT", r, "RIGHT", -STATUS_W, 0)
	r.item:SetJustifyH("LEFT")
	r.item:SetWordWrap(false)
	r.status = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.status:SetPoint("RIGHT", r, "RIGHT", 0, 0)
	r.status:SetWidth(STATUS_W - 6)
	r.status:SetJustifyH("RIGHT")
	r.status:SetWordWrap(false)
	return r
end

---------------------------------------------------------------------------
-- Settings: menus to choose from, boxes to tick
---------------------------------------------------------------------------
local function tooltipFor(b, tip)
	if not tip then return end
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		for line in tostring(type(tip) == "function" and tip() or tip):gmatch("[^\n]+") do
			GameTooltip:AddLine(line, 1, 1, 1, true)
		end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function makeButton(parent, text, width, onClick, tip)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(width, 22)
	b:SetText(text)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnClick", onClick)
	tooltipFor(b, tip)
	return b
end

-- The value after (or, with dir -1, before) cur in a list, going round.
local function cycle(list, cur, dir)
	for i, v in ipairs(list) do
		if v == cur then return list[(i - 1 + dir) % #list + 1] end
	end
	return list[1]
end

-- A button that shows a setting and opens a menu of its choices. options() returns { value, text }
-- pairs; set(value) changes it. Where the game has no menus, clicks step through them instead
-- (right-click back).
local function makeChoice(parent, title, options, get, set, tip)
	return makeButton(parent, "", BTN_W, function(self, mouse)
		local list = options()
		local shown = Menu(self, function(_, root)
			root:CreateTitle(title)
			for _, o in ipairs(list) do
				root:CreateRadio(o[2], function() return get() == o[1] end, function()
					set(o[1])
					return CLOSE()
				end)
			end
		end)
		if not shown then
			local values = {}
			for i, o in ipairs(list) do values[i] = o[1] end
			set(cycle(values, get(), (mouse == "RightButton") and -1 or 1))
		end
	end, tip)
end

-- A tick box with its label (the label is part of what you click).
local function makeCheck(parent, label, get, set, tip)
	local b = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	b:SetSize(24, 24)
	for _, k in ipairs({ "text", "Text" }) do -- the template's own label, not used
		local fs = rawget(b, k)
		if type(fs) == "table" and fs.SetText then fs:SetText("") end
	end
	b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.label:SetPoint("LEFT", b, "RIGHT", 2, 1)
	b.label:SetText(label)
	b:SetHitRectInsets(0, -130, 0, 0)
	b:SetScript("OnClick", function()
		set(not get())
		if PlaySound and SOUNDKIT then
			pcall(PlaySound, get() and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		end
		C:RefreshWindow(true)
	end)
	tooltipFor(b, tip)
	return b
end

local SHOW_TEXT = { always = "Show: Always", raid = "Show: In raids", group = "Show: In groups", never = "Show: Hidden" }
local SHOW_OPTIONS = {
	{ "always", "Always" }, { "raid", "In raids" }, { "group", "In groups" }, { "never", "Hidden (your key still works)" },
}
local WARN_STEPS = { 2, 5, 10, 15 }

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
function C:ClearAll()
	for _, def in ipairs(C.SLOTS) do self:Assign(def.key, nil) end
	self:Print("All tracked slots cleared. Right-click an icon on the bar (or click a square here) to pick their items again.")
	refresh()
end

if StaticPopupDialogs then
	StaticPopupDialogs.CONSUMERATION_CLEAR_ALL = {
		text = "Clear every slot Consumeration is tracking?\nYou'll pick their items again yourself.",
		button1 = _G.YES or "Yes",
		button2 = _G.NO or "No",
		OnAccept = function() C:ClearAll() end,
		timeout = 0,
		whileDead = true,
		hideOnEscape = true,
		preferredIndex = 3,
	}
end

local function createWindow()
	win = CreateFrame("Frame", "ConsumerationWindow", UIParent, "BackdropTemplate")
	win:SetFrameStrata("DIALOG")
	win:SetMovable(true)
	win:EnableMouse(true)
	win:RegisterForDrag("LeftButton")
	win:SetClampedToScreen(true)
	win:SetScript("OnDragStart", win.StartMoving)
	win:SetScript("OnDragStop", win.StopMovingOrSizing)
	win:SetBackdrop({
		bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
		edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true, tileSize = 32, edgeSize = 24,
		insets = { left = 6, right = 6, top = 6, bottom = 6 },
	})
	win:SetPoint("CENTER")
	win:Hide()
	win:SetScript("OnHide", function() wipe(kept) end)
	table.insert(UISpecialFrames, "ConsumerationWindow")

	local t = win:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	t:SetPoint("TOPLEFT", PAD, -14)
	t:SetText("Consumeration")
	win.who = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	win.who:SetPoint("LEFT", t, "RIGHT", 10, -1)

	local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -4, -4)

	-- footer: four settings, then Clear all and two tick boxes, then a hint
	win.footer = CreateFrame("Frame", nil, win)
	win.footer:SetSize(WIDTH - 2 * PAD, FOOTER_H - 12)
	win.show = makeChoice(win.footer, "Show the bar", function() return SHOW_OPTIONS end,
		function() return C.db.show end,
		function(v)
			C.db.show = v
			C:MarkDirty()
			C:RefreshWindow(true)
		end,
		"When the bar shows: always, only in a raid group or raid instance, in any group, dungeon or raid, or never. Your key works either way.")
	win.show:SetPoint("TOPLEFT", 0, 0)
	win.elixirs = makeChoice(win.footer, "Elixir slots", function()
			local list = {}
			for n = 1, C.MAX_ELIXIRS do list[n] = { n, tostring(n) } end
			return list
		end,
		function() return C:ElixirCount() end,
		function(n)
			C.char.elixirs = n
			if InCombatLockdown() then C:Print("The bar changes size after combat.") end
			refresh()
		end,
		"How many elixir slots you have (1-" .. C.MAX_ELIXIRS .. "). Elixirs, jujus, scrolls and other buff items share them.")
	win.elixirs:SetPoint("LEFT", win.show, "RIGHT", BTN_GAP, 0)
	win.potions = makeChoice(win.footer, "Potion slots", function()
			local list = {}
			for n = 1, C.MAX_POTIONS do list[n] = { n, tostring(n) } end
			return list
		end,
		function() return C:PotionCount() end,
		function(n)
			C.char.potions = n
			if InCombatLockdown() then C:Print("The bar changes size after combat.") end
			refresh()
		end,
		"How many potion slots you have (1-" .. C.MAX_POTIONS .. "). Once you've picked a potion they're always on the bar. " ..
		"Click a potion's icon to drink it, in combat too. Your key never drinks potions.")
	win.potions:SetPoint("LEFT", win.elixirs, "RIGHT", BTN_GAP, 0)
	win.warn = makeChoice(win.footer, "Refresh below", function()
			local list, mine = {}, false
			for _, m in ipairs(WARN_STEPS) do
				list[#list + 1] = { m, m .. " minutes" }
				if m == C.db.warn then mine = true end
			end
			if not mine then -- set with /cons warn
				list[#list + 1] = { C.db.warn, C.db.warn .. " minutes" }
				table.sort(list, function(a, b) return a[1] < b[1] end)
			end
			return list
		end,
		function() return C.db.warn end,
		function(m)
			C.db.warn = m
			refresh()
		end,
		"Your key refreshes buffs below this time. Long buffs turn yellow at 10 minutes and orange at 5. Short buffs use proportional warnings.")
	win.warn:SetPoint("LEFT", win.potions, "RIGHT", BTN_GAP, 0)
	win.clear = makeButton(win.footer, "Clear all", BTN_W, function(_, mouse)
		if mouse == "RightButton" then return end
		if StaticPopup_Show and StaticPopupDialogs and StaticPopupDialogs.CONSUMERATION_CLEAR_ALL then
			StaticPopup_Show("CONSUMERATION_CLEAR_ALL")
		else
			C:ClearAll()
		end
	end, "Clears every slot you're tracking, so nothing is on the bar until you pick again (asks first).")
	win.clear:SetPoint("TOPLEFT", win.show, "BOTTOMLEFT", 0, -5)
	win.chat = makeCheck(win.footer, "Chat reminders", function() return C.db.chat end, function(v) C.db.chat = v end,
		"Reminders in chat: when something wears off, after a wipe or dying, on a ready check, and when you enter a raid.")
	win.chat:SetPoint("TOPLEFT", win.elixirs, "BOTTOMLEFT", -2, -4)
	win.sound = makeCheck(win.footer, "Ready check sound", function() return C.db.sound end, function(v) C.db.sound = v end,
		"A sound on a ready check when you're missing something.")
	win.sound:SetPoint("TOPLEFT", win.potions, "BOTTOMLEFT", -2, -4)
	win.hint = win.footer:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	win.hint:SetPoint("TOPLEFT", win.clear, "BOTTOMLEFT", 0, -7)
	win.hint:SetWidth(WIDTH - 2 * PAD)
	win.hint:SetJustifyH("LEFT")
	win.hint:SetText("Only what you pick goes in a slot. Click a square to pick from your bags (or scroll over it), right-click it to clear it, or drop an item on it. Drag squares to reorder: top goes first.")
end

function C:RefreshWindow(force)
	if not win or (not win:IsShown() and not force) then return end
	local defs = self:WindowDefs()
	for i, def in ipairs(defs) do
		local r = rows[i] or makeRow()
		rows[i] = r
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", win, "TOPLEFT", PAD, -(TOP + (i - 1) * ROW_H))
		r:Show()
		r.cell.def = def
		r.label:SetText(def.label)
		local slot = self.char.slots[def.key]
		local id = slot and slot.item
		r.cell.icon:SetTexture(id and C.ItemIcon(id) or def.icon)
		r.cell.icon:SetDesaturated(not id)
		r.cell.icon:SetAlpha(id and 1 or 0.4)
		local st = self:StateFor(def.key)
		if id then
			local cnt = st and st.slot and st.slot.item == id and st.count or C.Count(id)
			r.item:SetText(C.ItemName(id) .. "  " .. ((cnt > 0) and ("|cff999999x" .. cnt .. "|r") or "|cffff6060x0|r"))
		else
			r.item:SetText("|cff777777empty|r")
		end
		local text = ""
		if st and (st.assigned or st.status ~= "na" or st.why ~= "nothing in this slot") then
			text = self:StateText(st)
		elseif not st and def.key == "offhand" then
			text = "|cff888888no off-hand weapon|r"
		end
		r.status:SetText(text)
	end
	for i = #defs + 1, #rows do rows[i]:Hide() end

	local footerTop = TOP + #defs * ROW_H + 6
	win.footer:ClearAllPoints()
	win.footer:SetPoint("TOPLEFT", win, "TOPLEFT", PAD, -footerTop)
	win:SetSize(WIDTH, footerTop + FOOTER_H)

	local key = self:KeyText()
	win.who:SetText(key and ("consume next: " .. key .. " or click the status icon") or "consume next: click the status icon")
	win.show:SetText(SHOW_TEXT[self.db.show] or SHOW_TEXT.always)
	win.elixirs:SetText("Elixir slots: " .. self:ElixirCount())
	win.potions:SetText("Potion slots: " .. self:PotionCount())
	win.warn:SetText("Warn: " .. self.db.warn .. " min")
	win.chat:SetChecked(self.db.chat and true or false)
	win.sound:SetChecked(self.db.sound and true or false)
end

local function openWindow(self)
	if not win then createWindow() end
	pcall(self.Evaluate, self)
	-- Ask the game for any item text it hasn't loaded, so every elixir shows up when you click.
	C.EachBagItem(function(id) pcall(self.StaticCategory, self, id) end)
	win:Show()
	if win.Raise then win:Raise() end
	self:RefreshWindow()
end

function C:ShowWindow()
	if not self.char then return end
	if not (win and win:IsShown()) then openWindow(self) end
end

function C:ToggleWindow()
	if not self.char then return end
	if win and win:IsShown() then
		win:Hide()
	else
		openWindow(self)
	end
end

---------------------------------------------------------------------------
-- Options > AddOns: where the game keeps addon settings, a way to the window.
---------------------------------------------------------------------------
C:On("PLAYER_LOGIN", function(self)
	if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
	local panel = CreateFrame("Frame")
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("Consumeration")
	local text = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
	text:SetWidth(560)
	text:SetJustifyH("LEFT")
	text:SetText("Slots and settings are in Consumeration's own window: right-click the bar's status icon, or type /cons.\n\n" ..
		"Click an icon on the bar to use it, right-click it to pick its item, shift-drag to reorder or move the bar. " ..
		"Bind the consume-next key under Key Bindings > AddOns > Consumeration.")
	local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	open:SetSize(200, 24)
	open:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -14)
	open:SetText("Open slots and settings")
	open:SetScript("OnClick", function()
		if SettingsPanel and HideUIPanel then pcall(HideUIPanel, SettingsPanel) end
		self:ShowWindow()
	end)
	local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, panel, "Consumeration")
	if ok and category then pcall(Settings.RegisterAddOnCategory, category) end
end)
