#!/usr/bin/env python3
"""Writes the test files of XeeBrokenFileTests: small pictures, PDF, SWF and .DS_Store files
with sizes, offsets and lengths that once made Xee crash, loop for ever or access memory out
of bounds. The *_good files are their valid counterparts; they show that the builders are
right. Run it in this folder."""
import os
from struct import pack

os.chdir(os.path.dirname(os.path.abspath(__file__)))


def write(name, data):
    with open(name, "wb") as file:
        file.write(data)


# --- IFF: chunks are padded to 2 bytes in FORM and to 4 in FOR4

def chunk(kind, data, align=2):
    return kind + pack(">I", len(data)) + data + b"\0" * (-len(data) % align)


def form(kind, content, *chunks):
    data = content + b"".join(chunks)
    return kind + pack(">I", len(data)) + data


def bmhd(width, height, masking=0, transparent=0, aspect=(1, 1)):
    return chunk(b"BMHD", pack(">HHHHBBBBHBBHH", width, height, 0, 0, 1, masking, 0, 0,
                               transparent, *aspect, width, height))


CMAP = chunk(b"CMAP", b"\0\0\0\xff\xff\xff")
BODY = chunk(b"BODY", b"\xaa\xaa" * 2)

write("ilbm_good.iff", form(b"FORM", b"ILBM", bmhd(16, 2), CMAP, BODY))
write("ilbm_transparent_index.iff",
      form(b"FORM", b"ILBM", bmhd(16, 2, masking=2, transparent=65535), CMAP, BODY))
write("ilbm_no_aspect.iff", form(b"FORM", b"ILBM", bmhd(16, 2, aspect=(0, 0)), CMAP, BODY))
# A DRNG range whose first cells have no colour
write("ilbm_drng_gap.iff", form(b"FORM", b"ILBM", bmhd(16, 2), CMAP,
      chunk(b"DRNG", pack(">BBHHBB", 0, 7, 100, 1, 1, 0) + bytes([5, 9, 9, 9])), BODY))
# A second, larger header after the picture, with colour cycling that draws it again
write("ilbm_second_header.iff", form(b"FORM", b"ILBM", bmhd(16, 2), CMAP,
      chunk(b"CRNG", pack(">HHHBB", 0, 16384, 1, 0, 1)), BODY, bmhd(2000, 2000)))
write("ilbm_zero_interval.iff", form(b"FORM", b"ILBM", bmhd(16, 2), CMAP,
      chunk(b"CCRT", pack(">HBBIIH", 1, 0, 1, 0, 0, 0)), BODY))


def maya(x1, y1, x2, y2, data):
    header = chunk(b"TBHD", pack(">IIIIHHI", 8, 8, 1, 1, 0, 1, 0) + b"\0" * 8, 4)
    tile = chunk(b"RGBA", pack(">HHHH", x1, y1, x2, y2) + data, 4)
    return form(b"FOR4", b"CIMG", header, form(b"FOR4", b"TBMP", tile))


write("maya_good.iff", maya(0, 0, 7, 7, b"A" * 192))
write("maya_tile_outside.iff", maya(200, 0, 207, 7, b"A" * 192))
write("maya_tile_outside_rle.iff", maya(0, 0, 65535, 65535, b"\xffA" * 100))

# --- PNM

write("pnm_good.pgm", b"P2 2 2 255 1 2 3 4\n")
write("pnm_huge_width.pgm", b"P2 2147483647 1 65535 " + b"65 " * 1000)
write("pnm_overflowing_number.pgm", b"P2 99999999999999999999 1 255 1\n")
write("pnm_no_number.pgm", b"P5 x 1 255\n")
write("pnm_maximum_0.pgm", b"P2 2 2 0 1 2 3 4\n")

# Two pixels, black and white (P1), and the 16-bit values 0x1234 and 0xfedc
write("pnm_bitmap.pbm", b"P1 2 1 10\n")
write("pnm_grey16.pgm", b"P5 2 1 65535\n\x12\x34\xfe\xdc")
write("pnm_rgb16.ppm", b"P6 1 1 65535\n\x12\x34\x56\x78\xfe\xdc")

# --- PCX


def pcx(bits, planes, bytes_per_line, data, version=4):
    header = pack("<BBBB6H", 10, version, 1, bits, 0, 0, 7, 1, 72, 72) + bytes(range(48))
    header += pack("<BBHHHH", 0, planes, bytes_per_line, 1, 0, 0)
    return header.ljust(128, b"\0") + data


write("pcx_good.pcx", pcx(1, 1, 2, b"\xaa\0" * 2))
# Version 3 has no palette. Colour 1 (blue) in the first row and 15 (white) in the second
write("pcx_version_3.pcx", pcx(1, 4, 2, (b"\xc1\xff\0" + b"\0" * 6) + b"\xc1\xff\0" * 4, 3))
write("pcx_version_3_mono.pcx", pcx(1, 1, 2, b"\0\0" + b"\xc1\xff\0", 3))
write("pcx_many_planes.pcx", pcx(8, 255, 65535, b"\xffA" * 1000))
write("pcx_0_bits.pcx", pcx(0, 1, 2, b"\0" * 600))

