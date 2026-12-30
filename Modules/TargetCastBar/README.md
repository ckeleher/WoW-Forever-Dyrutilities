# Target Cast Bar

Pin your target's cast bar to one place, whatever the target is, and set its scale and width.

| | |
|---|---|
| Module key | `targetcastbar` |
| Default | Off |
| Status | In development: works in the headless tests, first in-game use (0.2.0) showed the bar offset from its handle; the fix (0.2.1) is **not yet confirmed in game**. Of `/dyruprobe castbar`, only `compare` has been run |

## Functional

### What it does

Blizzard puts the target's cast bar in a different place depending on the
target: a friendly NPC, an enemy and a player each get a different spot. It
can end up overlapping, or tucked under, other parts of the UI. This feature
holds the bar in one place you choose, for every target.

It can also change the bar's scale and width. Scale, width and position are
independent: you can resize the bar and leave Blizzard's position alone.

Until you move the handle or change a size, nothing of Blizzard's is touched.

### How to use it

1. Turn on **Target Cast Bar** in `/dyru`.
2. Open Edit Mode (Esc > Edit Mode). The **Dyrutilities** panel appears under
   Edit Mode's own window.
3. Tick **Target Cast Bar** in that panel. A blue handle appears where the
   bar is now.
4. Drag the handle where you want the bar. Its position is saved straight
   away, and the bar appears there for every target from then on.
5. Close Edit Mode. The handle goes away.

Scale and width are set with the **−** and **+** buttons in this feature's
settings in `/dyru`. **Reset position** and **Reset size** there give each back
to Blizzard.

### Settings

| Setting | Default | Effect |
|---|---|---|
| Target Cast Bar (Edit Mode panel) | Unticked | Shows the handle while Edit Mode is open |
| Scale (`/dyru`) | Blizzard's | 50% to 200%, in steps of 10% |
| Width (`/dyru`) | Blizzard's | 80 to 400, in steps of 10, in the bar's own (unscaled) units |
| Reset position (`/dyru`) | | Forgets the position; Blizzard places the bar again |
| Reset size (`/dyru`) | | Forgets scale and width |

Everything is saved per character (D-4).

### Limits and known issues

- **Only the target's cast bar.** The focus cast bar and the player's own are
  not touched (F-3.3).
- The bar is centred on the handle. The spell icon and the spell name are part
  of Blizzard's bar and stay where Blizzard draws them relative to it (icon to
  the left, name underneath), so leave room for them.
- **A wider bar may look wrong** if Blizzard's border art has a fixed width.
  `/dyruprobe castbar` lists the bar's pieces and sizes to find out.
- If you use another addon that replaces or moves the target frame or its
  cast bar, the two will compete. This feature always re-applies its position
  after any change, so it usually wins.
- Positions are saved relative to the centre of the screen. A large change of
  resolution or UI scale can push the handle near the edge; it is clamped to
  the screen.

## Technical

### Files

| File | Role |
|---|---|
| `TargetCastBar.lua` | Registration, the anchor and its handle, the Edit Mode panel row, the settings pane |

The holding itself is in `Core/Compat.lua` (section "Target cast bar"), which
is the only code that touches Blizzard's bar.

### How it works

The module owns one frame, `DyrutilitiesTargetCastBarAnchor`, sized to the
bar's footprint on screen (width × scale × the target frame's own scale, which
the bar inherits; at least 30 high so it can be grabbed). It is re-measured
when the handle is shown. Its handle is a blue box at FULLSCREEN_DIALOG strata. It shows
only while Edit Mode is open and the panel's box is ticked. Dragging moves the
anchor with `StartMoving`. On drop, the anchor's centre is saved as an offset
from UIParent's centre, then applied.

**Holding the bar.** `Compat.SetTargetCastBarLayout{ anchor, scale, width }`
finds the bar (`TargetFrameSpellBar`, else `TargetFrame.spellbar`). The first
time, it installs `hooksecurefunc` post-hooks on the bar's **own** methods:
`SetPoint`, `SetAllPoints`, `SetParent`, `SetPointsOffset`,
`AdjustPointsOffset`, `ClearPointsOffset`, `SetScale`, `SetWidth` and `SetSize`
(those that exist). Whatever Blizzard code moves or sizes the bar, the hook runs afterwards. It
remembers Blizzard's new value, then puts ours back: `ClearAllPoints` plus
`SetPoint("CENTER", anchor, "CENTER")`, our scale, our width. A flag stops our
own calls from re-triggering the hooks. Blizzard's placement code is never
replaced or wrapped, so this does not depend on which function places the bar
or on its name.

On Forever something shifts the bar's offsets without a `SetPoint` (measured:
COMPAT_FINDINGS). The offset hooks are there for that. As a backstop, an
`OnShow` hook checks that the bar is exactly on the anchor each time it shows,
and re-applies if not. Points on our own anchor are never remembered as
Blizzard's.

**Letting go.** `Compat.ResetTargetCastBar()` (on turning off, or when nothing
is saved any more) puts back Blizzard's last-seen points, scale and width, and
clears the layout. The hooks can't be removed; with no layout they only keep
remembering. Blizzard's next placement then stands. Reset position or Reset
size alone hands back just that part.

