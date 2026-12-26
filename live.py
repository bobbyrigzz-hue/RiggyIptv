import bpy,sys,math,random,os
from math import pi,sin,cos,radians as R
from mathutils import Vector
# which size samples part parts frames : renders this part's share of a slow camera move round the object
which,W,SP,PART,PARTS,NF=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]),int(sys.argv[4]),int(sys.argv[5]),int(sys.argv[6]); H=W+1; OUT=sys.argv[7]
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
CAM={}
def cam(l,to,lens,f=None,fs=2.8): CAM.update(l=Vector(l),to=Vector(to),lens=lens,f=Vector(f))
def empty(l=(0,0,0),r=(0,0,0)):
    o=bpy.data.objects.new('e',None); S.collection.objects.link(o); o.location=l; o.rotation_euler=r; return o
BL=[]; RED=(1,.045,.06); WARM=(1,.72,.48); COOL=(.72,.82,1)
black=mat('black',(.012,.011,.012),0,.38,noise=.12,nscale=300); steel=mat('steel',(.62,.60,.59),1,.26,aniso=.6,noise=.05,nscale=6,stretch=(1,1,60)); dark=mat('dark',(.10,.095,.10),1,.30,aniso=.5,noise=.05,nscale=8,stretch=(1,1,50)); chrome=mat('chrome',(.85,.84,.83),1,.08); redm=mat('red',(.55,.008,.02),.55,.22,coat=1)
floor=mat('floor',(.005,.0045,.005),0,.27)
def ground(z=0): bpy.ops.mesh.primitive_plane_add(size=80,location=(0,0,z)); C.object.data.materials.append(floor)
w=bpy.data.worlds.new('w'); S.world=w; w.use_nodes=True; bg=w.node_tree.nodes.get('Background') or w.node_tree.nodes.new('ShaderNodeBackground'); 
wo=[x for x in w.node_tree.nodes if x.type=='OUTPUT_WORLD']; wo=wo[0] if wo else w.node_tree.nodes.new('ShaderNodeOutputWorld'); w.node_tree.links.new(bg.outputs[0],wo.inputs[0]); bg.inputs[0].default_value=(.004,.003,.004,1)
if which=='lens':
    e=empty((0,0,1.72),(R(90),0,R(-24)))   # axis points to -y, turned
    ribs=[(1.36,-.2)]
    def ring(r0,r1,z0,z1,m,b=.02): return lathe([(r0,z0+b),(r0+b,z0),(r1-b,z0),(r1,z0+b),(r1,z1-b),(r1-b,z1),(r0+b,z1),(r0,z1-b),(r0,z0+b)],m,par=e)
    ring(1.22,1.62,.95,1.18,black,.03); ring(1.30,1.66,.87,.95,redm,.012); ring(1.2,1.60,.30,.87,dark,.03)
    # knurled grip
    n=120
    for i in range(n):
        a=2*pi*i/n; o=box((1.62*cos(a),1.62*sin(a),-.12),(.09,.052,.70),black,.014,(0,0,a),e)
    ring(1.0,1.60,-.52,.28,black,.02); ring(1.1,1.58,-.72,-.54,steel,.02); ring(1.0,1.5,-1.7,-.74,black,.03); ring(1.1,1.54,-1.05,-.9,chrome,.01)
    # inner stepped barrel
    pr=[(1.24,1.10)]; 
    for k in range(9): r=1.22-k*.055; z=.98-k*.10; pr+=[(r,z),(r,z-.07),(r-.055,z-.07)]
    lathe(pr+[(.5,-.2),(0,-.2)],mat('in',(.008,.008,.009),0,.45),par=e)
    def glass(rad,z,bul,m,n=48):
        p=[(rad*j/n,z+bul*(1-(j/n)**2)) for j in range(n+1)]; q=[(rad*j/n,z-.05+bul*.75*(1-(j/n)**2)) for j in range(n,-1,-1)]; return lathe(p+q,m,par=e)
    # coated glass, layered reflections
    glass(1.17,.80,.26,mat('g1',(1,.93,.95),0,.0,trans=1,ior=1.52)); 
    glass(.86,.42,.18,mat('g2',(.9,.35,.55),.0,.02,trans=.85,ior=1.6)); glass(.62,.12,.16,mat('g3',(.95,.4,.2),.0,.02,trans=.8,ior=1.7))
    ring(.60,.80,.10,.18,steel,.01); 
    # iris blades
    for i in range(9):
        a=2*pi*i/9; o=box((.46*cos(a),.46*sin(a),-.02+.004*i),(.52,.36,.006),mat('bl%d'%i,(.05,.05,.055),1,.28),.001,(0,0,a+.62),e); BL.append((o,a))
    lathe([(0,-.12),(.32,-.12)],mat('core',(.2,0,0),0,.5,emit=(1,.05,.04),es=5),par=e)
    ground(.09)
    area((-4,-3.4,4.6),(0,-.4,1.7),1.4,520,WARM,4); area((4.2,-1.2,2.6),(0,0,1.6),1.0,470,RED,4); area((0,-5,6.5),(0,-1,1.7),2.4,210,COOL,.5); area((-3.4,3,3),(0,0,1.6),2,420,RED,3); area((.8,-6,.6),(0,-.5,1.6),.5,30,(1,1,1),2)
    cam((.9,-8.8,2.3),(0.22,0,1.72),56 if H>W else 62,(-.5,-1.1,1.7),1.6)