# --- Photoshop PICT: a "direct bits" rectangle in a picture of 8 x 8 pixels


def pict(top, left, bottom, right):
    rectangle = pack(">HHHH", top, left, bottom, right)
    header = b"\0" * 512 + pack(">HHHHH", 0, 0, 0, 8, 8)
    header += pack(">HHHH", 0x11, 0x2FF, 0xC00, 0xFFFE) + b"\0" * 22
    bits = pack(">H", 0x9A) + b"\0" * 6 + rectangle + b"\0\0" + pack(">H", 4) + b"\0" * 14
    bits += pack(">HHH", 32, 3, 8) + b"\0" * 12 + rectangle * 2 + pack(">H", 0)
    row = pack(">H", 2) + bytes([256 - 23, 0x41])
    return header + bits + row * 8 + pack(">H", 0xFF) + b"\0" * 600


write("pict_good.pict", pict(0, 0, 8, 8))
write("pict_no_header.pict", pict(0, 0, 8, 8)[512:])
write("pict_rectangle_outside.pict", pict(100, 0, 108, 8))
write("pict_negative_rectangle.pict", pict(0, 8, 8, 0))

# --- PSD


def psd(width, height, channels, depth, mode, data, resources=b"", layers=None):
    layers = pack(">II", 0, 0) if layers is None else layers
    header = b"8BPS" + pack(">H", 1) + b"\0" * 6
    header += pack(">HIIHH", channels, height, width, depth, mode) + pack(">I", 0)
    return (header + pack(">I", len(resources)) + resources
            + pack(">I", len(layers)) + layers + data)


GREY = pack(">H", 0) + b"\x55" * 16
BACKWARDS = b"8BIM" + pack(">HBBi", 1, 0, 0, -12)
write("psd_good.psd", psd(8, 2, 1, 8, 1, GREY))
write("psd_resource_backwards.psd", psd(8, 2, 1, 8, 1, GREY, resources=BACKWARDS))


def psd_channels(width, rows, values, packed, depth=8):
    """Pixels of one colour, a byte value per channel, plain or packed (PackBits)."""
    length = width * depth // 8
    if not packed:
        return pack(">H", 0) + b"".join(bytes([value]) * length * rows for value in values)
    row = {value: b"".join(bytes([257 - min(128, length - start), value])
                           for start in range(0, length, 128)) for value in values}
    sizes = b"".join(pack(">H", len(row[value])) * rows for value in values)
    return pack(">H", 1) + sizes + b"".join(row[value] * rows for value in values)


COLOUR = [0xC0, 0x60, 0x20]
for packed in (False, True):
    name = "packed" if packed else "plain"
    write(f"psd_rgb_{name}.psd", psd(21, 5, 3, 8, 3, psd_channels(21, 5, COLOUR, packed)))
write("psd_grey_packed.psd", psd(21, 5, 1, 8, 1, psd_channels(21, 5, [0x60], True)))
write("psd_rgb16.psd", psd(21, 5, 3, 16, 3, psd_channels(21, 5, COLOUR, True, 16)))
# Wide enough that 32-bit products of row and column overflowed
write("psd_wide.psd", psd(30000, 2, 3, 8, 3, psd_channels(30000, 2, COLOUR, True)))


def psd_layer(top, left, bottom, right, channels):
    """The record of a layer and its pixels; channels is a list of (id, value)."""
    width, rows = right - left, bottom - top
    pixels = [psd_channels(width, rows, [value], True) for _, value in channels]
    record = pack(">iiiiH", top, left, bottom, right, len(channels))
    record += b"".join(pack(">hI", number, len(data)) for (number, _), data in zip(channels, pixels))
    extra = pack(">II", 0, 0) + b"\x03abc"
    return record + b"8BIMnorm" + b"\xff\0\0\0" + pack(">I", len(extra)) + extra, b"".join(pixels)


# One layer with all channels, an empty one, and one that lacks a channel
LAYERS = [psd_layer(0, 0, 4, 6, [(0, 0x10), (1, 0x20), (2, 0x30)]),
          psd_layer(0, 0, 0, 0, [(0, 0), (1, 0), (2, 0)]),
          psd_layer(0, 0, 4, 6, [(0, 0x10), (1, 0x20)])]
info = pack(">h", len(LAYERS)) + b"".join(l[0] for l in LAYERS) + b"".join(l[1] for l in LAYERS)
info += b"\0" * (len(info) % 2)
write("psd_layers.psd", psd(21, 5, 3, 8, 3, psd_channels(21, 5, COLOUR, True),
      layers=pack(">I", len(info)) + info + pack(">I", 0)))

ANNOTATIONS = pack(">HHI", 2, 1, 0x7FFFFFFF) + b"\0" * 8
write("psd_empty_annotation.psd", psd(8, 2, 1, 8, 1, GREY, layers=pack(">II", 0, 0)
      + b"8BIMAnno" + pack(">I", len(ANNOTATIONS)) + ANNOTATIONS))
