#!/usr/bin/env python3
"""Makes the files broken/xee_*: small archives that each hit one error XADMaster had before
the audit of December 2026. The comments say what happened with them.

    python3 XeeTests/archive/make-broken.py
"""
import os
import struct
import zlib

FOLDER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "broken")


def write(name, data):
    with open(os.path.join(FOLDER, "xee_" + name), "wb") as file:
        file.write(data)


class Bits:
    """Collects bits, the highest one first."""

    def __init__(self):
        self.bits = []

    def put(self, value, count):
        self.bits += [(value >> shift) & 1 for shift in reversed(range(count))]

    def bytes(self):
        bits = self.bits + [0] * (-len(self.bits) % 8)
        return bytes(int("".join(map(str, bits[i:i + 8])), 2) for i in range(0, len(bits), 8))


# --- Endless loops: a size that leads back to data that has already been read ---

def warc():
    header = "WARC/1.0\r\nWARC-Type: response\r\nWARC-Record-ID: <a>\r\nContent-Length: %d\r\n\r\n"
    length = -100
    while len(header % length) != -length - 4:
        length = -(len(header % length) + 4)
    write("negative_length.warc", (header % length).encode() * 2)


def lzh():
    header = struct.pack("<H5sIIIBB", 4, b"-lh0-", 0, 0, 0, 0x20, 3)
    header += struct.pack("<HBII", 0, ord("U"), 0, 0)  # CRC, system, size of the header, no more headers
    write("no_header_size.lzh", header + bytes(40))


def tar():
    header = bytearray(512)
    header[0:5] = b"a.txt"
    header[100:108] = b"0000644\0"
    header[124:136] = b"\x80" + b"\xff" * 9 + b"\xfe\x00"  # -512
    header[257:265] = b"ustar  \0"
    header[156] = ord("0")
    header[148:156] = b" " * 8
    header[148:156] = b"%06o\0 " % sum(header)
    write("negative_size.tar", bytes(header) * 3)


def zip64():
    size = 2 ** 64 - (30 + 5 + 20)  # back to the start of the entry
    extra = struct.pack("<HHQQ", 1, 16, 5, size)
    entry = struct.pack("<4sHHHIIIIHH", b"PK\3\4", 45, 0, 0, 0, 0, 0xffffffff, 0xffffffff, 5, len(extra))
    write("negative_size.zip", entry + b"a.txt" + extra + bytes(64))


def rar5_block(kind, flags, body, extra=b"", data=b""):
    fields = bytes([kind, flags | (1 if extra else 0) | (2 if data else 0)])
    if extra:
        fields += variable(len(extra))
    if data:
        fields += variable(len(data))
    header = fields + body + extra
    size = variable(len(header))
    return struct.pack("<I", zlib.crc32(size + header)) + size + header + data


def variable(value):
    result = b""
    while value >= 0x80:
        result += bytes([value & 0x7f | 0x80])
        value >>= 7
    return result + bytes([value])


def rar5():
    extra = variable(2 ** 64 - 10) + bytes([7])  # a record whose size leads back to its start
    body = bytes([0, 1, 0, 0, 0, 5]) + b"a.txt"
    write("negative_record.rar", b"Rar!\x1a\x07\x01\0" + rar5_block(1, 0, b"\0") + rar5_block(2, 0, body, extra, b"x"))


# --- Endless loop: the second filter got no input, as the first one could not be set up ---