elif which=='reel':
    e=empty((0,.1,2.02),(R(90),0,R(20)))
    def flange(z,m):
        import bmesh
        R0=1.9; bpy.ops.mesh.primitive_cylinder_add(vertices=192,radius=R0,depth=.05,location=(0,0,z)); o=C.object
        cut=[]
        for i in range(5):
            a=2*pi*i/5+.3; bpy.ops.mesh.primitive_cylinder_add(vertices=96,radius=.47,depth=1,location=(1.12*cos(a),1.12*sin(a),z)); cut.append(C.object)
        for i in range(5):
            a=2*pi*(i+.5)/5+.3; bpy.ops.mesh.primitive_cylinder_add(vertices=48,radius=.12,depth=1,location=(1.42*cos(a),1.42*sin(a),z)); cut.append(C.object)
        bpy.ops.mesh.primitive_cylinder_add(vertices=48,radius=.16,depth=1,location=(0,0,z)); cut.append(C.object)
        for c in cut:
            x=o.modifiers.new('x','BOOLEAN'); x.operation='DIFFERENCE'; x.solver='EXACT'; x.object=c; c.hide_render=True; c.hide_viewport=False
        C.view_layer.objects.active=o; o.select_set(True)
        for x in list(o.modifiers): 
            with C.temp_override(object=o,active_object=o): bpy.ops.object.modifier_apply(modifier=x.name)
        for c in cut: bpy.data.objects.remove(c)
        fin(o,m,.014,3); o.parent=e
    brushed=mat('brushed',(.74,.72,.70),1,.24)
    t=brushed.node_tree;b=t.nodes['Principled BSDF'];tc=t.nodes.new('ShaderNodeTexCoord');vm=t.nodes.new('ShaderNodeVectorMath');vm.operation='LENGTH';t.links.new(tc.outputs['Object'],vm.inputs[0]);nt=t.nodes.new('ShaderNodeTexNoise');nt.noise_dimensions='1D';nt.inputs['Scale'].default_value=95;nt.inputs['Detail'].default_value=6;t.links.new(vm.outputs['Value'],nt.inputs['W'])
    bp=t.nodes.new('ShaderNodeBump');bp.inputs['Strength'].default_value=.22;bp.inputs['Distance'].default_value=.006;t.links.new(nt.outputs[0],bp.inputs['Height']);t.links.new(bp.outputs[0],b.inputs['Normal'])
    flange(.30,brushed); flange(-.30,brushed)
    lathe([(1.86,.33),(1.93,.345),(1.95,.30),(1.93,.255),(1.86,.27)],chrome,par=e); lathe([(1.86,-.33),(1.93,-.345),(1.95,-.30),(1.93,-.255),(1.86,-.27)],chrome,par=e)
    # wound film: fine ridges
    film=mat('film',(.018,.010,.010),0,.22,coat=.6); pr=[]
    lathe([(.5,.24),(1.66,.24)],mat('edge',(.03,.02,.02),.2,.3,noise=.5,nscale=2),par=e); lathe([(1.66,.24),(1.665,-.24)],film,par=e); lathe([(.5,-.24),(1.66,-.24)],film,par=e)
    for k in range(70): 
        r=.52+k*.0163; lathe([(r,.24),(r+.004,.2445+random.random()*.004),(r+.010,.24)],film,n=96,par=e)
    lathe([(.17,.36),(.34,.36),(.36,.34),(.36,.30)],chrome,par=e); lathe([(.17,.36),(.17,-.3)],dark,par=e)
    for i in range(5):
        a=2*pi*i/5+.93; lathe([(0,.345),(.03,.345),(.036,.335),(.036,.31)],dark,n=24,par=e).location=(.27*cos(a),.27*sin(a),0)
    # loose strip of film curling across the floor
    strip=mat('strip',(.02,.012,.012),0,.18,coat=1); fr=mat('frame',(.16,.05,.02),0,.12,trans=.4,coat=1); hole=mat('hole',(.7,.5,.4),0,.5,emit=(1,.35,.2),es=.12)
    N=260; P=[]
    for i in range(N+1):
        t=i/N; x=-3.3+6.6*t; y=-1.75+.55*sin(t*6.2+.4)-.35*t; P.append(Vector((x,y,.0)))
    ht=.5; v=[];f=[]
    for i,p in enumerate(P): 
        l=.10*sin(i/N*9); v+= [(p.x,p.y,.015),(p.x+.02,p.y+l,ht)]
    for i in range(N): f.append((2*i,2*i+2,2*i+3,2*i+1))
    def mesh(v,f,m,sol=0):
        me=bpy.data.meshes.new('m'); me.from_pydata(v,[],f); o=bpy.data.objects.new('m',me); S.collection.objects.link(o); me.materials.append(m)
        for p in me.polygons:p.use_smooth=True
        if sol: x=o.modifiers.new('s','SOLIDIFY'); x.thickness=sol; x.offset=0
        return o
    mesh(v,f,strip,.008)
    def patch(t0,t1,h0,h1,m):
        vv=[];ff=[];q=6
        for j in range(q+1):
            t=(t0+(t1-t0)*j/q)*N; i=min(int(t),N-1); u=t-i; a=Vector(v[2*i]).lerp(Vector(v[2*i+2]),u); b=Vector(v[2*i+1]).lerp(Vector(v[2*i+3]),u); d=(Vector(v[2*i+2])-Vector(v[2*i])).normalized(); nn=Vector((d.y,-d.x,0))*.007
            vv+=[a.lerp(b,h0)+nn,a.lerp(b,h1)+nn]
        for j in range(q): ff.append((2*j,2*j+2,2*j+3,2*j+1))
        mesh([tuple(k) for k in vv],ff,m)
    k=0;t=.01
    while t<.985:
        patch(t,t+.0052,.06,.13,hole); patch(t,t+.0052,.87,.94,hole)
        if k%5==0 and t<.95: patch(t+.002,t+.049,.2,.8,fr)
        t+=.0107;k+=1
    ground(0)
    area((-4.2,-4,5),(0,0,2),1.2,560,WARM,4.5); area((4.5,-.8,2.8),(0,0,1.8),1.0,430,RED,4); area((-2.5,3.2,4),(0,0,2),2,400,RED,3); area((2.5,-6,6),(0,0,2),2,170,COOL,.5)
    cam((.55,-8.9,2.5),(0,0,1.86),50 if H>W else 56,(-.2,-.35,2.1),2.0)
