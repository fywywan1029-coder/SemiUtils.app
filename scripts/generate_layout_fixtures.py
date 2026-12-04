"""记录修改版 WatermarkFilter 实际 paste 坐标，供 Swift 几何回归使用。"""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import sys
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / '.tools/python'))
sys.dont_write_bytecode = True
from convert_templates import REFERENCE


def main():
    os.chdir(REFERENCE)
    sys.path.insert(0, str(REFERENCE))
    from PIL import Image
    import processor
    import processor.filters as filters
    from processor.core import PipelineContext
    from core.logger import logger
    from core.util import get_template
    logger.remove()

    def size(width, height):
        return dict(width=width, height=height)

    def image(dimensions, name):
        result = Image.new('RGBA', (dimensions['width'], dimensions['height']))
        result.info['probe'] = name
        return result

    cases = []
    scenarios = [
        ('wide-logo', 900, 600, 120, [size(210, 24), size(160, 22), size(170, 24), size(125, 22)], None, size(500, 90), None, .9, 0, True),
        ('portrait-long-lens', 600, 900, 90, [size(960, 24), size(170, 22), size(310, 24), size(120, 22)], None, size(500, 90), None, .9, 0, True),
        ('minimum-fit', 90, 80, 20, [size(900, 40)] * 4, None, size(900, 60), None, 1, 0, False),
        ('left-logo', 900, 600, 120, [size(100, 24)] * 4, size(330, 110), None, None, 1, 0, False),
        ('center-oversize', 99, 60, 21, [size(2, 3)] * 4, None, None, size(300, 61), 1, 41, False),
        ('no-logo', 900, 600, 90, [size(120, 20), size(90, 18), size(100, 21), size(80, 19)], None, None, None, 1, 0, False),
        ('bankers-round', 900, 600, 21, [size(1, 2)] * 4, size(5, 2), size(7, 2), size(3, 2), 1, 5, False),
        ('small-negative-middle', 100, 70, 0, [size(7, 3)] * 4, None, size(11, 7), None, 1, 0, True),
    ]
    for name, width, height, bottom, blocks, left_logo, right_logo, center_logo, logo_scale, center_height, align_left in scenarios:
        raw = dict(image=size(width, height), left=3, right=5, top=2, bottom=bottom, middle=-1 if bottom == 0 else 3,
                   delimiter_width=0, logo_scale=logo_scale, center_height=center_height, align_left=align_left,
                   blocks=blocks, left_logo=left_logo, right_logo=right_logo, center_logo=center_logo)
        block_images = iter(image(dimensions, f'block-{i}') for i, dimensions in enumerate(blocks))
        logos = {key: image(value, key) for key, value in [('left_logo', left_logo), ('right_logo', right_logo), ('center_logo', center_logo)] if value}
        recorded = {}

        def paste(canvas, source, box=None, mask=None):
            key = source.info.get('probe', 'delimiter')
            recorded[key] = dict(x=box[0], y=box[1], width=source.width, height=source.height)

        config = dict(buffer=[image(raw['image'], 'source')], color='white', left_margin=raw['left'], right_margin=raw['right'],
                      top_margin=raw['top'], bottom_margin=bottom, middle_spacing=raw['middle'], delimiter_width=0,
                      logo_scale=logo_scale, center_logo_height=center_height, right_alignment='left' if align_left else 'right')
        for key in ['left_top', 'left_bottom', 'right_top', 'right_bottom']:
            config[key] = dict(processor_name='rich_text')
        config.update({key: key for key in logos})
        context = PipelineContext(config)
        with patch.object(filters, 'start_process', side_effect=lambda *args, **kwargs: next(block_images)), \
             patch.object(filters, '_load_logo', side_effect=lambda path: logos.get(path)), \
             patch.object(Image.Image, 'paste', paste):
            filters.WatermarkFilter().process(context)
        output = context.get_buffer()[0]
        expected = dict(canvas=size(output.width, output.height), blocks=[recorded[f'block-{i}'] for i in range(4)],
                        left_logo=recorded.get('left_logo'), right_logo=recorded.get('right_logo'),
                        center_logo=recorded.get('center_logo'), delimiter=recorded.get('delimiter'))
        cases.append(dict(id=name, input=raw, expected=expected))

    brands = []
    for brand in ['APPLE', 'Canon', 'DJI', 'FUJI', 'Fujifilm', 'Hasselblad', 'HUAWEI', 'LEICA', 'NIKON CORPORATION',
                  'OLYMPUS', 'OM Digital Solutions', 'Panasonic', 'PENTAX', 'RICOH', 'SONY', 'Unknown']:
        # 真正调用 reference 的 auto_logo（通过模板），不复制匹配算法。
        from jinja2 import Environment
        from core.jinja2renders import auto_logo
        environment = Environment(); environment.globals['auto_logo'] = auto_logo
        for use_make in [True, False]:
            fields = {'Make' if use_make else 'CameraModelName': brand}
            path = environment.from_string('{{auto_logo()}}').render(exif=fields)
            brands.append(dict(fields=fields, expected=Path(path).name if path else None))
    report = dict(reference_sha256=hashlib.sha256((REFERENCE / 'processor/filters.py').read_bytes()).hexdigest(),
                  note='Expected coordinates captured from actual modified desktop filter paste calls; text and logo pixels replaced only by tagged test images.',
                  cases=cases, brands=brands)
    target = ROOT / 'Tests/Fixtures/desktop-layout.json'
    target.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print(f'Captured {len(cases)} authoritative layouts and {len(brands)} automatic-logo cases.')


if __name__ == '__main__':
    main()
