"""Makes the finished film of one object from its graded steps (a closed loop). film2.py NAME DIR STEPS OUT
Each step is averaged with its neighbours (moved into place) to take out the flicker of the render, and
two pictures are made between every two steps, for 60 a second."""
import cv2,numpy as np,sys,subprocess,os
n,D,N,O=sys.argv[1],sys.argv[2],int(sys.argv[3]),sys.argv[4]; K=3; FPS=60; SZ=int(sys.argv[5]) if len(sys.argv)>5 else 0
os.makedirs(O,exist_ok=True); cv2.setNumThreads(0)
rd=lambda i: cv2.imread(f'{D}/{n}-{i%N:03d}.png',cv2.IMREAD_UNCHANGED)[...,:3].astype(np.float32)
a0=rd(0); h,w=a0.shape[:2]; SZ=SZ or w; yy,xx=np.mgrid[0:h,0:w].astype(np.float32); cl=cv2.createCLAHE(3,(8,8))
gray=lambda a: cl.apply(cv2.cvtColor((a/257).astype(np.uint8),cv2.COLOR_BGR2GRAY))
dis=cv2.DISOpticalFlow_create(cv2.DISOPTICAL_FLOW_PRESET_MEDIUM); dis.setFinestScale(1)
def flow(a,b): return cv2.GaussianBlur(dis.calc(a,b,None),(0,0),3)
def warp(im,f): return cv2.remap(im,xx+f[...,0],yy+f[...,1],cv2.INTER_CUBIC,borderMode=cv2.BORDER_REPLICATE)
def clean(i):
    a=rd(i); g=gray(a); s=a*2; k=2.0
    for j in (i-1,i+1):
        b=rd(j); s+=warp(b,flow(g,gray(b))); k+=1
    s/=k; d=np.abs(s-a).max(2)/257; d=cv2.GaussianBlur(d,(0,0),1.5); m=np.clip((d-7)/12,0,1)[...,None]      # where they don't match, keep the original
    return np.clip(s*(1-m)+a*m,0,65535)
# Ten bits a colour, so the dark parts have no steps, and one key picture for the whole loop, so nothing pulses.
P=subprocess.Popen(['ffmpeg','-y','-loglevel','error','-f','rawvideo','-pix_fmt','bgr48le','-s',f'{SZ}x{SZ}','-r',str(FPS),'-i','-','-an','-c:v','libx265','-preset','slow','-profile:v','main10','-crf',os.environ.get('CRF','18'),
  '-x265-params',f'log-level=error:keyint={N*K}:min-keyint={N*K}:scenecut=0:open-gop=0:bframes=3:aq-mode=3:aq-strength=1.0:deblock=-1,-1:rc-lookahead=40','-tag:v','hvc1','-vf','scale=out_color_matrix=bt709:flags=lanczos+accurate_rnd:sws_dither=ed,format=yuv420p10le',
  '-color_primaries','bt709','-color_trc','bt709','-colorspace','bt709','-movflags','+faststart',f'{O}/{n}.mp4'],stdin=subprocess.PIPE)
cur=clean(0); first=cur; mv=[]
for i in range(N):
    nx=first if i==N-1 else clean(i+1); g0,g1=gray(cur),gray(nx); f,b=flow(g0,g1),flow(g1,g0); mv.append(np.percentile(np.hypot(f[...,0],f[...,1]),99))
    for k in range(K):
        a=k/K
        if k==0: o=cur
        else:
            x=warp(cur,-(1-a)*a*f+a*a*b); y=warp(nx,(1-a)*(1-a)*f-a*(1-a)*b); o=x*(1-a)+y*a
        o=np.clip(o,0,65535).astype(np.uint16)
        if SZ!=w: o=cv2.resize(o,(SZ,SZ),interpolation=cv2.INTER_AREA)
        if i==0 and k==0: cv2.imwrite(f'{O}/{n}.jpg',(o/257).round().astype(np.uint8),[cv2.IMWRITE_JPEG_QUALITY,91])
        P.stdin.write(o.tobytes())
    cur=nx
P.stdin.close(); P.wait(); print(n,'steps move up to %.1f px'%max(mv),os.path.getsize(f'{O}/{n}.mp4')//1000,'KB')
