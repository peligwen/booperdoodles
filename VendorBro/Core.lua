-- Core.lua: VendorBro's helpers, saved settings and slash commands.
--
-- VendorBro buys any number of an item from a vendor in one go: Alt-click
-- the item in the vendor's window, or /vb [count] <item>. It began as
-- Auction Hound's vendor bulk-buy box and now stands on its own. The run
-- itself is Vendor.lua; the box and the Alt-click are UI.lua.
--
-- It also sells a run of bag slots at once: at a vendor, Alt-click the
-- first and last slot, or Alt-drag across them. Sell.lua reads and sells
-- them, holding back what a safeguard covers; SellUI.lua is the picking,
-- the box and the safeguards panel.
local ADDON, B = ...

B.VERSION = "1.1.0"
B.PREFIX = "|cff66ccffVendorBro|r: "

B.DEFAULTS = {
  pace = 5,          -- purchases or sales on their way at once; 1 waits for each before the next
  -- selling bag slots; gold amounts are in copper, 0 for off
  sellOn = true,         -- Alt-click or Alt-drag bag slots at a vendor to sell them
  sellQuality = 3,       -- the highest quality sold: 3 is Rare (blue); Epic and up are kept
  sellIlvl = 0,          -- gear above this item level is kept
  sellMaxEach = 0,       -- a slot worth more than this is kept
  sellQuick = 0,         -- a pick worth less than this sells without the box (12 slots at most)
  sellSets = true,       -- anything in an equipment set is kept
  sellKeepBoE = false,   -- unbound Bind on Equip gear is kept
}
B.PACE_MAX = 10

------------------------------------------------------------------------
-- Output
------------------------------------------------------------------------
function B.Print(msg)
  local out = B.PREFIX .. tostring(msg)
  if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
    DEFAULT_CHAT_FRAME:AddMessage(out)
  else
    print(out)
  end
end

function B.Printf(fmt, ...)
  B.Print(string.format(fmt, ...))
end

------------------------------------------------------------------------
-- Time: seconds with a fraction, for timing a run. GetTime is the
-- client's own clock, finer than the server's whole seconds.
------------------------------------------------------------------------
function B.Now()
  if type(GetTime) == "function" then return GetTime() end
  return time()
end

------------------------------------------------------------------------
-- Money, in copper.
------------------------------------------------------------------------
local function plainMoney(copper)
  copper = math.floor((copper or 0) + 0.5)
  local neg = copper < 0
  if neg then copper = -copper end
  local g = math.floor(copper / 10000)
  local s = math.floor((copper % 10000) / 100)
  local c = copper % 100
  local out
  if g > 0 then
    out = string.format("%dg %02ds %02dc", g, s, c)
  elseif s > 0 then
    out = string.format("%ds %02dc", s, c)
  else
    out = string.format("%dc", c)
  end
  if neg then out = "-" .. out end
  return out
end
B.PlainMoney = plainMoney

-- With coin icons when the client offers them.
function B.Money(copper)
  copper = math.floor((copper or 0) + 0.5)
  local fn = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
  if fn and copper >= 0 then return fn(copper) end
  return plainMoney(copper)
end

-- Short, for a setting: "5g", "2g50s", "75c"; "off" for none.
function B.ShortMoney(copper)
  copper = math.floor((copper or 0) + 0.5)
  if copper <= 0 then return "off" end
  local g, s, c = math.floor(copper / 10000), math.floor((copper % 10000) / 100), copper % 100
  local out = ""
  if g > 0 then out = out .. g .. "g" end
  if s > 0 then out = out .. s .. "s" end
  if c > 0 then out = out .. c .. "c" end
  return out
end

-- Reads an amount typed by hand: "5" or "1.5" is gold, else any of
-- "2g", "50s", "75c" together, as "2g 50s". "off", "0" or nothing is 0.
-- Nil when it cannot be read.
function B.ParseMoney(text)
  text = string.lower(string.match(text or "", "^%s*(.-)%s*$"))
  if text == "" or text == "off" or text == "none" then return 0 end
  local n = tonumber(text)
  if n then
    if n < 0 then return nil end
    return math.floor(n * 10000 + 0.5)
  end
  local total, any = 0, false
  for num, unit in string.gmatch(text, "(%d+%.?%d*)%s*([gsc])") do
    any = true
    total = total + tonumber(num) * (unit == "g" and 10000 or unit == "s" and 100 or 1)
  end
  local rest = string.gsub(string.gsub(text, "%d+%.?%d*%s*[gsc]", ""), "%s+", "")
  if not any or rest ~= "" then return nil end
  return math.floor(total + 0.5)
end

------------------------------------------------------------------------
-- Items
------------------------------------------------------------------------
function B.ItemName(itemID)
  if C_Item and C_Item.GetItemInfo then
    local name = C_Item.GetItemInfo(itemID)
    if name then return name end
  end
  return "item:" .. tostring(itemID)
end

-- How many of the item one stack holds: 1 for a bag or a piece of
-- gear, or nil while the client has yet to load the item.
function B.MaxStack(itemID)
  if not itemID or not C_Item then return nil end
  if C_Item.GetItemMaxStackSizeByID then
    local n = C_Item.GetItemMaxStackSizeByID(itemID)
    if type(n) == "number" and n > 0 then return n end
  end
  if C_Item.GetItemInfo then
    local n = select(8, C_Item.GetItemInfo(itemID))
    if type(n) == "number" and n > 0 then return n end
  end
  return nil
