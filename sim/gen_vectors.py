#!/usr/bin/env python3
"""Generuje wektory testowe dla tb_student_block (SHAKE128/256 przez hashlib).

Format pliku vectors.hex (po jednej liczbie hex 32-bit na linie):
  liczba_testow
  dla kazdego testu: N_in, N_in probek wejscia, N_out, N_out probek wyniku
"""
import hashlib, random, sys

def frame(msg: bytes, L: int, shake128: bool):
    odd = len(msg) % 2
    hdr = [L, (1 if shake128 else 0) | (odd << 1), 0, 0]
    m = msg + (b"\x00" if odd else b"")
    samples = hdr + [m[i] | (m[i + 1] << 8) for i in range(0, len(m), 2)]
    h = (hashlib.shake_128 if shake128 else hashlib.shake_256)(msg).digest(8 * L)
    out = [h[i] | (h[i + 1] << 8) for i in range(0, len(h), 2)]
    return samples, out

random.seed(1)
tests = []
for shake128 in (True, False):
    rate = 168 if shake128 else 136
    lens = sorted(set([0, 1, 2, 3, 7, 8, 9, 15, 16, 17, 100,
                       rate - 9, rate - 8, rate - 7, rate - 2, rate - 1, rate, rate + 1, rate + 8,
                       2 * rate - 1, 2 * rate, 2 * rate + 3, 1000, 2000]))
    for n in lens:
        L = random.choice([1, 2, 4, 16, 17, 21, 22, 43])
        tests.append(frame(bytes(random.randrange(256) for _ in range(n)), L, shake128))
# maksymalne wyjscie miesci sie w BRAM_OUT: 1024 slowa = 4096 probek
tests.append(frame(b"abc", 1024, False))
tests.append(frame(b"", 4, True))

with open(sys.argv[1] if len(sys.argv) > 1 else "vectors.hex", "w") as f:
    f.write(f"{len(tests):08x}\n")
    for i, o in tests:
        f.write(f"{len(i):08x}\n" + "".join(f"{x:08x}\n" for x in i))
        f.write(f"{len(o):08x}\n" + "".join(f"{x:08x}\n" for x in o))
print(f"{len(tests)} testow")
