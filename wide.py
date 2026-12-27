import bpy,sys,math,random,os
from math import pi,sin,cos,radians as R
from mathutils import Vector
# which size samples part parts frames out : renders this part's share of a closed loop: the camera floats round the object while it does its thing
which,W,SP=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]); H=W+1; OUT=sys.argv[4]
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
FLOOR=[]
def not_floor(o):
    c=bpy.data.collections.new('nf'); o.light_linking.receiver_collection=c
    for f in FLOOR: c.objects.link(f)
    for x in c.collection_objects: x.light_linking.link_state='EXCLUDE'
def back(l,to,sz,e,col,sy=None): not_floor(area(l,to,sz,e*.82,col,sy)); area(l,to,sz,e*.18,col,sy)
def empty(l=(0,0,0),r=(0,0,0)):
    o=bpy.data.objects.new('e',None); S.collection.objects.link(o); o.location=l; o.rotation_euler=r; return o
BL=[]; ACT=[]; RED=(1,.045,.06); WARM=(1,.72,.48); COOL=(.72,.82,1)
black=mat('black',(.012,.011,.012),0,.38,noise=.12,nscale=300); steel=mat('steel',(.62,.60,.59),1,.26,aniso=.6,noise=.05,nscale=6,stretch=(1,1,60)); dark=mat('dark',(.10,.095,.10),1,.30,aniso=.5,noise=.05,nscale=8,stretch=(1,1,50)); chrome=mat('chrome',(.85,.84,.83),1,.08); redm=mat('red',(.55,.008,.02),.55,.22,coat=1)
floor=mat('floor',(.005,.0045,.005),0,.27)
def ground(z=0): bpy.ops.mesh.primitive_plane_add(size=80,location=(0,0,z)); C.object.data.materials.append(floor); FLOOR.append(C.object)
w=bpy.data.worlds.new('w'); S.world=w; w.use_nodes=True; bg=w.node_tree.nodes.get('Background') or w.node_tree.nodes.new('ShaderNodeBackground'); 
wo=[x for x in w.node_tree.nodes if x.type=='OUTPUT_WORLD']; wo=wo[0] if wo else w.node_tree.nodes.new('ShaderNodeOutputWorld'); w.node_tree.links.new(bg.outputs[0],wo.inputs[0]); bg.inputs[0].default_value=(.004,.003,.004,1)
if which=='lens':
    e=empty((0,0,1.72),(R(90),0,R(-24)))   # axis points to -y, turned
    ribs=[(1.36,-.2)]
    def ring(r0,r1,z0,z1,m,b=.02): return lathe([(r0,z0+b),(r0+b,z0),(r1-b,z0),(r1,z0+b),(r1,z1-b),(r1-b,z1),(r0+b,z1),(r0,z1-b),(r0,z0+b)],m,par=e)
    ring(1.22,1.62,.95,1.18,black,.03); ring(1.30,1.66,.87,.95,redm,.012); ring(1.2,1.60,.30,.87,dark,.03)
    # knurled grip
    n=120; gr=empty(); gr.parent=e; ACT.append(lambda p: setattr(gr,'rotation_euler',(0,0,R(14)*sin(2*pi*p))))
    for i in range(n):
        a=2*pi*i/n; o=box((1.62*cos(a),1.62*sin(a),-.12),(.09,.052,.70),black,.014,(0,0,a),gr)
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
    area((-4,-3.4,4.6),(0,-.4,1.7),1.4,520,WARM,4); area((4.2,-1.2,2.6),(0,0,1.6),1.0,470,RED,4); area((0,-5,6.5),(0,-1,1.7),2.4,210,COOL,.5); back((-3.4,3,3),(0,0,1.6),2,420,RED,3); area((.8,-6,.6),(0,-.5,1.6),.5,30,(1,1,1),2)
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
    area((-4.2,-4,5),(0,0,2),1.2,560,WARM,4.5); area((4.5,-.8,2.8),(0,0,1.8),1.0,430,RED,4); back((-2.5,3.2,4),(0,0,2),2,400,RED,3); area((2.5,-6,6),(0,0,2),2,170,COOL,.5)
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
    im_=t.nodes.new('ShaderNodeTexImage'); im_.image=None; im_.extension='EXTEND'
    cb=t.nodes.new('ShaderNodeCombineXYZ'); t.links.new(mth('ADD',mth('DIVIDE',X,2.46),.5),cb.inputs[0]); t.links.new(mth('ADD',mth('DIVIDE',Z,1.54),.5),cb.inputs[1]); t.links.new(cb.outputs[0],im_.inputs[0])
    def show(p):
        f=os.path.join(os.path.dirname(os.path.abspath(__file__)),'scene','%03d.png'%(round(p*180)%180)); old=im_.image
        im_.image=bpy.data.images.load(f)
        if old: bpy.data.images.remove(old)
    ACT.append(show)
    t.links.new(im_.outputs[0],b.inputs['Emission Color']); fall=mth('SUBTRACT',1,mth('MULTIPLY',mth('POWER',d,3),.30)); t.links.new(mth('MULTIPLY',mth('MULTIPLY',fall,sc),1.7),b.inputs['Emission Strength'])
    # knobs and grille along the foot
    for kx in (.92,1.22):
        k=lathe([(0,.13),(.085,.13),(.10,.115),(.105,.0),(.13,.0),(.13,-.01)],chrome,n=64,par=e); k.location=(kx,-.49,.64); k.rotation_euler=(R(90),0,0)
    for i in range(34): rbox((-1.28+i*.058,-.495,.64),(.026,.03,.20),dark,.006)
    for sx in (-1.05,1.05):
        for sy in (-.1,.85):
            l=lathe([(0,0),(.035,0),(.075,.46),(0,.46)],steel,n=40,par=e); l.location=(sx*1.06,sy,0); l.rotation_euler=(R(6)*(1 if sy>0 else -1)*-1,R(-7)*(1 if sx>0 else -1),0)
    # aerials
    aer=mat('aer',(.80,.78,.76),.85,.42)
    for s_ in (-1,1):
        bpy.ops.mesh.primitive_cylinder_add(vertices=24,radius=.016,depth=1.7,location=(s_*.52,.35,3.40),rotation=(0,s_*R(34),0)); a=fin(C.object,aer); a.parent=e
        bpy.ops.mesh.primitive_uv_sphere_add(radius=.04,location=(s_*.995,.35,4.105)); a=fin(C.object,chrome); a.parent=e
    lathe([(0,2.86),(.22,2.84),(.30,2.76),(.32,2.68)],dark,par=e).location=(0,.35,0)
    ground(0)
    area((-4.4,-3.6,5),(0,0,1.6),1.2,480,WARM,4.5); area((4.6,.2,3),(0,0,1.6),1,620,RED,4); back((-3,3.4,4),(0,0,1.8),2,480,RED,3); area((1.5,-6,6.5),(0,0,2),2.4,120,COOL,.5)
    cam((.35,-9.6,2.35),(0,0,2.02),62 if H>W else 58,(0,-.6,1.7),2.4)