end

------------------------------------------------------------------------
-- A tiny event bus for VendorBro's own notices.
------------------------------------------------------------------------
B.Events = { handlers = {} }

function B.Events:On(name, fn)
  self.handlers[name] = self.handlers[name] or {}
  table.insert(self.handlers[name], fn)
end

function B.Events:Fire(name, ...)
  local list = self.handlers[name]
  if not list then return end
  for _, fn in ipairs(list) do fn(...) end
end

------------------------------------------------------------------------
-- Game events. One frame, many handlers per event. An event this
-- client does not know is said once, unless quiet, and its handlers
-- simply never run.
------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local eventHandlers = {}

eventFrame:SetScript("OnEvent", function(_, event, ...)
  local list = eventHandlers[event]
  if not list then return end
  for _, fn in ipairs(list) do fn(...) end
end)

function B.RegisterEvent(event, fn, quiet)
  if not eventHandlers[event] then
    eventHandlers[event] = {}
    local ok = pcall(eventFrame.RegisterEvent, eventFrame, event)
    if not ok and not quiet then B.Print("this client has no " .. event .. " event; that part is off") end
  end
  table.insert(eventHandlers[event], fn)
end

B.eventFrame = eventFrame

------------------------------------------------------------------------
-- Saved settings, and the last count bought of each item.
------------------------------------------------------------------------
function B.Settings()
  return VendorBroDB and VendorBroDB.settings or B.DEFAULTS
end

function B.InitDB()
  if type(VendorBroDB) ~= "table" then VendorBroDB = {} end
  local db = VendorBroDB
  db.settings = db.settings or {}
  for k, v in pairs(B.DEFAULTS) do
    if db.settings[k] == nil then db.settings[k] = v end
  end
  db.lastQty = db.lastQty or {}
  B.db = db
  return db
end

-- Auction Hound kept the last count bought of each item when it had
-- the box; those are brought over once, where VendorBro has none of
-- its own. Read only: Hound's saved file is left as it is.
function B.ImportHound()
  local db = B.db
  if not db or db.houndImported then return 0 end
  local hound = type(AuctionHoundDB) == "table" and AuctionHoundDB or nil
  if not hound then return 0 end
  local n = 0
  if type(hound.vendorQty) == "table" then
    for itemID, qty in pairs(hound.vendorQty) do
      if type(qty) == "number" and qty > 0 and db.lastQty[itemID] == nil then
        db.lastQty[itemID] = qty
        n = n + 1
      end
    end
  end
  db.houndImported = true
  return n
end

B.RegisterEvent("ADDON_LOADED", function(name)
  if name == ADDON then
    B.InitDB()
    B.Events:Fire("DB_READY")
  end
end)

B.RegisterEvent("PLAYER_LOGIN", function()
  if not B.db then B.InitDB() end
  B.ImportHound()
  B.Events:Fire("LOGIN")
end)

------------------------------------------------------------------------
-- Slash commands. Anything that is not a command is an item to buy.
------------------------------------------------------------------------
local commands = {}

commands.help = function()
  B.Print("at a vendor, Alt-click an item to buy any number of it, or:")
  B.Print("  /vb [count] <item link, id or name>   open the buy box for it")
  B.Print("  /vb stop          end a run after the purchases or sales on their way")
  B.Printf("  /vb pace [1-%d]   purchases or sales on their way at once, now %d; 1 waits for each", B.PACE_MAX, B.Settings().pace)
  B.Print("to sell, Alt-click the first and last bag slot at a vendor, or Alt-drag across them:")
  B.Print("  /vb sell          the selling safeguards, and how to change them")
end

commands.sell = function(rest)
  if B.SellUI then B.SellUI.Command(rest) end
end

commands.pace = function(rest)
  local S = B.Settings()
  local v = tonumber(rest)
  if rest ~= "" and not v then
    B.Printf("usage: /vb pace [1-%d]", B.PACE_MAX)
    return
  end
  if v then
    S.pace = math.max(1, math.min(B.PACE_MAX, math.floor(v)))
    B.Printf("pace set to %d purchase%s on their way at once", S.pace, S.pace == 1 and "" or "s")
  else
    B.Printf("pace is %d purchase%s on their way at once", S.pace, S.pace == 1 and "" or "s")
  end
end

commands.stop = function()
  if B.Sell and B.Sell.run then
    B.Sell.Stop("you stopped it")
    return
  end
  if not B.Vendor.job then
    B.Print("not buying or selling anything")
    return
  end
  B.Vendor.Stop("you stopped it")
end

function B.SlashCommand(msg)
  msg = msg or ""
  local cmd, rest = string.match(msg, "^%s*(%S*)%s*(.-)%s*$")
  if cmd == "" then
    commands.help()
    return
  end
  local fn = commands[string.lower(cmd)]
  if fn then
    fn(rest)
  else
    B.UI.Box.Command(msg)
  end
end

SLASH_VENDORBRO1 = "/vb"
SLASH_VENDORBRO2 = "/vendorbro"
SlashCmdList["VENDORBRO"] = B.SlashCommand
