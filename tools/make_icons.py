#!/usr/bin/env python3
# Copyright (C) 2026 MihajloPi and SignalQuest contributors
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes the launcher icons and the transparent logo.

Needs NumPy, SciPy and Pillow.

Typical usage, from the top folder:

  tools/make_icons.py logo.png preview.png
"""

import argparse
import dataclasses

import numpy as np
from PIL import Image
from PIL import ImageDraw
from scipy import ndimage

_LOGO_PATH = 'app/assets/brand/logo.png'
_RESOURCES = 'app/android/app/src/main/res'

# The densities of Android, and their pixels for each unit of a layout.
_DENSITIES = {
    'mdpi': 1,
    'hdpi': 1.5,
    'xhdpi': 2,
    'xxhdpi': 3,
    'xxxhdpi': 4,
}
# Sizes in units of a layout. Launchers cut an adaptive icon down to the
# visible part, in a shape of their own.
_ICON_SIZE = 48
_ADAPTIVE_SIZE = 108
_VISIBLE_SIZE = 72

# Everything darker than this belongs to the logo.
_WHITE_LEVEL = 110


@dataclasses.dataclass
class Logo:
    """The logo, cut out of its white background.

    Attributes:
        image: The logo with transparency, in a square.
        center: Its middle in the background layer, as x and y.
        background: Its colors, continued beyond its edge.
    """
    image: Image.Image
    center: tuple[float, float]
    background: Image.Image


def _resize(image: Image.Image, size: int) -> Image.Image:
    return image.resize((size, size), Image.LANCZOS)


def _find_logo(pixels: np.ndarray) -> np.ndarray:
    """Returns which pixels belong to the logo, and not to the background."""
    areas, _ = ndimage.label(pixels.min(axis=2) > _WHITE_LEVEL)
    corners = [areas[0, 0], areas[0, -1], areas[-1, 0], areas[-1, -1]]
    return ndimage.binary_fill_holes(~np.isin(areas, corners))


def _continue_colors(pixels: np.ndarray, source: np.ndarray) -> np.ndarray:
    """Gives every pixel the color of the nearest one in source."""
    nearest = ndimage.distance_transform_edt(~source,
                                             return_distances=False,
                                             return_indices=True)
    return pixels[nearest[0], nearest[1]]


def _make_background(pixels: np.ndarray, inside: np.ndarray,
                     padding: int) -> Image.Image:
    """Continues the colors of the logo beyond its edge.

    Args:
        pixels: The picture with the logo.
        inside: Which pixels belong to the logo.
        padding: How many pixels to add on each side.

    Returns:
        The blurred background layer.
    """
    height, width = inside.shape
    # The bevel at the edge would become a frame, so take the colors inside it.
    depth = ndimage.distance_transform_edt(np.pad(inside, 1))[1:-1, 1:-1]
    colors = _continue_colors(pixels, depth > width * 0.03)
    y, x = np.mgrid[-padding:height + padding, -padding:width + padding]
    filled = colors[np.clip(y, 0, height - 1), np.clip(x, 0, width - 1)]
    blurred = ndimage.gaussian_filter(filled, (25, 25, 0))
    return Image.fromarray(np.clip(blurred, 0, 255).astype(np.uint8))


def cut_out_logo(path: str) -> Logo:
    """Cuts the logo out of its background.

    Args:
        path: A picture of the logo on a white background.

    Returns:
        The logo and its background layer.
    """
    pixels = np.asarray(Image.open(path).convert('RGB')).astype(float)
    inside = _find_logo(pixels)

    # The edge has a white fringe, so its colors come from further inside.
    core = ndimage.binary_erosion(inside, iterations=4)
    edge = ndimage.binary_erosion(inside, iterations=1).astype(float)
    alpha = ndimage.gaussian_filter(edge, 0.8)
    layers = np.dstack([_continue_colors(pixels, core), alpha * 255])
    image = Image.fromarray(layers.round().astype(np.uint8), 'RGBA')

    rows, columns = np.where(inside)
    box = (columns.min(), rows.min(), columns.max() + 1, rows.max() + 1)
    image = image.crop(box)
    side = max(image.size)
    square = Image.new('RGBA', (side, side))
    square.paste(image, ((side - image.width) // 2, (side - image.height) // 2))

    padding = int(inside.shape[1] * 0.3)
    center = ((box[0] + box[2]) / 2 + padding, (box[1] + box[3]) / 2 + padding)
    return Logo(square, center, _make_background(pixels, inside, padding))


def make_layers(logo: Logo, density: float) -> tuple[Image.Image, Image.Image]:
    """Makes the layers of an adaptive icon.

    Args:
        logo: The logo.
        density: Pixels for each unit of a layout.

    Returns:
        The foreground and the background.
    """
    size = int(_ADAPTIVE_SIZE * density)
    logo_size = int(_VISIBLE_SIZE * density)
    foreground = Image.new('RGBA', (size, size))
    foreground.paste(_resize(logo.image, logo_size),
                     ((size - logo_size) // 2,) * 2)

    x, y = logo.center
    half = logo.image.width * _ADAPTIVE_SIZE / _VISIBLE_SIZE / 2
    background = logo.background.crop(
        (int(x - half), int(y - half), int(x + half), int(y + half)))
    return foreground, _resize(background, size)


def make_preview(logo: Logo) -> Image.Image:
    """Shows the logo, and the icon in the shapes that launchers use."""
    size = _VISIBLE_SIZE * 4
    margin = (_ADAPTIVE_SIZE - _VISIBLE_SIZE) // 2 * 4
    foreground, background = make_layers(logo, 4)
    icon = Image.alpha_composite(background.convert('RGBA'), foreground)
    icon = icon.crop((margin, margin, margin + size, margin + size))

    preview = Image.new('RGB', (1240, 330), (200, 120, 60))
    small_logo = _resize(logo.image, size)
    preview.paste(small_logo, (10, 20), small_logo)
    for i, radius in enumerate((144, 80, 20)):
        # Drawn four times as large, for smooth edges.
        mask = Image.new('L', (size * 4, size * 4))
        ImageDraw.Draw(mask).rounded_rectangle(
            (0, 0, size * 4 - 1, size * 4 - 1), radius * 4, fill=255)
        preview.paste(icon, (320 + 300 * i, 20), _resize(mask, size))
    return preview


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('logo', help='the logo on a white background')
    parser.add_argument('preview', help='picture to write, for checking')
    args = parser.parse_args()

    logo = cut_out_logo(args.logo)
    _resize(logo.image, 512).save(_LOGO_PATH)
    for name, density in _DENSITIES.items():
        folder = f'{_RESOURCES}/mipmap-{name}'
        icon = _resize(logo.image, int(_ICON_SIZE * density))
        icon.save(f'{folder}/ic_launcher.png')
        foreground, background = make_layers(logo, density)
        foreground.save(f'{folder}/ic_launcher_foreground.png')
        background.save(f'{folder}/ic_launcher_background.png')
    make_preview(logo).save(args.preview)


if __name__ == '__main__':
    main()
