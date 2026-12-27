-- Bar None: hover over a spell and press a key.
-- Works on anything that shows a spell's tooltip: the spellbook, talents, action bars, our window.

local _, ns = ...
local B = ns.B
local safe = B.safe

local MOUSE = { MiddleButton = "BUTTON3" }
for i = 4, 31 do MOUSE["Button" .. i] = "BUTTON" .. i end
local MODIFIER_KEYS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
	LMETA = true, RMETA = true, UNKNOWN = true }

local banner

-- The spell whose tooltip is up (its ID), or nil.
function B.HoveredSpell()
	if not GameTooltip:IsShown() then return nil end
	local _, id
	if TooltipUtil and TooltipUtil.GetDisplayedSpell then
		_, id = safe(TooltipUtil.GetDisplayedSpell, GameTooltip)
	elseif GameTooltip.GetSpell then
		_, id = safe(GameTooltip.GetSpell, GameTooltip)
	end
	if B.issecret(id) or type(id) ~= "number" then return nil end
	return id
end

local function WithModifiers(key)
	local out = ""
	if IsAltKeyDown() then out = out .. "ALT-" end
	if IsControlKeyDown() then out = out .. "CTRL-" end
	if IsShiftKeyDown() then out = out .. "SHIFT-" end
	if IsMetaKeyDown and IsMetaKeyDown() then out = out .. "META-" end
	return out .. key
end

local function Say(text, good)
	banner.text:SetText(text)
	if good then banner.text:SetTextColor(0.4, 1, 0.4) else banner.text:SetTextColor(1, 0.5, 0.4) end
end

-- One press while binding. Returns true when it was ours, so the game doesn't act on it too.
function B:BindPress(key)
	if key == "ESCAPE" then
		self:StopBinding()
		return true
	end
	if MODIFIER_KEYS[key] then return false end
	local spell = B.HoveredSpell()
	if not spell then return false end -- so you can still open your spellbook
	if key == "DELETE" or key == "BACKSPACE" then
		local n = self:RemoveSpell(spell)
		Say(n > 0 and ((B.SpellInfo(spell) or "It") .. " has no key now.") or "That spell has no key.", n > 0)
		return true
	end
	local ok, text = self:Set(WithModifiers(key), spell)
	Say(text, ok)
	return true
end

local function Build()
	banner = CreateFrame("Frame", "BarNoneBanner", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	banner:SetFrameStrata("FULLSCREEN_DIALOG")
	banner:SetSize(520, 58)
	banner:SetPoint("TOP", UIParent, "TOP", 0, -90)
	if banner.SetBackdrop then
		banner:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
		banner:SetBackdropColor(0, 0, 0, 0.85)
		banner:SetBackdropBorderColor(1, 0.82, 0.38, 0.9)
	end
	local title = banner:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOP", 0, -10)
	title:SetText("Hover over a spell and press a key. Delete clears it. Esc when you're done.")
	banner.text = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	banner.text:SetPoint("BOTTOM", 0, 12)
	banner.text:SetWidth(500)
	banner.text:SetWordWrap(false)
	banner:Hide()
	banner:SetScript("OnKeyDown", function(self, key)
		if InCombatLockdown() then return end -- what's passed on can't change in combat
		self:SetPropagateKeyboardInput(not B:BindPress(key))
	end)
	B.banner = banner
end

function B:StartBinding()
	if InCombatLockdown() then
		self:Print("Keys can't change in combat.")
		return
	end
	if not banner then Build() end
	self.binding = true
	banner:SetPropagateKeyboardInput(true)
	banner:EnableKeyboard(true)
	Say("Your spellbook, talents and action bars all work.", true)
	banner:Show()
	if self.RefreshWindow then self:RefreshWindow() end
end

function B:StopBinding()
	if not self.binding then return end
	self.binding = false
	banner:Hide() -- hidden frames don't get keys
	if self.RefreshWindow then self:RefreshWindow() end
end

B:On("GLOBAL_MOUSE_DOWN", function(self, button)
	if self.binding and MOUSE[button] then self:BindPress(MOUSE[button]) end
end)

B:On("PLAYER_REGEN_DISABLED", function(self)
	if self.binding then
		self:StopBinding()
		self:Print("Stopped setting keys: you're in combat.")
	end
end)
