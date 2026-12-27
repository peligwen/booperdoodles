# booperdoodles

A collection of addons for WoW: Forever (interface 16001).

| Addon | Version | Command | What it does |
|---|---|---|---|
| [Bar None](BarNone/README.md) | 0.1.0 | `/keys` | Hotkeys for spells without the action bar, per character. Heals go to your mouseover, then your target, then you. |
| [Consumeration](Consumeration/README.md) | 1.14.1 | `/cons` | Raid consumable bar: see what's up, running out or missing, and click an icon to use its item. |
| [Cozy Invite](CozyInvite/) | 1.2.1 | `/cozy` | Auto-invites players who whisper you, or ask nearby, while your Cozy Sleeping Bag is down. |
| [Fish a lil](FishALil/) | 1.1.0 | `/fal` | Fish with your Interact key, with pole swapping and lure top-ups. |
| [Mob Mentality](MobMentality/README.md) | 0.2.0 | `/mobs` | A list of the enemies you're fighting: who each one is on, how safe your threat is, and dimmed by range. Loose mobs light up on their nameplates. |
| [PallyProof](PallyProof/README.md) | 1.5.0 | `/proof` | One-button paladin prep: aura, Righteous Fury, blessings and judgement jobs. |
| [QuickTurnIn](QuickTurnIn/) | 1.0.0 | `/turnin` | One key clicks through repeatable quest turn-ins. |
| [VendorBro](VendorBro/) | 1.1.0 | `/vb` | Buy any number of an item, or sell a run of bag slots, in one go. |

## Install

1. Download or clone this repository.
2. Copy the addon folders you want into `World of Warcraft\_forever_\Interface\AddOns`.
   Each folder must sit directly inside `AddOns`, not inside a `booperdoodles` folder.
3. Restart the game, and enable the addons from the character screen.

The addons don't depend on each other, so you can install any of them on their own.

## Tests

Bar None, Consumeration, Cozy Invite, Mob Mentality and PallyProof have offline regression tests. With Lua installed, run them from the
root of this repository:

```
lua BarNone/tests/regression.lua
lua Consumeration/tests/regression.lua
lua CozyInvite/tests/regression.lua
lua MobMentality/tests/regression.lua
lua PallyProof/tests/regression.lua
```

## License

[MIT](LICENSE)
