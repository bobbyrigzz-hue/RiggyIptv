"""titles.py SRC_DIR OUT_DIR: the films' names on their posters, each in the lettering of its kind.
SRC_DIR holds p1.raw to p10.raw from "posters N 1000 1500"; the letters are open fonts from npm (@fontsource/…, unpacked in npm/)."""
import glob, os, sys, subprocess
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
here = os.path.dirname(os.path.abspath(__file__)); F = os.path.join(here, "fonts"); os.makedirs(F, exist_ok=True)
W = {'josefin-sans': 'latin-300-normal', 'playfair-display': 'latin-500-italic', 'oswald': 'latin-600-normal', 'cormorant-garamond': 'latin-500-italic', 'bebas-neue': 'latin-400-normal', 'michroma': 'latin-400-normal', 'cinzel': 'latin-500-normal', 'italiana': 'latin-400-normal', 'archivo-black': 'latin-400-normal', 'dm-serif-display': 'latin-400-normal', 'saira-extra-condensed': 'latin-300-normal'}
for k, w in W.items():
    p = os.path.join(F, k + ".ttf")
    if not os.path.exists(p):
        from fontTools.ttLib import TTFont
        f = TTFont(os.path.join(here, "npm", k, "package/files", f"{k}-{w}.woff2")); f.flavor = None; f.save(p)
def font(n, s): return ImageFont.truetype(os.path.join(F, n + ".ttf"), s)
def width(t, f, track): return sum(f.getlength(c) for c in t) + track * (len(t) - 1)
def line(d, t, f, cx, y, fill, track):
    x = cx - width(t, f, track) / 2
    for c in t: d.text((x, y), c, font=f, fill=fill, anchor="ls"); x += f.getlength(c) + track
def shade(im, frm, power, col=(0, 0, 0)):
    w, h = im.size; g = np.clip((np.arange(h) / h - frm) / (1 - frm), 0, 1) ** 1.2 * power; a = np.asarray(im, np.float32)
    a = a * (1 - g[:, None, None]) + np.array(col, np.float32) * g[:, None, None]; return Image.fromarray(a.astype(np.uint8))
def words(im, lines, glow=None):
    """lines: (text, font, size, baseline, fill, tracking)."""
    w, h = im.size; L = Image.new("RGBA", im.size, (0, 0, 0, 0)); d = ImageDraw.Draw(L)
    for t, f, s, y, fill, tr in lines:
        q = font(f, s)
        # Never wider than the picture allows.
        while width(t, q, tr) > w * .86: s -= 2; tr *= .98; q = font(f, s)
        line(d, t, q, w / 2, y, fill, tr)
    a = L.getchannel("A"); sh = Image.new("RGBA", im.size, (0, 0, 0, 255)); sh.putalpha(a.filter(ImageFilter.GaussianBlur(16)).point(lambda v: int(v * .62)))
    out = im.convert("RGBA"); out.alpha_composite(sh)
    if glow: g = Image.new("RGBA", im.size, glow + (255,)); g.putalpha(a.filter(ImageFilter.GaussianBlur(22)).point(lambda v: int(v * .55))); out.alpha_composite(g)
    out.alpha_composite(L); return out.convert("RGB")
