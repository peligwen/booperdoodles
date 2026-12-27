# Mob Mentality

A list of the enemies you're fighting, like the combat table in a turn-based game. As each mob joins
the fight it gets a row showing its health, who it's on and how safe your threat is.

This is an early version. It has only been tested offline, so expect to tune it after a dungeon or two.

## Reading a row
| Tag | If you're the tank | If you're not |
|---|---|---|
| **LOOSE** (red) | It's on someone who isn't a tank | It's on someone who isn't you or a tank |
| **ON YOU** (red) | - | It's on you |
| **slipping** / **careful** (orange) | You hold it, but someone is catching up | You're about to pull it off the tank |
| **safe** (green) | You hold it | - |
| no tag (blue) | Another tank has it | It's where it should be |
| **?** (grey) | The game won't say who has it. The row shows who it's looking at instead. | Same |

- Loose mobs go to the top. `/mobs sort` keeps them in the order they joined instead.
- Your target's row is lit up.
- Rows dim with distance: bright in range of your shortest attack, dimmer in range of a longer one,
  faint beyond all of them. `/mobs range Taunt` goes by one spell instead. Loose mobs never go fully faint.
- A mob that goes out of sight stays for a few seconds as "seen 3s ago".
- Mobs fighting other people aren't listed.

## On the nameplates
- A loose mob's nameplate gets a pulsing red border, with the name of whoever it's on beside it.
- Rest your cursor on a row and that mob's nameplate gets a white border, so you can find it in a pile.
- To see what a mark looks like without a fight, target any enemy with a nameplate and type `/mobs move`.
- `/mobs plates` turns the marks on or off.

If you're not the tank, "loose" needs to know who is, from their group role or main tank assignment.

## Are you the tank?
On **auto** it goes by your group role, main tank assignment, Defensive Stance, bear form or
Righteous Fury (as last seen out of combat), or your spec if PallyProof is installed. `/mobs role tank` or `/mobs role notank` settles it.

## Commands
- `/mobs move` - show sample rows and drag the list; again when you're done
- `/mobs role auto`, `tank` or `notank`
- `/mobs range <spell>` or `/mobs range auto`
- `/mobs plates` - nameplate marks on or off
- `/mobs sort`, `/mobs rows <1-30>`, `/mobs scale <0.5-2>`, `/mobs reset`, `/mobs on`, `/mobs off`
- `/mobs report` - what the game let the list read, for each kind of place

## Limits
- **You can't click a row to target the mob.** Forever doesn't let addons point a button at a new
  enemy during combat. The list never catches the mouse, so clicks go through it.
- **Turn on enemy nameplates.** Without one, a mob is only listed if it's your target, a boss, or
  a group member's target, and in dungeons the last two may be left out when the game hides which mob is which.
- In dungeons a mob that went out of sight may come back as a new row, for the same reason.
- No raid marks: Forever doesn't let addons draw them from hidden values.
