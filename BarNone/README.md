# Bar None

Hotkeys for your spells without putting them on an action bar, saved for each character. Each kind of
spell also knows who it should go to: heals go to whoever your mouse is over, then your target, then you.

This is an early version. It has only been tested offline.

## Setting keys
Type `/keys` and click **Set keys** (or `/keys bind`). Hover over a spell and press a key.
- It works on anything that shows the spell's tooltip: your spellbook, talents, action bars.
- Shift, Ctrl and Alt work, and so do extra mouse buttons.
- **Delete** clears the spell's keys. **Esc** finishes.
- For the mouse wheel: `/keys set mousewheelup Flash of Light`
- A lower rank from your spellbook stays that rank.

Your normal key bindings are never changed. If a key did something before, that comes back when you
take the spell off it, type `/keys off`, or turn the addon off.

## Who spells go to
| Kind | Tried in order |
|---|---|
| Heals, cures and dispels, buffs | mouseover > target > yourself |
| Resurrections | mouseover > target |
| Taunts | mouseover > target |
| Attacks | target |
| Heal or harm (Holy Shock, Dispel Magic) | mouseover > target |
| Ground spells | at your cursor |

"Mouseover" is anyone under your mouse: in the world, on a nameplate or on a party frame. Someone the
spell can't go to is skipped, so a heal with an enemy under your mouse goes to your target instead.

Click a setting in the window to change it, for a whole kind (all your characters) or for one key.
For orders the window doesn't offer, such as focus: `/keys order heal focus mouseover self`

## Commands
- `/keys` - the window
- `/keys bind`, `/keys set <key> <spell>`, `/keys clear <key>`
- `/keys order <heal, dispel, buff, res, taunt, attack, both, ground> <who>`, or `default`
- `/keys list` - your keys, and the exact macro behind each one
- `/keys on`, `/keys off` - all of this character's keys

## Limits
- **Keys can't change in combat.** Changes you make then arrive when the fight ends.
- **This only affects Bar None's keys.** Spells clicked or pressed on the action bar act as they always have.
- **No cooldowns.** For a spell that's on no bar, use the game's Cooldown Manager.
- The game only tells addons whether a spell is helpful or harmful, so heals, cures and taunts go by a
  list. A new heal it doesn't know counts as a buff, which goes to the same people by default.
- While you control something else (Mind Control, a vehicle), your keys go back to normal so its bar works.
