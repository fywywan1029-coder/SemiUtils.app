"""Windows/macOS read-only checks; Swift grammar checks are NOT an Xcode build."""
from __future__ import annotations

import ast
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import subprocess
import plistlib
import zipfile

ROOT = Path(__file__).resolve().parents[1]
if (ROOT / ".tools" / "python").exists():
    sys.path.insert(0, str(ROOT / ".tools" / "python"))
sys.dont_write_bytecode = True

import yaml
import numpy as np
from PIL import Image
from tree_sitter import Language, Parser
import tree_sitter_swift
from convert_templates import TEMPLATES, REFERENCE, BASELINE, convert_node


def check():
    checks = 0
    swift = Parser(Language(tree_sitter_swift.language()))
    for path in sorted([*(ROOT / "App").rglob("*.swift"), *(ROOT / "Tests").rglob("*.swift")]):
        source = path.read_bytes()
        assert not source.startswith(b"\xef\xbb\xbf"), path
        tree = swift.parse(source)
        if tree.root_node.has_error:
            pending = [tree.root_node]
            errors = []
            while pending:
                node = pending.pop()
                if node.is_error or node.is_missing:
                    errors.append(f"{path.relative_to(ROOT)}:{node.start_point.row+1} {source[node.start_byte:node.end_byte][:120]!r}")
                pending.extend(reversed(node.children))
            raise AssertionError("Swift syntax errors:\n" + "\n".join(errors))
        checks += 1
    for path in (ROOT / "scripts").glob("*.py"):
        ast.parse(path.read_text(encoding="utf-8")); checks += 1
    manifest = json.loads((ROOT / "Tests/Fixtures/manifest.json").read_text(encoding="utf-8"))
    assert manifest["pillow"] == "12.1.0", manifest["pillow"]
    for original, identifier, _ in TEMPLATES:
        path = ROOT / f"App/Resources/Templates/{identifier}.json"
        template = json.loads(path.read_text(encoding="utf-8"))
        assert template["schema_version"] == 1 and template["id"] == identifier
        assert template["nodes"] == [convert_node(node) for node in json.loads((REFERENCE / f"config/templates/{original}.json").read_text(encoding="utf-8"))]
        assert "{{" not in path.read_text(encoding="utf-8")
        for index, node in enumerate(template["nodes"]):
            assert all(0 <= source <= index for source in node.get("select", [])), identifier
        checks += 1
    reference_style = json.loads((ROOT / "App/Resources/Templates/reference_frame.json").read_text(encoding="utf-8"))
    assert reference_style["id"] == "reference_frame"
    assert [node["processor_name"] for node in reference_style["nodes"]] == ["margin", "watermark"]
    assert reference_style["nodes"][1]["blocks"]["left_top"]["text"] == "${lens}"
    assert reference_style["nodes"][1]["blocks"]["right_top"]["text"] == "${parametersStyled}"
    checks += 1
    baseline = json.loads((BASELINE / "manifest.json").read_text(encoding="utf-8"))
    for relative, expected in baseline["sha256"].items():
        assert hashlib.sha256((BASELINE / relative).read_bytes()).hexdigest() == expected, relative
        checks += 1
    for case in manifest["cases"]:
        for identifier, item in case["outputs"].items():
            path = ROOT / "Tests/Fixtures" / item["file"]
            assert hashlib.sha256(path.read_bytes()).hexdigest() == item["sha256"]
            with Image.open(path) as image:
                assert image.size == (item["width"], item["height"])
            checks += 1
    for probe in manifest["text_probes"]:
        with Image.open(ROOT / "Tests/Fixtures" / probe["file"]) as image:
            assert image.size == (probe["expected_width"], probe["expected_height"])
            assert (image.getchannel("A").getextrema()[1] > 0) == probe["has_ink"]
        checks += 1
    snapshot = json.loads((ROOT / "docs/reference-sha256.json").read_text(encoding="utf-8"))
    assert manifest['reference_sha256'] == snapshot, 'Regenerate desktop goldens after an authorized desktop source update'
    layouts = json.loads((ROOT / 'Tests/Fixtures/desktop-layout.json').read_text(encoding='utf-8'))
    assert layouts['reference_sha256'] == snapshot['processor/filters.py']
    assert len(layouts['cases']) == 8 and len(layouts['brands']) == 32
    for relative, expected in snapshot.items():
        assert hashlib.sha256((REFERENCE / relative).read_bytes()).hexdigest() == expected, f"Original file changed: {relative}"
        checks += 1
    project = yaml.safe_load((ROOT / "project.yml").read_text(encoding="utf-8"))
    assert str(project["options"]["deploymentTarget"]["iOS"]) == "27.0"
    target = project["targets"]["SemiUtils"]
    assert "UILaunchScreen" in target["info"]["properties"]
    assert "NSPhotoLibraryAddUsageDescription" in target["info"]["properties"]
    assert "resources" not in target, "XcodeGen resources must be declared in sources with buildPhase: resources"
    for source in target["sources"]:
        assert (ROOT / source["path"]).exists(), source
    for font in target["info"]["properties"]["UIAppFonts"]:
        assert (REFERENCE / "config" / font).is_file(), font
    checks += 1
    icon = Image.open(ROOT / "App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
    assert icon.size == (1024, 1024)
    for source in ["watermark.png", "about.png"]:
        assert Image.open(ROOT / "branding" / source).size == (1254, 1254)
    tab_assets = {
        "WatermarkTabSelected": ("watermark-selected.png", True),
        "WatermarkTabUnselected": ("watermark-unselected.png", False),
        "AboutTabSelected": ("about-selected.png", True),
        "AboutTabUnselected": ("about-unselected.png", False),
    }
    for name, (filename, selected) in tab_assets.items():
        folder = ROOT / "App/Resources/Assets.xcassets" / f"{name}.imageset"
        contents = json.loads((folder / "Contents.json").read_text(encoding="utf-8"))
        assert contents["properties"]["template-rendering-intent"] == "original"
        assert contents["images"][0]["filename"] == filename
        pixels = np.asarray(Image.open(folder / filename).convert("RGBA"))
        visible = pixels[pixels[:, :, 3] > 64]
        assert len(visible) > 100
        if selected:
            assert np.count_nonzero(visible[:, 2] > visible[:, 0] * 1.5) > len(visible) * 0.8
        else:
            assert np.count_nonzero(np.min(visible[:, :3], axis=1) > 245) > len(visible) * 0.98
    checks += len(tab_assets) + 1
    tab_view = (ROOT / "App/Views/ContentView.swift").read_text(encoding="utf-8")
    assert "TabView(selection: $selectedPage)" in tab_view
    assert ".labelStyle(.iconOnly)" in tab_view and ".renderingMode(.original)" in tab_view
    assert ".safeAreaInset(edge: .bottom" not in tab_view and "PageDock" not in tab_view
    checks += 1
    workflow = yaml.load((ROOT / ".github/workflows/ios.yml").read_text(encoding="utf-8"), Loader=yaml.BaseLoader)
    assert "workflow_dispatch" in workflow["on"]
    job = workflow["jobs"]["build"]
    assert job["runs-on"] == "xcode-27"
    commands = "\n".join(step.get("run", "") for step in job["steps"])
    assert "pipefail" in commands and "generic/platform=iOS" in commands and "CODE_SIGNING_ALLOWED=NO" in commands
    assert "-exportArchive" not in commands
    checks += 1
    # 实际运行打包脚本，确认 Payload 和可执行权限；模拟器包必须被拒绝。
    with tempfile.TemporaryDirectory(prefix="semi-package-") as temporary:
        archive = Path(temporary) / "Sample.xcarchive"
        app = archive / "Products/Applications/SemiUtils.app"
        app.mkdir(parents=True)
        for folder in ["fonts", "logos", "Templates", "Compatibility"]:
            (app / folder).mkdir(); (app / folder / "resource.txt").write_text("fixture")
        executable = app / "SemiUtils"
        executable.write_bytes(b"synthetic-package-test")
        executable.chmod(0o755)
        info = {"CFBundleSupportedPlatforms": ["iPhoneOS"], "UILaunchScreen": {}, "CFBundleExecutable": "SemiUtils"}
        (app / "Info.plist").write_bytes(plistlib.dumps(info))
        output = Path(temporary) / "test.ipa"
        command = [sys.executable, str(ROOT / "scripts/package_ipa.py"), "--archive", str(archive), "--output", str(output)]
        subprocess.run(command, check=True, capture_output=True)
        with zipfile.ZipFile(output) as zipped:
            assert "Payload/SemiUtils.app/SemiUtils" in zipped.namelist()
        info["CFBundleSupportedPlatforms"] = ["iPhoneSimulator"]
        (app / "Info.plist").write_bytes(plistlib.dumps(info))
        result = subprocess.run(command, capture_output=True)
        assert result.returncode != 0
    checks += 2
    from check_editor import check as check_editor
    checks += check_editor()
    print(f"PASS: {checks} local checks. Swift grammar / resources / references / packaging verified.")
    print("NOT RUN: Apple SDK type checking, simulator tests, archive, signing, physical-device acceptance.")
    return checks


if __name__ == "__main__":
    check()
