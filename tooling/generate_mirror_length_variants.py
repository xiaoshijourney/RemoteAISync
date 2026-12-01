from __future__ import annotations

import math
from pathlib import Path
from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "branding" / "concepts"
BRANDING = ROOT / "assets" / "branding"
BG = "#17181D"
FG = "#F4F5F7"
SIZE = 1024


def bar(draw: ImageDraw.ImageDraw, center: tuple[float, float], length: float, width: int, angle: float) -> None:
    import math

    dx = math.cos(angle) * length / 2
    dy = math.sin(angle) * length / 2
    start = (center[0] - dx, center[1] - dy)
    end = (center[0] + dx, center[1] + dy)
    draw.line((start, end), fill=BG, width=width)
    radius = width / 2
    for x, y in (start, end):
        draw.ellipse((x - radius, y - radius, x + radius, y + radius), fill=BG)


def make(
    name: str,
    long_corners: set[int],
    *,
    version: str = "v13",
    width: int = 54,
    inner_radius: int = 112,
    lengths: tuple[int, ...] = (220, 112),
) -> None:
    image = Image.new("RGBA", (SIZE, SIZE), BG)
    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle((164, 168, 860, 856), radius=238, fill=FG)

    # Each bar's inner cap sits near the center; longer bars extend farther outward.
    center = (512, 512)
    for index, angle in enumerate((-3 * 3.14159265 / 4, -3.14159265 / 4, 3.14159265 / 4, 3 * 3.14159265 / 4)):
        length = lengths[index] if len(lengths) == 4 else (lengths[0] if index in long_corners else lengths[1])
        midpoint_radius = inner_radius + length / 2
        midpoint = (
            center[0] + midpoint_radius * __import__("math").cos(angle),
            center[1] + midpoint_radius * __import__("math").sin(angle),
        )
        bar(draw, midpoint, length, width, angle)

    image.save(OUT / f"{version}_{name}.png", optimize=True)


def make_radial_growth() -> None:
    image = Image.new("RGBA", (SIZE, SIZE), BG)
    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle((164, 168, 860, 856), radius=238, fill=FG)

    center = (512, 512)
    inner_radius = 122
    lengths = (76, 92, 108, 124, 140, 156, 172, 188)
    for index, length in enumerate(lengths):
        angle = -math.pi / 2 + index * math.pi / 4
        midpoint_radius = inner_radius + length / 2
        midpoint = (
            center[0] + midpoint_radius * math.cos(angle),
            center[1] + midpoint_radius * math.sin(angle),
        )
        bar(draw, midpoint, length, 72, angle)

    image.save(OUT / "v17_eight_direction_growth.png", optimize=True)


def make_floating_bars(
    name: str,
    long_indices: set[int],
    *,
    width: int = 72,
    offset_x: int = 0,
    version: str = "v18",
) -> None:
    center = (512 + offset_x, 512)
    inner_radius = 112
    lengths = (224, 112)
    angles = (-3 * math.pi / 4, -math.pi / 4, math.pi / 4, 3 * math.pi / 4)

    def render(background: tuple[int, int, int, int]) -> Image.Image:
        image = Image.new("RGBA", (SIZE, SIZE), background)
        draw = ImageDraw.Draw(image)
        for index, angle in enumerate(angles):
            length = lengths[0] if index in long_indices else lengths[1]
            midpoint_radius = inner_radius + length / 2
            midpoint = (
                center[0] + midpoint_radius * math.cos(angle),
                center[1] + midpoint_radius * math.sin(angle),
            )
            dx = math.cos(angle) * length / 2
            dy = math.sin(angle) * length / 2
            start = (midpoint[0] - dx, midpoint[1] - dy)
            end = (midpoint[0] + dx, midpoint[1] + dy)
            draw.line((start, end), fill="#FFFFFF", width=width)
            radius = width / 2
            for x, y in (start, end):
                draw.ellipse((x - radius, y - radius, x + radius, y + radius), fill="#FFFFFF")
        return image

    render((0, 0, 0, 0)).save(OUT / f"{version}_{name}_transparent.png", optimize=True)
    render((23, 24, 29, 255)).save(OUT / f"{version}_{name}.png", optimize=True)

    tile = Image.new("RGBA", (SIZE, SIZE), (238, 239, 241, 255))
    tile_draw = ImageDraw.Draw(tile)
    tile_draw.rounded_rectangle((128, 128, 896, 896), radius=220, fill="#101114")
    for index, angle in enumerate(angles):
        length = lengths[0] if index in long_indices else lengths[1]
        midpoint_radius = inner_radius + length / 2
        midpoint = (
            center[0] + midpoint_radius * math.cos(angle),
            center[1] + midpoint_radius * math.sin(angle),
        )
        dx = math.cos(angle) * length / 2
        dy = math.sin(angle) * length / 2
        start = (midpoint[0] - dx, midpoint[1] - dy)
        end = (midpoint[0] + dx, midpoint[1] + dy)
        tile_draw.line((start, end), fill="#FFFFFF", width=width)
        radius = width / 2
        for x, y in (start, end):
            tile_draw.ellipse((x - radius, y - radius, x + radius, y + radius), fill="#FFFFFF")
    tile.save(OUT / f"{version}_{name}_rounded_black.png", optimize=True)


