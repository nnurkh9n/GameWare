# GameWare

Injected core for **CounterFlame 1.4.1 (build 7)**, bundle
`com.ScarletWork.CounterFlame`, iOS arm64, Unity IL2CPP metadata v31.

## Scope

- `src/GWTarget.hpp` - candidate build-specific RVAs and field offsets retained
  for later validation. The current build resolves gameplay types through the
  runtime IL2CPP API instead of those RVAs.
- `src/GWRuntime.*` - UnityFramework base lookup, bundle identity gate
  (`CounterFlame` + version `1.4.1` + build `7`), `os_log` breadcrumbs.
- `src/GWHook.*` and `src/GWRegistry.*` - retained experimental sources,
  excluded from the Makefile. No redirects are installed by the bootstrap.
- `src/GWMain.mm` - constructor + 2 s delayed bootstrap on the main queue;
  loads config, starts the feature engine, presents the menu.
- `src/GWIl2Cpp.*` - dynamic `dlsym` bridge to the `il2cpp_*` exports of
  `UnityFramework`. Classes, methods and fields are resolved by name against
  the live process; no Unity code is patched.
- `src/GWFeatures.*` - runtime feature engine (main-queue `NSTimer` driven).
  Every gameplay write lives here; the menu only reads `Esp`, `Logs`,
  `Statuses`, `StatusSummary` and `FovCircleNorm` snapshots.
- `src/GWConfig.*` - declarative settings catalog and local `NSUserDefaults`
  persistence; presets are separate from the current settings.
- `src/GWMenu.*` - floating `GW` button and dark, purple-accent UIKit panel,
  plus a non-interactive ESP/log canvas. The button opens/closes the panel,
  can be moved/resized, and can be hidden (long-press) or restored
  (triple-tap on the small dot). The panel scale and button size are
  configurable and persisted. The overlay controller supports both landscape
  orientations declared in the original IPA; UIKit owns the window geometry
  and the overlay never requests rotation or changes the game aspect ratio.
  Narrow panels use scrollable tabs; wider panels retain the vertical sidebar.

## Feature status

The full settings catalog is present in the UI (Rage, Legit, Visuals, Misc,
Ambience/World, Inventory, Settings). Each enabled group reports an honest
state in the panel footer: active, partial, or n/a. Unresolved targets are
logged once to `os_log`. No feature is reported as active unless its runtime
target actually resolved in the running game.

Wired through reflected targets:

- **Visuals**: wallhack outline (`TournamentWallHack.SetOnOutline/SetOff`),
  no-culling (`PlayerController.SetOccluded(false)`), ESP snapshot drawn by
  the overlay canvas (`PlayerController` list, `WorldToViewportPoint`,
  `PlayerSkeleton.GetHeadBone`, `get_Health`, Photon `get_Team` /
  `get_NickName`), team/enemy palette colors, max distance and refresh
  interval.
- **Aim**: aim assist, legit aimbot and rage aim target selection and camera
  rotation via transform euler angles plus `PlayerLock.rotationX`; aim part,
  gain, max degrees per tick, FOV, reaction delay, smoothing/humanize,
  min-damage gates, recol and fire pulses (`ArmsController.Fire`,
  `get_CanShoot`, `TryScope`).
- **Triggerbot**: FOV/delay/chance/min-damage gates then fire pulses.
- **Auto-wall**: `BulletTrace.TryStaticPath(from, to, damage, power, out ratio,
  out walls)` with `BulletPenetration.Power(weaponId)` as the power term filters
  targets before the shot, so the wall decision matches the one the game makes.
  `Walls` selects block / penetrate (>=60% damage) / ignore.
- **Tracers / hit marker**: `BulletTracers.Spawn(start, end, style)` on the
  muzzle, and `Hitmarker.Hit(point, headshot, kill, victim)` through the HUD.
  The engine spawner takes a `TracerStyle` index, not a colour, so the card
  offers a style slider and the colour rows are written back but unused.
- **Backtrack**: `PlayerNetwork._snapshots` is a `List<Snapshot>` of the last
  60 interpolated states; the aim point is swapped for the snapshot
  `backtrackTime` ms back. Reading the buffer works, server-side hitbox rewind
  is not provable from the client, so the module reports partial.
