"""Draws the roomie mark into assets/roomie.ico and assets/brand/*.png. Needs only Python 3.

Run from the project root: python3 tools/make_icon.py
The shapes match assets/brand/roomie-mark.svg, on the same 100 by 100 grid: a house split into
two rooms by a gap, the bigger one for Windows and the smaller one for Linux.
"""
import math, struct, zlib

TILE = (43, 47, 143)        # indigo
BIG = (255, 255, 255)       # Windows' room, on the tile
SMALL = (255, 201, 74)      # Linux's room, on the tile
MARK_BIG = (43, 47, 143)    # without the tile, on a light background
MARK_SMALL = (224, 162, 27)

# x, y on the 100 grid. The roof runs from (14,46) up to (50,14) and down to (86,46).
WINDOWS_ROOM = [(14, 46), (50, 14), (58, 21.11), (58, 88), (14, 88)]
LINUX_ROOM = [(63, 25.56), (86, 46), (86, 88), (63, 88)]


def in_polygon(x, y, points):
    inside = False
    for (x1, y1), (x2, y2) in zip(points, points[1:] + points[:1]):
        if (y1 > y) != (y2 > y) and x < x1 + (y - y1) * (x2 - x1) / (y2 - y1):
            inside = not inside
    return inside


def room_at(x, y):
    if in_polygon(x, y, WINDOWS_ROOM):
        return 'big'
    if in_polygon(x, y, LINUX_ROOM):
        return 'small'
    return None


def in_tile(x, y):
    half, radius = 0.48, 0.225
    qx, qy = abs(x - 0.5) - (half - radius), abs(y - 0.5) - (half - radius)
    return math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - radius <= 0


def render(size, tile=True):
    scale = (0.80 if size <= 32 else 0.70) if tile else 1
    samples = 6 if size < 48 else 4
    pixels = []
    for py in range(size):
        row = []
        for px in range(size):
            acc = [0.0, 0.0, 0.0, 0.0]
            for sy in range(samples):
                for sx in range(samples):
                    x = (px + (sx + 0.5) / samples) / size
                    y = (py + (sy + 0.5) / samples) / size
                    gx = (x - 0.5) / scale * 100 + 50
                    gy = (y - 0.5) / scale * 100 + 51
                    room = room_at(gx, gy)
                    if tile:
                        if not in_tile(x, y):
                            continue
                        color = BIG if room == 'big' else SMALL if room == 'small' else TILE
                    else:
                        if not room:
                            continue
                        color = MARK_BIG if room == 'big' else MARK_SMALL
                    acc[0] += color[0]; acc[1] += color[1]; acc[2] += color[2]; acc[3] += 1
            if acc[3]:
                row.append((round(acc[0] / acc[3]), round(acc[1] / acc[3]), round(acc[2] / acc[3]), round(acc[3] / samples ** 2 * 255)))
            else:
                row.append((0, 0, 0, 0))
        pixels.append(row)
    return pixels


def png(pixels):
    size = len(pixels)
    raw = b''.join(b'\x00' + bytes(c for p in row for c in p) for row in pixels)
    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data) & 0xffffffff)
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', size, size, 8, 6, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b''))


def dib(pixels):
    # Classic icon image: BITMAPINFOHEADER, bottom-up BGRA, then a 1-bit AND mask.
    size = len(pixels)
    header = struct.pack('<IiiHHIIiiII', 40, size, size * 2, 1, 32, 0, 0, 0, 0, 0, 0)
    color = b''.join(bytes((b, g, r, a)) for row in reversed(pixels) for (r, g, b, a) in row)
    stride = ((size + 31) // 32) * 4
    mask = b''
    for row in reversed(pixels):
        bits = bytearray(stride)
        for x, p in enumerate(row):
            if p[3] == 0:
                bits[x // 8] |= 0x80 >> (x % 8)
        mask += bytes(bits)
    return header + color + mask


def main():
    sizes = [16, 20, 24, 32, 40, 48, 64, 256]
    images = [png(render(s)) if s == 256 else dib(render(s)) for s in sizes]
    data = struct.pack('<HHH', 0, 1, len(sizes))
    offset = 6 + 16 * len(sizes)
    for s, img in zip(sizes, images):
        data += struct.pack('<BBBBHHII', s % 256, s % 256, 0, 0, 1, 32, len(img), offset)
        offset += len(img)
    data += b''.join(images)
    open('assets/roomie.ico', 'wb').write(data)
    open('assets/brand/roomie-icon-256.png', 'wb').write(images[-1])
    open('assets/brand/roomie-mark-64.png', 'wb').write(png(render(64, tile=False)))


main()
