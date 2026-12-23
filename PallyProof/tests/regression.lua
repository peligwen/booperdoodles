-- Offline regression tests. From the AddOns folder run: lua PallyProof/tests/regression.lua
-- Simulates client events and APIs without connecting to the game.
if type(GetBuildInfo) == "function" then error("Offline tests only") end
local function noop() end
local function no() return false end
local function yes() return true end
local now = 100
GetTime=function() return now end
local frames={}
CreateFrame=function()
 local f=setmetatable({SetScript=function(self,k,v) self[k]=v end},{__index=function() return noop end})
 table.insert(frames,f)
 return f
end
SlashCmdList={}
local timers={}
C_Timer={NewTicker=function() return {Cancel=noop} end, After=function(t,fn) timers[#timers+1]={t,fn} end}
local function loadaddon(file,ns) assert(loadfile(file..".lua"))(file,ns) end
local events={On=noop,Fire=noop}
wipe=function(t)for k in pairs(t)do t[k]=nil end end
InCombatLockdown=no

do
 GetAddOnMetadata=function()return '1.5.0' end
 local ns={}
 loadaddon('PallyProof/Core',ns)
 local P=ns.PP
 P.isPaladin=true;P.player='Me';P.db={readySound=true}
 P.char={aura={},judge={},assign={},personal={}}
 local function ev(k,...) P.eventFrame:OnEvent(k,...) end
 geterrorhandler=function()return error end
 loadaddon('PallyProof/GroupSpec',ns);loadaddon('PallyProof/Auras',ns)
 loadaddon('PallyProof/Assign',ns);loadaddon('PallyProof/State',ns)
 local original=CreateFrame
 CreateFrame=function()
  local f=original()
  f.CreateTexture=CreateFrame;f.CreateFontString=CreateFrame;f.CreateAnimationGroup=CreateFrame;f.CreateAnimation=CreateFrame
  return f
 end
 loadaddon('PallyProof/Button',ns)
 local sound=0
 SOUNDKIT={READY_CHECK=1};PlaySound=function()sound=sound+1 end
 P.Print=function(self,s)self.message=s end
 P.SendOwn=noop
 P.byName.Bob={name="Bob",class="PALADIN"}
 P:OnSpecMessage('Bob','Bob',3)
 P:OnSpecMessage('Peer','Bob',1)
 P:LearnTree('Bob',2,'inspect')
 assert(P:MemberTree(P.byName.Bob)==3)
 P.UnitFullName=function()return 'Bob' end
 P.NormalizeName=function(self,n)return n end
 now=now+120
 P:LearnTree('Bob',1,'inspect')
 assert(P:MemberTree(P.byName.Bob)==1)
 ev('PLAYER_SPECIALIZATION_CHANGED','party1')
 P:OnSpecMessage('Peer','Bob',1);assert(not P:MemberTree(P.byName.Bob))
 now=now+65
 P:OnSpecMessage('Peer','Bob',2)
 assert(P:MemberTree(P.byName.Bob)==2)
 P:LearnTree('Bob',2,'inspect');assert(P:MemberTree(P.byName.Bob)==2)
 P:OnSpecMessage('Bob','Bob',1);assert(P:MemberTree(P.byName.Bob)==1)
 print('PP02 source priority and swap checks passed')
 UnitCanAttack=yes; UnitIsDeadOrGhost=no
 P.JUDGEMENTS={{duration=40,seal='WISDOM'}}
 P.JudgeDebuffName=function()return 'Judgement' end
 local mine={name='Judgement',expirationTime=now+5,sourceUnit='player'}
 local other={name='Judgement',expirationTime=now+30,sourceUnit='party1'}
 for _,a in ipairs({{mine,other},{other,mine}}) do
  C_UnitAuras={GetAuraDataByIndex=function(u,i)return a[i] end}
  local t=P:ReadAuras('target','HARMFUL').Judgement
  assert(t.own.remaining==5 and t.remaining==30)
  InCombatLockdown=yes
  P:EvaluateJudge();assert(P.state.judge.status=='na' and not P.state.judge.active)
  P.char.judge.Me=1
  P:EvaluateJudge();assert(P.state.judge.remaining==30)
  C_UnitAuras.GetAuraDataByIndex=function(_,i) if i==1 then return mine end end
  P:EvaluateJudge();assert(P.state.judge.status=='soon')
  P.char.judge.Me=0
  P:EvaluateJudge();assert(P.state.judge.status=='na' and not P.state.judge.remaining)
  InCombatLockdown=no
 end
 print('PP03 both aura orders passed')
 local spellInfo,currentSeal=P.SpellInfo,P.CurrentSeal
 P.JUDGEMENT_ID=20271
 P.SpellInfo=noop
 P.CurrentSeal=function()return 'WISDOM' end
 C_UnitAuras.GetAuraDataByIndex=noop
 InCombatLockdown=yes
 P:OnPlayerCast(P.JUDGEMENT_ID)
 P.char.judge.Me=1
 P:EvaluateJudge();assert(P.state.judge.status=='need')
 P:OnPlayerCast(P.JUDGEMENT_ID)
 P:EvaluateJudge();assert(P.state.judge.remaining==40)
 P.char.judge.Me=0
 P:EvaluateJudge();assert(P.state.judge.status=='na' and not P.state.judge.remaining)
 P.SpellInfo,P.CurrentSeal=spellInfo,currentSeal
 InCombatLockdown=no
 print('Judgement assignment and cast checks passed')
 do
  local start=now
  local rf=setmetatable({db={role='tank'},RFName=function()return 'Fury' end,
   KnowsName=yes,IconOf=noop,ActiveSeal=noop,MarkDirty=noop,
   SpellInfo=function()return 'Fury' end,NameOf=noop},{__index=P})
  local function check(view,combat,status,task)
   local tasks={}
   rf:EvaluateRF(tasks,view,combat)
   assert(rf.state.rf.status==status and #tasks==(task and 1 or 0))
   if task then assert(tasks[1].kind==task) end
  end
  for _,combat in ipairs({false,true}) do
   check({rfLeft=601},combat,'ok')
   check({rfLeft=600},combat,'soon')
   check({rfLeft=301},combat,'soon')
   check({rfLeft=300,blind=true},combat,'low',not combat and 'rf')
   check({blind=true},combat,'need',not combat and 'rf')
  end
  local function read(left,combat)
   return rf:ReadSelf(left and {Fury={remaining=left,duration=1800}} or {},combat,combat)
  end
  check(read(601,false),false,'ok')
  rf.combatStart=start
  rf:OnPlayerCast(nil)
  now=start+1
  check(read(nil,true),true,'soon')
  now=start+301
  check(read(nil,true),true,'low')
  now=start+602
  check(read(P.HUGE,true),true,'need')
  check(read(nil,false),false,'need','rf')
  rf:OnPlayerCast(123)
  check(read(nil,true),true,'ok')
  rf.db.role='notank'
  check(read(300,true),true,'warn')
  check(read(300,false),false,'need','cancel')
  rf:OnCancelRF()
  now=start
  print('Righteous Fury thresholds, combat transitions and refresh checks passed')
 end
 do
  local start=now
  local S=setmetatable({RFName=noop,JudgeSeal=noop,MarkDirty=noop,NameOf=noop,
   SEALS={COMMAND={}},SealName=function()return 'Command' end,
   SpellInfo=function()return 'Command' end,
   ActiveSeal=function(_,buffs)
    if buffs.left then return 'COMMAND',buffs.left,30 end
   end},{__index=P})
  local st=S.state.seal
  local function scan(left,combat,status)
   S:EvaluateSeal(S:ReadSelf({left=left},combat,combat),combat)
   assert(st.status==status)
  end
  for _,combat in ipairs({false,true}) do
   scan(10.1,combat,'ok')
   scan(10,combat,'soon')
   scan(5,combat,'soon')
   scan(4.99,combat,'low')
   scan(3,combat,'low')
   assert(st.active=='COMMAND')
   now=now+3
   assert(S:SealTick(now) and not st.active and st.status==(combat and 'need' or 'na'))
  end
  scan(11,false,'ok')
  S.combatStart=now
  S:OnPlayerCast(nil)
  now=now+1
  assert(S:SealTick(now) and st.status=='soon')
  scan(nil,true,'soon')
  now=now+5
  assert(S:SealTick(now) and st.status=='soon' and st.remaining==5)
  now=now+0.25
  assert(S:SealTick(now) and st.status=='low' and st.remaining==4.75)
  now=now+1.75
  assert(S:SealTick(now) and st.status=='low' and st.active)
  scan(P.HUGE,true,'low')
  assert(st.remaining==3)
  now=now+3
  assert(S:SealTick(now) and not st.active)
  scan(nil,true,'need')
  scan(P.HUGE,true,'need')
  assert(not st.active)
  S:OnPlayerCast(123)
  scan(P.HUGE,true,'ok')
  assert(st.remaining==30)
  now=now+3
  scan(26,false,'ok')
  assert(st.remaining==26)
  scan(nil,false,'na')
  now=start
  print('Seal thresholds, hidden casts, expiry and combat transitions passed')
 end
 P.ReadSelf=noop;P.EvaluateJudge=noop;P.EvaluateAura=noop;P.EvaluateRF=noop;P.EvaluateSeal=noop
 P.BLESSINGS={{label='Wisdom'},{label='Might'}}
 P.byUnit={}
 for i=1,40 do
 local u={unit='raid'..i,name='Member'..i,class='WARRIOR',classID=1}
 P.roster[i]=u;P.byUnit[u.unit]=u
 end
 local plans,reads=0,0
 P.GroupKinds=function()return {}end
 P.AutoPlan=function()plans=plans+1;return {}end
 P.SpecSwaps=function()return {}end
 P.AnnounceSwaps=noop;P.UseGreater=no
 P.MyBlessingFor=function() return 1 end;P.KnowsBlessing=no
 P:Evaluate();P:SayReady(); assert(not P.state.ready and sound==0 and P.message:find('Incomplete'))
 P.KnowsBlessing=yes
 P.BlessName=function()return 'Wisdom' end;P.GreaterName=noop
 P.BlessingCastFor=noop
 local have=false;local hidden=false
 UnitGUID=function(u)return u end
 P.ReadAuras=function(self,u)if u~='player' then reads=reads+1 end;return have and {Wisdom={remaining=2000}} or {},hidden end
 P:Evaluate();assert(not P.state.ready and P.state.bless.tooLow==40)
 have=true;now=now+3;P:Evaluate();P:SayReady();assert(P.state.ready and sound==1)
 print('PP01 untrained, too low and ready sound passed')
 plans=0;reads=0
 P:Evaluate();assert(reads==40 and plans==1)
 now=now+0.4
 ev('UNIT_AURA','raid12');P:Tick();assert(reads==41 and plans==1)
 ev('UNIT_AURA','nameplate1');assert(not P.dirty)
 print('PP05 raid member reads on initial scan and single update:',40,reads-40)
 P:Evaluate();assert(reads==81 and plans==2)
 have=false;hidden=true
 P:Remember('raid1',1);P:Evaluate();assert(P.state.bless.tooLow==39)
 P:Remember('raid1',2);P:Evaluate();assert(P.state.bless.tooLow==40)
 P:Remember('raid1',1,10);now=now+12;P:Evaluate();assert(P.state.bless.tooLow==40)
 print('PP04 replacement and expiry passed')
 P.roster={P.roster[1]}; P.byUnit.raid1=P.roster[1]
 hidden=false;have=true;P:Evaluate()
 have=false;hidden=true;now=now+0.2;P:Evaluate(true);assert(not P.state.ready)
 P:Evaluate();assert(not P.state.ready)
 local recipient='GuyA'
 UnitGUID=function(u) return recipient end
 P.pending={at=now,recipients=P:CaptureRecipients({unit='raid1',blessing=1}),spellName='Wisdom',blessing=1}
 P.SpellInfo=function()return 'Wisdom' end; P.NameOf=noop;P.RFName=noop;P.SEALS={}
 recipient='GuyB';P:OnPlayerCast(123)
 P:Evaluate();assert(not P.state.ready)
 recipient='GuyA';P:Evaluate();assert(P.state.ready)
 UnitGUID=function(u) return ({raid1='Alice',raid2='Ben'})[u] end
 local covered=P:CaptureRecipients({cover={'raid1','raid2'},blessing=1})
 P.pending={at=now,recipients=covered,spellName='Wisdom',blessing=1,greaterClass=1}
 UnitGUID=function()return recipient end
 recipient='Cam';P:OnPlayerCast(123);P:Evaluate();assert(not P.state.ready)
 recipient='Ben';P:Evaluate();assert(P.state.ready)
 recipient='Alice';P:Evaluate();assert(P.state.ready)
 print('PP06/07/08 GUIDs, specialization freshness and restrictions passed')
 UnitGUID=function(u)return u end
 P.roster={};P.byUnit={}
 for i=1,40 do local u={unit='raid'..i,name='Member'..i,class='WARRIOR',classID=(i-1)%5+1}; P.roster[i]=u;P.byUnit[u.unit]=u end
 local assignments=0; P.MyBlessingFor=function() assignments=assignments+1;return 1 end
 local checks=0;UnitIsConnected=function()checks=checks+1;return true end
 have=true;hidden=false;P:Evaluate();checks=0;reads=0;assignments=0;now=now+0.4; ev("UNIT_AURA","raid12");P:Tick()
 print('PP09 connection checks, aura reads, assignments',checks,reads,assignments)
 assert(reads==1 and checks==1 and assignments==8)

 P.roster={P.roster[1],P.roster[2]}
 P.InRange=yes;P.IconOf=noop
 P.BlessingCastFor=function()return 'Wisdom',1 end
 P.GreaterName=function()return 'Greater Wisdom' end
 P.GreaterCastFor=function()return 'Greater Wisdom',2,1 end
 P.CLASS_SHORT={'Warrior','Mage'}
 for _,name in ipairs({'Wisdom','Greater Wisdom'}) do
  now=now+60
  P.db.threshold=10
  P.UseGreater=name=='Wisdom' and no or yes
  local left=601
  local own=true
  P.ReadAuras=function(_,unit)
   if unit=='player' then return {},false end
   if not left then return {},true end
   local t=unit=='raid1' and left or 1800
   return {[name]={remaining=t,own=own and {remaining=t},mine=own}},t==P.HUGE
  end
  local function check(status,count,remaining,reuse)
   P:Evaluate(reuse)
   local b=P.state.bless
   assert(b.status==status and b.remaining==remaining)
   assert(b.need==count and #P.state.tasks==count)
   if count>0 then assert((P.state.tasks[1].greater or false)==(name=='Greater Wisdom')) end
  end
  check('ok',0,601)
  left=P.HUGE;now=now+1
  check('soon',1,600,true)
  InCombatLockdown=yes
  check('soon',0,600,true)
  left=nil;now=now+299
  check('soon',0,301,true)
  now=now+1
  check('low',0,300,true)
  left=P.HUGE;now=now+301
  check('need',0,0,true)
  InCombatLockdown=no
  check('need',1,0,true)
  left=1800
  check('ok',0,1800)
  P.db.threshold=2
  left=300
  check('low',0,300)
  P.db.threshold=10
  P:Remember('raid1',1,3600)
  own=nil
  check('low',1,300)
  left=P.HUGE
  check('low',1,300)
  P:Remember('raid1',1,1800)
  check('ok',0,1800)
  print(name..' refresh queue, combat countdown and hidden expiry passed')
 end
 
end

do
 local seal='COMMAND'
 local P={state={},On=noop,issecret=no,MarkDirty=noop,AurasRestricted=yes,
  CurrentSeal=function()return seal end,KnowsSeal=yes,ECHO_MAX=3,ECHO_DURATION=15,
  ECHOES={COMMAND=1,RIGHTEOUSNESS=2}}
 loadaddon('PallyProof/Echo',{PP=P})
 P.EchoOn=yes
 C_UnitAuras={}
 local e=P.state.echo
 local function hit()
  now=now+1
  P:OnPlayerAuraChanged();P:OnSwing();P:EvaluateEcho()
 end
 for _,count in ipairs({3,1,2,3}) do
  seal='COMMAND'
  for i=1,count do
   hit()
   assert(e.n==i and (e.status=='warn')==(i==3))
   assert(e.swapTo==(i==3 and 'RIGHTEOUSNESS' or nil))
  end
  seal='RIGHTEOUSNESS'
  P:EvaluateEcho();assert(e.armed and not e.full)
  hit();assert(e.n==0 and e.status=='idle' and not e.back)
 end
 hit();hit();hit();assert(e.full and e.swapTo=='COMMAND')
 print('Echo switch and release checks passed')
end

do
 local original,bar,title=CreateFrame
 local positions={}
 CreateFrame=function(_,name)
  local f=original()
  if name=='PallyProofHUD' then bar=f end
  f.SetPoint=function(self,point,_,_,x)
   if point=='BOTTOMLEFT' and self.w==18 then positions[self.key]=x end
  end
  f.SetSize=function(self,w,h) self.w,self.h=w,h end
  f.SetWidth=function(self,w) self.w=w end
  f.IsShown=yes
  f.CreateFontString=function(_,_,_,font)
   local label=original()
   if font=='GameFontNormal' then title=label end
   label.SetText=function(self,text) self.text=text end
   label.SetFontObject=function(self,value) self.font=value end
   label.IsTruncated=no
   return label
  end
  return f
 end
 local st={tasks={},ready=true}
 local P={On=noop,state=st,hudReady=true,EchoOn=no,IconOf=noop,
  AURAS={{}},BLESSINGS={[3]={label='Kings'}},CLASS_SHORT={'Warrior'},
  SEALS={COMMAND={label='Command'},RIGHTEOUSNESS={label='Righteousness'}},
  JUDGEMENTS={{label='Wisdom',seal='WISDOM'}},SealText=function(_,key)return key end}
 loadaddon('PallyProof/Button',{PP=P})
 assert(bar.w==192 and bar.h==54 and P.button.w==44 and P.button.h==44)
 assert(positions.aura==0 and positions.rf==21 and positions.bless==42 and positions.seal==63 and positions.judge==84)
 local function expect(text)
  P:UpdateHUD()
  assert(title.text:gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')==text,title.text)
 end
 expect('READY TO PULL')
 title.IsTruncated=yes
 st.tasks={{kind='bless',blessing=3,greater=true,greaterClass=1}}
 expect('G. Kings -> Warrior')
 assert(title.font=='GameFontNormalSmall')
 title.IsTruncated=no
 P.EchoOn=yes;P:LayoutHUD();assert(bar.w==213)
 assert(positions.aura==0 and positions.echo==84 and positions.judge==105)
 st.inCombat=true
 st.seal={status='low',active='COMMAND',remaining=2}
 expect('Command fading')
 assert(title.font=='GameFontNormal')
 st.judge={role=1,status='need'}
 expect('JUDGE WISDOM!')
 st.echo={shown=true,full=true,n=3,seal='COMMAND',swapTo='RIGHTEOUSNESS'}
 expect('-> Righteousness')
 st.echo.seal,st.echo.swapTo='RIGHTEOUSNESS','COMMAND'
 expect('-> Command')
 st.seal={status='need'}
 expect('RESEAL!')
 st.seal,st.echo,st.judge={},{},{}
 expect('')
 P.EchoOn=no;P:LayoutHUD();assert(bar.w==192)
 assert(positions.judge==84)
 CreateFrame=original
 print('Compact HUD dimensions, font fallback and combat priorities passed')
end

do
 local original,special=CreateFrame,UISpecialFrames
 local window,close,shown
 UISpecialFrames={}
 CreateFrame=function(_,name,parent,template)
  local f=original()
  if name=='PallyProofWindow' then
   window=f
   f.CreateFontString=original
   f.IsShown=function() return shown end
   f.Show=function() shown=true end
   f.Hide=function() shown=false end
  elseif template=='UIPanelCloseButton' and parent==window then
   close=f
  end
  return f
 end
 local P={MAX_CLASSES=0,UpdateRoster=noop}
 loadaddon('PallyProof/Window',{PP=P})
 P.RefreshWindow=noop
 P:ToggleWindow()
 assert(shown and close)
 InCombatLockdown=yes
 close:OnClick('LeftButton')
 assert(not shown,'X should close the settings window during combat')
 P:ToggleWindow()
 assert(shown)
 InCombatLockdown=no
 close:OnClick('LeftButton')
 assert(not shown)
 CreateFrame,UISpecialFrames=original,special
 print('Settings X closes in and out of combat')
end
