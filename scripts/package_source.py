"""Create a clean uploadable source archive without tools, temp files, or user photos."""
from pathlib import Path
import hashlib
import json
import zipfile

ROOT = Path(__file__).resolve().parents[1]
INCLUDE = ["App", "Tests", "scripts", "docs", "reference", ".github"]
FILES = [".gitignore", ".gitattributes", "project.yml", "README.md"]
output = ROOT / "outputs/SemiUtils-iOS-source.zip"
output.parent.mkdir(exist_ok=True)
paths = [ROOT / name for name in FILES]
for name in INCLUDE:
    paths.extend(path for path in (ROOT / name).rglob("*")
                 if path.is_file() and "__pycache__" not in path.parts and path.suffix != ".pyc")
with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
    for path in sorted(set(paths)):
        archive.write(path, arcname="semi-utils-ios/" + path.relative_to(ROOT).as_posix())
summary = {"file": str(output), "bytes": output.stat().st_size,
           "sha256": hashlib.sha256(output.read_bytes()).hexdigest(), "files": len(paths)}
(output.parent / "source-package.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2)+"\n", encoding="utf-8")
print(json.dumps(summary, ensure_ascii=False))
