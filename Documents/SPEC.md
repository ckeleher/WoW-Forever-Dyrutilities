# Dyrutilities — Specification

**Status:** v0.1 draft, 25 November 2026. This version covers the framework and
the primary menu only; no features exist yet.
**Target client:** WoW Forever 1.60.1, Interface `16001` (reported, not yet
measured; see §8).
**Author / maintainer:** Clayton.

---

## 1. Purpose

A personal collection of utility changes, tools and quality-of-life fixes for
WoW Forever, possibly published later. Each feature is an independent
**submodule** with its own settings. One window lists them with a checkbox
each. **Every feature defaults to off.**

### 1.1 Non-goals for v0.1

- No actual features. v0.1 is the framework, the menu, the probe and the tests.
- No other clients. Forever only (D-1).
- No libraries (D-3).

---

## 2. Decision log

Every design decision, who made it, and when. Rows marked **Claude default**
were chosen to keep moving and are open to change. Confirm or overturn them.

| # | Decision | Outcome | By | Date |
|---|---|---|---|---|
| D-1 | Target client | WoW Forever 1.60.1 only. Interface `16001`, single TOC | User | 25 Nov 2026 |
| D-2 | Relationship to DyrueWoWTools | Port its Core (module registry, DB, Errors, Compat, Widgets, probe and test patterns) as a base. The two addons stay independent afterwards | User | 25 Nov 2026 |
| D-3 | Libraries | None. Plain frames and SavedVariables | User | 25 Nov 2026 |
| D-4 | Storage scope | Per-character, for everything: enabled state, module settings, window state. `SavedVariablesPerCharacter` only | User | 25 Nov 2026 |
| D-5 | Where the menu lives | Our own standalone window, plus a stub entry in Blizzard's Options › AddOns that opens it | User | 25 Nov 2026 |
| D-6 | Where module settings appear | Same window: feature list on the left, the selected feature's details and settings on the right | User | 25 Nov 2026 |
| D-7 | Toggle semantics | Live where possible. A module that cannot cleanly apply a change without a reload declares so, and the window offers a Reload button | User | 25 Nov 2026 |
| D-8 | Ways to open the menu | Slash command, and the minimap addon compartment. No minimap button, no keybinding. **Amended 25 Nov 2026:** Forever's minimap shows no compartment button (COMPAT_FINDINGS), so in practice the routes are the slash command and the Options page. The TOC registration is kept because it is harmless, but it is not advertised anywhere | User | 25 Nov 2026 |
| D-9 | Slash commands | `/dyru` and `/dyrutilities` | User | 25 Nov 2026 |
| D-10 | Probe packaging | A separate `Dyrutilities_Probe` addon (`/dyruprobe`), never shipped in a release | User | 25 Nov 2026 |
| D-11 | Tests and tools | Port DyrueWoWTools' headless Lua 5.1 test harness and `sync.ps1` now | User | 25 Nov 2026 |
| D-12 | Git workflow | Claude may commit, push and open PRs when asked, with standard attribution | User | 25 Nov 2026 |
| D-13 | Window look | Flat, hand-drawn box (DyrueWoWTools style), not Blizzard frame templates. The probe reports which Blizzard templates exist, so switching later is an informed choice | **Claude default** | 25 Nov 2026 |
| D-14 | Settings while a feature is off | Visible and editable. They take effect when the feature is turned on | **Claude default** | 25 Nov 2026 |
| D-15 | Account-wide storage | Not built. Added only when a module actually needs to share data between characters (that would also amend D-4) | **Claude default** | 25 Nov 2026 |
| D-16 | Escape key | Closes the menu window (registered in `UISpecialFrames`) | **Claude default** | 25 Nov 2026 |
| D-17 | TOC file name | Plain `Dyrutilities.toc`, not `Dyrutilities_Forever.toc`. With one client there is nothing to select between | **Claude default** | 25 Nov 2026 |
| D-18 | Module documentation | Each module lives in its own directory `Modules/<Name>/` with a `README.md` explaining it functionally and technically (§5.4). Enforced by `Tests/run_tests.py` | User | 26 Nov 2026 |
| D-19 | Module slash subcommands | A module may declare `/dyru <word>` subcommands (§5.5). One works only while its module is running; otherwise it says the feature is off. `/dyru help` lists a module's commands only while it is running | User | 27 Nov 2026 |
| D-20 | Releases | Merging to `main` publishes a GitHub release, only when something in the download changed (`Documents/RELEASING.md`) | User | 29 Nov 2026 |
| D-21 | Version numbers | `x.y.z` in the TOC, raised by the PR that changes the addon. CI fails the PR otherwise | User | 29 Nov 2026 |
| D-22 | Release notes | A player-facing `CHANGELOG.md` section per version, required by CI | User | 29 Nov 2026 |
| D-23 | Package contents | One `Dyrutilities/` folder: the TOC, the files it loads, `LICENSE`. No module READMEs | User | 29 Nov 2026 |
| D-24 | Distribution | GitHub releases, installed by hand (`INSTALL.md`). CurseForge undecided | User | 29 Nov 2026 |
| D-25 | Release mechanics | Tags `vX.Y.Z`, asset `Dyrutilities-X.Y.Z.zip`, 0.x published as normal releases (not pre-releases), so the "latest release" link works. First release is 0.1.0 | **Claude default** | 29 Nov 2026 |
| D-26 | Edit Mode panel shared between features | One "Dyrutilities" panel under Edit Mode's window (`Core/EditModePanel.lua`). Each feature adds its checkboxes to it; a feature's rows show only while it is on, and the panel only while at least one row does | User (shared panel); Claude (rows hidden while a feature is off), to confirm | 4 Dec 2026 |