elif which=='tv':
    e=empty((0,0,0),(0,0,R(17)))
    # curved screen front
    def rbox(l,s,m,b,par=e): return box(l,s,m,b,(0,0,0),par)
    rbox((0,.35,1.55),(3.0,1.5,2.3),mat('body',(.030,.028,.030),0,.22,coat=1),.26)
    rbox((0,-.42,1.55),(2.94,.14,2.24),mat('fr',(.66,.63,.61),1,.22,aniso=.6,noise=.06,nscale=5,stretch=(60,1,1)),.065)
    rbox((0,-.50,1.72),(2.62,.06,1.70),black,.028)
    # screen
    nx,ny=60,40;v=[];f=[];sw,sh=2.46,1.54
    for j in range(ny+1):
        for i in range(nx+1):
            a=i/nx*2-1;b=j/ny*2-1; x=a*sw/2*(1-.035*b*b); z=b*sh/2*(1-.035*a*a); v.append((x,-.535-.16*(1-a*a*.9)*(1-b*b*.9),1.72+z))
    for j in range(ny):
        for i in range(nx): q=j*(nx+1)+i; f.append((q,q+1,q+nx+2,q+nx+1))
    me=bpy.data.meshes.new('s'); me.from_pydata(v,[],f); o=bpy.data.objects.new('s',me); S.collection.objects.link(o); o.parent=e
    for p in me.polygons:p.use_smooth=True
    m=mat('scr',(.01,.004,.005),0,.06,coat=1,emit=(1,.04,.05),es=1.0); t=m.node_tree; b=t.nodes['Principled BSDF']; tc=t.nodes.new('ShaderNodeTexCoord'); sep=t.nodes.new('ShaderNodeSeparateXYZ'); t.links.new(tc.outputs['Object'],sep.inputs[0])
    def mth(op,a,bv=None,c=None):
        n=t.nodes.new('ShaderNodeMath'); n.operation=op
        for i,x in enumerate((a,bv,c)):
            if x is None: continue
            if isinstance(x,(int,float)): n.inputs[i].default_value=x
            else: t.links.new(x,n.inputs[i])
        return n.outputs[0]
    X,Z=sep.outputs[0],mth('SUBTRACT',sep.outputs[2],1.72); d=mth('SQRT',mth('ADD',mth('POWER',mth('MULTIPLY',X,.85),2),mth('POWER',mth('MULTIPLY',Z,1.25),2)))
    gl=mth('POWER',mth('SUBTRACT',1,mth('MULTIPLY',d,.80),),2.2); sc=mth('ADD',.72,mth('MULTIPLY',mth('SINE',mth('MULTIPLY',Z,260)),.28)); t.links.new(mth('MULTIPLY',mth('MAXIMUM',mth('MULTIPLY',mth('MULTIPLY',gl,sc),2.6),.03),1),b.inputs['Emission Strength']); me.materials.append(m)
    im_=t.nodes.new('ShaderNodeTexImage'); im_.image=bpy.data.images.load(os.path.join(os.path.dirname(os.path.abspath(__file__)),'scene.png')); im_.extension='EXTEND'
    cb=t.nodes.new('ShaderNodeCombineXYZ'); t.links.new(mth('ADD',mth('DIVIDE',X,2.46),.5),cb.inputs[0]); t.links.new(mth('ADD',mth('DIVIDE',Z,1.54),.5),cb.inputs[1]); t.links.new(cb.outputs[0],im_.inputs[0])
    t.links.new(im_.outputs[0],b.inputs['Emission Color']); fall=mth('SUBTRACT',1,mth('MULTIPLY',mth('POWER',d,3),.30)); t.links.new(mth('MULTIPLY',mth('MULTIPLY',fall,sc),1.7),b.inputs['Emission Strength'])
    # knobs and grille along the foot
    for kx in (.92,1.22):
        k=lathe([(0,.13),(.085,.13),(.10,.115),(.105,.0),(.13,.0),(.13,-.01)],chrome,n=64,par=e); k.location=(kx,-.49,.64); k.rotation_euler=(R(90),0,0)
    for i in range(34): rbox((-1.28+i*.058,-.495,.64),(.026,.03,.20),dark,.006)
    for sx in (-1.05,1.05):
        for sy in (-.1,.85):
            l=lathe([(0,0),(.035,0),(.075,.46),(0,.46)],steel,n=40,par=e); l.location=(sx*1.06,sy,0); l.rotation_euler=(R(6)*(1 if sy>0 else -1)*-1,R(-7)*(1 if sx>0 else -1),0)
    # aerials
    for s_ in (-1,1):
        bpy.ops.mesh.primitive_cylinder_add(vertices=24,radius=.016,depth=1.7,location=(s_*.52,.35,3.40),rotation=(0,s_*R(34),0)); a=fin(C.object,chrome); a.parent=e
        bpy.ops.mesh.primitive_uv_sphere_add(radius=.04,location=(s_*.995,.35,4.105)); a=fin(C.object,chrome); a.parent=e
    lathe([(0,2.86),(.22,2.84),(.30,2.76),(.32,2.68)],dark,par=e).location=(0,.35,0)
    ground(0)
    area((-4.4,-3.6,5),(0,0,1.6),1.2,480,WARM,4.5); area((4.6,.2,3),(0,0,1.6),1,620,RED,4); area((-3,3.4,4),(0,0,1.8),2,480,RED,3); area((1.5,-6,6.5),(0,0,2),2.4,120,COOL,.5)
    cam((.35,-9.6,2.35),(0,0,2.02),62 if H>W else 58,(0,-.6,1.7),2.4)
