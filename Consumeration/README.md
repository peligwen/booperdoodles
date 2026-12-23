# Consumeration

The Consumeration bar for WoW: Forever (English game client) shows a status icon, Food and every
applicable assigned slot, including buffs with plenty of time left.

Slots: **Food · Flask · Elixirs (1 to 5) · Alcohol · Weapon · Potions (1 to 5)** (and **Off hand** while
you hold a weapon there). Food is always on the bar (green border when you're fed, grey when it's empty).
Potion slots are always on the bar once set: blue when ready, green while the potion's buff is up, grey
with a timer on cooldown, red 0 when you're out. Only a click on a potion's icon drinks it: your key never
does, so pressing it again and again can't waste one.

The **top left** shows stock in white for 6 or more, yellow for 3–5, orange for 1–2 and red for 0.
Counts over 99 show as `99+`. Hover for the full count. The **bottom right** shows remaining buff
time in hours, minutes or seconds, such as `2h`, `24m` or `45s`. An active buff keeps its colour
even when you have no replacements. The off-hand marker sits at the top right.

The 28-pixel icons have 2-pixel gaps. In combat they stay in place and keep counting down.
Hover the status icon for the list of warnings.

Long buffs turn yellow at 10 minutes, orange at 5 minutes and red on expiry.
Buffs with a known duration of 10 minutes or less turn yellow halfway through
and orange in their final quarter. A grey question mark means the timer is unknown.
The color does not change when your key can use another item.

The status icon: a green check when everything's up, a red cross when something's missing, a yellow "?"
when something's running out or on its way, the Consumeration icon (an abacus of food) while nothing's
in your slots yet; crossed swords in combat. Under it, your consume-next key.
Hover it for what's next.

## Mouse
The bar works like action bars and bags:
- **Click an icon**: use that slot's item on its own, right now (a refresh before it runs out, or a
  potion: the only way to drink one). If its buff is still up with time to spare, or it's on cooldown, the
  click only tells you so, so a stray click doesn't waste a flask, a meal or a potion.
- **Ctrl-click an icon**: use it anyway, even while its buff is up.
- **Shift-click an icon** while typing in chat: link the item. (Not typing: same as a click.)
- **Right-click an icon**: pick its item from what's in your bags (with how many you have), clear it, or
  open slots and settings.
- **Click the status icon**: consume next, same as your key (never a potion).
- **Right-click the status icon** (or the bar's edge): slots and settings.
- **Shift-drag an icon onto another** to change the order. You can also drag the squares in the slots window.
- **Shift-drag the status icon** (or the bar's edge): move the bar (`/cons lock` stops that).
- **Hover** anything for details.

## Order
Things get used left to right, one per press of your key. The one exception, whatever the order: food
comes last, since using anything after you sit down to eat stops you eating. When one buff takes another off as it
goes on (Elixir of the Phalanx and Elixir of Greater Fortitude), put the one that has to go on first further
left (see below). Elixir slots are numbered left to right. The order is kept per character; `/cons order` lists it and
`/cons order reset` puts it back.

## The key
Key Bindings > AddOns > Consumeration > "Consume next (one per press)", or `/cons bind <key>`. Same as clicking the status icon.
Each press, out of combat, uses **one** thing: the first that's missing or running out, left to right,
with your food last. Then the key rests for a second (a sweep over the status icon shows it), or until a
weapon oil's cast is done; presses in that time do nothing. While you're casting or eating it waits too,
so a press never cuts either short. Hover the status icon to see what's next and what comes after.

It never drinks a potion: click a potion's icon for that (the pre-pot too). Once everything else is up,
the key does nothing more, however often you press it.

After a wipe: press once for each thing that's missing (flask, each elixir, the drink, the oil, the
food). Something you just used counts as on its way for a moment, so pressing fast never uses the same
thing twice, and each buff is on before the next goes, so if one knocks another off you're told which.

**In combat** the key (and a click on the status icon) does nothing; the first press in a fight reminds
you that potions are clicked. A click on an icon still uses that icon's item, so a click on a potion
drinks it (set as the fight starts; the game decides whether it can be used in combat). Buttons can't
change mid-fight, so in combat there's no "still up" check, and shift-click uses the item rather than
linking it. All potions share one cooldown, so a second click right after the first does nothing.

## Picking items
Only you put things in slots: right-click an icon on the bar (or click a square in the slots window) and
pick from what fits in your bags, or drop an item on it. Nothing you use, loot or eat ever fills or changes
a slot, the number of elixir slots never changes by itself, and your key only ever uses the items you
picked: when you run out of one, its slot shows a red 0 and waits for you.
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
flask or drink and none of its known buffs turns up, chat tells you so, once.

## When one buff knocks another off
Consumeration can't know ahead of time which buffs knock which off, and never reorders anything. But when
one of your slots' items goes on and another slot's buff goes away with time still left on it, you're told
right then, every time: in the middle of the screen (where the game says a more powerful spell is already
active), in chat, and in that slot's icon tooltip until it's back up. The same when one goes on and the next
knocks it off straight away, and when some other buff (a class buff, say) knocks one off. Chat
says what to do: if your key used the knocked-off one first, shift-drag the other left of it; if they knock
each other off either way round, they don't stack, so keep one. Uses from your bags count too.

## Slots and settings (right-click the status icon, or /cons, or Options > AddOns)
One row per slot. Click the square to pick from what fits in your bags (the same menu as right-clicking
an icon on the bar), scroll over it to step through them, right-click it to clear it, or drop an item from
your bags on it. Anything named Elixir or Juju counts as an
elixir; anything named Potion as a potion. Drag a square onto another row to change the order.
Click a setting to choose from a menu.
- **Show**: Always / In raids / In groups / Hidden (your key works either way).
- **Elixir slots**: 1 to 5.
- **Potion slots**: 1 to 5. Click their icons on the bar to drink them.
- **Warn** controls when your key refreshes an active buff, below 5 minutes by default.
- **Clear all**: clears every slot you're tracking (asks first). Tick boxes for **Chat reminders** and the **Ready check sound**.


## Reminders in chat
Something wore off (things that run out mid-fight are called out when it ends), back on your feet after
dying, a wipe, a ready check (with a sound), entering a raid. Only where the bar shows. A buff knocked off
by another is always said, wherever you are and even with chat reminders off.

Forever hides your buffs from addons in combat, so in combat the icons count down from the last reading
before the pull. Swapping weapons clears the previous enchant timer for that hand.

## Commands
`/cons` opens the window, `/cons help` lists everything: `status`, `bind <key>`, `elixirs <1-5>`,
`potions <1-5>`, `show always|raid|group|never`, `warn <min>`, `min <min>`, `clear <slot>|all`, `lock`, `unlock`,
`reset`, `scale <0.5-2>`, `order`, `order reset`, `chat`,
`sound`, `debug` (for bug reports).
