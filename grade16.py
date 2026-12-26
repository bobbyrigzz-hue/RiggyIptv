"""Film grade for the rendered pictures: halation, bloom, split tone, sharpening, vignette and grain. grade.py IN OUT [size] [quality]"""
import cv2,numpy as np,sys,os,glob
I,O=sys.argv[1:3]; SZ=int(sys.argv[3]) if len(sys.argv)>3 else 0; Q=int(sys.argv[4]) if len(sys.argv)>4 else 86
os.makedirs(O,exist_ok=True)
def ss(a,b,x): x=np.clip((x-a)/(b-a),0,1); return x*x*(3-2*x)
for f in sorted(glob.glob(I+'/*.png')):
    im=cv2.imread(f,cv2.IMREAD_UNCHANGED)[...,:3].astype(np.float32)/65535; h,w=im.shape[:2]; k=w/900
    s=cv2.resize(im,(w//4,h//4),interpolation=cv2.INTER_AREA); L=s.max(2,keepdims=True); hi=s*ss(.55,1,L)
    def up(x): return cv2.resize(x,(w,h),interpolation=cv2.INTER_CUBIC)
    bloom=up(cv2.GaussianBlur(hi,(0,0),4*k)*.28+cv2.GaussianBlur(hi,(0,0),16*k)*.40)
    hal=up(cv2.GaussianBlur(hi.max(2),(0,0),7*k))[...,None]*np.array([.03,.05,.42],np.float32)
    sharp=im+.55*(im-cv2.GaussianBlur(im,(0,0),1.1*k))+.18*(im-cv2.GaussianBlur(im,(0,0),9*k))
    x=np.clip(sharp,0,1); x=1-(1-x)*(1-np.clip(bloom,0,1))*(1-np.clip(hal,0,1))
    l=(x@np.array([.0722,.7152,.2126],np.float32))[...,None]
    x=x+(1-ss(0,.35,l))*l*np.array([.16,.02,-.10],np.float32)+ss(.35,.95,l)*np.array([-.045,.004,.03],np.float32)      # cool shadows, warm lights (BGR)
    x=l+(x-l)*1.06; x=np.clip(x,0,1); x=x*x*(3-2*x)*.35+x*.65                                     # gentle S curve
    yy,xx=np.mgrid[0:h,0:w].astype(np.float32); r=np.hypot((xx/w-.5)*1.05,(yy/h-.46)); x=x*(1-.42*ss(.38,.78,r))[...,None]
    x=x*(1-.62*ss(.60,.92,yy/h)*(1-.5*ss(.45,.9,xx/w)))[...,None]                                  # quiet where the words go
    g=np.random.default_rng(abs(hash(os.path.basename(f)))%9999).normal(0,0,(h,w,1)).astype(np.float32); x=x+cv2.GaussianBlur(g,(0,0),.7)[...,None]*(1-.6*l)*1.4
    o=(np.clip(x,0,1)*65535+.5).astype(np.uint16)
    if SZ and SZ!=w: o=cv2.resize(o,(SZ,SZ),interpolation=cv2.INTER_AREA)
    cv2.imwrite(f"{O}/{os.path.basename(f)[:-4]}.png",o)
