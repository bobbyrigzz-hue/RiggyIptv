"""Reads `dumpsys gfxinfo PKG framestats`: how long the app's own part of each picture took. Usage: … | frames.py NAME"""
import sys
head, ui, all_ = None, [], []
for l in sys.stdin:
    c = l.strip().split(",")
    if c[0] == "Flags": head = {n: i for i, n in enumerate(c)}
    elif head and len(c) >= 12 and c[0].isdigit():
        g = lambda n: int(c[head[n]])
        if g("HandleInputStart") > 0 and g("SyncQueued") > 0: ui.append((g("SyncQueued") - g("HandleInputStart")) / 1e6); all_.append((g("FrameCompleted") - g("HandleInputStart")) / 1e6)
if ui:
    ui.sort(); all_.sort(); n = len(ui)
    print(f"{sys.argv[1]:14} {n:4} pictures   the app's part: half under {ui[n//2]:.1f} ms, nine in ten under {ui[int(n*.9)]:.1f}, worst {ui[-1]:.1f}   with drawing: half under {all_[n//2]:.1f}, nine in ten under {all_[int(n*.9)]:.1f}")
else: print(sys.argv[1], "no pictures")
