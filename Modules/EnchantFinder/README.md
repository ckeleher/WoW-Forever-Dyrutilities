# Enchant Finder

Lists the gear you are wearing that could carry an enchant but has none, and the enchants that would fit each piece.

| | |
|---|---|
| Module key | `enchantfinder` |
| Default | Off |
| Status | In development: passes the headless suite; `/dyruprobe enchants` run 28 Nov 2026; an enchanted item's link is still unmeasured |

## Functional

### What it does

When you ask, it opens a small window listing each counted slot whose item
has no permanent enchant: the slot, the item's icon and its link. Hover a
row for the item's tooltip. Nothing shows on its own. It never marks the
character panel, and it never prints anything unless you ask (SPEC F-2.2).

Each row has an **Enchants** button. It opens a second window, "Enchants:
<slot>", beside the finder, listing every enchant that fits that item. The
Enchanting ones come first, highest Enchanting skill first. Below them
are the other sources (armor kits, scopes, Blacksmithing attachments,
arcanums, Argent Dawn mantles), highest level first. Each line shows the enchant's icon and name,
the skill or level it needs, and how it's obtained, with the profession that
makes it. Hover a line for the game's own tooltip, which has its exact
effect.

While the windows are open, they refresh themselves when you change gear or
level up.

### How to use it

1. Turn on **Enchant Finder** in `/dyru`.
2. Type `/dyru enchantfinder`, or click **Open Enchant Finder** in its
   settings. Type the command again, press Escape, or click the close button
   to close the window.
3. Click **Enchants** on a row to see what fits that item. Click another
   row's button to switch items, or the same one again to close it. Scroll
   with the mouse wheel. The list closes with the finder.
4. Raid enchants (Zul'Gurub, Ruins of Ahn'Qiraj, Naxxramas) are hidden
   until you tick **Show raid enchants** in the list, because Forever's raids
   aren't out yet.

While the feature is off, `/dyru enchantfinder` only says that it is off.
`/dyru help` lists the command only while the feature is on.

### Settings

| Setting | Default | Effect |
|---|---|---|
| Minimum level | 50 | Below this character level, nothing is checked and the window says why. Range 1 to 100, with − and + buttons |
| Minimum quality | Rare (blue) | Items below this quality are ignored. Click the button to cycle Poor → Common → Uncommon → Rare → Epic → Legendary |
| Slots to check | Neck, Back, Chest, Wrist, Hands, Feet, Main hand, Off hand ticked. Head, Shoulder, Legs, Ranged unticked | Only ticked slots are checked |
| Show raid enchants (in the list) | Unticked | Includes raid-only enchants in the list |

All settings are per character.

### Limits and known issues

- **Off hand** counts shields, off-hand weapons and held-in-off-hand items
  (orbs, tomes): Forever has Off-Hand enchants for the last.
- **Neck** is a slot because Forever has Necklace enchants.
- **Main hand** counts every weapon except fishing poles.
- **Ranged** counts bows, guns and crossbows (scopes), never wands or thrown
  weapons. If the client has no ranged slot, the box is not offered.
- **Empty slots** are not listed: there is nothing to enchant.
- Only **permanent** enchants count. Oils, sharpening stones and poisons are
  temporary and ignored either way.
- It knows *whether* an item is enchanted, not whether the enchant is a good
  one or the best available.
