"""Run the unmodified desktop templates against a real photograph."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / ".tools" / "python"))
sys.path.insert(0, str(ROOT / "scripts"))
from convert_templates import REFERENCE, TEMPLATES


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--exiftool", required=True, type=Path)
    args = parser.parse_args()
    source, output, tool = args.source.resolve(), args.output.resolve(), args.exiftool.resolve()
    targets = [output / f"{index:02d}-{name}.jpg" for index, (name, _, _) in enumerate(TEMPLATES, 1)]
    if any(target.exists() for target in targets):
        raise FileExistsError("Desktop outputs already exist; choose an empty output directory.")
    output.mkdir(parents=True, exist_ok=True)
    os.chdir(REFERENCE)
    sys.path.insert(0, str(REFERENCE))
    import core.util as util
    util.EXIFTOOL_PATH = tool
    from core.configs import load_config
    from core.logger import logger
    logger.remove()
    import processor
    from processor.core import start_process

    source_hash = hashlib.sha256(source.read_bytes()).hexdigest()
    metadata = util.get_exif(str(source))
    from PIL import Image
    with Image.open(source) as original:
        width, height = original.size
        if original.getexif().get(274) in {5, 6, 7, 8}:
            width, height = height, width
    metadata.update(ImageWidth=str(width), ImageHeight=str(height))
    context = dict(exif=metadata, filename=source.stem,
                   file_dir=source.parent.as_posix(), file_path=source.as_posix(), files=[str(source)])
    config = load_config()
    report = dict(source=str(source), source_sha256=source_hash, theme=source.parent.name, metadata=metadata,
                  reference_sha256=json.loads((ROOT / "docs/reference-sha256.json").read_text(encoding="utf-8")),
                  quality=config.getint("DEFAULT", "quality"),
                  subsampling=config.getint("DEFAULT", "subsampling"), outputs=[])
    for target, (name, identifier, _) in zip(targets, TEMPLATES):
        print(f"Rendering {identifier}...", flush=True)
        nodes = json.loads(util.get_template(name).render(context))
        (output / f"{identifier}-resolved.json").write_text(json.dumps(nodes, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        image = start_process(nodes, input_path=str(source), output_path=str(target))
        report["outputs"].append(dict(template=name, id=identifier, file=str(target), size=list(image.size)))
        print(f"Saved {target.name}: {image.width} x {image.height}", flush=True)
        del image
    # Keep generation evidence separate from the seven requested photographs.
    assert hashlib.sha256(source.read_bytes()).hexdigest() == source_hash, "Source photo changed"
    evidence = output / "电脑生成记录.json"
    evidence.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
