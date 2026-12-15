# GameWare

Minimal injected core for **CounterFlame 1.4.1 (build 7)**, bundle
`com.ScarletWork.CounterFlame`, iOS arm64, Unity IL2CPP metadata v31.

## Current slice: identity + registry only

- `src/GWTarget.hpp` — build-specific RVAs and field offsets from the
  Il2CppDumper 6.7.46 dump; a new build needs a new dump and table.
- `src/GWRuntime.*` - UnityFramework base lookup, bundle identity gate
  (`CounterFlame` + version `1.4.1` + build `7`), `os_log` breadcrumbs.
- `src/GWHook.*` - 16-byte arm64 redirect veneer
  (`ldr x16,#8; br x16; .quad hook`). Writes use `vm_protect` with
  `VM_PROT_COPY` (plain `mprotect` cannot write `__TEXT`).
- `src/GWRegistry.*` - six lifecycle redirects; each records `this` and
  forwards `(this, methodInfo)` to the original bytes.
- `src/GWMain.mm` — constructor + 2 s delayed bootstrap on the main queue.

Not present yet: overlay, menu, config/persistence, aim, wallhack, ESP,
skinchanger. Those get added one verified slice at a time.

## Build

GitHub Actions `build` workflow (macos-15-intel, theos SDK `master-146e41f`)
produces the thin arm64 dylib as artifact `GameWare-dylib`.
Path inside `.theos/obj`: `GameWare.dylib`.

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
[GW] [reg] lifecycle redirects installed: 6/6
[GW] [init] core ready: redirects=6/6
[GW] [reg] PlayerController registered 0x...
```

## Verify on device

1. Launch the game, confirm it reaches the lobby without crashing.
2. Capture `[GW]` lines from syslog or `os_log`.

Status: source complete for slice 1; build and device run not checked yet.
