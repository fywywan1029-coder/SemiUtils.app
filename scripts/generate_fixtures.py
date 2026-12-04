"""使用原始 processor 生成确定性对照图；元数据固定注入，不依赖 ExifTool。"""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
LOCAL_PACKAGES = ROOT / ".tools" / "python"
if LOCAL_PACKAGES.exists():
    sys.path.insert(0, str(LOCAL_PACKAGES))
sys.dont_write_bytecode = True

from PIL import Image, ImageColor, ImageDraw, ImageFont, ImageOps, __version__ as pillow_version
from convert_templates import REFERENCE, TEMPLATES

FIXTURES = ROOT / "Tests" / "Fixtures"
COMPATIBILITY = ROOT / "App" / "Resources" / "Compatibility"


def main():
    FIXTURES.mkdir(parents=True, exist_ok=True)
    COMPATIBILITY.mkdir(parents=True, exist_ok=True)
    os.chdir(REFERENCE)
    sys.path.insert(0, str(REFERENCE))
    import processor
    import processor.core as pipeline
    from processor.generators import RichTextGenerator, TextSegment
    from core.util import get_template
    from core.logger import logger
    logger.remove()
    metadata = {
        "Make": "NIKON CORPORATION", "CameraModelName": "NIKON Z_6_2", "LensModel": "NIKKOR Z 24-70mm f/4 S",
        "FocalLength": "50.0 mm", "FocalLengthIn35mmFormat": "50 mm", "FNumber": "4.0", "ShutterSpeed": "1/250", "ISO": "100",
        "DateTimeOriginal": "2026-12-02 10:24:36.000+08:00",
    }
    cases = [("landscape", 900, 600, 1, True), ("portrait", 600, 900, 1, True),
             ("rotated", 900, 600, 6, True), ("missing", 900, 600, 1, False)]
    results = []
    for case, width, height, orientation, has_metadata in cases:
        image = Image.new("RGB", (width, height))
        pixels = image.load()
        for y in range(height):
            for x in range(width):
                pixels[x, y] = (int(40+160*x/max(1,width-1)), int(30+160*y/max(1,height-1)), 80+((x//80+y//80)%2)*50)
        drawing = ImageDraw.Draw(image)
        drawing.rectangle((0, 0, 55, 55), fill="red")
        drawing.rectangle((width-56, height-56, width-1, height-1), fill="blue")
        source = FIXTURES / f"{case}.jpg"
        exif = Image.Exif()
        exif[274] = orientation
        image.save(source, quality=95, subsampling=0, exif=exif)
        fields = dict(metadata) if has_metadata else {}
        fields.update(ImageWidth=str(height if orientation in {5, 6, 7, 8} else width),
                      ImageHeight=str(width if orientation in {5, 6, 7, 8} else height))
        # 缺少 Make 时源码自动选 default.png，保持其真实路径匹配行为。
        pipeline.get_exif = lambda path, fields=fields: fields
        case_result = {"id": case, "source": source.name, "raw_width": width, "raw_height": height,
                       "orientation": orientation, "metadata": fields, "theme": "旅途", "outputs": {}}
        for name, identifier, _ in TEMPLATES:
            source_context = {"exif": fields, "filename": case, "file_dir": "/旅途", "file_path": str(source).replace("\\", "/"), "files": [str(source)]}
            nodes = json.loads(get_template(name).render(source_context))
            output = pipeline.start_process(nodes, input_path=str(source))
            target = FIXTURES / f"{case}-{identifier}.png"
            output.convert("RGB").save(target)
            case_result["outputs"][identifier] = {"file": target.name, "width": output.width, "height": output.height,
                                                   "sha256": hashlib.sha256(target.read_bytes()).hexdigest()}
        results.append(case_result)
    font = ImageFont.load_default()
    bbox = font.getbbox("Z")
    glyph = Image.new("RGBA", (bbox[2]-bbox[0], sum(font.getmetrics())), (0,0,0,0))
    ImageDraw.Draw(glyph).text((0,0), "Z", font=font, fill="white")
    glyph.save(COMPATIBILITY / "pillow-default-Z.png")
    palette = dict(ImageColor.colormap)
    palette["transparent"] = "#00000000"
    (COMPATIBILITY / "named-colors.json").write_text(json.dumps(palette, indent=2)+"\n", encoding="utf-8")
    metrics = {}
    for font_path in (REFERENCE / "config" / "fonts").iterdir():
        loaded = ImageFont.truetype(str(font_path), 512)
        metrics[font_path.name] = {"ascent": loaded.getmetrics()[0], "descent": loaded.getmetrics()[1]}
    (COMPATIBILITY / "font-metrics.json").write_text(json.dumps(metrics, indent=2)+"\n", encoding="utf-8")
    probes = []
    examples = [
        ("NIKON Z62", "AlibabaPuHuiTi-2-85-Bold.otf", 18, True, False),
        ("50.0mm f/4 1/250s ISO100", "AlibabaPuHuiTi-2-45-Light.otf", 18, True, False),
        ("NIKKOR Z 24-70mm f/4 S", None, 21, False, False),
        ("旅途", None, 18, False, False), ("    ", None, 18, False, False),
        ("Z", "SpecialAlphabets P04 Regular.otf", 24, True, True),
    ] + [("Ag 1/250 ISO100", name, 24, True, False) for name in metrics]
    for index, (text, font, height, trim, bold) in enumerate(examples):
        segment = TextSegment(text=text, font_path=font, height=height, trim=trim, is_bold=bold, color="white")
        output = RichTextGenerator.generate(segment)
        target = FIXTURES / f"text-probe-{index}.png"
        output.save(target)
        probes.append({"text": text, "font_path": font, "height": height, "trim": trim, "is_bold": bold,
                       "file": target.name, "expected_width": output.width, "expected_height": output.height,
                       "has_ink": output.getchannel("A").getextrema()[1] > 0})
    manifest = {"pillow": pillow_version, "reference_version": "user-modified-4e7b994", "cases": results, "text_probes": probes,
                "reference_sha256": json.loads((ROOT / "docs/reference-sha256.json").read_text(encoding="utf-8")),
                "notes": ["Original processors are imported without source edits.",
                          "ExifTool is replaced only by fixed metadata injection.",
                          "Fixtures are synthetic color patterns, not personal photos.",
                          "Golden PNGs compare pre-encoding RGB; platform JPEG/HEIC quality is tested separately."]}
    (FIXTURES / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2)+"\n", encoding="utf-8")
    print(f"Generated {len(cases)*len(TEMPLATES)} reference outputs with Pillow {pillow_version}.")


if __name__ == "__main__":
    main()
