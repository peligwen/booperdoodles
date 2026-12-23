# PallyProof

One-button paladin prep for WoW: Forever. Press the key to work through your assignments.
READY TO PULL means preparation is complete. INCOMPLETE means no available cast can
finish the remaining work. Hover over the button or type `/proof status` to see why.

## The key
Key Bindings > AddOns > PallyProof > "Do the next thing". Each press, out of combat, does the next job:

1. **Aura** - your assigned aura (Devotion if none is assigned and none is up)
2. **Righteous Fury** - on if you're tanking (by default: Protection spec), taken off if you're not
3. **Blessings** - whoever you owe a blessing, missing first, then whoever runs out soonest
   (refreshes at 10 minutes by default, skipping and listing out-of-range and dead players).
   In a party or raid these can go out as Greater Blessings, one cast per class (see below).

Seals aren't part of prep (they only last 30 s) and aren't assigned: the Seal light just watches
whatever seal you have on. In combat the key does nothing.

## The bar
The compact bar is 192 × 54, or 213 × 54 with the echo light. The title shows
the next task or combat prompt. Hover the main icon for the full task list and
anything blocking readiness. The status lights show the timers.
Five lights: Aura, Righteous Fury, Blessings, Seal, Judgement (six for Retribution with Unsealed
Wrath: an echo light after the Seal). Green means healthy, yellow gives early warning,
orange means little time remains, and red means missing or incorrect. Grey means no
action or unknown. Hover for details.
Drag the text to move it; right-click it (or the icon) for the assignment window.

The Seal light turns yellow at 10 seconds and orange below 5 seconds, in or out of combat.
If the timer expires in combat, the bar shows **RESEAL!**. A hidden timer keeps its
last known expiry until a recognized recast or readable timer updates it.
Out of combat a missing seal is grey and never holds up READY.

The Blessings light follows the shortest assigned blessing timer, including Greater Blessings.
It turns yellow at 10 minutes, orange at 5 minutes and red when coverage is missing.
In combat it keeps counting down from the last known expiry when the game hides buffs.
The key queues refreshes only outside combat. `/proof threshold` changes the refresh
time without changing the light's warning colors.

In combat the bar shows crossed swords, and the Righteous Fury, Seal and Judgement lights keep running. Forever hides your buffs and the
target's debuffs from addons in combat, so they run from your last reading and your own casts.
With a judgement job, the Judgement light is red ("JUDGE WISDOM!") until you've judged your current
target, then counts down 40 s (Justice 10 s), yellow near the end, red again when it's gone. Judge
with your job's seal up. Hover the Judgement light to see which seal to use.

Without an assignment, the Judgement light stays grey. Casting Judgement does not start a timer or trigger reminders.

## Unsealed Wrath echoes (Retribution)
With the Unsealed Wrath talent the bar gets an echo light. Each melee hit stores an echo of your seal
(up to 3, for 15 s); a hit with a different seal releases them all.
- 1-2 echoes: green, with the count and the seal they belong to.
- 3 echoes: yellow, and the bar shows **-> Righteousness** from Command or **-> Command** from Righteousness.
- You switched: green again. Your next hit releases them.
- After release, the light stays quiet until you build another 3 echoes.

None of this is red, and a missing seal ("RESEAL!") still comes first. Forever hides your buffs from
addons in combat, so in combat the count follows your swings. A swing only counts when your buffs change
with it, so a miss doesn't count. A swing right on a seal switch counts as a hit, since the two can't be
told apart. The number on the light is drawn by the game itself where the client allows it, so it's
the real count even when PallyProof's own count is one off. The light only shows in Retribution,
and swapping to another spec hides it.

## Greater Blessings
Click the Blessings light (or `/proof greater`) to switch them on/off. A "G" on the light means they're on.
- **Auto** (default): on in a party or raid when you have the **Reagent Economy** legacy talent,
  since then they cost no Symbol of Kings.
- **On**: always in a party or raid; without the talent it uses Symbols of Kings and falls back to
  normal blessings (with a warning) when you run out.
- **Off**: normal blessings only.