# soft haze behind
S.render.engine='CYCLES'; cy=S.cycles; cy.device='CPU'; cy.samples=SP; cy.use_adaptive_sampling=True; cy.adaptive_threshold=.02; cy.use_denoising=True
try: cy.denoiser='OPENIMAGEDENOISE'
except Exception as x: print(x)
cy.max_bounces=12; cy.transmission_bounces=12; cy.caustics_reflective=False; cy.caustics_refractive=False; cy.sample_clamp_indirect=6
S.render.resolution_x=W; S.render.resolution_y=H; S.render.threads_mode='AUTO'
S.view_settings.view_transform='AgX'
try: S.view_settings.look='AgX - Medium High Contrast'
except Exception as x: print(x)
S.view_settings.exposure=.25

# ---- depth: soft lights far behind, dust near the camera
rnd=random.Random({'lens':11,'reel':23,'tv':37}[which])
def dot(l,r,col,es):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=r,location=l,segments=16,ring_count=8); o=C.object; m=bpy.data.materials.new('d'); m.use_nodes=True; t=m.node_tree
    for n in list(t.nodes): t.nodes.remove(n)
    em=t.nodes.new('ShaderNodeEmission'); em.inputs[0].default_value=(*col,1); em.inputs[1].default_value=es; ou=t.nodes.new('ShaderNodeOutputMaterial'); t.links.new(em.outputs[0],ou.inputs[0]); o.data.materials.append(m); return o