- **Anti-aim**: pitch/yaw modes, offsets, spin/jitter, manual left/right,
  free-stand and avoid-backstab approximations through camera euler angles.
- **Offense**: `HWID Spoof` swaps `-[UIDevice identifierForVendor]` (and the
  AdSupport identifier when the framework is loaded) for a random per-install
  UUID and drops cached fingerprint keys from `NSUserDefaults`, so the
  `<DeviceId>` field of the auth payload changes with the install. `Unlock All
  Skins` appends every catalog tile to `InventoryController._entries` by cloning
  an existing entry, so the grid shows the skin even when the profile never
  owned it. `Kill All Players` raises the `[PunRPC] Suicide` event on every
  remote `PlayerController` view; `Player Lagger` raises `SetHidden(0,true,"gw")`
  on the view selected by index. Both RPC paths depend on the Photon server
  accepting an event raised against a view the sender does not own — that is
  unverified without a device, so the module reports `partial`, never `active`.
- **Movement/Misc**: bunnyhop convars and jump event, slow walk
  (`ChangeSpeed` / `ResetConVars`), prevent AFK (`_afkTimer`), air duck
  (`ToggleCrouch`), quick switch (`HudController.SelectBestAvailable`),
  auto-accept matchmaking (`PremierAcceptView.get_Visible/Accept/SetAccepted`),
  auto-buy (`BuyMenuView.get_IsOpened/RefreshItems/AutoBuy/Rebuy`), kill/death
  chat messages (`ChatManager.Send`).
- **Movement tuning**: `PlayerMovement._movement` is the live
  `SourceMovementTuning` object, so `Bunny hop` raises
  `BunnyJumpMaxSpeedFactor` to 1 (no speed lost on jump), `Air strafe` scales
  `AirAccelerate`/`AirWishSpeedCap`, and `Fast ladder` doubles
  `LadderClimbSpeed`. Every field is captured first and restored when the
  options go off. `No fall damage` caps the vertical speed of
  `PlayerMovement._core.Velocity` at 550 units/s, below this build's
  `MaxSafeFallSpeed` of 580, so the landing never reaches the damage
  threshold.
- **Ambience**: night/fullbright/sky/sunlight color and intensity, camera
  background color/clear flags, bloom, exposure and depth-of-field fields,
  and removals for lighting/post-processing/shadows/particles.
- **Inventory / skins**: the held weapon (or knife) viewmodel skin is applied
  locally through `ArmsController.SetSkin(string, StatTrak)`; the picker walks
  a generated catalog (8 categories, 46 weapons, 362 tiles) and shows previews
  sliced from an atlas compiled into the dylib, so no game memory is read for
  the UI. StatTrack, stickers, graffiti and gloves still need a server-side
  path and stay unresolved.
- **Radar**: enemies are re-added to the local observer's visible set through
  `RadarManager.AddVisible(Player, int, Vector3)` on a 100 ms interval, so the
  game's own line-of-sight removals are undone. The radar view reads the same
  cache the hack feeds, so it stays consistent with real spotting.
  Reported as partial: the observer filter is inferred from the dump and is
  not device-validated.
- **Fog**: distance and height fog are driven through the `GlobalFog` image
  effect (`distanceFog`, `heightFog`, `startDistance`, `heightDensity`), which
  is where the fog actually lives — build 8's `RenderSettings` only exposes fog
  getters. `Remove fog` disables the effect; `Fog` re-enables it and applies
  the configured distance/density, restoring the captured values when both
  toggles go off. Fog colour and falloff stay unresolved.
- **Smoke / flash checks** (legit aimbot and triggerbot): the engine is asked
  directly. `Smoke Check` drops a target when an active smoke cloud covers the
  segment from the camera to the hit point, using `SmokeField.Blocks` on the
  live field owned by `GrenadeManager`; `Flash Check` holds fire while the local
  view is inside a blind window (`_blindEnd > _clock`). Both read the manager
  lazily, cached and re-probed twice a second. `Visible Only` on the legit
  aimbot asks `OccclisonController.IsSeenBy` with the local player, i.e. the
  game's own spotting answer, and falls back to no filter if the query is
  missing in a future build.