One Greater Blessing goes to each class you're assigned. Personal exceptions (`/proof bless`) are
cast after it, and players under level 50 or missed by the Greater get a normal one.

## Blessings by spec
Shamans, druids and paladins get the blessings their spec wants:
- **Enhancement, Feral, Retribution**: Kings > Might > Wisdom.
- **Elemental, Restoration, Balance, Holy, Protection**: Kings > Wisdom > Might.

PallyProof inspects each of them out of combat, one every couple of seconds, the way the inspect
window does (they have to be within inspect range). It shares what it finds with other PallyProof
paladins and looks again after a loading screen or when the game says someone swapped specs.
It rechecks inspections after 10 minutes and a player's own report after 2 minutes.
For 5 seconds after a self-report, an older inspection can't override it. Another paladin's
report lasts up to a minute while you wait for direct information. Until the talents are known,
a druid's form (cat/bear or Moonkin/Tree) and then the
group role (healer, tank) stand in.

- A class follows the spec most of its players have here: two Enhancement shamans get Might as
  the shaman blessing (one Greater Blessing), and a Restoration shaman then gets a normal Wisdom.
- When the class blessing isn't what someone's spec wants and nobody else gives it, the PallyProof
  paladin whose blessing they want least gives them the wanted one instead. Chat says so once:
  "Thrall is Enhancement: Blessing of Might instead of Wisdom." The task reads
  "Might -> Thrall (Enh)", the window square shows "+1" (hover for who), and Report lists it.
- A blessing you set by hand (`/proof bless`, or a PallyPower personal assignment) always wins.
- `/proof specs` lists who's what and how PallyProof knows; `/proof specs off` (or the Specs button)
  goes back to one blessing per class.

## Righteous Fury
While tanking, the light turns yellow at 10 minutes, orange at 5 minutes and red
when the buff is missing. The countdown continues in combat using the last known
expiry or your last recognized cast. The key queues a refresh only out of combat
at 5 minutes or when the buff is missing.

**Auto** (default) follows your spec, meaning the tree with the most points:
- Protection keeps Righteous Fury on.
- Holy and Retribution take it off.
- A dual-spec swap switches it, and chat says so: "Retribution spec: Righteous Fury off."

With no talents to go by (none spent yet, or two trees tied) your group role or main tank decides.
`/proof tank` / `/proof notank` fix it on or off whatever your spec; `/proof role auto` goes back to auto.
If you put Righteous Fury on yourself in a non-tank spec, PallyProof takes the hint and treats you
as the tank until you leave the group or swap specs. A light with "off" on it means the key will
take Righteous Fury off.

## Assignments (`/proof`)
One row per paladin: a blessing per class, an aura, a judgement.
- Click a square for the next choice, right-click to go back, shift-click to copy a blessing to every class.
- **Auto-assign**: Kings > Wisdom > Might for anyone with mana, Kings > Might for warriors and rogues;
  shamans, druids and paladins by spec (above); Light and Sanctuary only with spare paladins. Also gives each paladin a different aura and
  hands out Wisdom / Light / Crusader judgements (not to tanks).
- **Report to chat** posts it all to raid/party.
- **Greater** button: Auto / On / Off.
- If nobody has assigned anything, every PallyProof user works out the same automatic plan around
  whatever PallyPower users and the leader have set. Faded squares are automatic.

## With PallyPower users
PallyProof talks PallyPower's own protocol: PallyPower users see your blessings and aura, and a
PallyPower leader can assign you (and vice versa). Judgement jobs and specs travel only between PallyProof users,
and spec exceptions are worked out only for PallyProof 1.5+ paladins (PallyPower users keep their assignments).
Disable PallyPower on your own character: if both are on, PallyProof only listens.

## Commands
`/proof help` lists them all. Most useful: `/proof tank`, `/proof notank`, `/proof role auto` (follow your spec),
`/proof judge wisdom`, `/proof specs`, `/proof bless <player> might` (overrides the spec pick),
`/proof greater on|off|auto`, `/proof threshold 15`, `/proof status`, `/proof lock`.
`/proof debug` prints what PallyProof can see (spec, role, Righteous Fury, judgement, echoes, Greater Blessings, group specs) for bug reports.