elif which=='stage':
    e=empty(); ground(0)
    area((-4.5,-1.5,6.5),(0,.5,0),1.6,240,WARM,3.5); area((4.8,.6,4.5),(0,.5,0),1.2,170,RED,4); back((-3.5,5,4.5),(0,0,1),3,300,RED,4); area((0,2.5,7),(0,1.2,0),2.6,170,WARM,1.2)
    cam((0,-9.5,1.75),(0,0,1.55),30,(0,-.4,.6),2)
else:
    e=empty((0,0,1.75),(R(90),0,R(-16)))
    satin=mat('satin',(.70,.68,.66),1,.24,aniso=.5,noise=.05,nscale=6,stretch=(1,50,1)); glow=mat('glow',(1,.05,.04),0,.4,emit=(1,.045,.04),es=7); ivory=mat('ivory',(.8,.78,.75),0,.35,emit=(1,.93,.85),es=.9)
    def shape(loops,depth,bev,m,z=0,par=e):
        """flat outline (x right, y up), facing the camera"""
        c=bpy.data.curves.new('c','CURVE'); c.dimensions='2D'; c.fill_mode='BOTH'; c.extrude=depth; c.bevel_depth=bev; c.bevel_resolution=6; c.offset=-bev
        for L in loops:
            sp=c.splines.new('POLY'); sp.points.add(len(L)-1); sp.use_cyclic_u=True
            for i,(x,y) in enumerate(L): sp.points[i].co=(x,y,0,1)
        o=bpy.data.objects.new('c',c); S.collection.objects.link(o); c.materials.append(m); o.parent=par; o.location=(0,0,z); return o
    def circ(x,y,r,n=96): return [(x+r*cos(2*pi*i/n),y+r*sin(2*pi*i/n)) for i in range(n)]
    def rrect(x0,y0,x1,y1,r,n=10):
        P=[]
        for cx,cy,a in ((x1-r,y1-r,0),(x0+r,y1-r,90),(x0+r,y0+r,180),(x1-r,y0+r,270)): P+=[(cx+r*cos(R(a+90*i/n)),cy+r*sin(R(a+90*i/n))) for i in range(n+1)]
        return P
    # brushed in circles, so it looks the same however far it has turned
    turned=mat('turned',(.72,.70,.68),1,.25); t=turned.node_tree; b=t.nodes['Principled BSDF']; tc=t.nodes.new('ShaderNodeTexCoord'); sp=t.nodes.new('ShaderNodeSeparateXYZ'); cx=t.nodes.new('ShaderNodeCombineXYZ'); vm=t.nodes.new('ShaderNodeVectorMath'); vm.operation='LENGTH'
    t.links.new(tc.outputs['Object'],sp.inputs[0]); t.links.new(sp.outputs[0],cx.inputs[0]); t.links.new(sp.outputs[1],cx.inputs[1]); t.links.new(cx.outputs[0],vm.inputs[0])
    nt=t.nodes.new('ShaderNodeTexNoise'); nt.noise_dimensions='1D'; nt.inputs['Scale'].default_value=95; nt.inputs['Detail'].default_value=6; t.links.new(vm.outputs['Value'],nt.inputs['W'])
    bp=t.nodes.new('ShaderNodeBump'); bp.inputs['Strength'].default_value=.20; bp.inputs['Distance'].default_value=.006; t.links.new(nt.outputs[0],bp.inputs['Height']); t.links.new(bp.outputs[0],b.inputs['Normal'])
    candy=mat('candy',(.52,.006,.016),.35,.16,coat=1); slab=mat('slab',(.022,.020,.022),0,.24,coat=1)
    def ease(x): x=max(0,min(1,x)); return x*x*x*(x*(6*x-15)+10)
    if which in('heart','shield','lock'):
        from shapely.geometry import Polygon
        def ring(g,n=300): b=g.exterior; return [tuple(b.interpolate(k/n,normalized=True).coords[0]) for k in range(n)]
    if which=='heart':
        P=[]
        for i in range(720):
            t=2*pi*i/720; P.append((1.62*sin(t)**3,.101*(13*cos(t)-5*cos(2*t)-2*cos(3*t)-cos(4*t))+.14))
        HP=Polygon(P).buffer(0); round_=lambda g: g.buffer(-.10).buffer(.10)
        hb=empty(); hb.parent=e
        o=shape([ring(HP.buffer(-.26).buffer(.06))],.16,.17,candy,par=hb); o.data.offset=0
        o=shape([ring(round_(HP).buffer(.15)),ring(round_(HP).buffer(.07))],.11,.018,chrome,-.10); o.data.offset=0
        gm=mat('halo',(1,.05,.04),0,.4,emit=(1,.045,.04),es=1); o=shape([ring(round_(HP).buffer(.045)),ring(round_(HP).buffer(.015))],.02,.004,gm,-.16); o.data.offset=0
        def beat(p):
            # two beats, a rest, twice in the loop
            q=(p*2)%1*4.5; k=math.exp(-((q-.62)/.17)**2)+.62*math.exp(-((q-1.12)/.22)**2)
            hb.scale=(1+.05*k,)*3; gm.node_tree.nodes['Principled BSDF'].inputs['Emission Strength'].default_value=1.6+9*k
        ACT.append(beat)
    elif which=='gear':
        def gear(R0,R1,n,h):
            P=[]
            for i in range(n):
                a=2*pi*i/n; w=2*pi/n
                for f,q in ((-.29,R0),(-.19,R1),(.19,R1),(.29,R0)): P.append((q*cos(a+f*w),q*sin(a+f*w)))
                for k in range(1,4): b=a+(.29+.42*k/4)*w; P.append((R0*cos(b),R0*sin(b)))
            return [P,circ(0,0,h)]
        g=empty((-.42,-.22,0)); g.parent=e; g.scale=(.92,)*3
        A=empty(); A.parent=g; B=empty((2.02*cos(R(36)),2.02*sin(R(36)),0)); B.parent=g
        shape(gear(1.16,1.46,10,.52),.20,.045,turned,par=A); lathe([(.50,.24),(.56,.26),(.62,.24),(.62,-.2),(.50,-.2)],chrome,par=A); lathe([(0,-.10),(.5,-.10)],mat('gl',(.2,0,0),0,.5,emit=(1,.05,.04),es=3),par=A)
        for i in range(5):
            a=2*pi*(i+.5)/5; lathe([(0,.262),(.05,.262),(.062,.25),(.062,.20)],dark,n=40,par=A).location=(.86*cos(a),.86*sin(a),0)
        shape(gear(.52,.70,9,.2),.16,.03,candy,par=B); lathe([(.20,.19),(.235,.205),(.27,.19),(.27,-.1),(.20,-.1)],chrome,par=B)
        def turn(p): A.rotation_euler=(0,0,-R(72)*p); B.rotation_euler=(0,0,R(16+20)+R(80)*p)
        ACT.append(turn)
    elif which=='search':
        g=empty((-.30,.30,0)); g.parent=e
        lathe([(1.02,.13),(1.08,.18),(1.22,.18),(1.28,.12),(1.28,-.12),(1.22,-.18),(1.08,-.18),(1.02,-.13),(1.02,.13)],turned,par=g); lathe([(1.0,.10),(1.03,.10),(1.03,-.10),(1.0,-.10),(1.0,.10)],redm,par=g)
        p=[(1.02*j/48,.02+.20*(1-(j/48)**2)) for j in range(49)]; q=[(1.02*j/48,-.02-.20*(1-(j/48)**2)) for j in range(48,-1,-1)]; lathe(p+q,mat('lens',(1,.97,.97),0,0,trans=1,ior=1.45),par=g)
        h=empty((0,0,0),(R(90),0,R(-135+90))); h.parent=g; h.rotation_euler=(R(90),0,R(-135))
        hz=empty(); hz.parent=g; hz.rotation_euler=(0,0,R(-45)); hy=empty(); hy.parent=hz; hy.rotation_euler=(0,R(90),0)     # +z now runs to the lower right
        lathe([(0,1.24),(.13,1.24),(.13,1.50),(.20,1.54),(.22,1.60),(.22,2.45),(.18,2.56),(0,2.58)][::-1],black,n=64,par=hy); lathe([(.225,1.60),(.24,1.62),(.24,1.70),(.225,1.72)][::-1],redm,n=64,par=hy); lathe([(.10,1.2),(.145,1.24),(.145,1.5),(.10,1.52)][::-1],chrome,n=64,par=hy); lathe([(.222,2.40),(.236,2.42),(.236,2.47),(.21,2.50)][::-1],chrome,n=64,par=hy)
        # small lights to look at, which stay where they are while the glass moves over them
        st=empty((-.30,.30,0)); st.parent=e; rr=random.Random(5)
        for k in range(9):
            a=k*2.4; q=.16*math.sqrt(k)*2.1; lathe([(0,-1.1),(rr.uniform(.045,.10),-1.1)],mat('s%d'%k,(1,.05,.04),0,.4,emit=rr.choice([(1,.045,.04),(1,.25,.10),(1,.60,.35)]),es=rr.uniform(3,7)),n=32,par=st).location=(q*cos(a),q*sin(a),0)
        ACT.append(lambda p: (setattr(g,'location',(-.30+.13*cos(2*pi*p),.30+.09*sin(2*pi*p),0)),setattr(g,'rotation_euler',(0,0,R(3)*sin(2*pi*p)))))
    elif which=='clock':
        g=empty(); g.parent=e; g.scale=(.80,)*3
        lathe([(1.30,.22),(1.34,.29),(1.44,.29),(1.50,.20),(1.50,-.22),(1.44,-.30),(0,-.30)],turned,par=g); lathe([(1.30,.22),(1.30,.02),(0,.02)],mat('face',(.012,.010,.011),0,.30,coat=.6),par=g)
        for i in range(60):
            a=2*pi*i/60; big=i%5==0; l=.17 if big else .06; o=box((1.14*sin(a),1.14*cos(a),.05),(.045 if big else .014,l,.03),ivory if big else satin,.004,(0,0,-a),g)
        def hand(a,l,w,z,m):
            k=empty(); k.parent=g; k.rotation_euler=(0,0,-a); box((0,l*.38,z),(w,l,.035),m,.012,par=k); return k
        hand(R(-58),.80,.085,.09,chrome); mh=hand(R(54),1.16,.06,.13,chrome); sh=hand(R(196),1.2,.020,.17,glow); lathe([(0,.21),(.07,.21),(.085,.19),(.085,.06)],redm,n=48,par=g)
        p=[(1.30*j/48,.19+.07*(1-(j/48)**2)) for j in range(49)]; q=[(1.30*j/48,.17+.07*(1-(j/48)**2)) for j in range(48,-1,-1)]; lathe(p+q,mat('gls',(1,1,1),0,0,trans=1,ior=1.3),par=g)
        # an arrow going back round the face
        ar=empty(); ar.parent=e; r0,r1=1.34,1.60; P=[]
        a0,a1=R(18),R(318)
        for k in range(121): a=a0+(a1-a0)*k/120; P.append((r1*cos(a),r1*sin(a)))
        for k in range(121): a=a1-(a1-a0)*k/120; P.append((r0*cos(a),r0*sin(a)))
        # head at the a0 end, pointing clockwise in the outline (the ring then turns the other way for the eye: back in time)
        head=[((r0+r1)/2+.0,0)]
        i0=len(P); rm=(r0+r1)/2; tip=a0-R(17); P+=[((r0-.19)*cos(a0),(r0-.19)*sin(a0)),(rm*cos(tip),rm*sin(tip)),((r1+.19)*cos(a0),(r1+.19)*sin(a0))]
        shape([P],.10,.04,candy,.02,par=ar); ar.scale=(-1,1,1)
        def rewind(p): sh.rotation_euler=(0,0,-R(196)+2*pi*p); ar.rotation_euler=(0,0,2*pi*p)
        ACT.append(rewind)
    elif which=='guide':
        shape([rrect(-1.62,-1.20,1.62,1.28,.22)],.14,.05,slab); shape([rrect(-1.70,-1.28,1.70,1.36,.28),rrect(-1.62,-1.20,1.62,1.28,.22)],.19,.022,satin)
        # the hours along the top, four channels below
        for k in range(13): 
            x=-1.38+k*.23; shape([rrect(x-.012,.98 if k%2 else .90,x+.012,1.08,.006,3)],.012,.004,ivory,.16)
        W4=[[.92,.62,1.10],[.58,1.24,.82],[1.28,.70,.66],[.76,.98,.90]]; bars=[]
        for j,row in enumerate(W4):
            x=-1.44; y=.70-j*.46; tot=sum(row)
            for k,wd in enumerate(row):
                wd=wd/tot*2.88; m=mat('bar%d%d'%(j,k),(.60,.58,.57) if (j+k)%2 else (.16,.15,.155),1,.26,aniso=.5,noise=.05,nscale=6,stretch=(1,50,1)); shape([rrect(x+.03,y-.36,x+wd-.03,y,.075)],.045,.02,m,.19); x+=wd
        nl=empty(); nl.parent=e; lathe([(0,-1.12),(.018,-1.12),(.018,1.12),(0,1.12)],mat('now',(1,.05,.04),0,.4,emit=(1,.05,.045),es=26),n=24,par=nl); nl.rotation_euler=(R(90),0,0)
        nk=empty(); nk.parent=e; lathe([(0,.10),(.055,.10),(.075,.08),(.075,-.02),(0,-.02)],mat('nowk',(1,.05,.04),0,.3,emit=(1,.06,.05),es=9),n=40,par=nk)
        def slide(p): x=-.05-1.05*cos(2*pi*p); nl.location=(x,-.06,.315); nk.location=(x,1.10,.27)
        ACT.append(slide)
    elif which=='download':
        ar=empty(); ar.parent=e
        A=[(-.30,1.36),(.30,1.36),(.30,.18),(.80,.18),(0,-.72),(-.80,.18),(-.30,.18)]; shape([A],.20,.075,candy,par=ar)
        U=[(-1.44,-.36),(-1.14,-.36),(-1.14,-1.04),(1.14,-1.04),(1.14,-.36),(1.44,-.36),(1.44,-1.36),(-1.44,-1.36)]; shape([U],.24,.06,satin)
        tr=mat('tray',(1,.05,.04),0,.4,emit=(1,.045,.04),es=4); shape([[(-1.05,-1.0),(1.05,-1.0),(1.05,-.95),(-1.05,-.95)]],.06,.01,tr)
        def drop(p):
            # falls into the tray, rests while the light comes up, and floats back
            y=.34*(1-ease(p/.30)) if p<.30 else 0 if p<.45 else .34*ease((p-.45)/.50)
            ar.location=(0,y-.10,0); lit=ease((p-.24)/.10)*(1-ease((p-.42)/.45)); tr.node_tree.nodes['Principled BSDF'].inputs['Emission Strength'].default_value=2.2+13*lit
        ACT.append(drop)
    elif which=='card':
        # two cards, one lacquer and one metal, standing on the glass
        def card(m,edge,loc,rot,logo):
            c=empty(loc,rot); c.parent=e; shape([rrect(-1.50,-.95,1.50,.95,.16)],.022,.012,m,par=c); shape([rrect(-1.515,-.965,1.515,.965,.17),rrect(-1.49,-.94,1.49,.94,.15)],.026,.006,edge,par=c)
            shape([rrect(-1.24,.02,-.82,.34,.06)],.006,.004,satin,.034,par=c)
            for k in range(3): shape([rrect(-1.24+.0,.095+k*.075,-.82,.105+k*.075,.002,2)],.002,.001,dark,.042,par=c)
            for k,wd in enumerate((1.25,.80)): shape([rrect(-1.24,-.46-k*.20,-1.24+wd,-.39-k*.20,.03)],.004,.003,satin if m is not satin else dark,.034,par=c)
            if logo: shape([rrect(.80,.32,1.26,.78,.11)],.010,.006,candy,.034,par=c)
        card(satin,chrome,(.34,.34,-.45),(0,R(6),R(-7)),False); card(slab,satin,(-.16,-.16,.12),(0,R(-4),R(5)),True)
    elif which=='shield':
        P=[]
        top=[(-1.18,.98),(-.62,1.02),(0,1.36),(.62,1.02),(1.18,.98)]
        def bez(a,b,c,d,n=40): return [tuple(((1-t)**3*a[i]+3*(1-t)**2*t*b[i]+3*(1-t)*t*t*c[i]+t**3*d[i]) for i in (0,1)) for t in [k/n for k in range(n+1)]]
        P=bez((0,1.42),(.40,1.14),(.85,1.02),(1.22,1.02))+bez((1.22,1.02),(1.24,-.10),(.92,-.98),(0,-1.42))+bez((0,-1.42),(-.92,-.98),(-1.24,-.10),(-1.22,1.02))+bez((-1.22,1.02),(-.85,1.02),(-.40,1.14),(0,1.42))
        SP_=Polygon(P).buffer(0); o=shape([ring(SP_.buffer(-.30).buffer(.05))],.12,.15,candy); o.data.offset=0
        o=shape([ring(SP_.buffer(.06)),ring(SP_.buffer(-.07))],.17,.03,satin,-.04); o.data.offset=0; o=shape([ring(SP_)],.05,.02,slab,-.14); o.data.offset=0
        K=[(-.52,.06),(-.30,.27),(-.10,.05),(.36,.52),(.57,.31),(-.10,-.38)]; shape([K],.05,.03,ivory,.30)
    elif which=='lock':
        body=rrect(-1.02,-1.30,1.02,.36,.26); shape([body],.34,.09,turned); shape([rrect(-.86,-1.14,.86,.20,.16)],.02,.02,slab,.40)
        pts=[]; rr_=.66
        c=bpy.data.curves.new('s','CURVE'); c.dimensions='3D'; c.bevel_depth=.155; c.bevel_resolution=12; sp=c.splines.new('POLY'); L=[(-rr_,.20)]+[(rr_*cos(pi-pi*k/48),.62+rr_*sin(pi-pi*k/48)) for k in range(49)]+[(rr_,.20)]; sp.points.add(len(L)-1)
        for i,(x,y) in enumerate(L): sp.points[i].co=(x,y,0,1)
        o=bpy.data.objects.new('s',c); S.collection.objects.link(o); c.materials.append(chrome); o.parent=e
        lathe([(0,.47),(.17,.47),(.17,.45)],glow,n=48,par=e).location=(0,-.36,0); shape([[(-.075,-.40),(.075,-.40),(.13,-.82),(-.13,-.82)]],.03,.004,glow,.44); lathe([(.20,.44),(.20,.475),(.27,.475),(.285,.44)],chrome,n=64,par=e).location=(0,-.36,0)
    ground({'clock':.06,'heart':.10,'gear':.12,'guide':.36,'card':.60,'shield':.18,'lock':.30}.get(which,.25))
    area((-4.2,-4,5),(0,0,1.8),1.3,540,WARM,4.5); area((4.4,-.9,2.8),(0,0,1.7),1.0,430,RED,4); back((-2.8,3.2,4),(0,0,1.8),2,420,RED,3); area((1.8,-6,6.2),(0,0,1.8),2.2,200,COOL,.5)
    cam((.5,-9.0,2.3),(0,0,1.72),54,(-.1,-.25,1.75),2)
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
rnd=random.Random({'lens':11,'reel':23,'tv':37}.get(which,sum(map(ord,which))))
def dot(l,r,col,es):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=r,location=l,segments=16,ring_count=8); o=C.object; m=bpy.data.materials.new('d'); m.use_nodes=True; t=m.node_tree
    for n in list(t.nodes): t.nodes.remove(n)
    em=t.nodes.new('ShaderNodeEmission'); em.inputs[0].default_value=(*col,1); em.inputs[1].default_value=es; ou=t.nodes.new('ShaderNodeOutputMaterial'); t.links.new(em.outputs[0],ou.inputs[0]); o.data.materials.append(m); return o
