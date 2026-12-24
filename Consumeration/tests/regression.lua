-- Offline only. Run from AddOns with lua Consumeration/tests/regression.lua
assert(not GetBuildInfo)
assert(loadfile("Consumeration/Window.lua"))
local now, combat, weapon, ms = 100, false, 11, 601000
local aura, events = nil, {}
local function noop() end
GetTime = function() return now end
InCombatLockdown = function() return combat end
GetInventoryItemID = function(_, inv) if inv == 16 then return weapon end end
C_UnitAuras = { GetAuraDataByIndex = function(_, i) if i == 1 then return aura end end }
C_PaperDollInfo = { GetTemporaryEnchantmentInfo = function(inv)
	if inv == 16 then return { remainingTimeMs = ms } end
end }
local C = {
	HUGE = 1e9, FmtLong = tostring, FmtShort = tostring, issecret = function() return false end,
	safe = function(f, ...) if f then return f(...) end end,
	flag = function(_, fallback) return fallback end,
	On = function(_, event, fn) events[event] = events[event] or fn end,
	Count = function() return 10 end, ItemClass = function() return 2, 0 end,
	ItemSpell = function() return 3 end, ItemCooldown = noop, ItemGap = noop, Notice = noop,
	ItemName = function(id) return "item " .. id end, MarkDirty = noop,
	char = { slots = {flask={item=1,buff="Test"}, weapon={item=2},
		food={item=3,buff="Well Fed"}, potion={item=4,buff="Potion"}} }
}
assert(loadfile("Consumeration/Tracker.lua"))("Consumeration", {C=C})
C.IsLure = function() return false end
C.SlotBuffs = function(_, _, slot) return {[slot.buff]=true} end
local function probe(key, warn)
	C:ScanAuras()
	C:ScanWeapons()
	local st = C:SlotState(C.SLOT_BY_KEY[key or "flask"], now, warn or 300)
	C.states = {st}
	return st
end
-- due: a plain click uses it (missing, or below the Warn time).
local function due(key) return C:SlotUse(key, false) ~= nil end
local function check(stage, isDue, warn)
	local st = probe("flask", warn)
	assert((st.stage or st.status) == stage)
	local fight = combat
	combat = false
	assert(due("flask") == isDue)
	combat = fight
	return st
end
-- Mock the HUD and use the real count cache and duration formatter.
local buttons = {}
local function frame()
	-- Methods are capitalized; the addon's own fields are not.
	local f = setmetatable({}, {__index=function(_, k) if k:find("^%u") then return noop end end})
	f.CreateAnimationGroup, f.CreateAnimation = frame, frame
	f.CreateTexture = function()
		local t = frame()
		f.firstTexture = f.firstTexture or t
		return t
	end
	f.CreateFontString = function()
		local label = frame()
		label.SetFont = function(_, _, size, flags) label.size,label.flags=size,flags end
		label.SetText = function(_, text) label.text=text end
		label.SetTextColor = function(_, r,g,b) label.color={r,g,b} end
		return label
	end
	return f
