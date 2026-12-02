"""Mechanical conversion of the original desktop icon; no new logo artwork."""
from pathlib import Path
import json
import sys

ROOT = Path(__file__).resolve().parents[1]
if (ROOT / ".tools/python").exists():
    sys.path.insert(0, str(ROOT / ".tools/python"))
from PIL import Image

folder = ROOT / "App/Resources/Assets.xcassets/AppIcon.appiconset"
folder.mkdir(parents=True, exist_ok=True)
original = Image.open(ROOT / "reference/semi-utils-main/static/logo.ico").convert("RGBA")
original = original.resize((1024, 1024), Image.Resampling.LANCZOS)
canvas = Image.new("RGB", original.size, "white")
canvas.paste(original, mask=original.getchannel("A"))
canvas.save(folder / "AppIcon.png")
(folder / "Contents.json").write_text(json.dumps({
    "images": [{"filename": "AppIcon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
    "info": {"author": "xcode", "version": 1}
}, indent=2)+"\n", encoding="utf-8")
(folder.parent / "Contents.json").write_text('{"info":{"author":"xcode","version":1}}\n', encoding="utf-8")
print("Prepared AppIcon from the original desktop logo.ico.")