def xz():
    filters = bytes([0x21, 1, 24, 0x21, 0])  # LZMA2, and before it LZMA2 without its properties
    header = bytes([1]) + filters
    header = bytes([(len(header) + 3) // 4]) + header
    header += bytes(-len(header) % 4)
    write("missing_filter.xz", b"\xfd7zXZ\0\0\1" + struct.pack("<I", zlib.crc32(b"\0\1"))
          + header + struct.pack("<I", zlib.crc32(header)) + bytes(64))


# --- Crash: endless recursion ---

def seven_zip_with(header):
    start = struct.pack("<QQI", 0, len(header), zlib.crc32(header))
    return b"7z\xbc\xaf\x27\x1c\0\4" + struct.pack("<I", zlib.crc32(start)) + start + header


def seven_zip_circle():
    coders = bytes([3]) + bytes([1, 0]) * 3
    bindings = bytes([1, 0, 0, 0])  # input 1 reads from output 0, and so does its own input 0
    streams = bytes([6, 0, 1, 9, 1, 0]) + bytes([7, 11, 1, 0]) + coders + bindings + bytes([12, 1, 1, 1, 0, 0])
    files = bytes([5, 1, 17, 5, 0]) + "a".encode("utf-16le") + bytes([0, 0, 0])
    write("coder_circle.7z", seven_zip_with(bytes([1, 4]) + streams + files + bytes([0])))


# --- Memory errors ---

def cabinet():
    # LZX with a window of 2^31 bytes, which was not checked.
    name = b"a.txt\0"
    file_offset = 36 + 8
    data_offset = file_offset + 16 + len(name)
    body = struct.pack("<IHH", data_offset, 1, 3 | 31 << 8)
    body += struct.pack("<IIHHHH", 100, 0, 0, 0, 0, 0x20) + name
    body += struct.pack("<IHH", 0, 40, 100) + bytes(range(40))
    size = 36 + len(body)
    write("window_size.cab", struct.pack("<4sIIIIIBBHHHHH", b"MSCF", 0, size, 0, file_offset, 0, 3, 1, 1, 1, 0, 0, 0) + body)


def zip_jpeg():
    # A JPEG with quantisation table 200 of 4, and Huffman table 15 of 4: read outside of the tables.
    jpeg = b"\xff\xd8" + b"\xff\xc0" + struct.pack(">HBHHB", 11, 8, 16, 16, 1) + bytes([1, 0x11, 200])
    jpeg += b"\xff\xda" + struct.pack(">HB", 8, 1) + bytes([1, 0xff, 0, 63, 0])
    data = bytes([4, 0x10, 1, 0]) + struct.pack("<HH", len(jpeg), 0) + jpeg + bytes(range(200))
    fields = struct.pack("<HHHIIIIHH", 45, 0, 96, 0, 0, len(data), 1000, 5, 0)
    entry = b"PK\3\4" + fields + b"a.jpg"
    directory = b"PK\1\2" + struct.pack("<H", 45) + fields + struct.pack("<HHHII", 0, 0, 0, 0, 0) + b"a.jpg"
    end = struct.pack("<4sHHHHIIH", b"PK\5\6", 0, 0, 1, 1, len(directory), len(entry) + len(data), 0)
    write("jpeg_tables.zip", entry + data + directory + end)


def arc_crushed():
    # A string with a number behind the end of the table, once numbers have 13 bits.
    bits = [bit for index in range(4400) for bit in [0] + [index * 7 >> shift & 1 for shift in range(8)]]
    bits += [1] * 200
    bits += [0] * (-len(bits) % 8)
    data = bytes(sum(bit << shift for shift, bit in enumerate(bits[i:i + 8])) for i in range(0, len(bits), 8))
    header = struct.pack("<BB13sIHHHI", 0x1a, 10, b"A.TXT", len(data), 0x21, 0, 0, 100000)
    write("crushed_number.arc", header + data + b"\x1a\0")


def complete_code(symbols):
    """Code lengths for a prefix code without gaps, and the codes that belong to them."""
    longest = (symbols - 1).bit_length()
    short = 2 ** longest - symbols
    lengths = [longest - 1] * short + [longest] * (symbols - short)
    codes, code, previous = [], 0, lengths[0]
    for length in lengths:
        code <<= length - previous
        codes.append((code, length))
        code, previous = code + 1, length
    return lengths, codes


def machine_number(bits, value):
    bits.put(3, 2)
    bits.put(value & 0xffffffff, 32)


def forged_program(crc, length):
    """A program for the filters of RAR 3 that XADMaster takes for one it knows by its checksum.

    XADMaster knows its filters by the CRC-32 of their programs, and the first byte of a program
    has to be the XOR of the others. So try programs until both are right.
    """
    for attempt in range(1 << 20):
        # A block of static data that takes up all of the program.
        bits = Bits()
        bits.put(1, 1)
        bits.put(1, 2)
        bits.put(length - 4, 8)
        bits.put(attempt, 24)
        body = bits.bytes()
        body += bytes(length - 1 - 4 - len(body))
        start = bytes([attempt & 0xff]) + body
        program = start + crc_suffix(start, crc)
        check = 0
        for byte in program[1:]:
            check ^= byte
        if check == program[0]:
            return program


CRC_TABLE = []
for index in range(256):
    entry = index
    for _ in range(8):
        entry = entry >> 1 ^ (0xedb88320 if entry & 1 else 0)
    CRC_TABLE.append(entry)


def crc_suffix(start, wanted):
    """The four bytes that give the data the wanted CRC-32."""
    state = wanted ^ 0xffffffff
    indexes = []
    for _ in range(4):
        index = next(i for i in range(256) if CRC_TABLE[i] >> 24 == state >> 24)
        indexes.append(index)
        state = (state ^ CRC_TABLE[index]) << 8 & 0xffffffff
    state = zlib.crc32(start) ^ 0xffffffff
    result = b""
    for index in reversed(indexes):
        result += bytes([(state ^ index) & 0xff])
        state = state >> 8 ^ CRC_TABLE[index]
    return result


def rar3(name, program, registers):
    packed = Bits()
    packed.put(0, 2)  # no PPMd, new tables
    lengths, codes = complete_code(20)
    for length in lengths:
        packed.put(length, 4)
    main = None
    for symbols in (299, 60, 17, 28):
        table, symbol_codes = complete_code(symbols)
        main = main or symbol_codes
        for length in table:
            packed.put(*codes[length])
    for _ in range(20):
        packed.put(*main[65])

    command = Bits()
    command.put(0, 6)  # a new list of filters
    machine_number(command, 0)  # starts here
    machine_number(command, 10)  # length
    command.put(sum(1 << register for register, _ in registers), 7)
    for _, value in registers:
        machine_number(command, value)
    machine_number(command, len(program))
    for byte in program:
        command.put(byte, 8)
    command = command.bytes()
    packed.put(*main[257])
    packed.put(0x80 | 0x20 | 0x10 | 7, 8)
    packed.put(len(command), 16)
    for byte in command:
        packed.put(byte, 8)
    for _ in range(3000):
        packed.put(*main[65])
    data = packed.bytes()

    file_header = struct.pack("<IIBIIBBHI", len(data), 2000, 3, 0, 0, 29, 0x33, 5, 0) + b"a.txt"
    write(name, b"Rar!\x1a\x07\0" + struct.pack("<HBHHHI", 0, 0x73, 0, 13, 0, 0)
          + struct.pack("<HBHH", 0, 0x74, 0x8000, 7 + len(file_header)) + file_header + data)


def rar3_filters():
    # The filters wrote outside of the memory of the virtual machine.
    rar3("delta_length.rar", forged_program(0x0e06077d, 29), [(0, 1), (4, -0x10000)])
    rar3("audio_channels.rar", forged_program(0xbc85e701, 216), [(0, 0x7fffffff), (4, 1000)])
    # A program that jumps to itself: never ended.
    rar3("endless_program.rar", bytes([0x40, 0x40, 0]), [(0, 1)])


if __name__ == "__main__":
    for make in (warc, lzh, tar, zip64, rar5, xz, seven_zip_circle, cabinet, zip_jpeg, arc_crushed, rar3_filters):
        make()