---

## 3. Client facts

What is known about the client, and how well it is known. Measurements go in
`COMPAT_FINDINGS.md`, and this table is updated to point at them.

| Fact | Source | Confidence |
|---|---|---|
| Forever is Mainline-family: "the vast majority of APIs available in 12.1.5" | warcraft.wiki.gg, Patch 1.60.1 API notes | Reported (beta-era notes) |
| Midnight's addon restrictions, including **secret values**, are active | same; probe 25 Nov 2026 | **Measured**: `issecretvalue` etc. present, and `UnitHealth("player")` is secret **even out of combat**. Any unit-data feature must be designed around secrets and probed first |
| Interface number `16001` | warcraft.wiki.gg TOC format page; 35 installed Forever addons; probe | **Measured**: `16001` (a number), build `71139` |
| Project ID | probe | **Measured**: `WOW_PROJECT_ID = 18 = WOW_PROJECT_CAMELOT`. There is no `WOW_PROJECT_FOREVER` |
| `## AddonCompartmentFunc` is supported | TOC format page; probe; by eye | **Measured**: we are in `AddonCompartmentFrame.registeredAddons`, but **Forever's minimap shows no compartment button**, so the entry cannot be reached |
| `_Forever` / `_Camelot` TOC suffixes are accepted | 1.60.1 notes, Beta 4 | Reported; unused (D-17) |
| Lua `require` renamed to `import` | 1.60.1 notes | Reported; irrelevant to us |
| `Settings.RegisterCanvasLayoutCategory` and friends exist | probe | **Measured**: present, and registration succeeds. The legacy `InterfaceOptions_*` API is absent |
| Templates: `UIPanelButtonTemplate`, `UIPanelCloseButton`, `UICheckButtonTemplate` | probe | **Measured**: present, along with 11 others including `PortraitFrameTemplate` and `ButtonFrameTemplate` (relevant to D-13) |
| AddOns folder is `World of Warcraft\_forever_\Interface\AddOns` | third-party guide; the folder exists on the dev machine | Likely |

**Rule:** no feature may rest on a "Reported" or "Unknown" row without a probe
that confirms it.

---

## 4. Architecture

```
Dyrutilities/
├── Dyrutilities.toc
├── Core/
│   ├── Compat.lua      ★ the only file that calls version-sensitive APIs
│   ├── Errors.lua      chat output + per-context circuit breaker
│   ├── DB.lua          the per-character SavedVariables
│   ├── Module.lua      submodule registry and lifecycle
│   ├── Widgets.lua     shared UI primitives
│   ├── EditModePanel.lua  the Dyrutilities panel under Edit Mode's window (D-26)
│   └── Core.lua        bootstrap, slash commands, compartment entry
├── UI/
│   ├── MainWindow.lua  the primary menu
│   └── SettingsStub.lua  the Options › AddOns entry
├── Modules/            one directory per feature (none yet), §5.4
│   └── <Name>/
│       ├── <Name>.lua  registers the module; more files if needed
│       └── README.md   functional + technical explanation (required)
├── Probe/Dyrutilities_Probe/   separate addon; not shipped
├── Tests/              headless Lua 5.1 suite + static checks
├── Tools/sync.ps1      copies/links into the Forever AddOns folder
└── Documents/          SPEC.md, COMPAT_FINDINGS.md
```