CREDIT = "saira-extra-condensed"
def credits(names, y=1428, col=(255, 255, 255, 118)): return [(names[0], CREDIT, 27, y, col, 2.2), (names[1], CREDIT, 27, y + 32, col, 2.2)]
P = {
 1: ("movie-1", .66, .62, (2, 6, 12), lambda i: words(i, [("THE LAST", "josefin-sans", 118, 1266, (240, 247, 255, 255), 34), ("SIGNAL", "josefin-sans", 176, 1398, (240, 247, 255, 255), 44)] + credits(("A LENA HART FILM   AVA MORGAN   DANIEL REYES", "PRIYA SHAH   TOM ELLERY"), 1446))),
 2: ("movie-2", .70, .55, (6, 3, 14), lambda i: words(i, [("Midnight", "playfair-display", 176, 1262, (247, 240, 255, 255), 0), ("Harbour", "playfair-display", 176, 1404, (247, 240, 255, 255), 0)] + credits(("NOAH LINDQVIST   INES CARVALHO   OMAR HADDAD", ""), 1462))),
 3: ("movie-3", .62, .70, (8, 3, 1), lambda i: words(i, [("ORBIT RUN", "oswald", 214, 1352, (255, 246, 232, 255), 8)] + credits(("MARA VOSS   ELIAS GRANT   SUN-HEE PARK", "DIRECTED BY T. OKONKWO"), 1420))),
 4: ("movie-4", .72, .50, (14, 3, 12), lambda i: words(i, [("Paper", "cormorant-garamond", 214, 1240, (255, 240, 226, 255), -2), ("Lanterns", "cormorant-garamond", 214, 1396, (255, 240, 226, 255), -2)] + credits(("MEI TANAKA   JONAS WELL", ""), 1458))),
 5: ("movie-5", .70, .66, (1, 8, 9), lambda i: words(i, [("NORTHBOUND", "bebas-neue", 236, 1376, (236, 255, 246, 255), 10)] + credits(("SAGA NILSEN   PETER CROFT   ANYA BELL", "MUSIC BY R. HOLT"), 1432))),
 6: ("movie-6", .66, .66, (1, 7, 12), lambda i: words(i, [("GLASS", "michroma", 132, 1254, (232, 250, 255, 255), 30), ("CITY", "michroma", 132, 1396, (232, 250, 255, 255), 58)] + credits(("LENNOX ADE   CLARA VOIGT   HUGO MARSH", ""), 1458), glow=(30, 150, 180))),
 7: ("movie-7", .74, .30, (6, 4, 3), lambda i: words(i, [("ECHO", "cinzel", 176, 1262, (255, 232, 186, 255), 34), ("VALLEY", "cinzel", 138, 1398, (255, 232, 186, 255), 30)] + credits(("IRIS BLAKE   WILL SUTTER   ROSA DIAZ", ""), 1460, (255, 226, 176, 130)))),
 8: ("movie-8", .74, .42, (10, 22, 34), lambda i: words(i, [("Silent Tide", "italiana", 186, 1342, (246, 250, 253, 255), 4)] + credits(("A FILM BY J. AVERY   MAYA BROOKS   LEO GRANT", ""), 1410, (246, 250, 253, 140)))),
 9: ("series-1", .72, .40, (6, 2, 3), None),
 10: ("series-2", .66, .55, (2, 9, 14), lambda i: words(i, [("Harbour", "dm-serif-display", 190, 1262, (255, 241, 220, 255), 0), ("Lights", "dm-serif-display", 190, 1412, (255, 241, 220, 255), 0)])),
}
def lost(im):
    """The name breaks up as the picture does."""
    w, h = im.size; f = font("archivo-black", 200); m = Image.new("L", im.size, 0); d = ImageDraw.Draw(m); line(d, "SIGNAL", f, w / 2, 1260, 255, -4); line(d, "LOST", f, w / 2, 1430, 255, -4)
    a = np.asarray(m).copy(); src = a.copy()
    for y0, y1, dx in ((1136, 1144, 20), (1190, 1200, -34), (1238, 1244, 14), (1312, 1320, -22), (1376, 1386, 38), (1412, 1418, -14)): a[y0:y1] = np.roll(src[y0:y1], dx, 1)
    o = np.asarray(im, np.float32).copy(); sh = np.asarray(Image.fromarray(a).filter(ImageFilter.GaussianBlur(18)), np.float32)[..., None] / 255; o *= 1 - .5 * sh
    for c, dx in ((0, 5), (1, 0), (2, -5)): k = np.roll(a, dx, 1).astype(np.float32) / 255; o[..., c] = o[..., c] * (1 - k) + (250, 232, 228)[c] * k
    return Image.fromarray(np.clip(o, 0, 255).astype(np.uint8))
if __name__ == "__main__":
    src, out = sys.argv[1:3]; os.makedirs(out, exist_ok=True); only = [int(x) for x in sys.argv[3:]]
    for i, (n, frm, power, col, f) in P.items():
        if only and i not in only: continue
        im = Image.frombytes("RGB", (1000, 1500), open(f"{src}/p{i}.raw", "rb").read()); im = shade(im, frm, power, col); im = f(im) if f else lost(im)
        im.resize((500, 750), Image.LANCZOS).save(f"{out}/{n}.png"); print(n)
