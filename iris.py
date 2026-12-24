import bpy,sys,math,random
from math import pi,sin,cos,radians as R
from mathutils import Vector
SZ,SP,A0,A1,STEP=[int(x) for x in sys.argv[1:6]]; W=H=SZ
bpy.ops.wm.read_factory_settings(use_empty=True); S=bpy.context.scene; C=bpy.context; random.seed(4)
def mat(n,col,metal=0,rough=.4,aniso=0,emit=None,es=0,trans=0,coat=0,ior=1.5,noise=0,nscale=40,stretch=(1,1,1)):
    m=bpy.data.materials.new(n); m.use_nodes=True; t=m.node_tree; b=t.nodes.get('Principled BSDF') or t.nodes.new('ShaderNodeBsdfPrincipled')
    o=[x for x in t.nodes if x.type=='OUTPUT_MATERIAL']; o=o[0] if o else t.nodes.new('ShaderNodeOutputMaterial'); t.links.new(b.outputs[0],o.inputs[0])
    def s(k,v):
        if k in b.inputs: b.inputs[k].default_value=v
    s('Base Color',(*col,1)); s('Metallic',metal); s('Roughness',rough); s('Anisotropic',aniso); s('Transmission Weight',trans); s('Coat Weight',coat); s('IOR',ior); s('Coat Roughness',.05)
    if emit: s('Emission Color',(*emit,1)); s('Emission Strength',es)
    if noise:
        tc=t.nodes.new('ShaderNodeTexCoord'); mp=t.nodes.new('ShaderNodeMapping'); mp.inputs['Scale'].default_value=stretch; nt=t.nodes.new('ShaderNodeTexNoise'); nt.inputs['Scale'].default_value=nscale; nt.inputs['Detail'].default_value=8
        bp=t.nodes.new('ShaderNodeBump'); bp.inputs['Strength'].default_value=noise; bp.inputs['Distance'].default_value=.02
        mr=t.nodes.new('ShaderNodeMapRange'); mr.inputs['To Min'].default_value=max(.03,rough-.12); mr.inputs['To Max'].default_value=rough+.14
        t.links.new(tc.outputs['Object'],mp.inputs[0]); t.links.new(mp.outputs[0],nt.inputs['Vector']); t.links.new(nt.outputs[0],bp.inputs['Height']); t.links.new(bp.outputs[0],b.inputs['Normal']); t.links.new(nt.outputs[0],mr.inputs[0]); t.links.new(mr.outputs[0],b.inputs['Roughness'])
    return m
def fin(o,m,bev=0,seg=4,smooth=True):
    o.data.materials.clear(); o.data.materials.append(m)
    if bev: x=o.modifiers.new('b','BEVEL'); x.width=bev; x.segments=seg; x.limit_method='ANGLE'; x.angle_limit=R(35)
    if smooth:
        for p in o.data.polygons: p.use_smooth=True
        if bev: o.modifiers.new('w','WEIGHTED_NORMAL')
    return o
def lathe(pts,m,n=192,name='l',par=None):
    """profile (r,z) round the z axis"""
    v=[];f=[];k=len(pts)
    for i in range(n):
        a=2*pi*i/n
        for r,z in pts: v.append((r*cos(a),r*sin(a),z))
    for i in range(n):
        for j in range(k-1):
            a=i*k+j;b=((i+1)%n)*k+j; f.append((a,b,b+1,a+1))
    me=bpy.data.meshes.new(name); me.from_pydata(v,[],f); me.update(); o=bpy.data.objects.new(name,me); S.collection.objects.link(o); o.data.materials.append(m)
    for p in me.polygons: p.use_smooth=True
    me.set_sharp_from_angle(angle=R(28)) if hasattr(me,'set_sharp_from_angle') else None
    if par:o.parent=par
    return o
def box(l,s,m,bev=.03,rot=(0,0,0),par=None):
    bpy.ops.mesh.primitive_cube_add(size=1,location=l,rotation=rot); o=C.object; o.scale=s; bpy.ops.object.transform_apply(location=False,rotation=False,scale=True); fin(o,m,bev); 
    if par:o.parent=par
    return o
