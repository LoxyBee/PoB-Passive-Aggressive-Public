"""Assemble a portable Windows candidate from program files only. Run from repo root."""
import hashlib
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[1]
FILES = """PoB - Passive Aggressive.exe
START HERE.txt
ASSISTANT_CLIENT.md
RC3-NOTES.md
POE2_TRADE_HANDOFF.md
LICENSE.md
help.txt
changelog.txt
manifest.xml
Open-AssistantPoB.cmd
Start-AssistantPoB.ps1
Send-AssistantCommand.ps1
Compare-AssistantRoutes.ps1
Compare-AssistantJewels.ps1
Test-AssistantBridge.ps1
trade_search.py
src/Launch.lua
src/LaunchServer.lua
src/GameVersions.lua
src/HeadlessWrapper.lua
src/_SimpleGraphic.def.lua
src/UpdateApply.lua
src/UpdateCheck.lua
UPDATE_POLICY.md
runtime/AssistantUpdates.exe
runtime/Path{space}of{space}Building-PoE2.exe""".splitlines()
FOLDERS = {
    "src/Modules": {".lua"}, "src/Classes": {".lua"},
    "src/Data": {".lua", ".zst", ".png", ".jpg", ".webp"},
    "src/Assets": {".zst", ".png", ".jpg", ".webp", ".lua"},
    "src/TreeData": {".lua", ".png", ".jpg", ".webp", ".zst", ".json"},
    "runtime/lua": {".lua"}, "runtime/SimpleGraphic/Fonts": {".tgf", ".tga"},
}

def collect():
    paths = {ROOT / name for name in FILES}
    paths.update((ROOT / "runtime").glob("*.dll"))
    for folder, extensions in FOLDERS.items():
        for path in (ROOT / folder).rglob("*"):
            if path.is_dir():
                continue
            if path.suffix.lower() not in extensions or (path.suffix == ".json" and path.name != "tree.json"):
                raise ValueError(f"Review unexpected file before packaging: {path}")
            paths.add(path)
    for path in sorted(paths):
        if not path.is_file() or path.resolve() != path:
            raise ValueError(f"Missing or linked file: {path}")
        yield path

def main():
    out = ROOT / "dist"
    out.mkdir(exist_ok=True)
    target = out / "PoB-Passive-Aggressive-Windows-x64-RC3.zip"
    temp = target.with_suffix(".partial")
    with ZipFile(temp, "w", ZIP_DEFLATED, compresslevel=3) as archive:
        for path in collect():
            archive.write(path, path.relative_to(ROOT).as_posix())
    with ZipFile(temp) as archive:
        bad = archive.testzip()
        if bad:
            raise ValueError(f"Damaged file: {bad}")
        print(len(archive.namelist()), "files verified")
    temp.replace(target)
    digest = hashlib.sha256(target.read_bytes()).hexdigest()
    target.with_suffix(".sha256").write_text(f"{digest}  {target.name}\n", encoding="ascii")
    print(target, target.stat().st_size, digest)

if __name__ == "__main__":
    main()

