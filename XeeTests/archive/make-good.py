#!/usr/bin/env python3
"""Makes the files good/xee_*: small archives in rare formats, or with a rare detail, that
XADMaster could not read before December 2026.

    python3 XeeTests/archive/make-good.py

Needs the program zstd, for example from Homebrew.
"""
import bz2
import gzip
import io
import lzma
import os
import struct
import subprocess
import tarfile
import zipfile
import zlib

FOLDER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "good")


def write(name, data):
    with open(os.path.join(FOLDER, "xee_" + name), "wb") as file:
        file.write(data)


def pseudo_random(count, seed=1):
    for _ in range(count):
        seed = (seed * 1103515245 + 12345) & 0x7fffffff
        yield seed >> 16


def sample_text(length):
    """Text with many repetitions, but enough variety to fill the table of a compressor."""
    words = ["comic", "page", "Xee", "archive", "shrink", "leaf", "tree", "old", "method", "\n"]
    text = ""
    for number in pseudo_random(length):
        text += words[number % len(words)] + (str(number % 977) if number % 3 == 0 else " ")
        if len(text) >= length:
            break
    return text[:length].encode()


# --- ZIP ---

def zip_file(name, method, packed, data, attributes=0):
    fields = struct.pack("<HHHHHIIIHH", 20, 0, method, 0, 0x21, zlib.crc32(data), len(packed), len(data), len(name), 0)
    entry = b"PK\3\4" + fields + name + packed
    directory = b"PK\1\2" + struct.pack("<H", 20) + fields + struct.pack("<HHHII", 0, 0, 0, attributes, 0) + name
    return entry + directory + struct.pack("<4sHHHHIIH", b"PK\5\6", 0, 0, 1, 1, len(directory), len(entry), 0)


def zip_pictures(name, method, pack):
    """The files of images.zip, packed by another method."""
    files, directory, count = b"", b"", 0
    with zipfile.ZipFile(os.path.join(FOLDER, "images.zip")) as images:
        for path in images.namelist():
            data = images.read(path)
            stored = path.endswith("/")
            packed = data if stored else pack(data)
            encoded = path.encode()
            fields = struct.pack("<HHHHHIIIHH", 63, 0, 0 if stored else method, 0, 0x21, zlib.crc32(data),
                                 len(packed), len(data), len(encoded), 0)
            directory += (b"PK\1\2" + struct.pack("<H", 63) + fields
                          + struct.pack("<HHHII", 0, 0, 0, 0, len(files)) + encoded)
            files += b"PK\3\4" + fields + encoded + packed
            count += 1
    write(name, files + directory
          + struct.pack("<4sHHHHIIH", b"PK\5\6", 0, 0, count, count, len(directory), len(files), 0))


def zstandard(data):
    return subprocess.run(["zstd", "-q", "-19", "-c"], input=data, stdout=subprocess.PIPE, check=True).stdout


def zip_zstandard_and_xz():
    zip_pictures("zstd.zip", 93, zstandard)
    zip_pictures("xz.zip", 95, lzma.compress)


# --- Zstandard outside of ZIP ---

def seven_zip_zstandard():
    """One file, packed as by 7-Zip ZS. All numbers in the header stay below 128: one byte each."""
    data = b"Zstandard in 7z. " * 6
    packed = zstandard(data)
    crc = struct.pack("<I", zlib.crc32(data))
    name = "a.txt\0".encode("utf-16-le")
    header = bytes([
        1, 4,                                     # header, main streams
        6, 0, 1, 9, len(packed), 0,               # one packed stream and its size
        7, 11, 1, 0,                              # one folder, described here
        1, 0x24, 0x04, 0xf7, 0x11, 0x01,          # one coder: an ID of 4 bytes, with properties
        5, 1, 6, 19, 0, 0,                        # version 1.6, level 19
        12, len(data), 10, 1]) + crc + bytes([0,  # unpacked size, checksum
        8, 0, 0,                                  # one file in the folder
        5, 1, 17, 1 + len(name), 0]) + name + bytes([0, 0])
    assert len(packed) < 128
    start = struct.pack("<QQI", len(packed), len(header), zlib.crc32(header))
    write("zstd.7z", b"7z\xbc\xaf\x27\x1c\0\4" + struct.pack("<I", zlib.crc32(start)) + start + packed + header)


def tar_zstandard():
    # Two frames after each other, as made by joining files.
    file = io.BytesIO()
    with tarfile.open(fileobj=file, mode="w", format=tarfile.USTAR_FORMAT) as archive:
        content = b"Zstandard"
        info = tarfile.TarInfo("a.txt")
        info.size = len(content)
        archive.addfile(info, io.BytesIO(content))
    data = file.getvalue()
    write("frames.tar.zst", zstandard(data[:700]) + zstandard(data[700:]))