def area(l,to,sz,e,col,sy=None):
    d=bpy.data.lights.new('a','AREA'); d.energy=e; d.color=col; d.size=sz; 
    if sy: d.shape='RECTANGLE'; d.size_y=sy
    o=bpy.data.objects.new('a',d); S.collection.objects.link(o); o.location=l; o.rotation_euler=(Vector(to)-Vector(l)).to_track_quat('-Z','Y').to_euler(); return o
def cam(l,to,lens,f=None,fs=2.8):
    d=bpy.data.cameras.new('c'); d.lens=lens; o=bpy.data.objects.new('c',d); S.collection.objects.link(o); o.location=l; o.rotation_euler=(Vector(to)-Vector(l)).to_track_quat('-Z','Y').to_euler(); S.camera=o
    if f is not None: d.dof.use_dof=True; d.dof.focus_distance=(Vector(f)-Vector(l)).length; d.dof.aperture_fstop=fs
def empty(l=(0,0,0),r=(0,0,0)):
    o=bpy.data.objects.new('e',None); S.collection.objects.link(o); o.location=l; o.rotation_euler=r; return o
RED=(1,.045,.06); WARM=(1,.72,.48); COOL=(.72,.82,1)
black=mat('black',(.012,.011,.012),0,.38,noise=.12,nscale=300); steel=mat('steel',(.62,.60,.59),1,.26,aniso=.6,noise=.05,nscale=6,stretch=(1,1,60)); dark=mat('dark',(.10,.095,.10),1,.30,aniso=.5,noise=.05,nscale=8,stretch=(1,1,50)); chrome=mat('chrome',(.85,.84,.83),1,.08); redm=mat('red',(.55,.008,.02),.55,.22,coat=1)
floor=mat('floor',(.005,.0045,.005),0,.27)
def ground(z=0): bpy.ops.mesh.primitive_plane_add(size=80,location=(0,0,z)); C.object.data.materials.append(floor)
w=bpy.data.worlds.new('w'); S.world=w; w.use_nodes=True; bg=w.node_tree.nodes.get('Background') or w.node_tree.nodes.new('ShaderNodeBackground'); 
wo=[x for x in w.node_tree.nodes if x.type=='OUTPUT_WORLD']; wo=wo[0] if wo else w.node_tree.nodes.new('ShaderNodeOutputWorld'); w.node_tree.links.new(bg.outputs[0],wo.inputs[0]); bg.inputs[0].default_value=(.004,.003,.004,1)
import bmesh
from svgpathtools import parse_path
bpy.data.objects
bg.inputs[0].default_value=(.0012,.0010,.0012,1)
e=empty((0,0,0),(R(90),0,0))          # local z looks at the camera
def ring(r0,r1,z0,z1,m,b=.012,par=e): return lathe([(r0,z0+b),(r0+b,z0),(r1-b,z0),(r1,z0+b),(r1,z1-b),(r1-b,z1),(r0+b,z1),(r0,z1-b),(r0,z0+b)],m,n=240,par=par)
def turned(n,col,rough,scale=110,st=.2,coat=0):
    m=mat(n,col,1,rough,coat=coat);t=m.node_tree;b=t.nodes['Principled BSDF'];tc=t.nodes.new('ShaderNodeTexCoord');vm=t.nodes.new('ShaderNodeVectorMath');vm.operation='LENGTH';t.links.new(tc.outputs['Object'],vm.inputs[0]);nt=t.nodes.new('ShaderNodeTexNoise');nt.noise_dimensions='1D';nt.inputs['Scale'].default_value=scale;nt.inputs['Detail'].default_value=6;t.links.new(vm.outputs['Value'],nt.inputs['W']);bp=t.nodes.new('ShaderNodeBump');bp.inputs['Strength'].default_value=st;bp.inputs['Distance'].default_value=.006;t.links.new(nt.outputs[0],bp.inputs['Height']);t.links.new(bp.outputs[0],b.inputs['Normal']);return m
