#!/usr/bin/env python3
"""Makes a channel as it really arrives out of a tidy one: remux.py IN.ts OUT.ts [late=SECONDS] [lost=FROM-TO] [length=SECONDS]
late: the sound of a picture comes so much later in the stream than the picture. lost: that part went missing on its way."""
import sys
TS = 188
data = open(sys.argv[1], "rb").read(); opts = dict(a.split("=") for a in sys.argv[3:])
packets = [data[i:i + TS] for i in range(0, len(data) - TS + 1, TS)]
pid = lambda p: (p[1] & 31) << 8 | p[2]
body = lambda p: p[4 + (p[4] + 1 if p[3] & 32 else 0):]
def table(want):
    for p in packets:
        if pid(p) == want and p[1] & 64: b = body(p); return b[1 + b[0]:]
pat = table(0); pmt = (pat[10] & 31) << 8 | pat[11]; t = table(pmt)
end = 3 + ((t[1] & 15) << 8 | t[2]) - 4; i = 12 + ((t[10] & 15) << 8 | t[11]); sound = None
while i < end:
    if t[i] in (3, 4, 15, 17, 0x81, 0x87, 6): sound = (t[i + 1] & 31) << 8 | t[i + 2]
    i += 5 + ((t[i + 3] & 15) << 8 | t[i + 4])
# When each packet is sent, by the clock in the stream.
clock, marks = 0.0, []
for n, p in enumerate(packets):
    if p[3] & 32 and p[4] >= 7 and p[5] & 16: marks.append((n, (p[6] << 25 | p[7] << 17 | p[8] << 9 | p[9] << 1 | p[10] >> 7) / 90000))
first = marks[0][1]; at = []; m = 0
for n in range(len(packets)):
    while m + 2 < len(marks) and n >= marks[m + 1][0]: m += 1
    (a, x), (b, y) = marks[m], marks[m + 1]; at.append(x + (y - x) * (n - a) / (b - a) - first)
late = float(opts.get("late", 0)); lost = [float(x) for x in opts.get("lost", "1e9-1e9").split("-")] if "lost" in opts else [1e9, 1e9]; length = float(opts.get("length", 1e9))
out = sorted((at[n] + (late if pid(p) == sound else 0), n) for n, p in enumerate(packets) if at[n] < length)
out = [packets[n] for when, n in out if not lost[0] <= when < lost[1]]
open(sys.argv[2], "wb").write(b"".join(out))
print(sys.argv[2], "sound", sound, len(packets), "->", len(out), "packets")