def export_selected_icon() -> None:
    center = (512 - 48, 512)
    scale = 1.10
    inner_radius = 112 * scale
    width = round(88 * scale)
    lengths = (round(224 * scale), round(112 * scale))
    long_indices = {1, 2}
    angles = (-3 * math.pi / 4, -math.pi / 4, math.pi / 4, 3 * math.pi / 4)

    image = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle((128, 128, 896, 896), radius=220, fill="#101114")
    paths = []
    for index, angle in enumerate(angles):
        length = lengths[0] if index in long_indices else lengths[1]
        midpoint_radius = inner_radius + length / 2
        midpoint = (
            center[0] + midpoint_radius * math.cos(angle),
            center[1] + midpoint_radius * math.sin(angle),
        )
        dx = math.cos(angle) * length / 2
        dy = math.sin(angle) * length / 2
        start = (midpoint[0] - dx, midpoint[1] - dy)
        end = (midpoint[0] + dx, midpoint[1] + dy)
        draw.line((start, end), fill="#FFFFFF", width=width)
        radius = width / 2
        for x, y in (start, end):
            draw.ellipse((x - radius, y - radius, x + radius, y + radius), fill="#FFFFFF")
        paths.append(
            f'<path d="M {start[0]:.2f} {start[1]:.2f} L {end[0]:.2f} {end[1]:.2f}" '
            f'stroke="#FFFFFF" stroke-width="{width}" stroke-linecap="round"/>'
        )

    # Enlarge the complete mark and tile together within the same transparent canvas.
    icon_scale = 1.10
    enlarged = image.resize((round(SIZE * icon_scale), round(SIZE * icon_scale)), Image.Resampling.LANCZOS)
    offset = (SIZE - enlarged.width) // 2
    canvas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    canvas.alpha_composite(enlarged, (offset, offset))
    canvas.save(BRANDING / "remoteaisync_icon_selected.png", optimize=True)
    svg = (
        '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n'
        '  <title>RemoteAISync selected icon</title>\n'
        '  <g transform="translate(-51.2 -51.2) scale(1.1)">\n'
        '  <rect x="128" y="128" width="768" height="768" rx="220" fill="#101114"/>\n'
        + "\n".join(f"  {path}" for path in paths)
        + "\n  </g>\n</svg>\n"
    )
    (BRANDING / "remoteaisync_icon_selected.svg").write_text(svg, encoding="utf-8")

    transparent = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    transparent_draw = ImageDraw.Draw(transparent)
    for index, angle in enumerate(angles):
        length = lengths[0] if index in long_indices else lengths[1]
        midpoint_radius = inner_radius + length / 2
        midpoint = (
            center[0] + midpoint_radius * math.cos(angle),
            center[1] + midpoint_radius * math.sin(angle),
        )
        dx = math.cos(angle) * length / 2
        dy = math.sin(angle) * length / 2
        start = (midpoint[0] - dx, midpoint[1] - dy)
        end = (midpoint[0] + dx, midpoint[1] + dy)
        transparent_draw.line((start, end), fill="#FFFFFF", width=width)
        radius = width / 2
        for x, y in (start, end):
            transparent_draw.ellipse((x - radius, y - radius, x + radius, y + radius), fill="#FFFFFF")

    transparent.save(BRANDING / "remoteaisync_icon_selected_transparent.png", optimize=True)
    transparent_svg = (
        '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n'
        '  <title>RemoteAISync selected transparent icon</title>\n'
        + "\n".join(f"  {path}" for path in paths)
        + "\n</svg>\n"
    )
    (BRANDING / "remoteaisync_icon_selected_transparent.svg").write_text(transparent_svg, encoding="utf-8")


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    BRANDING.mkdir(parents=True, exist_ok=True)
    # Opposite long bars preserve 180-degree balance; the second layout rotates the pair.
    make("inward_long_diagonal", {0, 3})
    make("inward_long_other_diagonal", {1, 2})
    make("inward_long_diagonal", {0, 3}, version="v14", width=72, inner_radius=78)
    make("inward_long_other_diagonal", {1, 2}, version="v14", width=72, inner_radius=78)
    make("inward_left_long", {0, 3}, version="v15", width=72, inner_radius=78, lengths=(176, 92))
    make("inward_right_long", {1, 2}, version="v15", width=72, inner_radius=78, lengths=(176, 92))
    make("inward_tl_br_long", {0, 2}, version="v15", width=72, inner_radius=78, lengths=(176, 92))
    make("inward_bl_tr_long", {1, 3}, version="v15", width=72, inner_radius=78, lengths=(176, 92))
    make("inward_clockwise_growth", set(), version="v16", width=72, inner_radius=78, lengths=(84, 116, 148, 180))
    make_radial_growth()
    make_floating_bars("floating_tl_br_long", {0, 2})
    make_floating_bars("floating_tr_bl_long", {1, 3})
    make_floating_bars("floating_tl_br_long_bold", {0, 2}, width=88)
    make_floating_bars("floating_tr_bl_long_bold", {1, 3}, width=88)
    make_floating_bars("floating_right_long_bold", {1, 2}, width=88)
    make_floating_bars("floating_left_long_bold", {0, 3}, width=88)
    make_floating_bars("right_long_shift_left_32", {1, 2}, width=88, offset_x=-32, version="v21")
    make_floating_bars("right_long_shift_left_48", {1, 2}, width=88, offset_x=-48, version="v21")
    export_selected_icon()


if __name__ == "__main__":
    main()
