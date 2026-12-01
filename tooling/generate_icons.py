from pathlib import Path
import shutil

from PIL import Image


ROOT = Path(__file__).resolve().parent.parent
SOURCE_PNG = ROOT / "assets" / "branding" / "remoteaisync_icon_selected.png"
SOURCE_SVG = ROOT / "assets" / "branding" / "remoteaisync_icon_selected.svg"


def render(size, maskable=False):
    """Resize the selected brand mark for each platform icon target.

    The selected PNG already contains the approved rounded mark. Maskable web
    icons receive an opaque background so browsers do not apply an unexpected
    transparent mask around the logo.
    """
    source = Image.open(SOURCE_PNG).convert("RGBA")
    source = source.resize((size, size), Image.Resampling.LANCZOS)
    if not maskable:
        return source

    background = Image.new("RGBA", (size, size), (23, 24, 29, 255))
    background.alpha_composite(source)
    return background


def main():
    svg_path = ROOT / "assets" / "branding" / "remoteaisync_icon.svg"
    svg_path.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(SOURCE_SVG, svg_path)

    android_sizes = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    for folder, size in android_sizes.items():
        render(size).save(ROOT / "android" / "app" / "src" / "main" / "res" / folder / "ic_launcher.png", optimize=True)

    web_icons = {
        "Icon-192.png": 192,
        "Icon-512.png": 512,
        "Icon-maskable-192.png": 192,
        "Icon-maskable-512.png": 512,
    }
    for filename, size in web_icons.items():
        render(size, maskable="maskable" in filename).save(
            ROOT / "web" / "icons" / filename, optimize=True
        )
    render(32).save(ROOT / "web" / "favicon.png", optimize=True)

    render(256).save(
        ROOT / "windows" / "runner" / "resources" / "app_icon.ico",
        format="ICO",
        sizes=[(size, size) for size in (16, 24, 32, 48, 64, 128, 256)],
    )


if __name__ == "__main__":
    main()