Load order (TOC): Compat → Errors → DB → Module → Widgets →
`Modules/<Name>/*.lua` → UI → Core. Modules register at file load. Core's bootstrap runs on events.

### 4.1 Lifecycle

| Event | What happens |
|---|---|
| File load | Each module calls `ns:RegisterModule`. Nothing touches SavedVariables yet |
| `ADDON_LOADED` (ours) | `DB:Initialize()`, then every module's `Initialize`: its settings table is filled from `defaults`, then `OnInitialize` runs |
| `PLAYER_LOGIN` | Every module whose stored state is *on* and which is available is enabled (`OnEnable`). Settings stub registered. First-run message once per character |
| Checkbox / slash toggle | §5.3 |

### 4.2 Compat rule

Inherited from the sibling addons: **feature-probe, never version-check.** No
code outside `Core/Compat.lua` calls an API whose existence or shape is
uncertain, and every such call there is guarded (`pcall`, an existence check,
or both) so a missing API degrades to "not available" rather than a load error.

---

## 5. Module contract

```lua
local ADDON, ns = ...

ns:RegisterModule("autorepair", {
    title    = "Auto Repair",                 -- shown in the list
    summary  = "Repairs at vendors.",         -- shown in the detail pane
    defaults = { useGuildFunds = false },     -- per-character settings

    reloadToEnable  = false,  -- true: turning ON applies after /reload
    reloadToDisable = false,  -- true: turning OFF applies after /reload
                              --   (e.g. it used hooksecurefunc, which cannot be undone)

    Available     = function(self) return true end,  -- optional: false, "reason"
    OnInitialize  = function(self) end,  -- self.db ready; build nothing
    OnEnable      = function(self) end,  -- start: events, hooks, frames
    OnDisable     = function(self) end,  -- stop: hide, unhook what can be unhooked
    BuildSettings = function(self, panel) end, -- optional; builds controls into `panel`
                                               -- once, the first time it is shown
    OnSettingChanged = function(self, key, value) end, -- optional
})
```

### 5.1 Services a module gets

- `self.db`: its per-character settings table, defaults filled in.
- `self:RegisterEvent(event, handler)`: bound only while enabled. Unknown events
  are skipped with a debug line instead of an error.
- `self:Safe(what, fn, ...)`: error containment under the module's name. After
  5 failures that context is switched off and reported once.
- `self:Schedule(key, delay, fn)`: coalesced deferred work.
- `self:Set(key, value)`: write a setting and fire `OnSettingChanged` if the
  module is running. Settings widgets use this.
- `self:Print(...)`, `self:Debug(...)`.

### 5.2 State model

Two booleans per module:

- **wanted**: what the user chose. Saved (`DyrutilitiesCharDB.modules[name].enabled`).
  Default `false`.
- **running**: whether `OnEnable` has run without a matching `OnDisable`. Not saved.

They differ only when a change is **pending a reload**. The window shows a
banner and a Reload button whenever any module is pending.

If `OnEnable` throws, the module is marked not running, its events are
unbound, and the error is reported. *wanted* stays as the user set it, so the
next login tries again.

### 5.3 Toggling

| Change | Module flag | Result |
|---|---|---|
| off → on | (none) | `OnEnable` now |
| off → on | `reloadToEnable` | saved; pending until reload |
| on → off | (none) | `OnDisable` now |
| on → off | `reloadToDisable` | saved; keeps running until reload |
| either | module unavailable | refused; the checkbox is disabled and shows the reason |

Flipping a pending change back before reloading clears the pending state.

### 5.4 Module directory and README (D-18)

Every module is a directory, `Modules/<Name>/`, where `<Name>` is the module's
PascalCase file name. The registered key stays lowercase, e.g.
`Modules/AutoRepair/AutoRepair.lua` registers `"autorepair"`. Each of its Lua
files is listed in the TOC. A loose `.lua` file directly in `Modules/` is not
allowed.

Each directory must contain a `README.md`, written from
`Documents/MODULE_README_TEMPLATE.md`, with two required top-level sections:

- **`## Functional`**: for the player. What the feature does, when it acts,
  how to use it, each setting and its default, and its known limits.
