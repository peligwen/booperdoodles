# Consumeration

The Consumeration bar for WoW: Forever (English game client) shows a status icon, Food and every
applicable assigned slot, including buffs with plenty of time left.

Slots: **Food · Flask · Elixirs (1 to 5) · Alcohol · Weapon · Potions (1 to 5)** (and **Off hand** while
you hold a weapon there). Food is always on the bar (green border when you're fed, grey when it's empty).
Potion slots are always on the bar once set: blue when ready, green while the potion's buff is up, grey
with a timer on cooldown, red 0 when you're out.

Each item is used by clicking its own icon. There is no key or button that uses things for you.

The **top left** shows stock in white for 6 or more, yellow for 3–5, orange for 1–2 and red for 0.
Counts over 99 show as `99+`. Hover for the full count. The **bottom right** shows remaining buff
time in hours, minutes or seconds, such as `2h`, `24m` or `45s`. An active buff keeps its colour
even when you have no replacements. The off-hand marker sits at the top right.

The 28-pixel icons have 2-pixel gaps. In combat they stay in place and keep counting down.
Hover the status icon for the list of warnings.

Long buffs turn yellow at 10 minutes, orange at 5 minutes and red on expiry.
Buffs with a known duration of 10 minutes or less turn yellow halfway through
and orange in their final quarter. A grey question mark means the timer is unknown.
The color does not depend on the Warn setting.

The status icon: a green check when everything's up, a red cross when something's missing, a yellow "?"
when something's running out, the Consumeration icon (an abacus of food) while nothing's in your slots yet
or the bar is hidden; crossed swords in combat. Hover it for what needs attention.

## The cooldown between items
After you use something, every icon sweeps dark like an action bar's cooldown, for a second and a half (or
until a weapon oil's cast is done). When the sweep ends with a flash, the next item is ready to click;
clicks before then do nothing. The icon you clicked has a light gray border until its buff shows up. If the
game refuses or interrupts the item, the sweep stops and the icon goes straight back to how it was. The
game's own global cooldown shows the same way. Potions only follow their own cooldown.

## Mouse
The bar works like action bars and bags:
- **Click an icon**: use that slot's item. If its buff is still up with time to spare, or it's on cooldown,
  a short note on screen says so, so a stray click doesn't waste a flask, a meal or a potion.
- **Ctrl-click an icon**: use it anyway, even while its buff is up.
- **Shift-click an icon** while typing in chat: link the item. (Not typing: same as a click.)
- **Right-click an icon**: pick its item from what's in your bags (with how many you have), clear it, or
  open slots and settings.
- **Right-click the status icon** (or the bar's edge): slots and settings.
- **Shift-drag an icon onto another** to change the order. You can also drag the squares in the slots window.
- **Shift-drag the status icon** (or the bar's edge): move the bar (`/cons lock` stops that).
- **Hover** anything for details.

## Order
The order is yours to choose, and only changes where the icons sit. It is kept per character; `/cons order`
lists it and `/cons order reset` puts it back. Elixir slots are numbered left to right. Eat last: using
anything after you sit down to eat stops you eating.

## In combat
A click on an icon uses that icon's item (set as the fight starts; the game decides whether it can be used
in combat). Buttons can't change mid-fight, so in combat there's no "still up" check, and shift-click uses
the item rather than linking it. All potions share one cooldown, so a second click right after the first
does nothing.

## Picking items
Only you put things in slots: right-click an icon on the bar (or click a square in the slots window) and
pick from what fits in your bags, or drop an item on it. Nothing you use, loot or eat ever fills or changes
a slot, and the number of elixir slots never changes by itself: when you run out of an item, its slot shows a
red 0 and waits for you.
- **Food**: food that gives a buff. One whose tooltip mentions none (Roasted Quail, most fish, conjured
  bread) isn't offered.
- **Flask**: flasks.
- **Elixirs**: elixirs, and other buff items like jujus, scrolls, Zanza and firewater. A buff no longer
  than the Warn time becomes eligible for refresh only in its last quarter.
- **Alcohol**: Rumsey Rum, Gordok Green Grog and the like.
- **Weapon / Off hand**: an oil, stone or poison for that hand. A fishing lure (Shiny Bauble,
  Nightcrawlers...) can go in the Weapon slot and counts only while you hold your fishing pole.
- **Potions**: any potion, healing and mana ones too. Set how many potion slots you have in the window.

Items with a buff shorter than `/cons min` (Crystal Basilisk Spine's minute) aren't offered for elixir
slots. Feasts and banquets count as food, firewater as an elixir; Chronoboon Displacers never go in a slot.

## When a slot counts as up
While the buff of its item is on you: the buff the item's use casts (or one of that name), or one named
like the item. Food also counts Well Fed, or an "Increased ..." food buff (Grilled Squid's Increased
Agility), but never the short buff while you sit eating, nor one named like an elixir, flask, potion or
drink, nor one another slot's item gives. Weapon slots go by the temporary enchant on that hand.

When an item's buff goes by some other name, its slot would stay red: right-click its icon, choose **Buff
it gives**, and pick the buff from the ones on you now (or go back to its own). If you use an elixir,
flask or drink and a buff turns up that no slot knows, chat names it, once.

## When one buff knocks another off
Consumeration can't know ahead of time which buffs knock which off. But when one of your slots' items goes
on and another slot's buff goes away with time still left on it, a line in the middle of the screen says so,
and that slot's icon tooltip does until it's back up. With chat reminders on, chat says it too. The same when
some other buff (a class buff, say) knocks one off.

## Slots and settings (right-click the status icon, or /cons, or Options > AddOns)
One row per slot. Click the square to pick from what fits in your bags (the same menu as right-clicking
an icon on the bar), scroll over it to step through them, right-click it to clear it, or drop an item from
your bags on it. Anything named Elixir or Juju counts as an
elixir; anything named Potion as a potion. Drag a square onto another row to change the order.
Click a setting to choose from a menu.
- **Show**: Always / In raids / In groups / Hidden. Whenever the bar doesn't show (outside a raid or group,
  or Hidden), just the Consumeration icon stays, to right-click or move. To be rid of that too, disable the
  addon.
- **Elixir slots**: 1 to 5.
- **Potion slots**: 1 to 5. Click their icons on the bar to drink them.
- **Warn**: below this time left (5 minutes by default) a click refreshes a buff; above it, ctrl-click.
- **Clear all**: clears every slot you're tracking (asks first). Tick boxes for **Chat reminders** and the **Ready check sound**.


The version number is next to the title.

## Reminders in chat
One short line, color coded: red for missing or worn off, yellow for running low, orange for knocked off,
gray for none left in your bags. You get one when something wears off (things that run out mid-fight are
called out when it ends), when you're back up after dying, on a ready check (with a sound) and when you enter
a raid. Only where the bar shows, and never with **Chat reminders** off.

Forever hides your buffs from addons in combat, so in combat the icons count down from the last reading
before the pull. Swapping weapons clears the previous enchant timer for that hand.

## Commands
`/cons` opens the window, `/cons help` lists everything: `status`, `elixirs <1-5>`,
`potions <1-5>`, `show always|raid|group|never`, `warn <min>`, `min <min>`, `clear <slot>|all`, `lock`, `unlock`,
`reset`, `scale <0.5-2>`, `order`, `order reset`, `chat`,
`sound`, `debug` (for bug reports).
