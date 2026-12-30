# Packs the sculpted people of Steal Drive Repeat (shapes.bin) for this game: python3 tools/people.py in/shapes.bin out/people.bin
# For each of two levels of detail: counts, where each part (shirt, legs, skin...) starts, corners of 24 bytes, triangles.
import struct, json, sys
from array import array
b = open(sys.argv[1], 'rb').read(); n = struct.unpack('<I', b[:4])[0]; head = json.loads(b[4:4 + n]); o = 4 + n + (4 - n % 4) % 4; S = {}
for name, l in head:
    s = {}
    for (k, t), c in zip([('p', 'f'), ('n', 'b'), ('b', 'B'), ('w', 'B'), ('k', 'B'), ('i', 'I')], l): a = array(t); size = c * a.itemsize; a.frombytes(b[o:o + size]); s[k] = a; o += (size + 3) // 4 * 4
    S[name] = s
out = bytearray(); KEEP = {0, 1, 2, 3, 4, 6, 7, 8, 9, 10, 11, 13}
for name in ['body0', 'body1']:
    s = S[name]; parts = [[] for _ in range(14)]; I = s['i']; K = s['k']
    for t in range(0, len(I), 3):
        if K[I[t]] in KEEP: parts[K[I[t]]].extend(I[t:t + 3])
    used = sorted({v for p in parts for v in p}); at = {v: i for i, v in enumerate(used)}; start = 0; out += struct.pack('<2I', len(used), sum(map(len, parts)))
    for p in parts: out += struct.pack('<2I', start, len(p)); start += len(p)
    for v in used: out += struct.pack('<3f4b4B4B', *s['p'][v * 3:v * 3 + 3], *s['n'][v * 3:v * 3 + 3], K[v], *s['b'][v * 4:v * 4 + 4], *s['w'][v * 4:v * 4 + 4])
    for p in parts: out += struct.pack(f'<{len(p)}I', *[at[v] for v in p])
    print(name, len(used), 'corners', start // 3, 'triangles')
open(sys.argv[2], 'wb').write(out)