gun=turned('gun',(.115,.108,.112),.27); silver=turned('silver',(.60,.58,.565),.22); deep=turned('deep',(.045,.042,.045),.34)
# ---- fixed bezel
ring(2.02,2.34,-.34,.10,gun,.03); lathe([(1.70,.02),(2.02,.10),(2.02,.0)],deep,n=240,par=e); ring(1.655,1.70,-.2,.045,chrome,.01); ring(2.34,2.40,-.30,.02,silver,.012)
# turning knurled ring outside
kn=empty();kn.parent=e; ring(2.42,2.56,-.40,-.02,deep,.02,kn)
for i in range(150):
    a=2*pi*i/150; box((2.565*cos(a),2.565*sin(a),-.21),(.05,.054,.34),deep,.008,(0,0,a),kn)
# second ring with screws, turning the other way
sr=empty();sr.parent=e
for i in range(9):
    a=2*pi*(i+.5)/9; o=lathe([(0,.125),(.038,.125),(.046,.115),(.046,.09)],chrome,n=32,par=sr); o.location=(2.25*cos(a),2.25*sin(a),0); q=box((2.25*cos(a),2.25*sin(a),.126),(.075,.010,.006),black,.001,(0,0,a*3+i),sr)
# ---- 100 markers
mk=mat('mk',(.16,.15,.15),1,.3);t=mk.node_tree;b=t.nodes['Principled BSDF'];oi=t.nodes.new('ShaderNodeObjectInfo')
sep=t.nodes.new('ShaderNodeSeparateColor');t.links.new(oi.outputs['Color'],sep.inputs[0]); mu=t.nodes.new('ShaderNodeMath');mu.operation='MULTIPLY';mu.inputs[1].default_value=11;t.links.new(oi.outputs['Alpha'],mu.inputs[0]);t.links.new(oi.outputs['Color'],b.inputs['Emission Color']);t.links.new(mu.outputs[0],b.inputs['Emission Strength'])
M=[]
for i in range(100):
    a=pi/2-2*pi*(i+.5)/100; big=i%10==9; l=.20 if big else .125; r=1.955-l/2
    z=.02+(r-1.70)/.32*.08+.012; o=box((r*cos(a),r*sin(a),z),(l,.040 if big else .030,.018),mk,.006,(0,0,a),e); o.rotation_euler=(0,-math.atan(.25),0); 
    # tilt with the slope, then turn round the dial
    from mathutils import Matrix
    o.matrix_parent_inverse=Matrix(); o.rotation_euler=(Matrix.Rotation(a,3,'Z')@Matrix.Rotation(-math.atan(.25),3,'Y')).to_euler(); M.append(o)
# ---- iris blades, rebuilt for every frame
NB=11; RC=1.66; bladem=[]
for i in range(NB): bladem.append(mat('b%d'%i,(.17,.16,.165),1,.25+.015*(i%3),aniso=.65,noise=.03,nscale=5,stretch=(1,40,1),coat=.25))
B=[]
for i in range(NB):
    me=bpy.data.meshes.new('b'); o=bpy.data.objects.new('b',me); S.collection.objects.link(o); o.parent=e; me.materials.append(bladem[i]); B.append(o); x=o.modifiers.new('s','SOLIDIFY'); x.thickness=.010; x.offset=0; x=o.modifiers.new('v','BEVEL'); x.width=.004; x.segments=2; x.limit_method='ANGLE'
def blades(op):
    d=1.60*op; tw=op*1.15
    for i,o in enumerate(B):
        me=o.data; me.clear_geometry(); n=60; v=[];xs=[]
        for j in range(n+1):
            x=-RC+2*RC*j/n; rim=math.sqrt(max(RC*RC-x*x,0)); ed=d-x*x/(2*2.4)*(.35+.65*min(1,op*3)); lo=max(ed,-rim)
            if rim-lo<.004: continue
            xs.append((x,lo,rim))
        k=6
        for x,lo,hi in xs:
            for q in range(k+1): y=lo+(hi-lo)*q/k; v.append((x,y,-.10+.062*x-.02*y))
        f=[(a*(k+1)+q,(a+1)*(k+1)+q,(a+1)*(k+1)+q+1,a*(k+1)+q+1) for a in range(len(xs)-1) for q in range(k)]
        me.from_pydata(v,[],f); me.update(); me.materials.append(bladem[i]) if not me.materials else None
        o.rotation_euler=(0,0,2*pi*i/NB+tw)
