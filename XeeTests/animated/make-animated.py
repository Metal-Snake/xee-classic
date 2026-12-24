#!/usr/bin/env python3
"""Makes the animated pictures in this folder.

    python3 XeeTests/animated/make-animated.py

Needs gif2webp (Homebrew: webp) and ffmpeg. The PNGs are written here, chunk by chunk, to use
every way in which a frame can build on the one before. What each frame has to look like is
calculated in expected_frames() by the rules of the PNG specification and stored as
<name>.rgba: all frames after each other, 4 bytes per pixel, not premultiplied.
"""
import os
import struct
import subprocess
import zlib

FOLDER = os.path.dirname(os.path.abspath(__file__))
SIZE = 32
RED, GREEN, BLUE = (255, 0, 0, 255), (0, 255, 0, 255), (0, 0, 255, 255)
HALF_YELLOW, CLEAR, GREY = (255, 255, 0, 128), (0, 0, 0, 0), (9, 9, 9, 255)
KEEP, CLEAR_AFTERWARDS, RESTORE = 0, 1, 2  # what happens to the area after the frame
REPLACE, BLEND = 0, 1

# x, y, width, height, delay (numerator, denominator), afterwards, drawing, colour
FRAMES = [
    (0, 0, 32, 32, 1, 10, KEEP, REPLACE, RED),
    (4, 4, 8, 8, 0, 0, CLEAR_AFTERWARDS, REPLACE, GREEN),
    (8, 8, 16, 16, 5, 100, RESTORE, BLEND, HALF_YELLOW),
    (2, 2, 6, 6, 1, 2, KEEP, BLEND, HALF_YELLOW),
    (16, 16, 8, 8, 20, 1000, KEEP, REPLACE, CLEAR),
    (0, 0, 4, 32, 3, 100, KEEP, BLEND, BLUE),
]


def path(name):
    return os.path.join(FOLDER, name)


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def pixels(width, height, colour):
    return zlib.compress((b"\0" + bytes(colour) * width) * height)


def write_png(name, frames, hidden=None, before=b""):
    """hidden: the colour of a first picture that is not part of the animation."""
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 6, 0, 0, 0)) + before
    data += chunk(b"acTL", struct.pack(">II", len(frames), 0))
    if hidden:
        data += chunk(b"IDAT", pixels(SIZE, SIZE, hidden))
    number = 0
    for index, (x, y, width, height, numerator, denominator, afterwards, drawing, colour) in enumerate(frames):
        data += chunk(b"fcTL", struct.pack(">IIIIIHHBB", number, width, height, x, y, numerator, denominator,
                                           afterwards, drawing))
        number += 1
        if index == 0 and not hidden:
            data += chunk(b"IDAT", pixels(width, height, colour))
        else:
            data += chunk(b"fdAT", struct.pack(">I", number) + pixels(width, height, colour))
            number += 1
    with open(path(name), "wb") as file:
        file.write(data + chunk(b"IEND", b""))


def blend(over, under):
    alpha = over[3] / 255
    below = under[3] / 255 * (1 - alpha)
    total = alpha + below
    if total == 0:
        return CLEAR
    return tuple(round((over[i] * alpha + under[i] * below) / total) for i in range(3)) + (round(total * 255),)


def expected_frames(frames):
    canvas = [CLEAR] * (SIZE * SIZE)
    result = b""
    for x, y, width, height, _, _, afterwards, drawing, colour in frames:
        before = list(canvas)
        area = [row * SIZE + column for row in range(y, y + height) for column in range(x, x + width)]
        for position in area:
            canvas[position] = blend(colour, canvas[position]) if drawing == BLEND else colour
        result += b"".join(bytes(pixel) for pixel in canvas)
        for position in area:
            if afterwards == CLEAR_AFTERWARDS:
                canvas[position] = CLEAR
            elif afterwards == RESTORE:
                canvas[position] = before[position]
    return result


if __name__ == "__main__":
    write_png("frames.png", FRAMES)
    write_png("hidden-picture.png", FRAMES, hidden=GREY)
    # acTL is not in the first 4096 bytes, which decide about the loader.
    write_png("late.png", FRAMES, before=chunk(b"teSt", bytes(5000)))
    write_png("one-frame.png", FRAMES[:1])
    with open(path("frames.rgba"), "wb") as file:
        file.write(expected_frames(FRAMES))

    # The frames of this GIF are known, see gif/README.md or gif/suite.
    gif = os.path.join(FOLDER, "../gif/suite/animated_loop_variable_delay.gif")
    subprocess.run(["gif2webp", "-quiet", gif, "-o", path("gif.webp")], check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc2=s=64x48:r=10:d=0.5",
                    "-c:v", "libsvtav1", path("sequence.avif")], check=True, stderr=subprocess.DEVNULL)