def zip_by_finder():
    """images.zip with what the Finder adds for a file with extended attributes: a companion file
    in the format AppleDouble, here with an empty resource fork."""
    companion = struct.pack(">II16xHIII", 0x00051607, 0x00020000, 1, 2, 38, 0)
    file = io.BytesIO()
    with zipfile.ZipFile(os.path.join(FOLDER, "images.zip")) as images, zipfile.ZipFile(file, "w") as archive:
        for path in images.namelist():
            if not path.endswith("/"):
                archive.writestr(zipfile.ZipInfo(path), images.read(path))
                folder, name = os.path.split(path)
                archive.writestr(zipfile.ZipInfo("__MACOSX/" + folder + "/._" + name), companion)
    write("mac.zip", file.getvalue())


def packed_tars():
    """The files of images.zip as a TAR, packed by the usual programs."""
    file = io.BytesIO()
    with zipfile.ZipFile(os.path.join(FOLDER, "images.zip")) as images:
        with tarfile.open(fileobj=file, mode="w", format=tarfile.USTAR_FORMAT) as archive:
            for path in images.namelist():
                if not path.endswith("/"):
                    info = tarfile.TarInfo(path)
                    info.size = len(images.read(path))
                    archive.addfile(info, io.BytesIO(images.read(path)))
    data = file.getvalue()
    write("images.tar.gz", gzip.compress(data, mtime=0))
    write("images.tbz2", bz2.compress(data))
    write("images.tar.xz", lzma.compress(data))
    write("images.tar.zst", zstandard(data))
    write("images.tzst", zstandard(data))