- **`## Technical`**: for the maintainer. Files, events and hooks,
  Blizzard APIs used (and which `Compat` accessors wrap them), secret-value
  exposure, reload flags and why, saved data shape, combat or taint concerns,
  and the probes and COMPAT_FINDINGS rows the feature rests on.

The README is updated in the same change as any change to the module's
behaviour or internals. `Tests/run_tests.py` fails when a module directory or
a TOC-listed module file lacks a README, or the README lacks either section.

### 5.5 Module subcommands (D-19)

```lua
ns:RegisterModule("enchantfinder", {
    ...
    commands = {
        enchantfinder = { help = "list gear missing an enchant", run = function(self, rest) end },
    },
})
```

- The word is lowercase and must not clash with a core command (§6.3) or
  another module's; a clash fails loudly at load.
- While the module is **not running**, the command runs nothing and prints
  "<Title> is off. Turn it on in /dyru."
- `/dyru help` lists the module's commands after the core ones, only while
  the module is running.

---

## 6. The primary menu

### 6.1 Window

- A movable window named `DyrutilitiesMainWindow` (~560×380), dragged by its
  title bar and clamped to the screen. Its position is saved per character (D-4).
  Escape closes it (D-16).
- Title bar: "Dyrutilities" plus version, and a close button.
- **Left**: a scrolling list of every registered module in TOC order. Each
  row has a checkbox (wanted state) and the title. Clicking the row selects
  it. Clicking the checkbox toggles it. An unavailable module's checkbox is
  disabled and its title greyed.
- **Right**: the selected module's title, a status line (*On*, *Off*,
  *On after reload*, *Off after reload*, *Unavailable: reason*), its summary,
  then its settings panel (`BuildSettings`), or "This feature has no settings."
- **Bottom banner**, shown only while something is pending: "Some changes
  take effect after a reload." plus a **Reload UI** button.
- Empty state, before any module exists: "No features yet."
- The last selected module is remembered per character.

### 6.2 Opening it

| Route | Behaviour |
|---|---|
| `/dyru`, `/dyrutilities` | Toggle the window |
| Addon compartment | Click toggles the window; hover shows a tooltip. **Not visible on Forever** (D-8); registered but not advertised |
| Options › AddOns › Dyrutilities | A canvas page with one line of text and an **Open Dyrutilities** button, which closes the Settings panel and opens the window |

### 6.3 Slash subcommands

| Command | Does |
|---|---|
| `/dyru` | Toggle the window |
| `/dyru help` | List commands |
| `/dyru reset` | Move the window back to the centre |
| `/dyru compat` | What `Compat` detected on this client |
| `/dyru errors [reset]` | Errors recorded this session; `reset` re-arms anything switched off |
| `/dyru debug` | Toggle verbose logging |
| `/dyru <module command>` | A running module's own command (§5.5), e.g. `/dyru enchantfinder` |
| anything else | Prints help. It never falls through to a default action |

---

## 7. Saved variables

```lua
DyrutilitiesCharDB = {          -- SavedVariablesPerCharacter
    version   = 1,
    debug     = false,
    firstRun  = true,           -- cleared after the welcome line
    window    = { point = { "CENTER", "UIParent", "CENTER", 0, 0 }, selected = "autorepair" },
    modules   = {
        autorepair = {
            enabled  = false,   -- wanted state, §5.2
            settings = { useGuildFunds = false },
        },
    },
}
```

- Defaults are filled in explicitly, not through metatables, and shallow-copied
  so a default table is never shared with saved data.
- A module's entry is created the first time it registers, so adding a module
  needs no migration. Changing the shape of an existing stored value does: bump
  `version` and write a migration in `DB.lua`.
- A file stamped with a newer version than the code knows is left untouched,
  with one warning.
- `enabled` sits beside `settings`, not inside it, so a module setting can never
  collide with it.

---

## 8. Probes

`Dyrutilities_Probe` has no dependency on the addon, so it still runs when the
addon fails to load.

