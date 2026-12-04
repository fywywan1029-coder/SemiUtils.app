"""将随仓库提供的七套 Jinja 模板转换成原生 JSON，不修改 reference。"""
from __future__ import annotations

import ast
import hashlib
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REFERENCE = ROOT / "reference" / "semi-utils-main"
BASELINE = ROOT / "Tests" / "Fixtures" / "TemplateBaseline"
DESTINATION = ROOT / "App" / "Resources" / "Templates"
TEMPLATES = [
    ("标准水印", "standard", "标准水印"),
    ("标准水印2", "standard_shadow", "标准水印2"),
    ("右下角参数", "corner_parameters", "右下角参数"),
    ("文件夹名+右下角参数", "folder_timestamp", "主题名称＋拍摄时间"),
    ("logo居中", "center_logo", "Logo 居中"),
    ("背景模糊", "blur", "背景模糊"),
    ("尼康专用背景模糊", "nikon_blur", "尼康专用背景模糊"),
]
DIMENSIONS = {
    "width", "height", "text_spacing", "blur_radius", "border_radius", "shadow_radius",
    "left_margin", "right_margin", "top_margin", "bottom_margin", "middle_spacing",
    "delimiter_width", "center_logo_height", "spacing",
}


def text_binding(text: str) -> str:
    if "{{" not in text:
        return text
    if "fmt_focal" in text:
        return "${desktopParameters}"
    if "fmt_date" in text:
        return "${desktopDate}"
    if "exif.Lens or" in text:
        return "${desktopLens}"
    if "exif.Model or" in text:
        return "${desktopCamera}"
    if "file_dir" in text:
        return "${theme}"
    if "partition('Z')[0]" in text:
        return "${modelBeforeZ}"
    if "partition('Z')[2]" in text:
        return "${modelAfterZ}"
    if "CameraModelName" in text:
        return "${camera}"
    if "LensModel" in text:
        return "${lens}"
    if "FocalLengthIn35mmFormat" in text:
        return "${parameters}" if "default(" in text else "${parametersStrict}"
    if "DateTimeOriginal" in text:
        return "${date}"
    raise ValueError(f"Unmapped text expression: {text}")


def dimension(value):
    if isinstance(value, (int, float)):
        return value
    value = value.strip()
    match = re.fullmatch(r"{{\s*vmin\(([\d.]+)\)\s*}}", value)
    if match:
        return {"min": [{"vw": float(match[1])}, {"vh": float(match[1])}]}
    if "|min" in value:
        return {"min": [{unit: float(number)} for unit, number in re.findall(r"(vw|vh)\(([\d.]+)\)", value)]}
    match = re.fullmatch(r"{{\s*(vw|vh)\(([\d.]+)\)\s*}}", value)
    if match:
        return {match[1]: float(match[2])}
    return float(value) if "." in value else int(value)


def dimension_array(value):
    if value.startswith("{{") and value.endswith("}}"):
        value = value[2:-2]
    value = re.sub(r"{{\s*(vw|vh)\(([\d.]+)\)\s*}}", lambda m: repr({m[1]: float(m[2])}), value)
    value = re.sub(r"(vw|vh)\(([\d.]+)\)", lambda m: repr({m[1]: float(m[2])}), value)
    # 原模糊模板中 -{{vh(3)}} 表示负的原图高度百分比。
    value = re.sub(r"-\{'(vw|vh)': ([\d.]+)\}", lambda m: repr({m[1]: -float(m[2])}), value)
    return ast.literal_eval(value)


def convert_node(original: dict) -> dict:
    node = {}
    blocks = {}
    for key, value in original.items():
        if key in {"left_top", "left_bottom", "right_top", "right_bottom"}:
            blocks[key] = convert_node(value)
        elif key == "center_height":
            continue  # 原处理器不读取该字段，保留实际的整底栏高度行为。
        elif key == "buffer_path":
            assert value == ["{{file_path}}"]
            node["sources"] = ["source"]
        elif key in {"left_logo", "right_logo", "center_logo"}:
            assert "auto_logo()" in value
            node[key] = "auto"
        elif key == "text":
            node[key] = text_binding(value)
        elif key in DIMENSIONS:
            node[key] = dimension(value)
        elif key in {"offsets", "offset"}:
            node[key] = dimension_array(value)
        elif key in {"weights", "select"}:
            node[key] = json.loads(value)
        elif key == "text_segments":
            node[key] = [{k: text_binding(v) if k == "text" else v for k, v in segment.items()} for segment in value]
        else:
            node[key] = value
    if blocks:
        node["blocks"] = blocks
    return node


def main():
    DESTINATION.mkdir(parents=True, exist_ok=True)
    for original_name, identifier, display_name in TEMPLATES:
        # 用户已明确要求所有模板与修改后的桌面源码一致。
        path = REFERENCE / "config" / "templates" / f"{original_name}.json"
        document = {"schema_version": 1, "id": identifier, "name": display_name,
                    "nodes": [convert_node(node) for node in json.loads(path.read_text(encoding="utf-8"))]}
        output = DESTINATION / f"{identifier}.json"
        output.write_text(json.dumps(document, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        assert "{{" not in output.read_text(encoding="utf-8")
    tracked = [path for path in REFERENCE.rglob("*") if path.is_file() and "__pycache__" not in path.parts]
    snapshot = {str(path.relative_to(REFERENCE)).replace("\\", "/"): hashlib.sha256(path.read_bytes()).hexdigest()
                for path in sorted(tracked)}
    snapshot_path = ROOT / "docs" / "reference-sha256.json"
    snapshot_path.parent.mkdir(parents=True, exist_ok=True)
    if not snapshot_path.exists():
        snapshot_path.write_text(json.dumps(snapshot, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    else:
        assert json.loads(snapshot_path.read_text(encoding="utf-8")) == snapshot, "reference changed"
    print(f"Converted {len(TEMPLATES)} templates; verified {len(snapshot)} original files.")


if __name__ == "__main__":
    main()