end
CreateFrame = function(kind, _, parent)
	local f = frame()
	f.GetParent = function() return parent end
	if kind == "Button" then buttons[#buttons+1] = f end
	return f
end
local stock, reads = 10, 0
GetItemCount=function() reads=reads+1; return stock end
local ns={}
assert(loadfile("Consumeration/Core.lua"))("Consumeration",ns)
C.FmtShort, C.Count, C.Paint = ns.C.FmtShort, ns.C.Count, ns.C.Paint
assert(loadfile("Consumeration/UI.lua"))("Consumeration", {C=C})
local flask,potion,offhand
for _,button in ipairs(buttons) do
	if type(button.def)=="table" and button.def.key=="flask" then flask=button end
	if type(button.def)=="table" and button.def.key=="potion" then potion=button end
	if type(button.def)=="table" and button.def.key=="offhand" then offhand=button end
end
C.uiReady=true
C.ItemIcon=noop
C.RefreshWindow=noop
flask.IsShown=function()return true end
local border,grey,shown
flask.Show=function() shown=true end
flask.Hide=function() shown=false end
flask.icon.SetDesaturated=function(_,v) grey=v end
flask.bg.SetColorTexture=function(_,r,g,b)border={r,g,b} end
local function expectBorder(r,g,b)
	C:UpdateUI()
	assert(border[1]==r and border[2]==g and border[3]==b)
end
aura = {name="Test",spellId=2,auraInstanceID=1,expirationTime=701,duration=1800}
assert(not C:NeedsAttention(check("up",false)))
C.db={point="TOPLEFT",relPoint="BOTTOMLEFT",show="always"}
C:LayoutHUD()
assert(shown,"Healthy assigned flask should stay on the bar")
combat=true
local before=reads
expectBorder(0.15,0.8,0.15)
assert(reads==before and flask.tag.text=="10" and flask.text.text=="10m")
assert(flask.text.size>flask.tag.size and flask.text.flags=="OUTLINE" and flask.tag.flags=="OUTLINE")
local state=C.states[1]
state.key,state.left,state.count="offhand",7200,120
offhand.IsShown=function()return true end
C:UpdateUI()
assert(offhand.text.text=="2h" and offhand.tag.text=="99+" and offhand.tag.size==7)
state.count=12
C:UpdateUI()
assert(offhand.tag.size==9 and offhand.oh.text:find("OH"))
offhand.IsShown=noop
combat=false
aura.expirationTime=nil
now=101
assert(C:NeedsAttention(check("soon",false)))
assert(not C:SlotUse("flask",false))
combat=true
expectBorder(1,210/255,0)
now=401
check("low",false)
expectBorder(1,128/255,0)
assert(flask.text.text=="5m")
now=402
check("low",true)
assert(not due("flask"),"Icons are set up before a fight, not during it")
now=656
check("low",true)
for _,v in ipairs({{150,"99+",1,1},{99,"99",1,1},{6,"6",1,1},{5,"5",210/255,0},
	{3,"3",210/255,0},{2,"2",128/255,0},{1,"1",128/255,0},{0,"0",0.2,0.2}}) do
	stock=v[1]
	probe("flask")
	expectBorder(1,128/255,0)
	assert(not grey and flask.text.text=="45s" and flask.tag.text==v[2])
	assert(flask.tag.color[2]==v[3] and flask.tag.color[3]==v[4])
end
now=701
check("missing",false)
expectBorder(1,0.2,0.2)
assert(grey and flask.text.text=="" and flask.tag.text=="0")
stock=10
check("missing",true)
expectBorder(1,0.2,0.2)
assert(not grey and flask.text.text=="")
combat=false
check("missing",true)
C:DrawHUD(false)
aura.auraInstanceID=2
check("unknown",false)
aura.expirationTime=now+400
check("soon",true,480)
check("soon",false,0)
aura.duration=300
aura.expirationTime=now+150
check("soon",false)
aura.expirationTime=now+75
check("low",false)
now=now+1
check("low",true)
print("Timer colors, hidden expiry, combat HUD and refresh rules passed")
ms=200000
assert(probe("weapon").stage=="low")
ms=nil
assert(probe("weapon").left==200)
combat=true
weapon=12
assert(probe("weapon").status=="missing")
combat=false
ms=800000
assert(probe("weapon").stage=="up")
combat=true
events.PLAYER_EQUIPMENT_CHANGED(C,16)
assert(probe("weapon").status=="missing")
combat=false
aura={name="Food",spellId=3,expirationTime=now+30,duration=30}
C.pending.food=now+4
assert(probe("food").status=="pending")
combat=true
events.PLAYER_REGEN_DISABLED(C)
assert(probe("food").status=="missing")
now=now+90
assert(probe("food").status=="missing")
combat=false
aura={name="Potion",spellId=4,expirationTime=now+5,duration=15}
assert(probe("potion").status=="up" and not due("potion"))
potion.IsShown=function()return true end
C:UpdateUI()
assert(potion.text.text=="5")
now=now+5
assert(probe("potion").status=="ready" and due("potion"))
C.ItemCooldown=function() return 90 end
assert(probe("potion").status=="cooldown" and not due("potion"))
C:UpdateUI()
assert(potion.text.text=="1m")
C.ItemCooldown=noop
print("Weapon swaps, interrupted eating and potions passed")

-- The cooldown between items: one click each, a sweep on every icon, nothing yellow on the way.
local sweep
flask.cd.SetCooldown=function(_,start,dur) sweep={start,dur} end
flask.cd.Clear=function() sweep=nil end
local function slots(...)
	local list={}
	for i,key in ipairs({...}) do list[i]=C:SlotState(C.SLOT_BY_KEY[key],now,300) end
	C.states=list
	return list[1]
end
combat,aura,stock,C.pending=false,nil,10,{}
C.SlotBuffs=function(_,_,slot) return {[slot.buff or "?"]=true} end
C.ItemSpell=function(id) return id and 100+id end
C.SpellCastTime=function() return 0 end
now=now+10
C:ScanAuras()
local function click(key)
	local st=C:SlotUse(key,false)
	if st then C:MarkPending(st) C:StartGap(st) end
	return st~=nil
end
slots("flask","food")
assert(click("food") and not click("flask"),"The next item waits for the cooldown")
slots("flask","food")
C:UpdateUI()
assert(sweep and sweep[1]==now and sweep[2]==C.USE_GAP)
expectBorder(1,0.2,0.2)
now=now+C.USE_GAP
slots("flask","food")
C:UpdateUI()
assert(sweep,"A sweep that ran its time ends by itself, with its flash")
assert(click("flask"))
slots("flask")
expectBorder(0.75,0.75,0.75)
-- Refused by the game: straight back to red, and nothing waits.
events.UNIT_SPELLCAST_FAILED(C,"player",nil,999)
assert(slots("flask").status=="pending","Another spell's failure means nothing")
events.UNIT_SPELLCAST_FAILED(C,"player",nil,101)
assert(slots("flask").status=="missing" and not C.gap)
expectBorder(1,0.2,0.2)
assert(sweep==nil and click("flask"))
-- Once it went through, a later refusal doesn't undo it.
events.UNIT_SPELLCAST_SUCCEEDED(C,"player",nil,101)
events.UNIT_SPELLCAST_FAILED(C,"player",nil,101)
assert(slots("flask").status=="pending")
-- The game's own global cooldown counts too, and potions only follow that.
now=now+20
C.gap={key="food",start=now,dur=1.5}
C.ItemCooldown=noop
C.pending={}
slots("flask","potion")
assert(not click("flask") and click("potion"))
C.gap,C.pending=nil,{}
C.ItemGap=function() return now-0.5,1.5 end
slots("flask","potion")
assert(not click("flask") and not click("potion"))
C.ItemGap=noop
C.pending={}
print("Cooldown between items, refused uses and potions passed")

-- Hidden, or outside a raid or group: the Consumeration icon stays, and nothing else.
local hud=C.button:GetParent()
local barShown
hud.Show=function() barShown=true end
hud.Hide=function() barShown=false end
hud.SetShown=function(_,v) barShown=v end
hud.IsShown=function() return barShown end
shown=true
C.db.show="never"
C:LayoutHUD()
assert(barShown and not shown and not C:InContext())
local texture
C.button.firstTexture.SetTexture=function(_,v) texture=v end
local place
IsInInstance=function() return place~=nil,place or "none" end
local function logo() C:UpdateUI() return barShown and texture:find("Logo",1,true)~=nil end
for mode,inside in pairs({raid="raid",group="party"}) do
	C.db.show,place=mode,inside
	slots("flask")
	assert(not logo() and barShown and shown,"The whole bar shows: "..mode)
	place=nil
	assert(logo() and not shown and not C:InContext(),"Only the icon stays: "..mode)
	-- Nothing changes mid-fight; the bar comes or goes when it ends.
	combat,place=true,inside
	assert(logo() and not shown)
	combat=false
	assert(not logo() and barShown and shown)
	combat,place=true,nil
	assert(not logo() and barShown and shown)
	combat=false
	assert(logo() and not shown)
end
IsInInstance=nil
C.db.show="always"
slots("flask")
C:LayoutHUD()
assert(barShown and shown)
print("Hidden bar keeps its icon passed")

-- Zone transfers can briefly return both an empty aura list and empty bags.
local messages = {}
stock=6
C.db = {chat=true, show="always"}
C.ActiveDefs = function() return {C.SLOT_BY_KEY.food} end
C.UpdateUI, C.Flash = noop, noop
C.SlotItemName = function() return "Baked Salmon" end
C.Count = function(id)
	ns.C.zoneReadyAt,ns.C.leavingWorld=C.zoneReadyAt,C.leavingWorld
	return ns.C.Count(id)
end
C.Print = function(_, msg, ...) messages[#messages+1]=msg:format(...) end
local fed = {name="Well Fed",spellId=3,expirationTime=now+900,duration=900}
aura=fed
C:Evaluate()
assert(C.prevStatus.food=="up")
events.PLAYER_LEAVING_WORLD(C)
aura,stock=nil,0
now=now+5
C:Evaluate()
events.PLAYER_ENTERING_WORLD(C)
C:Evaluate()
assert(C.states[1].count==6)
now=now+1
events.ZONE_CHANGED_NEW_AREA(C)
C:Evaluate()
assert(#messages==0 and C.prevStatus.food=="up")
stock=nil
C:Evaluate()
assert(C.states[1].count==6)
aura,stock=fed,6
now=now+4
C:Evaluate()
assert(#messages==0 and C.states[1].count==6)
events.ZONE_CHANGED_NEW_AREA(C)
aura,stock=nil,0
C:Evaluate()
assert(#messages==0)
stock=6
now=now+4
C:Evaluate()
C:Evaluate()
assert(#messages==1 and messages[1]=="|cffff4040Baked Salmon wore off.|r")
aura,stock=fed,0
C:Evaluate()
aura=nil
now=now+4
C:Evaluate()
assert(#messages==2 and messages[2]:find("None left: Baked Salmon.",1,true))
assert(C.states[1].count==0)
stock=12
C.char.slots.flask.item=C.char.slots.food.item
C.ActiveDefs=function() return {C.SLOT_BY_KEY.food,C.SLOT_BY_KEY.flask} end
before=reads
C:Evaluate()
assert(reads==before+1 and C.states[1].count==12 and C.states[2].count==12)
print("Zone transfers, real buff loss and empty bag reminders passed")

-- Reminders: one line, only where the bar shows, only with chat reminders on.
local count=#messages
C.ActiveDefs=function() return {C.SLOT_BY_KEY.food} end
now=now+20
C:Evaluate()
assert(C:ReportMissing("Ready check.") and #messages==count+1)
assert(messages[#messages]=="Ready check. |cffff4040Missing: Baked Salmon.|r")
now=now+20
C.db.chat=false
assert(C:ReportMissing("Ready check.") and #messages==count+1)
C.db.chat,C.db.show=true,"never"
assert(not C:ReportMissing("Ready check.") and #messages==count+1)
print("Short, quiet reminders passed")
