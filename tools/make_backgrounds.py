"""
Готовит фоны для движка. Игра идёт в 16:9 (1920x1080), а генераторы часто
выдают квадрат, поэтому на выходе два файла:

  <имя>.webp       — кадр 1920x1080, обрезанный по 16:9
  <имя>_full.webp  — полная картинка целиком, для медленной вертикальной
                     панорамы в катсценах (классический приём: квадратный кадр
                     не выбрасывается, а «проезжается» камерой)

Вертикальный сдвиг обрезки настраивается в BIAS: 0.0 — по верхнему краю,
0.5 — по центру, 1.0 — по нижнему.

Запуск:  python tools/make_backgrounds.py
"""

from PIL import Image
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "backgrounds"
DST = ROOT / "assets" / "bg"

OUT_W, OUT_H = 1920, 1080

# Для отдельных фонов кадрирование удобно смещать вручную: у класса важен и
# верх (доска), и низ (парты), но парты читаются лучше — берём чуть ниже центра.
BIAS = {
    "classroom": 0.58,
}
DEFAULT_BIAS = 0.5


def crop_16x9(img: Image.Image, bias: float) -> Image.Image:
    target = OUT_W / OUT_H
    w, h = img.size
    if w / h > target:
        new_w = round(h * target)
        left = round((w - new_w) * 0.5)
        img = img.crop((left, 0, left + new_w, h))
    else:
        new_h = round(w / target)
        top = round((h - new_h) * bias)
        img = img.crop((0, top, w, top + new_h))
    return img.resize((OUT_W, OUT_H), Image.LANCZOS)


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
        img = Image.open(path).convert("RGB")
        name = path.stem.lower().replace("-", "_").replace(" ", "_")
        bias = BIAS.get(name, DEFAULT_BIAS)

        crop_16x9(img, bias).save(DST / f"{name}.webp", quality=92, method=6)

        full = img
        if full.width > 2048:
            full = full.resize(
                (2048, round(full.height * 2048 / full.width)), Image.LANCZOS
            )
        full.save(DST / f"{name}_full.webp", quality=92, method=6)

        lost = 100 - round(OUT_H / OUT_W * img.width / img.height * 100)
        print(f"{path.name:20} -> {name}.webp (1920x1080, обрезано {lost}% "
              f"по высоте) + {name}_full.webp {full.width}x{full.height}")


if __name__ == "__main__":
    main()
