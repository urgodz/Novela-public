"""
Превращает сгенерированные картинки персонажей в готовые спрайты для движка:
белый фон -> прозрачность, обрезка по содержимому, приведение к единой высоте.

Запуск:  python tools/make_sprites.py
Вход:    characters/*.jpg
Выход:   assets/chars/*.png
"""

from PIL import Image, ImageDraw, ImageFilter
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "characters"
DST = ROOT / "assets" / "chars"

TARGET_HEIGHT = 1500  # высота спрайта в пикселях (для игры 1920x1080 с запасом)
KEY = (255, 0, 255)   # служебный цвет для заливки фона
TOLERANCE = 42        # допуск по «белизне»: JPEG мылит края, нужен запас


def strip_background(img: Image.Image) -> Image.Image:
    """Убирает однородный светлый фон заливкой от краёв, оставляя мягкий край."""
    rgb = img.convert("RGB")
    w, h = rgb.size

    # Заливаем фон служебным цветом от всех четырёх углов и середин сторон.
    # Заливка от краёв не тронет светлые участки внутри персонажа (рубашка,
    # белки глаз), потому что они отрезаны от фона контуром.
    seeds = [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1),
             (w // 2, 0), (w // 2, h - 1), (0, h // 2), (w - 1, h // 2)]
    for seed in seeds:
        ImageDraw.floodfill(rgb, seed, KEY, thresh=TOLERANCE)

    arr = np.array(rgb)
    is_bg = np.all(arr == np.array(KEY, dtype=arr.dtype), axis=-1)

    alpha = np.where(is_bg, 0, 255).astype(np.uint8)
    alpha_img = Image.fromarray(alpha, mode="L")

    # Сжимаем маску на пиксель внутрь и слегка размываем: убирает белую
    # каёмку от JPEG и даёт мягкий контур вместо «лестницы».
    alpha_img = alpha_img.filter(ImageFilter.MinFilter(3))
    alpha_img = alpha_img.filter(ImageFilter.GaussianBlur(0.8))

    out = img.convert("RGBA")
    out.putalpha(alpha_img)
    return out


def trim_and_scale(img: Image.Image, height: int) -> Image.Image:
    """Обрезает по непрозрачному содержимому и масштабирует к единой высоте."""
    bbox = img.getchannel("A").point(lambda v: 255 if v > 8 else 0).getbbox()
    if bbox:
        img = img.crop(bbox)
    scale = height / img.height
    return img.resize(
        (max(1, round(img.width * scale)), height), Image.LANCZOS
    )


def main() -> None:
    DST.mkdir(parents=True, exist_ok=True)
    files = sorted(
        p for p in SRC.iterdir()
        if p.suffix.lower() in {".jpg", ".jpeg", ".png", ".webp"}
    )
    if not files:
        print(f"В {SRC} нет картинок.")
        return

    for path in files:
        sprite = trim_and_scale(strip_background(Image.open(path)), TARGET_HEIGHT)
        name = path.stem.lower().replace("-", "_").replace(" ", "_")
        out_path = DST / f"{name}.png"
        sprite.save(out_path)

        opaque = int((np.array(sprite.getchannel("A")) > 8).mean() * 100)
        print(f"{path.name:24} -> {out_path.name:24} "
              f"{sprite.width}x{sprite.height}  непрозрачно {opaque}%")


if __name__ == "__main__":
    main()
