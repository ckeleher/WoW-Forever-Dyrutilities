# Tank Role

When you turn on Righteous Fury, your Group Finder role becomes Tank.

| | |
|---|---|
| Module key | `tankrole` |
| Default | Off |
| Status | Working out of combat (confirmed in game 29 Dec 2026). **Not yet tested in game:** casting Righteous Fury in combat, being listed at the time, and using List Self afterwards |

## Functional

### What it does

The Group Finder has three boxes for the roles you're willing to play: Tank,
Healer and Damage. When a paladin turns on Righteous Fury, this feature ticks
Tank, unticks the other two, and says so in chat.

It acts only when Righteous Fury **comes on**. It does nothing when:

- Righteous Fury ends or is cancelled. The role stays Tank.
- you log in, reload or change zone with Righteous Fury already on.
- you turn the feature on with Righteous Fury already on.
- your role is already Tank only.

If you change the boxes yourself afterwards, they stay as you set them until
the next time Righteous Fury comes on.

### How to use it

Turn on **Tank Role** in `/dyru`, on a paladin. Then cast Righteous Fury.

### Settings

None.

### Limits and known issues

- **Paladins only.** On other classes the feature is greyed out. Bear Form and
  Defensive Stance are not supported (F-4.8).
- **Your party or raid role is not changed** (F-4.1): that is the tank, healer
  or damage icon other members see. While you're in a group, the Group Finder
  window shows that role instead of the three boxes, so you'll see this
  feature's change there only once you're out of the group.
- **Cast in combat, it may wait.** The game can hide your buffs from addons
  during combat. The role is then set just after combat ends, if Righteous
  Fury is still on.
- Recasting Righteous Fury while it's still on is not "coming on", and neither
  is losing and recasting it within one fight if the game hid both.
- It ignores buff changes for about two seconds after a loading screen.

## Technical

### Files

| File | Role |
|---|---|
| `TankRole.lua` | Registration, the trigger table, buff tracking, setting the role |

The API calls are in `Core/Compat.lua` (sections "The player's class and
buffs" and "Group Finder roles").

### How it works

`TRIGGERS` maps a class to the buff that means it is tanking. Paladin is the
only entry (F-4.9).

The module remembers the last **real** reading of the buff in `self.active`
(nil, false or true). `Check` takes a new reading. Off to on calls `SetTank`.
The first reading (nil to anything) only sets the baseline.

| Event | What happens |
|---|---|
| `UNIT_AURA` for the player | `Check` |
| `PLAYER_REGEN_ENABLED` | `Check` 0.5 s later, to catch up on what was hidden |
| `PLAYER_LEAVING_WORLD` | Stops checking: the buff list may empty out |
| `PLAYER_ENTERING_WORLD`, and `OnEnable` | Checking resumes after 2 s, compared with the reading from before |

`SetTank` reads the current roles, stops if they are already Tank only, then
sets them. If the client returns failure, the chat line says it was refused.
If the roles can't be read, it sets them anyway.

**The finder's boxes.** Blizzard's window doesn't update its boxes when an
addon changes the roles, and its List Self button saves whatever the boxes
show, which would undo the change. So `SetTank` then runs the window's own
`LFGListingFrame:LoadSoloRoles()`, which copies the real roles into the boxes,
and runs it again 0.5 s later in case the client reports the new roles late.
It also runs when the roles were already Tank only. If the window isn't loaded
yet, there is nothing to do: it reads the saved roles when it loads.

### Game APIs

| API | Wrapped by | Verified? |
|---|---|---|
| `C_LFGListRoles.GetRoles` / `SetRoles` | `Compat.HasGroupFinderRoles`, `GetGroupFinderRoles`, `SetGroupFinderRoles` | Yes, out of combat and unlisted: changes and saves the roles, nothing blocked. In combat or listed: **no** (`/dyruprobe tankrole set`) |
| `LFGListingFrame:LoadSoloRoles` | `Compat.RefreshGroupFinderBoxes` | Yes: the boxes switch to Tank (user, 29 Dec 2026) |
| `C_UnitAuras.GetPlayerAuraBySpellID` with 25780 | `Compat.PlayerHasAura` | Yes, out of combat |
| `C_Secrets.ShouldSpellAuraBeSecret`, else `ShouldAurasBeSecret` | `Compat.PlayerHasAura` | Present, and right out of combat. In combat unmeasured: `/dyruprobe tankrole buffs watch` |
| `UnitClass` | `Compat.GetPlayerClass` | Yes |
| `UNIT_AURA` on gaining the buff | | Yes, out of combat: the feature reacted to it |

Retail's `SetLFGRoles` is **not** what Forever's Group Finder uses; see
COMPAT_FINDINGS.

### Secret values

The player's buffs can be secret, and `GetPlayerAuraBySpellID` then returns
nothing, just as for a missing buff. `Compat.PlayerHasAura` therefore asks
`C_Secrets` first and answers nil ("can't tell") when the buff would be
hidden. Without `C_Secrets`, being in combat counts as hidden. A nil answer
never changes `self.active`. A secret unit token in `UNIT_AURA` is ignored
rather than compared.

### Lifecycle and reload flags

No reload flags: it uses only events, which the framework unbinds. Turning it
off leaves the roles as they are.

### Saved data

None beyond the on/off choice.

### Combat and taint

Ticks the finder's role boxes through Blizzard's `LoadSoloRoles`, which writes
no Lua fields, so it should not taint List Self (**not confirmed in game**).
Touches nothing protected. `SetRoles` is not documented as combat-restricted; the
probe's `set` in combat checks that no action is blocked.

### Probes and tests

- `/dyruprobe tankrole [watch | set]` and `/dyruprobe tankrole buffs [watch]`
- `Tests/tests.lua`: "module: tank role", "module: tank role, unavailable",
  "probe: tankrole", "probe: tankrole buffs"
