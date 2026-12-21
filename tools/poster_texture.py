"""Draws Assets/Textures/poster.tga: a western WANTED poster sheet with a burnt edge,
and Assets/Textures/close.tga: the poster's close mark, a thin white X to tint.

Light, warm parchment (ambientCG Paper 006, CC0) with deep uneven bites, burnt corners,
a black flaky rim and a wide toasted halo, on a transparent background. Drawn at the
posters' shape (220 x 262) and squeezed to 512 x 512, so the game's stretch brings the
bites back to their shape. Fixed seeds: the same input gives the same texture.

    python3 tools/poster_texture.py <path to parchment.webp>

parchment.webp is the website's resources/images/textures/parchment.webp.
Needs Python 3 with numpy, scipy and Pillow.
"""
import os
import sys

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

WIDTH, HEIGHT = 430, 512
SIZE = 512
MARGIN = 20
RIM = 3.2
HALO = 30
CORNER_REACH = 70
CORNER_DEPTH = 26
TEXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Assets", "Textures")
OUTPUT = os.path.join(TEXTURES, "poster.tga")
CLOSE_OUTPUT = os.path.join(TEXTURES, "close.tga")
CLOSE_SIZE = 64
CLOSE_STROKE = 5.5
CLOSE_INSET = 12
CLOSE_SUPERSAMPLE = 4
PAPER_TINT = np.array([1.08 * 1.04 * 1.03, 1.08 * 0.97 * 0.98, 1.08 * 0.86 * 0.88])
TOAST_COLOR = np.array([0.55, 0.33, 0.12]) * 1.25
TOAST_STRENGTH = 0.85
BAND_COLOR = np.array([0.24, 0.12, 0.05])
BAND_STRENGTH = 0.7
RIM_COLOR = np.array([0.06, 0.04, 0.03])


def noise(sigma, seed):
    """Smooth random noise with mean 0 and spread 1; larger sigma, larger shapes."""
    field = gaussian_filter(np.random.default_rng(seed).standard_normal((HEIGHT, WIDTH)), sigma, mode="wrap")
    return (field - field.mean()) / field.std()


def paper(parchment_path):
    """The parchment: warm, a little lighter, smoothed, with a soft vignette."""
    tile = np.asarray(Image.open(parchment_path).convert("RGB").resize((WIDTH, HEIGHT))).astype(float) / 255
    grey = tile.mean(axis=2, keepdims=True)
    sheet = grey + (tile - grey) * 1.15
    sheet = sheet * PAPER_TINT
    sheet = gaussian_filter(sheet, (1.2, 1.2, 0))
    sheet *= (1 + 0.025 * noise(30, 3))[..., None]
    rows, cols = np.mgrid[0:HEIGHT, 0:WIDTH]
    spread = ((cols - WIDTH / 2) / (WIDTH / 2)) ** 2 + ((rows - HEIGHT / 2) / (HEIGHT / 2)) ** 2
    return np.clip(sheet * (1 - 0.12 * spread)[..., None], 0, 1)


def depth():
    """How far each pixel lies inside the burnt edge: below 0 is burnt away."""
    rows, cols = np.mgrid[0:HEIGHT, 0:WIDTH].astype(float)
    across, down = np.minimum(cols, WIDTH - 1 - cols), np.minimum(rows, HEIGHT - 1 - rows)
    edge = np.minimum(across, down)
    edge += 9 * noise(42, 11) + 4.5 * noise(10, 12) + 1.0 * noise(1.3, 13)
    edge -= np.abs(noise(16, 21)) * 6
    edge -= CORNER_DEPTH * np.clip(1 - np.hypot(across, down) / CORNER_REACH, 0, 1) ** 1.3
    return edge - MARGIN


def draw(parchment_path):
    """The sheet as RGBA floats: toasted halo, dark brown band, black flaky rim."""
    inside = depth()
    sheet = paper(parchment_path)
    reach = HALO * (1 + 0.35 * noise(20, 31)).clip(0.5, 1.6)
    toast = np.clip(1 - inside / reach, 0, 1)[..., None] ** 1.8
    sheet = sheet * (1 - TOAST_STRENGTH * toast) + TOAST_COLOR * sheet * TOAST_STRENGTH * toast
    band = np.clip(1 - inside / (RIM * 3), 0, 1)[..., None] ** 1.5
    sheet = sheet * (1 - BAND_STRENGTH * band) + BAND_COLOR * BAND_STRENGTH * band
    flakes = RIM + 1.4 * noise(1.1, 41)
    rim = np.clip(1 - (inside - flakes * 0.4) / (RIM * 0.6), 0, 1)[..., None]
    sheet = sheet * (1 - rim) + RIM_COLOR * rim
    return np.dstack([np.clip(sheet, 0, 1), np.clip(inside + 0.5, 0, 1)])


def close_mark():
    """A white X with round ends on a transparent square, smooth at any size."""
    scale = CLOSE_SUPERSAMPLE
    side = CLOSE_SIZE * scale
    rows, cols = (np.mgrid[0:side, 0:side].astype(float) + 0.5) / scale
    low, high = CLOSE_INSET, CLOSE_SIZE - CLOSE_INSET
    distance = np.full(rows.shape, np.inf)
    for start, end in (((low, low), (high, high)), ((low, high), (high, low))):
        along = np.clip(((cols - start[0]) * (end[0] - start[0]) + (rows - start[1]) * (end[1] - start[1]))
                        / ((end[0] - start[0]) ** 2 + (end[1] - start[1]) ** 2), 0, 1)
        gap = np.hypot(cols - (start[0] + along * (end[0] - start[0])), rows - (start[1] + along * (end[1] - start[1])))
        distance = np.minimum(distance, gap)
    alpha = np.clip(CLOSE_STROKE / 2 - distance + 0.5 / scale, 0, 1)
    alpha = alpha.reshape(CLOSE_SIZE, scale, CLOSE_SIZE, scale).mean(axis=(1, 3))
    pixels = np.dstack([np.ones((CLOSE_SIZE, CLOSE_SIZE, 3)), alpha])
    return Image.fromarray((pixels * 255).round().astype(np.uint8), "RGBA")


def main():
    """Writes both textures next to the addon's other textures."""
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    pixels = (draw(sys.argv[1]) * 255).round().astype(np.uint8)
    image = Image.fromarray(pixels, "RGBA").resize((SIZE, SIZE), Image.LANCZOS)
    image.save(OUTPUT)
    close_mark().save(CLOSE_OUTPUT)
    print("poster.tga", SIZE, "x", SIZE, "and close.tga", CLOSE_SIZE, "x", CLOSE_SIZE)


if __name__ == "__main__":
    main()
