# Farmhand

A World of Warcraft: Forever loot tracker that **doesn't reset when you log off**. A session keeps running across logins until you end it yourself. Ending it saves the session to your history.

## What it tracks

- **Items you loot**: counts, quality and vendor value
- **Gold you loot**: from mobs, chests and your share of group loot
- **Where it dropped**: the zone or dungeon, and the mob when you looted a corpse yourself
- **Gold per hour**: based on time actually logged in and not AFK, so a session spread over several evenings stays honest

Each character has its own session and its own history.

## Using it

- Open with `/farm`, the minimap button, or the addon compartment.
- Click **Start session** (or `/farm start`) to start the clock straight away, or a session starts by itself with your first loot. The name defaults to the zone you earned most in. Click the name to rename it.
- **Pause** stops recording loot and time without ending the session.
- **End session** asks for confirmation, then saves the session to **History**. Click a past session to see what dropped, or right-click it to delete it.
- Group the list by **Item** or **Where it dropped**, and filter by quality.
- Hover an item to see every place it dropped. Shift-click to link it in chat.
- Drag the bottom-right corner to resize or reshape the window. The gear button sets how see-through the background is.

| Command | What it does |
|---|---|
| `/farm` | Open or close the window |
| `/farm start` | Start a session now, before your first loot |
| `/farm end` | End the session and save it to history |
| `/farm pause` | Pause or resume recording |
| `/farm minimap` | Show or hide the minimap button |
| `/farm opacity 10-100` | Background opacity, in percent |
| `/farm reset` | Reset the window's size and position |

## Install (WowUp)

**Get Addons → Install from URL**, then paste `https://github.com/Torment1669/Farm-Hand`. WowUp offers updates as new releases come out.

## Notes

- Only your own loot counts. Items from quest rewards, mail, crafting and vendors aren't loot, so they're left out. Gold from those isn't counted either.
- The game hides chat messages from addons during boss encounters and Mythic+. When that happens, Farmhand records the item it saw you take from the loot window instead.
- Vendor value appears once the game has the item's details. Items with no vendor price show `-`.

## Development

```sh
lua5.1 tools/test_addon.lua      # offline test of a full farming session with a stubbed WoW API
bash tools/package.sh v0.1.0     # build the release zip
```

Release: bump `VERSION` and push to `main`. The **Release** workflow tests, packages and publishes `v<VERSION>`.
