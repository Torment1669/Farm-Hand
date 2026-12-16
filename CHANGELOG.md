# Changelog

## v0.1.4

- Escape no longer closes the window. Close it with the X, `/farm`, the minimap button or the addon compartment.

## v0.1.3

- **Start session** button (and `/farm start`) when no session is running, so the clock and gold per hour start before your first loot, for example when you begin travelling to a farm spot. Looting without starting still starts a session automatically.

## v0.1.2

- Text no longer spills out of the totals tiles in a small window. Below 560 pixels wide the tiles stack 2 x 2, and every label and value is capped to its tile.
- The Group by, quality filter and footer buttons switch to short labels in a narrow window, so they don't overlap.
- The default window is a little wider (560 x 560), so the four totals fit on one row.

## v0.1.1

- The window can be resized and reshaped by dragging its bottom-right corner. Its contents re-fit as you drag.
- Semi-transparent background (75% by default). Change it with the gear button in the title bar or `/farm opacity 10-100`. Only the background fades; text and icons stay solid.
- Window size, position and opacity are remembered. `/farm reset` restores the default size and position.

## v0.1.0

First build.

- Sessions that last across log-offs until you end them, with a per-character history
- Items, gold, vendor value and gold per hour (logged-in, non-AFK time only)
- Where each item dropped: zone or dungeon, and mob
- Pause and resume, rename sessions, delete history entries
- Group by item or by where it dropped, with a quality filter
- Minimap button, addon compartment entry, `/farm`
