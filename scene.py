"""The moving picture on the television: a drive past red hills at dusk, 180 frames that loop."""
import cairocffi as cairo, math, os, random
W,H,N=768,480,180; os.makedirs('scene',exist_ok=True)
def wave(x,seed,parts):
    r=random.Random(seed); return sum(a*math.sin(2*math.pi*(k*x)+r.uniform(0,6.28)) for k,a in parts)
def ridge(c,off,base,seed,parts,col,step=3):
    c.move_to(0,H)
    for px in range(0,W+step,step): c.line_to(px,H*(base+wave(px/W+off,seed,parts)))
    c.line_to(W,H); c.close_path(); c.set_source_rgb(*col); c.fill()
rt=random.Random(3); trees=[(rt.random(),rt.uniform(.10,.22),rt.uniform(.028,.05)) for _ in range(15)]
for n in range(N):
    p=n/N; im=cairo.ImageSurface(cairo.FORMAT_RGB24,W,H); c=cairo.Context(im)
    g=cairo.LinearGradient(0,0,0,H*.74)
    for o,col in ((0,(.16,.012,.035)),(.34,(.48,.03,.05)),(.62,(.86,.16,.07)),(.84,(1,.46,.16)),(1,(1,.70,.34))): g.add_color_stop_rgb(o,*col)
    c.set_source(g); c.paint()
    sx,sy,r=W*.63,H*.47,H*.135
    for k,(q,a) in enumerate(((3.4,.10),(2.3,.14),(1.6,.18))):
        h=cairo.RadialGradient(sx,sy,r*.6,sx,sy,r*q); h.add_color_stop_rgba(0,1,.62,.30,a*2.2); h.add_color_stop_rgba(1,1,.5,.2,0); c.set_source(h); c.paint()
    c.arc(sx,sy,r,0,7); c.set_source_rgb(1,.90,.72); c.fill()
    # thin clouds that go round once
    for k,(y,l,sp,al) in enumerate(((.19,.34,1,.30),(.27,.22,1,.24),(.36,.42,1,.26),(.44,.26,1,.18))):
        for w in (-1,0,1):
            x=((k*.37-p*sp)%1+w)*W*1.0; cg=cairo.LinearGradient(x,0,x+l*W,0); cg.add_color_stop_rgba(0,1,.55,.35,0); cg.add_color_stop_rgba(.5,1,.60,.38,al); cg.add_color_stop_rgba(1,1,.55,.35,0)
            c.set_source(cg); c.rectangle(x,H*y,l*W,H*.012); c.fill()
    ridge(c,0,.63,1,((1,.045),(2,.030),(5,.012),(9,.006)),(.72,.13,.08))
    ridge(c,p,.70,2,((1,.050),(3,.022),(7,.008)),(.50,.055,.065))
    ridge(c,p,.79,5,((1,.035),(2,.028),(5,.010)),(.29,.025,.050))
    # pines by the road
    c.set_source_rgb(.105,.010,.024)
    for x0,h,w in trees:
        for k in (-1,0,1):
            x=((x0-2*p)%1+k)*W*1.12-W*.06; yb=H*(.93+.012*math.sin(x0*40))
            for t in range(4):
                y=yb-h*H*(t/4.6); ww=w*W*(1-t/4.6)*.62; c.move_to(x-ww,y); c.line_to(x+ww,y); c.line_to(x,y-h*H*.42); c.close_path(); c.fill()
    c.rectangle(0,H*.915,W,H); c.fill()
    im.write_to_png(f'scene/{n:03d}.png')
