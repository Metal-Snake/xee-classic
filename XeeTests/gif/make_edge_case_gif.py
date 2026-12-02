# Writes edge_cases.gif for XeeGIFLoaderTests by hand: a comment extension,
# sub-rectangle frames, transparency, disposal "restore to background" with the
# background index as transparent index, and delays of 0, 2 and 1 hundredths of a second.
#
#   python3 make_edge_case_gif.py edge_cases.gif
import struct, sys

def lzw_uncompressed(indices, min_code_size=2):
    # "Uncompressed" LZW: a clear code after every two pixels keeps the code width at
    # min_code_size + 1, so no dictionary bookkeeping is needed.
    clear, end = 1 << min_code_size, (1 << min_code_size) + 1
    width = min_code_size + 1
    codes = []
    for position, index in enumerate(indices):
        if position % 2 == 0:
            codes.append(clear)
        codes.append(index)
    codes.append(end)
    bits, bitcount, out = 0, 0, bytearray()
    for code in codes:
        bits |= code << bitcount
        bitcount += width
        while bitcount >= 8:
            out.append(bits & 0xff); bits >>= 8; bitcount -= 8
    if bitcount:
        out.append(bits & 0xff)
    blocks = bytearray([min_code_size])
    for start in range(0, len(out), 255):
        chunk = out[start:start + 255]
        blocks += bytes([len(chunk)]) + chunk
    return bytes(blocks + b'\x00')

def graphic_control(delay, disposal, transparent=None):
    flags = (disposal << 2) | (1 if transparent is not None else 0)
    return b'\x21\xf9\x04' + bytes([flags]) + struct.pack('<H', delay) + bytes([transparent or 0]) + b'\x00'

def frame(left, top, width, height, indices):
    return b'\x2c' + struct.pack('<HHHH', left, top, width, height) + b'\x00' + lzw_uncompressed(indices)

palette = bytes([255, 0, 0,  0, 255, 0,  0, 0, 255,  255, 255, 255])  # red, green, blue, white
data = b'GIF89a' + struct.pack('<HH', 4, 4) + bytes([0x81, 3, 0]) + palette  # background index 3
data += b'\x21\xff\x0bNETSCAPE2.0\x03\x01\x00\x00\x00'                       # loop forever
data += b'\x21\xfe' + bytes([14]) + b'Hello from Xee' + b'\x00'              # comment extension
data += graphic_control(0, 1) + frame(0, 0, 4, 4, [0] * 16)                  # red, delay 0, keep
data += graphic_control(2, 2, transparent=3) + frame(1, 1, 2, 2, [2, 3, 2, 2])  # blue 2x2, one transparent, 20 ms, restore bg
data += graphic_control(1, 1) + frame(0, 0, 1, 1, [1])                       # green 1x1, 10 ms
data += b'\x3b'
open(sys.argv[1], 'wb').write(data)