def shrink(data):
    """ZIP method 1: LZW with codes of 9 to 13 bits, where clearing only removes the leaves."""
    control, first_free, table_size = 256, 257, 8192
    codes, parents = {}, {}  # (code, next byte) -> code, code -> (code before it, last byte)
    bits, bit_count, code_size = 0, 0, 9

    def put(code):
        nonlocal bits, bit_count
        bits |= code << bit_count
        bit_count += code_size

    next_free, clearings = first_free, 0
    current = data[0]
    for byte in data[1:]:
        if (current, byte) in codes:
            current = codes[current, byte]
            continue
        while current >= 1 << code_size:
            put(control)
            put(1)
            code_size += 1
        put(current)

        while next_free < table_size and next_free in parents:
            next_free += 1
        if next_free < table_size:
            codes[current, byte] = next_free
            parents[next_free] = (current, byte)
        else:
            put(control)
            put(2)
            clearings += 1
            used = {parent for parent, _ in parents.values()}
            for code in [code for code in parents if code not in used]:
                codes.pop(parents.pop(code), None)
            # The decoder adds a symbol for the code above and this one, so do the same. If the
            # code above is gone now, the new symbol means nothing and must not be used.
            next_free = min(code for code in range(first_free, table_size) if code not in parents)
            if current < control or current in parents:
                codes[current, byte] = next_free
            parents[next_free] = (current, byte)
        current = byte
    put(current)
    return bits.to_bytes((bit_count + 7) // 8, "little"), clearings


def zip_shrink():
    data = sample_text(90000)
    packed, clearings = shrink(data)
    assert clearings >= 2
    write("shrink.zip", zip_file(b"a.txt", 1, packed, data))


def zip_dos_attributes():
    # Garbage in the upper half of the attributes, which looks like a symbolic link.
    write("dos_attributes.zip", zip_file(b"a.txt", 0, b"not a link", b"not a link", 0xa5c30020))


# --- ARC by SEA ARC 7 ---

class AdaptiveTree:
    """The adaptive Huffman tree of LZHUF. Nodes are numbered by falling frequency."""

    LEAVES = 314

    def __init__(self):
        count = 2 * self.LEAVES - 1
        self.frequency = [0] * (self.LEAVES - 1) + [1] * self.LEAVES
        self.content = [None] * count  # the value of a leaf, or the pair of nodes below
        self.parent = [None] * count
        for value in range(self.LEAVES):
            self.content[count - 1 - value] = value
        for node in reversed(range(self.LEAVES - 1)):
            self.content[node] = (2 * node + 1, 2 * node + 2)
            self.parent[2 * node + 1] = self.parent[2 * node + 2] = node
            self.frequency[node] = self.frequency[2 * node + 1] + self.frequency[2 * node + 2]

    def encode(self, value):
        node = self.content.index(value)
        code = []
        leaf = node
        while self.parent[node] is not None:
            code.append(1 if self.content[self.parent[node]][0] == node else 0)
            node = self.parent[node]
        self.update(leaf)
        return code[::-1]

    def update(self, node):
        while node is not None:
            self.frequency[node] += 1
            target = node
            while target > 0 and self.frequency[target - 1] < self.frequency[node]:
                target -= 1
            if target != node:
                self.swap(node, target)
            node = self.parent[target]

    def swap(self, first, second):
        # The contents change places, the nodes and their parents stay.
        for table in (self.content, self.frequency):
            table[first], table[second] = table[second], table[first]
        for node in (first, second):
            if isinstance(self.content[node], tuple):
                for child in self.content[node]:
                    self.parent[child] = node


def trim(data):
    """ARC method 10 of SEA ARC 7: RLE90, then LZHUF with a stop code."""
    packed = data.replace(b"\x90", b"\x90\0")  # no runs, only the escaped marker
    offset_lengths = [3] + [4] * 3 + [5] * 8 + [6] * 12 + [7] * 24 + [8] * 16
    offset_codes, code = [], 0
    for index, length in enumerate(offset_lengths):
        offset_codes.append([code >> 8 - length + bit & 1 for bit in reversed(range(length))])
        code += 1 << 8 - length

    tree, bits, position = AdaptiveTree(), [], 0
    while position < len(packed):
        length = 0
        for candidate in range(min(59, len(packed) - position), 2, -1):
            start = packed.rfind(packed[position:position + candidate], max(0, position - 4000), position + candidate - 1)
            if 0 <= start < position:
                length = candidate
                break
        if length:
            offset = position - start - 1
            bits += tree.encode(256 + length - 2)
            bits += offset_codes[offset >> 6] + [offset >> bit & 1 for bit in reversed(range(6))]
            position += length
        else:
            bits += tree.encode(packed[position])
            position += 1
    bits += tree.encode(256)
    bits += [0] * (-len(bits) % 8)
    return bytes(int("".join(map(str, bits[i:i + 8])), 2) for i in range(0, len(bits), 8))


def crc16(data):
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = crc >> 1 ^ (0xa001 if crc & 1 else 0)
    return crc


def arc_entry(method, name, packed, data):
    return struct.pack("<BB13sIHHHI", 0x1a, method, name, len(packed), 0x21, 0, crc16(data), len(data)) + packed


def arc_trim():
    data = sample_text(6000) + bytes(range(256))
    write("trim.arc", arc_entry(0x14, b"", b"information", b"") + arc_entry(0x0a, b"A.TXT", trim(data), data) + b"\x1a\0")


# --- Files with a RAR archive inside, which was opened in their place ---

RAR5_FILES = (("a.rar", b"Rar!\x1a\x07\x01\0" + bytes(100)), ("b.txt", b"second file"))
RAR4_FILES = (("a.rar", b"Rar!\x1a\x07\0" + bytes(100)), ("b.txt", b"second file"))


def cpio_with_rar():
    archive = b""
    for name, data in RAR5_FILES + (("TRAILER!!!", b""),):
        fields = (1, 0o100644, 0, 0, 1, 0, len(data), 0, 0, 0, 0, len(name) + 1, 0)
        archive += b"070701" + b"".join(b"%08X" % field for field in fields) + name.encode() + b"\0"
        archive += bytes(-len(archive) % 4) + data
        archive += bytes(-len(archive) % 4)
    write("rar5_inside.cpio", archive)


def iso_with_rar():
    def both(layout, value):  # numbers are stored in both byte orders
        return struct.pack("<" + layout, value) + struct.pack(">" + layout, value)

    def record(name, sector, length, flags):
        name += bytes(1 - len(name) % 2)
        size = len(name.rstrip(b"\0")) or 1
        return (bytes([33 + len(name), 0]) + both("I", sector) + both("I", length) + bytes([124, 12, 24, 0, 0, 0, 0])
                + bytes([flags, 0, 0]) + both("H", 1) + bytes([size]) + name)

    def descriptor(kind, content=b""):
        return (bytes([kind]) + b"CD001\1" + content).ljust(2048, b"\0")

    root_sector, first_file_sector = 18, 19
    root = record(b"\0", root_sector, 2048, 2)
    folder = root + record(b"\1", root_sector, 2048, 2)
    files = b""
    for index, (name, data) in enumerate(RAR4_FILES):
        folder += record(name.upper().encode() + b";1", first_file_sector + index, len(data), 0)
        files += data.ljust(2048, b"\0")
    sectors = first_file_sector + len(RAR4_FILES)
    volume = b"\0" + b" " * 32 + b"XEE".ljust(32) + bytes(8) + both("I", sectors) + bytes(32)
    volume += both("H", 1) + both("H", 1) + both("H", 2048) + bytes(24) + root
    write("rar4_inside.iso", bytes(16 * 2048) + descriptor(1, volume) + descriptor(255) + folder.ljust(2048, b"\0") + files)


def tar_with_rar():
    archive = io.BytesIO()
    with tarfile.open(fileobj=archive, mode="w", format=tarfile.USTAR_FORMAT) as tar:
        for name, data in RAR5_FILES:
            entry = tarfile.TarInfo(name)
            entry.size = len(data)
            tar.addfile(entry, io.BytesIO(data))
    write("rar5_inside.tar", archive.getvalue())


if __name__ == "__main__":
    for make in (zip_shrink, zip_dos_attributes, zip_zstandard_and_xz, seven_zip_zstandard, tar_zstandard,
                 packed_tars, zip_by_finder, arc_trim, tar_with_rar, cpio_with_rar, iso_with_rar):
        make()
