import re
from jinja2 import pass_context

from core.configs import logos_dir


_BRAND_LOGO_MAP = {
    'apple': 'apple.png',
    'canon': 'canon.png',
    'dji': 'DJI.jpg',
    'fuji': 'fujifilm.png',
    'fujifilm': 'fujifilm.png',
    'hasselblad': 'hasselblad.png',
    'huawei': 'xmage.png',
    'leica': 'leica_logo.png',
    'nikon': 'nikon.png',
    'olympus': 'olympus_blue_gold.png',
    'om digital': 'olympus_blue_gold.png',
    'panasonic': 'panasonic.png',
    'pentax': 'pentax.png',
    'ricoh': 'ricoh.png',
    'sony': 'sony.png',
}


@pass_context
def vw(context, percent):
    exif = context.get('exif', {})
    return int(int(exif.get('ImageWidth', 0)) * percent / 100)


@pass_context
def vh(context, percent):
    exif = context.get('exif', {})
    return int(int(exif.get('ImageHeight', 0)) * percent / 100)


@pass_context
def vmin(context, percent):
    """按图片短边百分比计算像素值，保证横竖构图与不同分辨率下视觉比例一致。"""
    exif = context.get('exif', {})
    w = int(exif.get('ImageWidth', 0))
    h = int(exif.get('ImageHeight', 0))
    return int(min(w, h) * percent / 100)


@pass_context
def auto_logo(context, brand: str = None):
    exif = context.get('exif', {})
    brand = (brand or exif.get('Make') or exif.get('CameraModelName') or 'default').lower()

    for key, filename in _BRAND_LOGO_MAP.items():
        if key in brand:
            candidate = logos_dir / filename
            if candidate.exists():
                return str(candidate.absolute()).replace('\\', '/')

    for f in sorted(logos_dir.iterdir()):
        if f.suffix.lower() in {'.png', '.jpg', '.jpeg'} and f.stem.lower() in brand:
            return str(f.absolute()).replace('\\', '/')

    default_logo = logos_dir / 'default.png'
    if default_logo.exists():
        return str(default_logo.absolute()).replace('\\', '/')
    return ''


def fmt_focal(value) -> str:
    """将焦距格式化为 1.5.2 风格（例如 '9.0 mm ...' -> '9mm'，'24.5 mm' -> '24.5mm'）。"""
    if not value:
        return '-'
    match = re.search(r'(\d+(?:\.\d+)?)', str(value))
    if not match:
        return '-'
    num = match.group(1)
    if '.' in num:
        num = num.rstrip('0').rstrip('.')
    return f'{num}mm'


def fmt_aperture(value) -> str:
    """统一光圈显示格式为 f/X.X。"""
    if not value:
        return 'f/-'
    s = str(value).strip()
    if s.lower().startswith('f/'):
        s = s[2:].strip()
    return f'f/{s}' if s else 'f/-'


def fmt_shutter(value) -> str:
    """统一快门速度格式，去除多余空格与末尾 s，与 1.5.2 一致。"""
    if not value:
        return '-'
    s = str(value).strip().rstrip('sS').strip()
    return s or '-'


def fmt_date(value) -> str:
    """提取 YYYY-MM-DD 日期，与 1.5.2 一致。"""
    if not value:
        return '-'
    s = str(value).strip()
    if len(s) >= 10:
        return s[:10].replace(':', '-')
    return s or '-'
