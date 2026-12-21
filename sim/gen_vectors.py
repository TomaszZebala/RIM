#!/usr/bin/env python3
"""Generuje wektory testowe SHAKE128/SHAKE256 (hashlib) dla tb_keccak i tb_system.

Ramka wejsciowa = naglowek 64-bit (L w bitach 15-0, M w bicie 16) + wiadomosc,
bajty little-endian, pakowane w slowa 64-bit.

Format vectors.hex (jedna liczba hex 64-bit na linie):
  liczba_testow
  dla kazdego testu: bajty_wejscia, slowa_wejscia, slowa wejscia...,
                     slowa_wyniku, slowa wyniku...
"""
import hashlib, random, sys

def words(b: bytes):
    b = b + bytes(-len(b) % 8)
    return [int.from_bytes(b[i:i + 8], "little") for i in range(0, len(b), 8)]

def frame(msg: bytes, L: int, shake128: bool):
    hdr = (L | (int(shake128) << 16)).to_bytes(8, "little")
    out = (hashlib.shake_128 if shake128 else hashlib.shake_256)(msg).digest(8 * L)
    return len(hdr) + len(msg), words(hdr + msg), words(out)

random.seed(1)
tests = []
for shake128 in (True, False):
    rate = 168 if shake128 else 136
    lens = sorted(set([0, 1, 2, 3, 7, 8, 9, 15, 16, 17, 100,
                       rate - 9, rate - 8, rate - 7, rate - 2, rate - 1, rate, rate + 1, rate + 8,
                       2 * rate - 1, 2 * rate, 2 * rate + 3, 1000, 2000, 8184]))
    for n in lens:
        L = random.choice([1, 2, 4, 16, 17, 21, 22, 43])
        tests.append(frame(bytes(random.randrange(256) for _ in range(n)), L, shake128))
# maksymalny wynik miesci sie w BRAM_OUT: 1024 slowa 64-bit
tests.append(frame(b"abc", 1024, False))
tests.append(frame(b"", 4, True))

with open(sys.argv[1] if len(sys.argv) > 1 else "vectors.hex", "w") as f:
    f.write(f"{len(tests):016x}\n")
    for nb, i, o in tests:
        f.write(f"{nb:016x}\n{len(i):016x}\n" + "".join(f"{x:016x}\n" for x in i))
        f.write(f"{len(o):016x}\n" + "".join(f"{x:016x}\n" for x in o))
print(f"{len(tests)} testow")