# ---- red chamber behind, stepped
hot=mat('hot',(0,0,0),0,.5,emit=(1,.012,.026),es=1); HOT=hot.node_tree.nodes['Principled BSDF'].inputs['Emission Strength']
t=hot.node_tree;tc=t.nodes.new('ShaderNodeTexCoord');vm=t.nodes.new('ShaderNodeVectorMath');vm.operation='LENGTH';t.links.new(tc.outputs['Object'],vm.inputs[0]);rp=t.nodes.new('ShaderNodeMapRange');rp.inputs['From Min'].default_value=0;rp.inputs['From Max'].default_value=1.9;rp.inputs['To Min'].default_value=1;rp.inputs['To Max'].default_value=.03;t.links.new(vm.outputs['Value'],rp.inputs[0]);mm=t.nodes.new('ShaderNodeMath');mm.operation='MULTIPLY';mm.inputs[1].default_value=1;t.links.new(rp.outputs[0],mm.inputs[0]);t.links.new(mm.outputs[0],HOT);HV=mm.inputs[1]
dk=lathe([(0,0),(2.0,0)],hot,n=96,par=e); dk.location=(0,0,-2.7)
pr=[]
for k in range(8): r=1.64-.02*k; z=-.32-k*.29; pr+=[(r,z),(r,z-.21),(r-.09,z-.21),(r-.09,z-.29)]
lathe(pr,turned('tun',(.10,.07,.075),.32),n=200,par=e)
# ---- the R, polished metal, waiting behind the iris
P=parse_path('M300 220H604C726 220 806 298 806 408C806 498 754 562 672 586L806 804H634L516 602H450V804H300ZM452 318V500L614 409Z')
cu=bpy.data.curves.new('R','CURVE'); cu.dimensions='2D'; cu.fill_mode='BOTH'
for sub in P.continuous_subpaths():
    pts=[]
    for g in sub:
        n=1 if type(g).__name__=='Line' else 24
        for q in range(n): c=g.point(q/n); pts.append((c.real,c.imag))
    pts=[p for i,p in enumerate(pts) if i==0 or abs(p[0]-pts[i-1][0])+abs(p[1]-pts[i-1][1])>.5]
    if abs(pts[0][0]-pts[-1][0])+abs(pts[0][1]-pts[-1][1])<.5: pts.pop()
    sp=cu.splines.new('POLY'); sp.points.add(len(pts)-1); sp.use_cyclic_u=True
    for p,(x,y) in zip(sp.points,pts): x=x-math.tan(R(8))*y+74; X=(x-556)/360; Y=-(y-512)/360; p.co=(X,Y,0,1)
cu.extrude=.13; cu.bevel_depth=.028; cu.bevel_resolution=5
Ro=bpy.data.objects.new('R',cu); S.collection.objects.link(Ro); Ro.parent=e
rm=mat('Rm',(.93,.90,.89),1,.16,emit=(1,.90,.87),es=0); cu.materials.append(rm); RE=rm.node_tree.nodes['Principled BSDF'].inputs['Emission Strength']
# ---- dust in the light
dm=mat('dust',(0,0,0),0,.5,emit=(1,.30,.24),es=2.2); random.seed(9); DU=[]
bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1,radius=.008); d0=C.object; d0.data.materials.append(dm)
for i in range(46):
    o=d0 if i==0 else bpy.data.objects.new('d',d0.data); 
    if i: S.collection.objects.link(o)
    o.scale=[random.uniform(.5,1.4)]*3; DU.append((o,random.uniform(-2.4,2.4),-random.uniform(.6,4.6),random.uniform(-2.3,2.3),random.uniform(-.5,.5),random.uniform(.1,.6)))
