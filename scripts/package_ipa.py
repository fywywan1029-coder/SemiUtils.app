"""Package the unsigned device archive; never use a simulator app as an IPA."""
from pathlib import Path
import argparse
import plistlib
import zipfile

parser = argparse.ArgumentParser()
parser.add_argument("--archive", type=Path, default=Path("build/SemiUtils.xcarchive"))
parser.add_argument("--output", type=Path, default=Path("build/SemiUtils-unsigned.ipa"))
args = parser.parse_args()
apps = list((args.archive / "Products" / "Applications").glob("*.app"))
if len(apps) != 1:
    raise SystemExit(f"Expected one device app, found {len(apps)}")
app = apps[0]
with (app / "Info.plist").open("rb") as stream:
    info = plistlib.load(stream)
if info.get("CFBundleSupportedPlatforms") != ["iPhoneOS"]:
    raise SystemExit("Refusing to package a non-iPhoneOS application")
if "UILaunchScreen" not in info:
    raise SystemExit("UILaunchScreen missing")
for directory in ["fonts", "logos", "Templates", "Compatibility"]:
    if not (app / directory).is_dir():
        raise SystemExit(f"Missing resource folder: {directory}")
if not (app / info["CFBundleExecutable"]).is_file():
    raise SystemExit("Application binary missing")
args.output.parent.mkdir(parents=True, exist_ok=True)
with zipfile.ZipFile(args.output, "w", compression=zipfile.ZIP_DEFLATED) as archive:
    for path in sorted(app.rglob("*")):
        if path.is_file():
            entry = zipfile.ZipInfo("Payload/" + path.relative_to(app.parent).as_posix())
            entry.external_attr = (path.stat().st_mode & 0xFFFF) << 16
            entry.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(entry, path.read_bytes())
print(f"Packaged unsigned device IPA: {args.output} ({args.output.stat().st_size:,} bytes)")
