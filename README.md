# GameWare

Minimal injected core for **CounterFlame 1.4.1 (build 7)**, bundle
`com.ScarletWork.CounterFlame`, iOS arm64, Unity IL2CPP metadata v31.

## Current slice: identity + settings UI (no gameplay hooks)

- `src/GWTarget.hpp` — candidate build-specific RVAs and field offsets retained
  for later validation. They are not consumed by this settings-only slice.
- `src/GWRuntime.*` - UnityFramework base lookup, bundle identity gate
  (`CounterFlame` + version `1.4.1` + build `7`), `os_log` breadcrumbs.
- `src/GWHook.*` and `src/GWRegistry.*` — retained experimental sources,
  excluded from the Makefile. No redirects are installed by the bootstrap.
- `src/GWMain.mm` - constructor + 2 s delayed bootstrap on the main queue.
- `src/GWConfig.*` - declarative settings catalog and local `NSUserDefaults`
  persistence; presets are separate from the current settings.
- `src/GWMenu.*` - floating `GW` button and dark, purple-accent UIKit panel.
  The button opens/closes the panel, can be moved/resized, and can be hidden
  (long-press) or restored (triple-tap on the small dot). The panel scale and
  button size are configurable and persisted. The overlay controller supports
  both landscape orientations declared in the original IPA. UIKit sizes its
  window; the overlay does not request rotation or set a game aspect ratio.
  Narrow panels use scrollable tabs; wider panels retain the vertical sidebar.
  The panel and floating button are constrained to the
  current safe area and relaid out when bounds change.
  The current `GW` text is a placeholder, not the requested logo monogram.

The supplied catalog is present in the UI, including Rage, Legit, Visuals,
Miscellaneous (including Radar Hack), Ambience/World, Inventory, and settings.
This slice is explicitly **settings-only**: no gameplay toggles are wired to
the game. Labels say so where appropriate; Radar Hack and other game-specific
controls do not imply implementation. The UI does not change game state.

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
[GW] [init] core ready: hooks=disabled menu=settings-only
```

## Verify on device

1. Launch the game, confirm it reaches the lobby without crashing.
2. Compare `[GW] [layout]` lines before and after the overlay appears. In
   landscape, expect `landscape=1`, width greater than height, and matching
   scene and overlay dimensions in points. Compare the lobby with the original
   app on the same device. UIKit geometry does not measure Unity rendering.
3. Check all categories, preset save/load/delete, circle size, panel scale,
   hide/restore, and touches passing through empty overlay space.
4. Rotate the device and background/foreground the app. Check menu placement
   and confirm settings survive relaunch. Check `gw::DismissMenu()` teardown
   using a development harness; no user-facing unload control is provided.

Historical baseline: revision `05bae08` built successfully as an arm64 dylib
in [GitHub Actions run 49589987879](https://github.com/nnurkh9n/GameWare/actions/runs/49589987879).
Foundation configuration tests and all 14 source-contract checks passed.
Device runtime, the reported 9:16 distortion, rotation, and the loading-screen
crash remain unverified. Host source-contract tests do not prove UI behavior;
do not treat settings-only controls as live gameplay features.