- **Streamer mode** (Settings page): while the main screen is captured — a
  ReplayKit broadcast, a recording, an AirPlay mirror, or the 750 ms window
  after a manual screenshot — the ESP canvas, menu and floating button are
  concealed with `alpha = 0` plus `userInteractionEnabled = NO`. `hidden` is
  never toggled, so each element's own visibility state survives the capture,
  and the game window is untouched: the landscape presentation and aspect
  ratio do not change.

Partial or unresolved (logged once, shown as partial/n/a):

- Rage extras (silent aim, rapid fire, tick-base, double-tap, peek/stop
  helpers, weapon profiles, spread/history, kill delay), legit extras
  (multi-point, weapon filter), trigger extras (lethal-only).
- Backtrack reads `PlayerNetwork._snapshots` and aims at the position the
  target held `backtrackTime` ms ago; whether the server rewinds the hitbox
  there is server-side, so it reports partial.
- weather/lightning/wet surfaces/skybox presets/per-map ambience, fog colour
  and falloff,
  inventory extras (StatTrack, stickers, graffiti, gloves), identity override,
  hit/kill sounds, super toss,
  knife bot, auto grenade, combat event logs, anti-aim freeze/yaw-base/color
  options.
- Many movement helpers (jump bug, edge jump, strafe view-angle/movement-key
  helpers, sub-tick strafe, strafe bot, stand-alone quick stop) are not wired.

Device runtime validation is not available in this environment. Host tests
and a successful GitHub Actions build do not prove in-game behavior; verify
on a device before trusting any feature.

## Build

GitHub Actions `build` workflow (macos-15-intel, theos SDK `master-146e41f`)
produces the thin arm64 dylib as artifact `GameWare-dylib`.
Path inside `.theos/obj`: `GameWare.dylib`.

## Host tests

Source-contract checks (also runnable on Windows):

```sh
python -m unittest discover -s tests -v
```

Foundation behavior tests (macOS, no UIKit or game process required):

```sh
clang++ -x objective-c++ -std=c++17 -fobjc-arc -Wall -Wextra \
  -DGW_CONFIG_TESTING -framework Foundation -Isrc \
  tests/config_test.mm src/GWConfig.mm -o /tmp/gameware-config-tests
/tmp/gameware-config-tests
```

The test-only provider uses a UUID-named preferences suite and removes it in
`@finally`, including on assertion failure. Production uses standard defaults.
Source checks do not prove Foundation behavior, iOS compilation, or layout.

## Inject

```
python tools/inject_dylib.py \
  CounterFlame-1.4.1-c7-ios.ipa \
  GameWare.ipa \
  GameWare.dylib
```

Then re-sign and install. Expected log breadcrumbs:

```
[GW] [init] loaded
[GW] [identity] com.ScarletWork.CounterFlame 1.4.1 (7) matches=1 base=0x...
[GW] [feature] init il2cpp=1 missing=0 pc=1 gc=1 cam=1 move=1 arms=1
[GW] [init] core ready: features=1 menu=runtime
```

## Verify on device

1. Launch the game, confirm it reaches the lobby without crashing.
2. Compare `[GW] [layout]` lines before and after the overlay appears. In
   landscape, expect `landscape=1`, width greater than height, and matching
   scene and overlay dimensions in points. Compare the lobby with the original
   app on the same device. UIKit geometry does not measure Unity rendering.
3. Check all categories, preset save/load/delete, circle size, panel scale,
   hide/restore, and touches passing through empty overlay space.
4. Toggle individual features and watch the panel footer status and the
   `[feature]` log lines; confirm unresolved entries stay n/a and do not
   crash. Check that ESP boxes and the aim FOV circle line up with the game
   view.
5. Rotate the device and background/foreground the app. Check menu placement
   and confirm settings survive relaunch. Check `gw::DismissMenu()` teardown
   using a development harness; no user-facing unload control is provided.

Historical baseline: revision `05bae08` built successfully as an arm64 dylib
in [GitHub Actions run 49589987879](https://github.com/nnurkh9n/GameWare/actions/runs/49589987879).
That baseline was the settings-only slice; the current feature engine was
added afterwards and is unverified on a device.
