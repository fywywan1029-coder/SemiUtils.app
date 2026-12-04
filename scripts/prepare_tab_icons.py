"""Create transparent blue and white variants for the native tab bar."""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
if (ROOT / ".tools/python").exists():
    sys.path.insert(0, str(ROOT / ".tools/python"))
import numpy as np
from PIL import Image

SOURCE = ROOT / "branding"
ASSETS = ROOT / "App/Resources/Assets.xcassets"
CANVAS = 96
GLYPH = 72


def create_variants(source_name: str, selected_name: str, unselected_name: str) -> None:
    pixels = np.asarray(Image.open(SOURCE / source_name).convert("RGB"), dtype=np.float32)
    blue_pixels = pixels[(pixels[:, :, 2] > pixels[:, :, 0] * 1.5) &
                         (pixels[:, :, 0] < 120) & (pixels[:, :, 1] < 220)]
    if blue_pixels.size == 0:
        raise ValueError(f"No blue artwork found in {source_name}")

    blue = np.median(blue_pixels, axis=0)
    contrast = 255 - blue
    alpha = np.clip(np.sum((255 - pixels) * contrast, axis=2) / np.dot(contrast, contrast), 0, 1)
    alpha_image = Image.fromarray(np.round(alpha * 255).astype(np.uint8), mode="L")
    bounds = alpha_image.getbbox()
    if bounds is None:
        raise ValueError(f"No visible artwork found in {source_name}")
    alpha_image = alpha_image.crop(bounds)
    fitted = alpha_image.resize((GLYPH, GLYPH), Image.Resampling.LANCZOS)

    selected = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    blue_layer = Image.new("RGBA", fitted.size, tuple(int(value) for value in np.round(blue)) + (255,))
    blue_layer.putalpha(fitted)
    selected.alpha_composite(blue_layer, ((CANVAS - GLYPH) // 2, (CANVAS - GLYPH) // 2))

    unselected = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    white_layer = Image.new("RGBA", fitted.size, (255, 255, 255, 255))
    white_layer.putalpha(fitted)
    unselected.alpha_composite(white_layer, ((CANVAS - GLYPH) // 2, (CANVAS - GLYPH) // 2))

    selected.save(ASSETS / f"{selected_name}.imageset" / f"{selected_name.removesuffix('TabSelected').lower()}-selected.png")
    unselected.save(ASSETS / f"{unselected_name}.imageset" / f"{unselected_name.removesuffix('TabUnselected').lower()}-unselected.png")
    print(f"Prepared {selected_name} and {unselected_name} from {source_name} using RGB {tuple(np.round(blue).astype(int))}.")


if __name__ == "__main__":
    create_variants("watermark.png", "WatermarkTabSelected", "WatermarkTabUnselected")
    create_variants("about.png", "AboutTabSelected", "AboutTabUnselected")