DOTS=[]
for i in range(46):
    y=rnd.uniform(9,24); w=(y+9)*.80; x=rnd.uniform(-w,w); z=rnd.uniform(.4,.42*(y+9)*.62+1.2)
    c=rnd.choice([(1,.10,.10),(1,.16,.12),(1,.55,.28),(1,.72,.45),(1,.35,.15)]); DOTS.append(dot((x,y,z),rnd.uniform(.05,.11)*(y+9)/18,c,rnd.choice([1.2,2,3,5,9])))
for i in range(0):
    y=rnd.uniform(-7.2,-5.2); dot((rnd.uniform(-1.1,1.1),y,rnd.uniform(1.0,3.0)),rnd.uniform(.0025,.006),(1,.75,.6),rnd.uniform(8,26))
d=bpy.data.cameras.new('c'); d.lens=CAM['lens']*{'reel':.98}.get(which,1); co=bpy.data.objects.new('c',d); S.collection.objects.link(co); S.camera=co
d.dof.use_dof=True; d.dof.aperture_blades=9; d.dof.aperture_rotation=.3
AP={'lens':.40,'tv':.38}.get(which,.36); base=e.rotation_euler.copy()
S.render.image_settings.file_format='PNG'; S.render.image_settings.color_depth='16'; S.render.resolution_y=W//2
import os,time
os.makedirs(OUT,exist_ok=True); S.render.use_persistent_data=False
# How close: the lens and the reel fill the frame, the others stand whole in it.
d.lens*={'lens':.74,'reel':.70,'tv':.60,'heart':.62,'clock':.63,'guide':.66,'gear':.60,'search':.58,'card':.62}.get(which,.62)
aim={'lens':(.10,0,.10),'reel':(0,0,.16),'tv':(0,0,-.14),'search':(.18,0,-.12),'heart':(0,0,-.03),'clock':(0,0,-.03),'gear':(.10,0,.02),'guide':(0,0,-.05)}.get(which,(0,0,-.08))
to=CAM['to']; p=to+Vector((CAM['l']-to)); p.z+=.10
co.location=p; co.rotation_euler=(to+Vector(aim)-p).to_track_quat('-Z','Y').to_euler()
fp=CAM['f']; look=(to-p).normalized(); d.dof.focus_distance=(fp-p).dot(look); d.dof.aperture_fstop=d.lens/1000/AP
P01={'heart':.15,'download':.6,'guide':.30}.get(which,.02)
for o,a in BL: o.rotation_euler=(0,0,a+.42); o.location.x=.52*cos(a); o.location.y=.52*sin(a)
for f in ACT: f(P01)
def shot(n,sp):
    t0=time.time(); cy.samples=sp; S.render.filepath=f'{OUT}/{which}-{n}.png'; bpy.ops.render.render(write_still=True); print('T',which,n,round(time.time()-t0,1),flush=True)
shot('full',SP)
# In layers, so the lights behind can move a little against the object: the object without them, its shape, and the lights alone.
for o in DOTS: o.hide_render=True
shot('object',SP)
for o in FLOOR: o.hide_render=True
S.render.film_transparent=True; S.render.image_settings.color_mode='RGBA'; shot('shape',48)
S.render.film_transparent=False; S.render.image_settings.color_mode='RGB'
for o in FLOOR: o.hide_render=False
for o in S.objects: o.hide_render=not(o in DOTS or o in FLOOR)
shot('lights',max(64,SP//2))