write("psd_indexed_1_bit.psd",
      psd(64, 64, 1, 1, 2, pack(">H", 1) + b"\0\2" * 64 + b"\0\1" * 64))

# --- XPM and Dreamcast PVR ("small VQ", whose palette size follows from the picture size)

write("xpm_0_characters.xpm", b'/* XPM */\nstatic char *a[] = {\n"8 8 1 0",\n" c #000000",\n'
      + b'"        ",\n' * 8 + b"};\n")
# Comments with quotes in them, and a quote and a backslash as pixels
write("xpm_comments.xpm", b'/* XPM */\nstatic char *a[] = {\n/* "one" * */\n"2 1 2 1",\n'
      b'/* "two" **/ "\\" c #FF0000",\n"\\\\ c #0000FF",\n/* pixels */\n"\\"\\\\"\n};\n')
write("xbm_huge.xbm", b"#define a_width 2147483647\n#define a_height 2147483647\n"
      b"static char a_bits[] = {\n0x00,0x01,0x02};\n")
write("dreamcast_large_palette.pvr", b"PVRT" + pack("<IBBHHH", 0, 1, 0x10, 0, 8192, 8192)
      + b"\0" * 1000)
write("dreamcast_small_palette.pvr", b"PVRT" + pack("<IBBHHH", 0, 1, 0x10, 0, 16, 16)
      + b"\0" * 128 + b"\xff" * 64)

# --- PDF and SWF


def pdf(*objects):
    data, offsets = b"%PDF-1.4\n", []
    for number, content in enumerate(objects, 1):
        offsets.append(len(data))
        data += b"%d 0 obj\n" % number + content + b"\nendobj\n"
    start = len(data)
    data += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objects) + 1)
    data += b"".join(b"%010d 00000 n \n" % offset for offset in offsets)
    return data + b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (
        len(objects) + 1, start)


IMAGE = (b"<< /Type /XObject /Subtype /Image /Width 2 /Height 2 /BitsPerComponent 8 "
         b"/ColorSpace /DeviceGray %s/Length 4 >>\nstream\n\x00\x40\x80\xff\nendstream")
write("pdf_good.pdf", pdf(b"<< /Type /Catalog /Pages 2 0 R >>",
      b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
      b"<< /Type /Page /Parent 2 0 R /Resources << /XObject << /A 4 0 R >> >> >>",
      IMAGE % b""))
GREY16 = (b"<< /Type /XObject /Subtype /Image /Width 2 /Height 1 /BitsPerComponent 16 "
          b"/ColorSpace /DeviceGray /Length 4 >>\nstream\n\x12\x34\xfe\xdc\nendstream")
write("pdf_grey16.pdf", pdf(b"<< /Type /Catalog /Pages 2 0 R >>",
      b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
      b"<< /Type /Page /Parent 2 0 R /Resources << /XObject << /A 4 0 R >> >> >>", GREY16))
write("pdf_page_cycle.pdf", pdf(b"<< /Type /Catalog /Pages 2 0 R >>",
      b"<< /Type /Pages /Kids [2 0 R 2 0 R] /Count 1 >>", IMAGE % b""))
write("pdf_short_decode.pdf", pdf(b"<< /Type /Catalog /Pages 2 0 R >>",
      b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
      b"<< /Type /Page /Parent 2 0 R /Resources << /XObject << /A 4 0 R >> >> >>",
      IMAGE % b"/Decode [0] "))


def swf(tags):
    body = b"\x08\x00" + pack("<HH", 256, 1) + tags
    return b"FWS\x05" + pack("<I", 8 + len(body)) + body


write("swf_negative_tag.swf", swf(pack("<Hi", 9 << 6 | 0x3F, -6) + b"\0" * 20))

# --- .DS_Store of the folder above the one that is opened


def ds_store(offset, records):
    data = pack(">I", 1) + b"Bud1" + b"\0" * 12 + pack(">I", offset) + pack(">I", 0)
    return data.ljust(0x40, b"\0") + pack(">III", 0, 0, len(records)) + b"".join(records)


def record(name, attribute, kind, value):
    return pack(">I", len(name)) + name.encode("utf-16-be") + attribute + kind + value


TEXT = pack(">I", 2) + "Hi".encode("utf-16-be")
write("dsstore/good.bin", ds_store(0x40, [record("folder", b"cmmt", b"ustr", TEXT)]))
write("dsstore/offset.bin", ds_store(0x80000000, []) + b"\0" * 64)
write("dsstore/name_length.bin", ds_store(0x40, [pack(">I", 0xC0000000) + b"\0" * 64]))
write("dsstore/blob_length.bin", ds_store(0x40, [
      record("folder", b"lsvp", b"blob", pack(">I", 0xFFFFFFF0))]))
write("dsstore/wrong_type.bin", ds_store(0x40, [
      record("folder", b"lsvp", b"long", pack(">I", 5))]))