- The enchant list shows **everything that fits** the item, not what suits
  your class or spec. Smarter filtering is planned. Class-restricted
  enchants (the Zul'Gurub idols) are listed for every class.
- The list is a snapshot of **Wowhead's Forever database on 28 Nov 2026**.
  Enchants Forever adds later won't appear until the data file is
  refreshed. A source of "no source listed" means Wowhead had none.
- Forever's enchant "vellum" scroll items aren't listed, since they had no
  source yet.
- If the game hides a value from addons (a "secret" value), the window says
  so rather than guessing: an unreadable level means gear is checked anyway,
  an unreadable item is listed under "Could not read", and an item whose
  quality can't be read is counted.
- Rings are not offered: on the content this targets, only an enchanter can
  enchant their own rings.

## Technical

### Files

| File | Role |
|---|---|
| `EnchantData.lua` | `ns.EnchantData`: every enchant the list can show, from Wowhead's Forever database (28 Nov 2026). Loaded first |
| `EnchantFinder.lua` | Registration and the `/dyru enchantfinder` command, the scan, the finder window, the settings pane |
| `EnchantList.lua` | The enchant list: what fits, the filter-and-sort pipeline, the list window. Loaded after `EnchantFinder.lua`, which it extends |

### How it works

**The command.** The module declares `commands.enchantfinder` in its
definition (SPEC §5.5, D-19). Core routes `/dyru enchantfinder` to it only
while the module is running, and otherwise prints "Enchant Finder is off".
It calls `ToggleWindow`.

**The scan** (`M:Scan`) runs each time the window is shown or refreshed:

1. `Compat.GetPlayerLevel()`. If it is readable and below `minLevel`, stop
   and report `belowLevel`. If it is unreadable (nil), carry on (F-2.11).
2. For each ticked slot, `Compat.GetInventorySlotId(slotName)` then
   `Compat.GetEquippedItem(id)`:
   - nil: the slot is empty, skip it;
   - `{ secret = true }`: the link is secret, list it as unreadable;
   - otherwise skip it if its quality is known and below `minQuality`, or
     if the slot's rule rejects it (`accepts`: off hand, main hand, ranged).
     Then it is *counted*, and *missing* if `enchantId == 0`.

`Compat.ParseEnchantId` reads the second field of `item:<id>:<enchant>:…`;
empty or `0` means no permanent enchant.

**The window** is our own `Widgets:Window` named
`DyrutilitiesEnchantFinder` (Escape closes it), 380 px wide, with its height
fitted to the rows. It shares DIALOG strata with the `/dyru` menu, so it is
opened with `Present()` (Show, then `Raise`) and is `SetToplevel(true)`.
Otherwise the two windows sit at the same frame level and their parts
interleave. This was seen in game on 27 Nov 2026: the finder opened under
the menu, with its rows drawn over the menu's background. Rows are pooled Buttons: icon, slot label, item link. Hover
calls `Compat.ShowInventoryTooltip`, which is `GameTooltip:SetInventoryItem`.
A status line sits above the rows and a footer below them, giving the
quality and level in force.

**The enchant data** (`EnchantData.lua`) is one list. Enchanting entries
carry a spell ID and the skill they need. Other entries carry an item ID and
the level needed to use it. Each entry targets either armor slot keys
(`slot` / `slots`) or, for weapon slots, a `fits` rule: `weapon`, `2h`,
`2hmelee`, `shield`, `held` or `ranged`. Entries also carry a fallback English
name, Wowhead's source text, the crafting profession, and a `raid` tag. The
Enchanting part was generated from the page's own data, not hand-copied.

**The enchant list** (`EnchantList.lua`). `M:EnchantsFor(slotId)` builds a
context (`slot`, `slotId`, `item`, `level`) and runs every entry through
`M.enchantFilters`, an ordered list of `{ key, fn }`, which today holds
`fits` and `raid`. The result goes through `M.SortEnchants`: Enchanting first,
by skill, then the rest by level, both highest first, with name breaking
ties. This is the
extension point for character-aware filtering. Add to the context in
`M:BuildEnchantContext`, then add a filter or replace the sorter; neither the
data nor the window changes.

`fits` reads the item's equip location and weapon subclass. An unreadable
equip location fits, the same rule as F-2.12. Names come from the client
(`C_Spell.GetSpellName`, `C_Item.GetItemNameByID`), falling back to the
data's name when the client has none, such as an uncached item. The data's
name is always used for the five Voracity arcanums, which share one client
name. Hover runs `GameTooltip:SetSpellByID` / `SetItemByID` through
`Compat.ShowIdTooltip`.

The list window, `DyrutilitiesEnchantList`, is one shared window anchored to
the finder's right edge each time it opens, and raised. A hand-rolled
`ScrollFrame` scrolls it with the mouse wheel; no scroll template is
verified. Rows and section headers are pooled. It closes from the finder's
`OnHide`, from `OnDisable`, and on refresh when its slot is emptied.

**Refresh.** `PLAYER_EQUIPMENT_CHANGED` and `PLAYER_LEVEL_UP` are bound while
the module runs. They schedule one coalesced refresh (0.2 s) only if the
window is open, since swapping a gear set fires once per slot. A setting
changed while the window is open refreshes it at once. Refreshing the
finder also refreshes an open enchant list.

### Game APIs

| API | Wrapped by | Verified? |
|---|---|---|
| `GetInventorySlotInfo(name)` | `Compat.GetInventorySlotId` | measured 28 Nov 2026: present, including `NeckSlot` (2) and `RangedSlot` (18). Falls back to retail's slot numbers only if the function is absent |
| `GetInventoryItemLink("player", id)` | `Compat.GetEquippedItem` | measured 28 Nov 2026: readable out of combat; combat not measured |
| Item link enchant field | `Compat.ParseEnchantId` | measured 28 Nov 2026: empty when unenchanted. **An enchanted item's link is unmeasured**; retail's shape is assumed (SPEC F-2.15) |
| `GetInventoryItemQuality`, `GetInventoryItemTexture` | `Compat.GetEquippedItem` | measured 28 Nov 2026: present, quality readable |
| `C_Item.GetItemInfoInstant` (or the global) | `Compat.GetEquippedItem` | measured 28 Nov 2026: `C_Item` only. Weapon class 2, wand 19 and fishing pole 20 match |
| `UnitLevel("player")` | `Compat.GetPlayerLevel` | measured 28 Nov 2026: readable, not secret |
| `GameTooltip:SetInventoryItem` | `Compat.ShowInventoryTooltip` | measured 28 Nov 2026: present |
| `ITEM_QUALITY_COLORS[q].hex` | `Compat.ItemQualityHex` | measured 28 Nov 2026: the table exists; built-in colours if absent |
| Events `PLAYER_EQUIPMENT_CHANGED`, `PLAYER_LEVEL_UP` | `Module:RegisterEvent` | measured 28 Nov 2026: both register |
| `C_Spell.GetSpellName` / `GetSpellTexture` (or the globals) | `Compat.GetSpellName` / `GetSpellIcon` | measured 28 Nov 2026: sampled spell IDs resolve, including Forever-new ones |
| `C_Item.GetItemNameByID` / `GetItemIconByID` | `Compat.GetItemName` / `GetItemIcon` | measured 28 Nov 2026: nil for uncached items (three of four sampled), which fall back to the data's name |
| `GameTooltip:SetSpellByID` / `SetItemByID` | `Compat.ShowIdTooltip` | measured 28 Nov 2026: present; what they display is unmeasured |

### Secret values

Reads the player's level and equipped items' links, qualities and item
info, and spell and item names and icons by ID. Every value passes through `Compat.IsSecret` before use. A secret
level is treated as unknown (gear is checked anyway). A secret link is
reported as unreadable and never parsed. A secret quality or item-info
field is treated as unknown, which counts the item. Nothing secret is ever
compared, concatenated or printed.

### Lifecycle and reload flags

- **OnEnable** binds the two events. The window is built the first time it is
  opened.
- **OnDisable** hides both windows. Events are unbound by the framework.

Neither reload flag is set: the module hooks nothing and touches no
Blizzard frame.

### Saved data

`self.db` (per character, `DyrutilitiesCharDB.modules.enchantfinder.settings`):

| Key | Shape | Meaning |
|---|---|---|
| `minLevel` | number, default 50 | F-2.5 |
| `minQuality` | number 0–5, default 3 (Rare) | F-2.5 |
| `slot_<key>` | boolean | Whether that slot is checked. Keys: `head`, `neck`, `shoulder`, `back`, `chest`, `wrist`, `hands`, `legs`, `feet`, `mainhand`, `offhand`, `ranged` |
| `window` | `{ point = { "CENTER", "UIParent", "CENTER", x, y } }` | The finder's position. The list's isn't saved: it opens beside the finder |
| `showRaid` | boolean, default false | F-2.20 |

### Combat and taint

Touches nothing protected. It only reads, and it shows its own frames. The
tooltip is Blizzard's `GameTooltip`, used the way any addon uses it.

### Probes and tests

- `/dyruprobe enchants`: every API above, each value's secrecy, the raw
  links and their enchant field, Forever's item class enums, and whether
  the ranged and neck slots exist, plus whether a sample of the enchant
  spell and item IDs resolve to names. Run it wearing at least one enchanted and one
  unenchanted item, and an off-hand item if you have one.
- `Tests/tests.lua`, suite "module: enchant finder": defaults, the command
  while off and on, help listing, the scan rules (quality, slot ticks,
  off-hand, fishing pole, wand, gun, empty and unreadable quality), the
  level threshold, secret level and link, live refresh, the settings pane,
  and disable. Suite "…, edge cases": link parsing, a client without a
  ranged slot, and module-command clashes. Suite "…, enchant list": the
  data table's shape, opening, switching and closing the list, order and
  headings, and the fit rules (one-hander, two-hander, staff, shield, held
  item, head, neck, gun, wand). It also covers raid entries hidden then
  shown, name fallbacks, and closing with the item, the finder or the
  feature. Suite "probe: enchants".
