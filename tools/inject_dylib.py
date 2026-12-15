#!/usr/bin/env python3
"""Inject GameWare.dylib into a decrypted .ipa (optional path).

Sideloadly / Esign already do this when you hand them the dylib, so this
script exists for the manual route: it copies the dylib into
Payload/CounterFlame.app/Frameworks/ and adds one LC_LOAD_DYLIB entry to the
main executable. Signing is NOT done here - the re-signing tool must re-sign
the whole bundle afterwards (zsign / ldid / Sideloadly).

Usage:
    python tools/inject_dylib.py in.ipa out.ipa path/to/GameWare.dylib

Requires: pip install lief
"""

import shutil
import sys
import tempfile
import zipfile
from pathlib import Path

try:
    import lief
except ImportError:
    sys.exit("lief is required: pip install lief")

EXECUTABLE = "Payload/CounterFlame.app/CounterFlame"
DYLIB_INSTALL_NAME = "@executable_path/Frameworks/GameWare.dylib"


def patch_binary(binary_path: Path) -> None:
    fat = lief.MachO.parse(str(binary_path))
    if fat is None:
        sys.exit(f"not a Mach-O: {binary_path}")

    changed = 0
    for binary in fat:
        names = [c.name for c in binary.libraries]
        if DYLIB_INSTALL_NAME in names:
            print(f"  slice {binary.header.cpu_type}: already present")
            continue
        lib = lief.MachO.DylibCommand.load_dylib(DYLIB_INSTALL_NAME)
        binary.add(lib)
        changed += 1
        print(f"  slice {binary.header.cpu_type}: LC_LOAD_DYLIB added")

    if changed:
        fat.write(str(binary_path))
        print(f"  wrote {binary_path}")


def main() -> None:
    if len(sys.argv) != 4:
        sys.exit(__doc__)

    ipa, out, dylib = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    if not dylib.exists():
        sys.exit(f"dylib not found: {dylib}")

    work = Path(tempfile.mkdtemp(prefix="cf_inject_"))
    with zipfile.ZipFile(ipa) as z:
        z.extractall(work)

    target = work / "Payload/CounterFlame.app/Frameworks/GameWare.dylib"
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(dylib, target)
    print(f"  dylib -> {target.relative_to(work)}")

    patch_binary(work / EXECUTABLE)

    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for path in (work / "Payload").rglob("*"):
            z.write(path, path.relative_to(work))

    print(f"written {out}")
    print("next: re-sign the bundle (zsign / Sideloadly) before installing")


if __name__ == "__main__":
    main()