**With no saved position**, the anchor is placed at the bar's current centre
(converted from the bar's scale to UIParent's), so the handle starts where the
bar is. If that can't be read, it goes under `TargetFrame`.

**Combat.** Retail's bar is not protected. As a guard, if `IsProtected()` says
it is and we are in combat lockdown, the change waits for
`PLAYER_REGEN_ENABLED`.

**Edit Mode** is reached through `Compat.OnEditMode` (the `EditMode.Enter` /
`EditMode.Exit` callbacks). The checkbox lives in the shared panel,
`Core/EditModePanel.lua` (D-26), which this module and Loot Frame Positions
both add rows to. A row shows only while its module is running.

### Game APIs

| API | Wrapped by | Verified? |
|---|---|---|
| `TargetFrameSpellBar` / `TargetFrame.spellbar` | `Compat.TargetCastBarAvailable` | **No**: `/dyruprobe castbar` |
| `hooksecurefunc` on the bar's `SetPoint`, `SetAllPoints`, `SetParent`, `SetPointsOffset`, `AdjustPointsOffset`, `ClearPointsOffset`, `SetScale`, `SetWidth`, `SetSize`, and its `OnShow` | `Compat.SetTargetCastBarLayout` | **No**: `/dyruprobe castbar move` holds the bar the same way and reports whether each cast stayed put |
| Which Blizzard code places the bar, and when | (not wrapped; hooks catch every caller) | **No**: `/dyruprobe castbar watch` logs each call with its caller and the target's kind |
| The bar's `GetCenter`, `GetEffectiveScale`, `GetWidth`, `GetHeight`, `GetScale` | `Compat.AnchorAtTargetCastBar`, `Compat.GetTargetCastBarDefaults` | **No** |
| The bar inherits `TargetFrame`'s scale | `Compat.GetTargetCastBarParentScale` | Yes: `/dyruprobe castbar compare` |
| The bar not protected; moving it in combat raises no blocked action | | **No**: `move` in combat, with the probe's blocked-action listener |
| `EventRegistry` `EditMode.Enter` / `EditMode.Exit` | `Compat.OnEditMode` | Yes: COMPAT_FINDINGS "Edit Mode" |
| A frame at FULLSCREEN_DIALOG over Edit Mode | | Yes (26 Nov 2026) |

### Secret values

Reads no unit or combat data. It reads only frame geometry: the bar's points,
size, scale and centre. Every number read from Blizzard's bar goes through
`Compat.IsSecret`, and a secret is treated as unreadable.

### Lifecycle and reload flags

- **OnEnable** builds the anchor once (the panel row is added at file load),
  applies what is saved and hooks Edit Mode once.
- **OnDisable** gives the bar back to Blizzard's last values and hides the
  handle.

Neither reload flag is set: letting go is exact, and the hooks go inert.

### Saved data

`self.db` (per character, `DyrutilitiesCharDB.modules.targetcastbar.settings`):

| Key | Shape | Meaning |
|---|---|---|
| `point` | `{ "CENTER", "UIParent", "CENTER", x, y }` or nil | Where the bar is held; nil = Blizzard's |
| `scale` | number or nil | 0.5 to 2.0; nil = Blizzard's |
| `width` | number or nil | 80 to 400; nil = Blizzard's |
| `showHandle` | boolean, default false | The Target Cast Bar box in the Edit Mode panel |

### Combat and taint

The bar is assumed not protected (retail's isn't; unmeasured on Forever).
Nothing protected is called. The only Blizzard frame touched is the bar, and
only through its own setters. `/dyruprobe castbar` lists any frames anchored
to the bar; if a protected one were, moving the bar in combat could be
blocked. The combat guard above covers the bar itself being protected.

### Probes and tests

- `/dyruprobe castbar`: the bar's frame, parent, anchors, size, fields, the
  bar's and TargetFrame's placement methods, related globals, its pieces,
  what anchors to it, and Edit Mode's cast bar settings.
- `/dyruprobe castbar watch`: every call that moves or sizes the bar, with
  its caller and the target's kind. Target casters of each kind.
- `/dyruprobe castbar move`: holds the bar in a test box for two minutes,
  at 130% scale and 60 wider, the way this module does. It reports HELD or
  NOT HELD for each cast, and at the end how often Blizzard re-placed and
  re-sized it.
- `/dyruprobe castbar compare`: where the bar and the handle are on screen,
  the offset between their centres and their size ratio. With the fix the
  offset should be 0, 0 and the width ratio 1.
- `Tests/tests.lua`, suite "module: target cast bar": defaults, availability,
  the shared panel with one and two features on, dragging and saving, holding
  against Blizzard's placement for each kind of target and against offset
  shifts, the handle following the target frame's scale, scale and width held
  and clamped, the combat guard, off and on, and both resets. Suite
  "…, missing bar": unavailable with no bar. Suite "probe: target cast bar":
  the survey, watch and move.