for i in range(26):
    y=rnd.uniform(9,24); w=(y+9)*.42; x=rnd.uniform(-w,w); z=rnd.uniform(.4,.42*(y+9)*.62+1.2)
    c=rnd.choice([(1,.10,.10),(1,.16,.12),(1,.55,.28),(1,.72,.45),(1,.35,.15)]); dot((x,y,z),rnd.uniform(.05,.11)*(y+9)/18,c,rnd.choice([1.2,2,3,5,9]))
for i in range(0):
    y=rnd.uniform(-7.2,-5.2); dot((rnd.uniform(-1.1,1.1),y,rnd.uniform(1.0,3.0)),rnd.uniform(.0025,.006),(1,.75,.6),rnd.uniform(8,26))
d=bpy.data.cameras.new('c'); d.lens=CAM['lens']*{'lens':1.0,'reel':.98,'tv':1.0}[which]; co=bpy.data.objects.new('c',d); S.collection.objects.link(co); S.camera=co
d.dof.use_dof=True; d.dof.aperture_blades=9; d.dof.aperture_rotation=.3
AP={'lens':.40,'reel':.36,'tv':.38}[which]; base=e.rotation_euler.copy()
S.render.image_settings.file_format='PNG'; S.render.image_settings.color_depth='16'; S.render.resolution_y=W
import os,time
os.makedirs(OUT,exist_ok=True)
for n in range(PART,NF,PARTS):
    t0=time.time(); u=n/(NF-1)*2-1; az=R(8.5)*u; to=CAM['to']; r=CAM['l']-to
    p=to+Vector((r.x*cos(az)-r.y*sin(az),r.x*sin(az)+r.y*cos(az),r.z+.30*u)); p=to+(p-to)*(1-.035*(1-u*u))
    co.location=p; co.rotation_euler=(to+Vector((0,0,-.12))-p).to_track_quat('-Z','Y').to_euler()
    fp=CAM['f']; look=(to-p).normalized(); d.dof.focus_distance=(fp-p).dot(look); d.dof.aperture_fstop=d.lens/1000/AP
    if which=='reel': e.rotation_euler=(base.to_matrix()@__import__('mathutils').Matrix.Rotation(R(26)*u,3,'Z')).to_euler()
    for o,a in BL: o.rotation_euler=(0,0,a+.62+.16*u); q=.46-.05*u; o.location.x=q*cos(a); o.location.y=q*sin(a)
    S.render.filepath=f'{OUT}/{which}-{n:03d}.png'; bpy.ops.render.render(write_still=True); print('T',which,n,round(time.time()-t0,1),flush=True)
