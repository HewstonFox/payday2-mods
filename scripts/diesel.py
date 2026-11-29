"""Readers for PAYDAY 2's packed assets: the Diesel hash, .crate archives and .strings files."""
import struct
from pathlib import Path

M = (1 << 64) - 1


def _mix(a, b, c):
    a = (a - b - c) & M; a ^= c >> 43
    b = (b - c - a) & M; b ^= (a << 9) & M
    c = (c - a - b) & M; c ^= b >> 8
    a = (a - b - c) & M; a ^= c >> 38
    b = (b - c - a) & M; b ^= (a << 23) & M
    c = (c - a - b) & M; c ^= b >> 5
    a = (a - b - c) & M; a ^= c >> 35
    b = (b - c - a) & M; b ^= (a << 49) & M
    c = (c - a - b) & M; c ^= b >> 11
    a = (a - b - c) & M; a ^= c >> 12
    b = (b - c - a) & M; b ^= (a << 18) & M
    c = (c - a - b) & M; c ^= b >> 22
    return a, b, c


def idstring(s) -> int:
    """Diesel Idstring: Bob Jenkins' lookup8 hash, level 0."""
    k = s.encode("utf-8") if isinstance(s, str) else s
    n = len(k)
    a = b = 0
    c = 0x9E3779B97F4A7C13
    i = 0
    while n - i >= 24:
        a = (a + int.from_bytes(k[i:i + 8], "little")) & M
        b = (b + int.from_bytes(k[i + 8:i + 16], "little")) & M
        c = (c + int.from_bytes(k[i + 16:i + 24], "little")) & M
        a, b, c = _mix(a, b, c)
        i += 24
    t = k[i:]
    c = (c + n) & M
    for j, byte in enumerate(t):
        if j < 8:
            a = (a + (byte << (8 * j))) & M
        elif j < 16:
            b = (b + (byte << (8 * (j - 8)))) & M
        else:
            c = (c + (byte << (8 * (j - 15)))) & M
    a, b, c = _mix(a, b, c)
    return c


DEFAULT_LANGUAGE = 0  # the crate's language mask for English / untagged assets


class Crate:
    """A .crate archive: 'YAOI' magic, u32 version, u64 count, then 48-byte entries
    (ext hash, name hash, offset, size, compressed size, language mask). Data is zlib, or raw when
    the compressed size is 0."""

    def __init__(self, path):
        self.path = Path(path)
        with open(self.path, "rb") as f:
            magic, ver, count = struct.unpack("<4sIQ", f.read(16))
            if magic != b"YAOI":
                raise ValueError(f"{path}: not a crate ({magic!r})")
            table = f.read(count * 48)
        self.entries = [struct.unpack_from("<QQQQQQ", table, i * 48) for i in range(count)]

    def read(self, entry) -> bytes:
        import zlib
        _, _, off, size, csize, _ = entry
        with open(self.path, "rb") as f:
            f.seek(off)
            if csize:
                return zlib.decompress(f.read(csize))
            return f.read(size)


def parse_strings(b: bytes) -> dict[int, str]:
    """A .strings file: header with entry count at 0x08 and table offset at 0x18, 32-byte entries
    (id hash, 0, text offset, flags), texts are NUL-terminated UTF-8."""
    count = struct.unpack_from("<Q", b, 0x08)[0]
    table = struct.unpack_from("<Q", b, 0x18)[0]
    out = {}
    for i in range(count):
        h, _, off, _ = struct.unpack_from("<QQQQ", b, table + i * 32)
        end = b.index(b"\0", off)
        out[h] = b[off:end].decode("utf-8", errors="replace")
    return out