# ---- lights
key=area((-4.5,-4.6,4.4),(0,0,0),.7,300,WARM,5); rim=area((4.8,-1.7,-1.0),(0,0,0),.7,250,RED,5); top=area((.4,-3.4,5.6),(0,0,0),3.4,120,COOL,.4); front=area((-1.2,-8,2.0),(0,1,0),1.2,0,(1,.93,.9),3)
inner=area((0,2.45,0),(0,-4,0),2.2,0,(1,.05,.06)); inner.visible_camera=False
cam((0,-9,0),(0,0,0),70,(0,-.1,0),1.2); cm=S.camera
def sm(a,b,x): x=min(1,max(0,(x-a)/(b-a))); return x*x*(3-2*x)
def pose(p,o):
    """p 0..1 loading, o 0..1 after it's ready"""
    op=.015+.72*sm(.02,1.0,p)**1.25+.265*sm(0,.55,o); blades(min(op,1.0))
    kn.rotation_euler=(0,0,-p*1.6-o*.6); sr.rotation_euler=(0,0,p*1.1+o*.5)
    for i,m in enumerate(M):
        q=min(1,max(0,p*100-i)); lead=max(0,1-abs(p*100-i-.6)/2.6) if p<1 else 0
        c=(1,.03+.45*lead,.045+.36*lead); m.color=(*c,(.13*q+.30*lead*q)*(1+1.2*o) if q>0 else 0)
    HV.default_value=1.1+.5*sm(0,1,p)+.5*sm(0,1,o); inner.data.energy=30+150*sm(0,1,p)+160*o
    Ro.location=(0,0,-1.35+.25*p+1.15*sm(0,1,o)); Ro.rotation_euler=(0,R(-24)*(1-sm(.25,1,p)),0); s_=.98+.16*p; Ro.scale=(s_,)*3; RE.default_value=.03+.40*sm(.5,1,p)+.5*sm(0,1,o); front.data.energy=230+230*sm(.3,1,p)-170*o
    u=sm(0,1,p); az=R(-44)*(1-u); el=R(-13)*(1-u)+R(0); dist=7.0+5.2*sm(0,.92,p)-1.5*sm(0,1,o)
    cm.location=(dist*math.sin(az)*cos(el),-dist*cos(az)*cos(el),dist*sin(el)+.0); tg=Vector((-.62*(1-u),0,.42*(1-u))); cm.rotation_euler=(tg-cm.location).to_track_quat('-Z','Y').to_euler()
    f=Vector((-1.35*(1-u),-.12,.9*(1-u))); cm.data.dof.focus_distance=(f-cm.location).length; cm.data.dof.aperture_fstop=.45+2.2*u
    for o_,x,y,z,vx,vz in DU: o_.location=(x+vx*(p+o*.3),y,z+vz*(p+o*.3))
S.render.engine='CYCLES'; cy=S.cycles; cy.device='CPU'; cy.samples=SP; cy.use_adaptive_sampling=True; cy.adaptive_threshold=.03; cy.use_denoising=True; cy.denoiser='OPENIMAGEDENOISE'
cy.max_bounces=6; cy.glossy_bounces=4; cy.diffuse_bounces=2; cy.transmission_bounces=0; cy.caustics_reflective=False; cy.caustics_refractive=False; cy.sample_clamp_indirect=4; cy.seed=3
S.render.use_persistent_data=True; S.render.resolution_x=W; S.render.resolution_y=H; S.view_settings.view_transform='Khronos PBR Neutral'; S.view_settings.exposure=.15; S.render.image_settings.file_format='PNG'; S.render.image_settings.color_depth='16'
import os,time
NP=120; NO=26; os.makedirs('fr%d'%SZ,exist_ok=True)
for k in range(A0,A1,STEP):
    fn=os.path.abspath('fr%d/%03d.png'%(SZ,k))
    if os.path.exists(fn): continue
    t0=time.time(); pose(min(1,k/NP),max(0,(k-NP)/NO)); S.render.filepath=fn; bpy.ops.render.render(write_still=True); print('T',k,round(time.time()-t0,1),flush=True)
