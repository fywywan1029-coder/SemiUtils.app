"""比较 Jinja 原始解析结果与原生配置解析语义，不冒充 iOS 渲染测试。"""
from __future__ import annotations

import json
import os
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
if (ROOT / ".tools/python").exists():
    sys.path.insert(0, str(ROOT / ".tools/python"))
sys.dont_write_bytecode = True
from convert_templates import DIMENSIONS, REFERENCE, TEMPLATES


def resolve_native(document, fields, theme, source_path):
    width, height = int(fields["ImageWidth"]), int(fields["ImageHeight"])
    def dimension(value):
        if isinstance(value, (int, float)):
            return int(value)
        if "min" in value:
            return min(map(dimension, value["min"]))
        key = next(iter(value))
        return int((width if key == "vw" else height) * value[key] / 100)
    def parameters(compact, fallback):
        focal = fields.get("FocalLengthIn35mmFormat", "")
        if compact:
            focal = focal.replace(" ", "")
        return (f"{focal} f/{fields.get('AperatureValue') or fields.get('FNumber',fallback)} "
                f"{fields.get('ShutterSpeed') or fields.get('ShutterSpeedValue',fallback)}s ISO{fields.get('ISO', '0' if fallback else '')}")
    date_keys = ["DateTimeOriginal", "CreateDate", "DigitalCreationDate", "DateCreated", "DateTimeCreated", "DigitalCreationDateTime"]
    date = next((fields[key] for key in date_keys if fields.get(key)), "0")
    model = fields.get("CameraModelName", "-")
    def first(keys, default="-"):
        return next((fields[k] for k in keys if fields.get(k)), default)
    # 独立实现原生格式逻辑，随后与当前 Jinja filters 比较。
    focal_match = re.search(r"\d+(?:\.\d+)?", first(["FocalLength", "FocalLengthIn35mmFormat"]))
    focal = focal_match[0] if focal_match else "-"
    if "." in focal:
        focal = focal.rstrip("0").rstrip(".")
    aperture = first(["FNumber", "ApertureValue", "AperatureValue"], "").strip()
    if aperture.lower().startswith("f/"):
        aperture = aperture[2:].strip()
    shutter = first(["ExposureTime", "ShutterSpeed", "ShutterSpeedValue"], "").strip().rstrip("sS").strip()
    desktop_date = first(date_keys, "").strip()
    values = {"camera": model.replace("_", ""), "lens": fields.get("LensModel", "-"),
              "date": date[:16], "theme": theme, "parameters": parameters(True, "-"),
              "parametersStrict": parameters(False, ""),
              "modelBeforeZ": fields.get("CameraModelName", "").partition("Z")[0],
              "modelAfterZ": fields.get("CameraModelName", "").partition("Z")[2].replace("_", "")}
    values.update(desktopLens=first(["LensModel", "Lens", "LensType"]),
                  desktopCamera=first(["CameraModelName", "Model"]).replace("_", ""),
                  desktopParameters=f"{focal + 'mm' if focal_match else '-'} f/{aperture or '-'} {shutter or '-'} ISO{first(['ISO'], '0')}",
                  desktopDate=desktop_date[:10].replace(":", "-") if len(desktop_date) >= 10 else desktop_date or "-")
    def expand(value):
        return re.sub(r"\$\{([^}]+)\}", lambda match: values[match[1]], value)
    def transform(item):
        if isinstance(item, list):
            return [transform(value) for value in item]
        if not isinstance(item, dict):
            return item
        output = {}
        for key, value in item.items():
            if key == "blocks":
                output.update({name: transform(block) for name, block in value.items()})
            elif key in DIMENSIONS:
                output[key] = dimension(value)
            elif key in {"offset", "offsets"}:
                output[key] = [[dimension(x) for x in pair] for pair in value] if key == "offsets" else [dimension(x) for x in value]
            elif key == "text":
                output[key] = expand(value)
            elif key in {"left_logo", "right_logo", "center_logo"}:
                from core.jinja2renders import logos_dir
                brand = (fields.get("Make") or fields.get("CameraModelName") or "default").lower()
                aliases = [("apple", "apple.png"), ("canon", "canon.png"), ("dji", "DJI.jpg"), ("fuji", "fujifilm.png"),
                           ("fujifilm", "fujifilm.png"), ("hasselblad", "hasselblad.png"), ("huawei", "xmage.png"),
                           ("leica", "leica_logo.png"), ("nikon", "nikon.png"), ("olympus", "olympus_blue_gold.png"),
                           ("om digital", "olympus_blue_gold.png"), ("panasonic", "panasonic.png"),
                           ("pentax", "pentax.png"), ("ricoh", "ricoh.png"), ("sony", "sony.png")]
                path = next((logos_dir / filename for key, filename in aliases if key in brand and (logos_dir / filename).exists()), None)
                if path is None:
                    path = next((p for p in sorted(logos_dir.iterdir()) if p.stem.lower() in brand and p.suffix.lower() in {".png", ".jpg", ".jpeg"}), logos_dir / "default.png")
                output[key] = str(path.absolute()).replace("\\", "/") if path.exists() else ""
            elif key == "sources":
                output["buffer_path"] = [str(source_path).replace("\\", "/")]
            else:
                output[key] = transform(value)
        return output
    return transform(document["nodes"])


def normalize_original(item):
    if isinstance(item, list):
        return [normalize_original(value) for value in item]
    if not isinstance(item, dict):
        return item
    output = {}
    for key, value in item.items():
        if key == "center_height":
            continue
        if key in DIMENSIONS:
            output[key] = int(value)
        elif key in {"select", "weights", "offset", "offsets"}:
            output[key] = json.loads(value)
        else:
            output[key] = normalize_original(value)
    return output


def main():
    os.chdir(REFERENCE)
    sys.path.insert(0, str(REFERENCE))
    from core.util import get_template
    manifest = json.loads((ROOT / "Tests/Fixtures/manifest.json").read_text(encoding="utf-8"))
    count = 0
    cases = list(manifest["cases"])
    for brand in ["SONY", "Leica", "OM Digital Solutions", "Olympus", "Huawei", "FUJI", "unknown", ""]:
        cases.append(dict(id="brand-" + brand, source="landscape.jpg", theme="旅途", metadata=dict(ImageWidth="900", ImageHeight="600", Make=brand)))
    cases.append(dict(id="fallback-fields", source="portrait.jpg", theme="旅途", metadata=dict(
        ImageWidth="600", ImageHeight="900", Model="SONY_A7", LensType="24mm", FocalLength="24.50 mm (equivalent: 35)",
        ApertureValue="F/ 2.8", ExposureTime=" 1/4 sS ", CreateDate="2026:12:01 00:00:00")))
    for case in cases:
        fields = case["metadata"]
        source = ROOT / "Tests/Fixtures" / case["source"]
        for name, identifier, _ in TEMPLATES:
            original = normalize_original(json.loads(get_template(name).render({
                "exif": fields, "file_dir": "/"+case["theme"], "file_path": str(source).replace("\\", "/"),
                "filename": case["id"], "files": [str(source)]})))
            native = resolve_native(json.loads((ROOT / f"App/Resources/Templates/{identifier}.json").read_text(encoding="utf-8")),
                                    fields, case["theme"], source)
            assert original == native, f"Resolver mismatch: {case['id']}/{identifier}\nORIGINAL: {original}\nNATIVE: {native}"
            count += 1
    print(f"PASS: {count} native-template resolutions match the original Jinja resolver exactly.")


if __name__ == "__main__":
    main()