| Command | Answers |
|---|---|
| `/dyruprobe` | Build, TOC version, project IDs (every `WOW_PROJECT_*` global), the API paths the framework relies on, events, templates (each built with its proper frame type), secret-value functions. Saved to `DyrutilitiesProbeDB.survey` |
| `/dyruprobe settings` | Registers a throwaway canvas category, reports each call's result, then tries to open it |
| `/dyruprobe compartment` | Does `AddonCompartmentFrame` exist, and is Dyrutilities registered in it? |
| `/dyruprobe globals <pattern>` | Every global whose name matches a Lua pattern. Discovery for "does an API for X exist?" |
| `/dyruprobe ns <Namespace>` | Every member of a namespace table, e.g. `C_AddOns` |
| `/dyruprobe lootframes [move \| managed \| simulate \| alertanchor \| watch \| timing]` | Loot roll and alert frames (§11): which exist, their anchors, parents, protection and layout-manager flags. `move`: temporarily moves them, shows a preview alert, reports whether Blizzard re-anchors them, restores them. `managed`: the bottom managed stack and what anchors to the roll container. `simulate`: shows the empty roll container to see how the stack lays it out. `alertanchor`: tests `AlertFrame:SetBaseAnchorFrame`. `watch`: records where real roll frames appear. `timing`: when Blizzard's loot roll code appeared during this load |
| `/dyruprobe editmode [watch]` | Can an addon take part in Edit Mode? `Enum.EditModeSystem`, `C_EditMode`, the manager frame's API and registered systems. `watch` reports Edit Mode enter/exit callbacks and shows a test overlay while Edit Mode is open |
| `/dyruprobe enchants` | Equipped gear (§11, F-2): each slot's ID, raw item link, the link's enchant field, quality, equip location and item class, each checked for secrecy; the player's level and its secrecy; the ranged slot's existence; the events and tooltip method the feature needs; whether a sample of the enchant spell and item IDs (from Wowhead's Forever data) resolve to names. Saved to `DyrutilitiesProbeDB.enchants` |
| `/dyruprobe castbar [watch \| move \| compare \| clear]` | The target's cast bar (§11, F-3): its frame, parent, anchors, size, scale, fields, placement methods on it and on `TargetFrame`, related globals, its pieces, what anchors to it, Edit Mode's cast bar settings. `watch`: every call that moves or sizes the bar, with its caller and the target's kind. `move`: holds the bar in a test box for two minutes, scaled and widened, as the feature does, and reports whether each cast stayed put and how often Blizzard re-placed or re-sized it. `compare`: where the bar and Target Cast Bar's Edit Mode handle are on screen (in screen pixels, so different scales compare), the offset between their centres and their size ratio, with both frames' anchors and scales. Saved to `DyrutilitiesProbeDB.castbar` |
| `/dyruprobe tankrole [watch \| set \| clear \| buffs …]` | Righteous Fury and Group Finder roles (§11, F-4): whether vanilla's spell ID (25780) names Righteous Fury here and is known, the ID a name lookup gives, every buff on the player with its secrecy, the direct aura lookup, the Group Finder roles (`C_LFGListRoles`, current and saved), whether the player is listed, and the finder window's checkboxes, and which aura/role APIs and events exist. `watch`: `UNIT_AURA`'s payload (added and removed auras), Righteous Fury casts, role and listing events, combat start and end. `set`: sets the roles to Tank only, reads them back at once and after 5 seconds (with listing state and blocked actions), then puts the old roles back; also whether the finder's boxes follow, before and after its own `LoadSoloRoles`, and how often `LFG_LIST_ROLE_UPDATE` fired. If already Tank only, it switches to Damage first. Saved to `DyrutilitiesProbeDB.tankrole`. `buffs [target <name or ID> \| watch \| mark <note> \| button \| clear]`: whether a missing buff can be told from a hidden one: which aura, secrecy and restriction APIs exist, every helpful aura, whether the watched buff (default Righteous Fury) is found by list, spell ID, name and a remembered instance ID, or is secret, and the context (combat, group, instance, role, resting, mounted, dead); its `watch` records these on every relevant event, through reloads; `mark` adds a note; `button` shows a click-to-cast secure button. Saved to `DyrutilitiesProbeDB.buffs` |
| `/dyruprobe dump` | Re-print the last survey |

Every new feature that leans on an unverified API adds a probe subcommand
before the feature is written.

---

## 9. Tests

Headless suite in real Lua 5.1 (`lupa`) against a stubbed API. It covers:
bootstrap; every module defaulting to off; live enable/disable; the reload
flags and pending state; availability gating; `OnEnable` failure; per-character
defaults; the circuit breaker; slash routing, including that an unknown
subcommand does nothing but print help; the window's rows, checkbox, selection
and banner; the settings stub with and without the `Settings` API; and the
compartment function.

What it cannot cover: rendering, real taint/secret behaviour, and whether any
API actually exists on Forever. The probe covers those.

---

## 10. Open questions

1. D-13 to D-17 await confirmation.
2. Whether combat lockdown needs a per-module "no toggling in combat" flag.
   Nothing needs it until a feature touches protected frames.
3. ~~The first features, and what each needs probed.~~ First feature: §11.

---

## 11. Feature log

A feature's decisions are recorded here until its module directory exists.
After that they live in the module's README (§5.4), and this log keeps only a
one-line pointer.

### F-1 Loot frame positions (in development, 26 Nov 2026)

Module: `Modules/LootFramePositions/` (see its README). Handles and toasts
are verified in game. The roll prompts are presumed working, not yet seen in
a real roll (confirm with `/dyruprobe lootframes watch`).

Move the game's loot roll prompts (Need/Greed/Pass) and its "you won" loot
popup to a position the player chooses.

| # | Decision | Outcome | By |
|---|---|---|---|
| F-1.1 | Which frames | Both: the roll prompts and the loot-won popup, **each with its own handle** | User |
| F-1.2 | The popup shares one anchor with every Blizzard toast | **Move the shared anchor**, so all toasts (achievements, reputation, etc.) appear at the new position | User |
| F-1.3 | How the player positions them | **Edit Mode only**, if addons can take part in it. The dummy-frame "reposition" button in `/dyru` is built only if Edit Mode integration proves impossible | User |
| F-1.4 | Where positions are saved | Per character (D-4) | Follows D-4 |
| F-1.5 | How the handles appear in Edit Mode | Through **our own show-checkboxes**: a small Dyrutilities panel attached to the Edit Mode window, with "Loot Rolls" and "Alerts" checkboxes. A handle shows only while its box is ticked | User |
| F-1.6 | Resetting to Blizzard's default | A **"Reset positions" button in the feature's settings** in `/dyru`, which resets both | User |

**Answered by the first probes (26 Nov 2026, COMPAT_FINDINGS "Loot roll
and alert frames" and "Edit Mode"):**
1. The frames are `GroupLootContainer` (holding `GroupLootFrame1`–`4`) and
   `AlertFrame`. **Neither is protected.**
2. `AlertFrame` is not managed, and stays where an addon puts it.
   `GroupLootContainer` is **managed**, slot 3 in `BottomManagedFrameContainer`,
   so Blizzard positions it whenever a roll shows it (see 5).
3. Edit Mode has no addon-facing registration. But its enter/exit callbacks fire
   and our own frame shows over it, so **our own draggable handles, shown
   while Edit Mode is open, are feasible.** F-1.3 holds, and no fallback is needed.
4. No native system exists for roll prompts or alerts. (`LootFrame = 10` is the
   personal loot window, already movable in Edit Mode.)

**Answered since:**
5. The bottom stack re-anchors a moved roll container on its next layout, and
   nothing anchors to the container (26 Nov 2026). Moving the container
   would not stick; see F-1.8.
6. `AlertFrame:SetBaseAnchorFrame` moves toasts cleanly, and
   `ResetBaseAnchorFrame` puts them back (26 Nov 2026). It is the mechanism
   for F-1.2, and needs no reload either way.

| # | Decision | Outcome | By |
|---|---|---|---|
| F-1.7 | The handles' checkboxes start | Unticked, so opening Edit Mode shows only the panel until the player asks | Claude default, to confirm |
| F-1.8 | How the roll prompts are moved | **Re-anchor the prompts** (`GroupLootFrame1`–`4`) to our anchor after each Blizzard layout, leaving the container in the stack. Accepted side effect: the stack keeps the rolls' slot while a roll is up | User |
| F-1.9 | Spacing between stacked prompts | 4 px (Blizzard's is unmeasured) | Claude default, to confirm |

### F-2 Enchant Finder (in development, 27 Nov 2026)

Module: `Modules/EnchantFinder/` (see its README). Rests on
`/dyruprobe enchants`, **not yet run in game**.

Find the player's own equipped gear that could carry an enchant but has none.

| # | Decision | Outcome | By |
|---|---|---|---|
| F-2.1 | What it is | Flag missing enchants on the player's **own** gear. No profession, reagent or tooltip features | User |
| F-2.2 | Where it shows | **Not** on the character panel. A module command, `/dyru enchantfinder`, opens a small popup window listing the unenchanted slots | User |
| F-2.3 | Which slots count | A checkbox per slot. On by default: back, chest, wrist, hands, feet, main hand, off hand. Off by default: head, shoulder, legs, ranged | User 
| F-2.3a | Neck slot | Forever has Necklace enchants (Wowhead, 28 Nov 2026), so neck is added as a slot, **on** by default like Enchanting's other slots | Claude default, to confirm |
| F-2.4 | Off hand | Counts only a shield or an off-hand weapon, never a held-in-off-hand item (which cannot be enchanted). **Amended 28 Nov 2026:** Forever has Off-Hand enchants for held items (Wowhead), so held-in-off-hand items count too | User (with F-2.3); amended on evidence |
| F-2.5 | Levelling filter | Two settings: minimum character level, default **60**, **changed to 50 on 28 Nov 2026** (pre-raid best-in-slot items can be slightly lower level), and minimum item quality, default **Rare** (blue) | User |
| F-2.6 | The command while the feature is off | Prints that it is off (D-19) | User |
| F-2.7 | The command while the window is open | Closes it (a toggle, like `/dyru`) | Claude default, to confirm |
| F-2.8 | Empty slots | Not listed: there is nothing to enchant | Claude default, to confirm |
| F-2.9 | Ranged slot | Counts bows, guns and crossbows (scopes); never wands or thrown. Hidden from settings if the client has no ranged slot | Claude default, to confirm |
| F-2.10 | Main hand | Every weapon except fishing poles | Claude default, to confirm |
| F-2.11 | Level unreadable (secret or absent) | Check anyway, and say the level could not be read | Claude default, to confirm |
| F-2.12 | Item quality unreadable | Count the item (better a false flag than a missed one) | Claude default, to confirm |
| F-2.13 | Live updates | While the window is open it refreshes when equipment changes | Claude default, to confirm |
| F-2.14 | Settings controls | Level: − / + buttons (1 to 100). Quality: a button that cycles Poor → Legendary. An "Open Enchant Finder" button | Claude default, to confirm |
| F-2.15 | How an enchant is detected | The enchant field of the item link (`item:<id>:<enchantId>:…`) is non-zero. Permanent enchants only; temporary ones (oils, poisons) are ignored | Claude default. The user accepted it as correct for now on 28 Nov 2026; an enchanted item's link is still unmeasured |
| F-2.16 | Enchant list per item | Each row in the finder has an **Enchants** button. It opens one shared window, "Enchants for <item>", listing every enchant that fits that item | User |
| F-2.17 | Where the list comes from | A table in the addon of Wowhead's Forever data (28 Nov 2026): spell IDs for Enchanting, item IDs for everything else, with slot, required skill and source. **Names and effect text come from the game client** (hover tooltip). The table keeps an English name as a fallback | User |
| F-2.18 | Which enchants | Enchanting, plus other sources: armor kits, scopes, Blacksmithing attachments, arcanums, Argent Dawn mantles, and the raid shoulder, head and leg enchants (ZG, AQ20, Naxxramas). Forever's enchant "vellum" scroll items are left out (no listed source yet), and so are quest-only items such as Arcanum of Binding | User (scope); Claude (exclusions), to confirm |
| F-2.19 | Order | Enchanting first, by required skill, then the other sources by required level, both high to low (changed from low to high on 28 Nov 2026 at the user's request). The list goes through a filter-and-sort pipeline (`M.enchantFilters`, `M.SortEnchants`) so smarter, character-aware filtering can be added later without reshaping the data | User (order); Claude (pipeline) |
| F-2.20 | Raid content | Forever's raids aren't released yet. Raid-sourced entries are tagged, and hidden unless "Show raid enchants" is ticked in the enchant window (unticked by default) | Claude default, to confirm |
| F-2.21 | Window behaviour | One shared window, placed beside the finder. Clicking another row's button switches it to that item; clicking the same one again closes it. It scrolls with the mouse wheel and closes with the finder | User (shared window); Claude (details) |

### F-3 Target Cast Bar (in development, 4 Dec 2026)

Module: `Modules/TargetCastBar/` (see its README). Rests on
`/dyruprobe castbar`, of which only `compare` has been run in game.

The target's cast bar appears in a different place for a friendly NPC, an
enemy and a player, and overlaps other UI. The feature holds it at one point
for every kind of target.

| # | Question | Outcome | By |
|---|---|---|---|
| F-3.1 | How the player places it | **Edit Mode handle**, as F-1: a "Target Cast Bar" box in the Dyrutilities panel under Edit Mode's window, which becomes shared (D-26) | User |
| F-3.2 | What else it controls | Position, **scale and width** | User |
| F-3.3 | Which cast bars | **Target only** (not focus, not the player's) | User |
| F-3.4 | How the bar is held | Post-hooks on the bar's own `SetPoint` / `SetAllPoints` / `SetParent` / `SetPointsOffset` / `AdjustPointsOffset` / `ClearPointsOffset` / `SetScale` / `SetWidth` / `SetSize` put ours back after any change, whoever makes it. The position is also checked each time the bar shows (offset methods and check added after `compare` found the bar shifted without a `SetPoint`). Blizzard's placement code is not wrapped. Blizzard's latest values are remembered and handed back on stopping | Claude default, to confirm by `/dyruprobe castbar move` |
| F-3.5 | Where on the handle | The bar's CENTER on the handle's CENTER, so scale doesn't shift it | Claude default, to confirm |
| F-3.6 | Scale and width ranges | Scale 50%–200% in 10% steps; width 80–400 in steps of 10 (unscaled); − / + buttons in `/dyru`. Each starts from Blizzard's value | Claude default, to confirm |
| F-3.7 | Resetting | Two buttons in `/dyru`: **Reset position** and **Reset size** (scale and width) | Claude default, to confirm |
| F-3.8 | With nothing saved | Nothing of Blizzard's is touched (as F-1). The handle starts where the bar is | Claude default, to confirm |
| F-3.9 | The handle's checkbox starts | Unticked (as F-1.7) | Claude default, to confirm |
| F-3.10 | A protected bar in combat | Wait for combat to end. A guard only: retail's bar is not protected | Claude default, to confirm |

### F-4 Tank Role (in development, 29 Dec 2026)

Module: `Modules/TankRole/` (see its README). Rests on `/dyruprobe tankrole`,
of which the survey and one `set` have been run in game.

When a paladin turns on Righteous Fury, set their Group Finder roles to Tank.

| # | Question | Outcome | By |
|---|---|---|---|
| F-4.1 | Which role | The **Group Finder roles**. The party/raid role icon (`UnitSetRole`) is left alone. **Amended 29 Dec 2026:** they are set with `C_LFGListRoles.SetRoles`, not `SetLFGRoles`, which Forever's finder doesn't use (COMPAT_FINDINGS). In a group the finder shows the party role instead of these roles; the user confirmed the party role is still left alone | User |
| F-4.2 | What the roles become | **Tank only**: Healer and Damage are unticked. (Forever's roles have no leader flag, so keeping it no longer arises) | User |
| F-4.3 | When Righteous Fury ends | Nothing: the roles stay Tank. It never switches away from Tank | User |
| F-4.4 | While queued | **Change the roles anyway**. Forever has listings rather than a queue; what the change does to an active listing is for `/dyruprobe tankrole set` to show | User |
| F-4.5 | Feedback | A short chat line each time it changes the roles | User |
| F-4.6 | What triggers it | Righteous Fury **coming on**, not every aura update, and not logging in with it already on | Claude default, to confirm |
| F-4.7 | Roles already Tank only | Nothing is set and nothing is printed | Claude default, to confirm |
| F-4.8 | Other tank classes | **Not supported**: no Bear Form, no Defensive Stance. Righteous Fury only | User |
| F-4.9 | Room for them later | Triggers are a table of class + aura (or form/stance) entries, with Righteous Fury the only one. A second class adds an entry and per-class sub-checkboxes under the feature in `/dyru`; until then there are no per-class settings | User (room to grow); Claude (shape), to confirm |
| F-4.10 | Feature name | "Tank Role" (`Modules/TankRole/`), not named for Righteous Fury, so other classes fit later | Claude default, to confirm |
| F-4.11 | Buffs hidden by the client (in combat) | Not guessed at: the last real reading stands, and the buff is read again when combat ends. So a Righteous Fury cast in combat may set the roles just after it | Claude default, to confirm |
| F-4.12 | Classes other than paladin | The feature is shown greyed out, with the reason | Claude default, to confirm |
| F-4.13 | Turning the feature on with Righteous Fury already on | Nothing, as at login (F-4.6) | Claude default, to confirm |
| F-4.14 | Loading screens | Buff changes are ignored until 2 s after one, so a refilling buff list is not taken for the buff coming on | Claude default, to confirm |
| F-4.15 | The finder's boxes | Blizzard's window doesn't follow an addon's change, so its own `LoadSoloRoles` is run after setting the roles (measured need, 29 Dec 2026). Nothing else in the window is touched | Claude default, to confirm |
