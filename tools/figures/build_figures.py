"""Build six original clothed teaching figures over MakeHuman CC0 anatomy.
Run: E:/JIANMO/blender.exe -b --factory-startup --python tools/figures/build_figures.py
All source graphical assets and rig weights are CC0; no MakeHuman code is used.
"""
import bpy, json, math
from pathlib import Path
import numpy as np
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / 'assets/figures/source'
OUT = ROOT / 'assets/figures/generated'
EDIT = SRC / 'editable'
OUT.mkdir(parents=True, exist_ok=True)
EDIT.mkdir(parents=True, exist_ok=True)
V, GROUPS = [], {}
group = ''
for line in (SRC/'makehuman_base.obj').read_text(encoding='utf8').splitlines():
    if line.startswith('v '): V.append(list(map(float,line.split()[1:])))
    elif line.startswith('g '): group=line[2:]
    elif line.startswith('f '): GROUPS.setdefault(group,[]).append([int(s.split('/')[0])-1 for s in line.split()[1:]])
V = np.array(V,dtype=float)
for name in ['asian-male-young.target','universal-male-young-averagemuscle-averageweight.target']:
    for line in (SRC/name).read_text(encoding='utf8').splitlines():
        p=line.split()
        if len(p)==4 and not line.startswith('#'): V[int(p[0])] += np.array(list(map(float,p[1:])))
V = V * .1
V[:,1] += .822
RIG = json.loads((SRC/'default.mhskel').read_text(encoding='utf8'))
WEIGHTS = json.loads((SRC/'default_weights.mhw').read_text(encoding='utf8'))['weights']
JOINTS = {k:V[a].mean(0) for k,a in RIG['joints'].items()}
BONES = RIG['bones']

# Blender z up / forward -y. GLTF export restores Godot y up / forward +z.
def xyz(v): return (float(v[0]),-float(v[2]),float(v[1]))
def material(name, color, cloth=False):
    m=bpy.data.materials.new(name);m.diffuse_color=(*color,1);m.use_nodes=True
    n=m.node_tree.nodes; l=m.node_tree.links; bs=n.get('Principled BSDF')
    bs.inputs['Base Color'].default_value=(*color,1)
    bs.inputs['Roughness'].default_value=.88 if cloth else .72
    if cloth:
        noise=n.new('ShaderNodeTexNoise');noise.inputs['Scale'].default_value=190
        bump=n.new('ShaderNodeBump');bump.inputs['Strength'].default_value=.12;bump.inputs['Distance'].default_value=.001
        l.new(noise.outputs['Fac'],bump.inputs['Height']);l.new(bump.outputs['Normal'],bs.inputs['Normal'])
    return m
def mesh(name, vertices, faces, mat, smooth=True):
    me=bpy.data.meshes.new(name);me.from_pydata([xyz(v) for v in vertices],[],faces);me.update()
    ob=bpy.data.objects.new(name,me);bpy.context.collection.objects.link(ob);ob.data.materials.append(mat)
    for p in me.polygons:p.use_smooth=smooth
    return ob
def finish(ob, sub=1):
    bpy.context.view_layer.objects.active=ob
    if sub:
        mod=ob.modifiers.new('Tailored surface','SUBSURF');mod.levels=sub
        bpy.ops.object.modifier_apply(modifier=mod.name)
    return ob
def tint_surface(ob, name, colors, roughness):
    values = np.ones((len(colors), 4), dtype=np.float32)
    values[:, :3] = colors
    attr = ob.data.color_attributes.new(name=name, type='FLOAT_COLOR', domain='POINT')
    attr.data.foreach_set('color', values.ravel())
    mat = material(name, (1.0, 1.0, 1.0))
    mat.diffuse_color = (*np.mean(colors, axis=0), 1.0)
    nodes = mat.node_tree.nodes
    tint = nodes.new('ShaderNodeVertexColor')
    tint.layer_name = attr.name
    shader = nodes.get('Principled BSDF')
    shader.inputs['Roughness'].default_value = roughness
    mat.node_tree.links.new(tint.outputs['Color'], shader.inputs['Base Color'])
    ob.data.materials.clear()
    ob.data.materials.append(mat)


def smoothstep(value):
    t = np.clip(value, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def gaussian(value):
    return np.exp(-(value * value))


def sculpture_points(ob):
    return np.array([(v.co.x, v.co.z, -v.co.y) for v in ob.data.vertices])


def surface_tree(ob):
    return BVHTree.FromPolygons(
        [v.co for v in ob.data.vertices],
        [p.vertices[:] for p in ob.data.polygons],
    )


def front_depth(tree, x, height):
    hit, _, _, _ = tree.ray_cast(Vector((x, -.45, height)), Vector((0, 1, 0)))
    return -hit.y if hit is not None else None


def tint_face(ob, cfg, variant, shift, base_color, hair_color, eye_centers):
    # Colour follows the same continuous mesh as the eyelids, lips and nose.
    # Nothing is laid over the lips, and the beard deforms with the face.
    points = sculpture_points(ob)
    x, height, forward = points.T
    y = height - shift
    ax = np.abs(x)
    front = smoothstep((forward - .077) / .039)
    color = np.tile(base_color, (len(points), 1))

    def paint(tone, opacity):
        opacity = np.clip(opacity, 0, 1)[:, None]
        color[:] = color * (1 - opacity) + np.asarray(tone) * opacity

    cheeks = gaussian((ax - .041) / .020) * gaussian((y - 1.490) / .024) * front
    paint((.56, .265, .182), .19 * cheeks)
    ear = smoothstep((ax - .054) / .017) * gaussian((y - 1.492) / .028)
    paint((.49, .242, .160), .22 * ear)
    mouth_width = [.024, .023, .022, .026, .022, .024][variant]
    mouth_y = 1.451 + .003 * (ax / mouth_width) ** 2
    lip_region = smoothstep((mouth_width + .002 - ax) / .008) * front
    paint((.43, .194, .147), .68 * lip_region * gaussian((y - mouth_y - .002) / .0067))
    paint((.175, .074, .059), .52 * lip_region * gaussian((y - mouth_y) / .0018))

    brow_levels = [0, .001, .001, -.002, 0, .0005]
    brow_heights = [1.0, 1.12, .85, 1.0, .90, .87]
    for ex, ey, _ in eye_centers:
        direction = 1 if ex > 0 else -1
        u = (x - ex) * direction
        eye_height = ey - shift
        lid_y = eye_height - .0045 + .14 * np.abs(u)
        lid = smoothstep((.015 - np.abs(u)) / .005) * gaussian((y - lid_y) / .0026)
        paint((.35, .207, .143), .28 * front * lid)
        centerline = eye_height + .0148 + brow_levels[variant] + .0035 * gaussian((u - .002) / .010)
        falloff = smoothstep((.020 - np.abs(u)) / .007)
        brow = falloff * gaussian((y - centerline) / (.003 * brow_heights[variant]))
        paint((.068, .044, .030), .89 * front * brow)

    if cfg.get('beard'):
        # The upper lip and sideburns are separate masks on the real facial
        # anatomy; a narrow skin border keeps the mouth silhouette legible.
        jawline = 1.438 + .113 * np.minimum(ax / .073, 1.0) ** 1.7
        outer = smoothstep((.075 - ax) / .009) * smoothstep((forward - .043) / .049)
        bottom = smoothstep((y - 1.408 - .016 * (ax / .075) ** 2) / .009)
        jaw = smoothstep((jawline - y) / .010) * outer * bottom
        moustache_y = 1.465 + .008 * gaussian((ax - .012) / .013) - .005 * (ax / .032) ** 2
        moustache = (
            gaussian((y - moustache_y) / .0049)
            * smoothstep((ax - .002) / .005)
            * smoothstep((.033 - ax) / .008)
            * front
        )
        grain = .88 + .12 * np.sin(x * 1333 + y * 521) * np.sin(y * 813 - forward * 223)
        paint((.059, .040, .029), np.maximum(jaw, moustache) * grain)

    # Feather the hairline on the actual scalp and recess its temples smoothly.
    temple = gaussian((ax - .047) / .017)
    asymmetry = x * [.15, .04, -.08, .04, -.03, .08][variant]
    front_line = [1.584,1.591,1.579,1.592,1.590,1.583][variant] + .009 * temple + asymmetry
    rear_line = 1.444 if cfg.get('long_hair') else 1.473
    near_front = smoothstep((forward - .040) / .076)
    line = rear_line + (front_line - rear_line) * near_front
    ear_clearance = 1 - (smoothstep((ax - .060) / .011) * gaussian((y - 1.507) / .017))
    scalp = smoothstep((y - line) / .009) * ear_clearance
    strands = .91 + .075 * np.sin(290 * x + 57 * forward + 62 * y) + .040 * np.sin(537 * x - 88 * y)
    paint(np.asarray(hair_color)[None, :] * strands[:, None], scalp)
    volume = (.0057 if cfg.get('long_hair') else .0033) * scalp
    for vertex, amount in zip(ob.data.vertices, volume):
        if amount > .0001:
            vertex.co += vertex.normal * amount
    ob.data.update()
    tint_surface(ob, 'Skin and scalp', color, .77)


def scalp_section(ob, height):
    points = []
    for edge in ob.data.edges:
        a, b = (ob.data.vertices[i].co for i in edge.vertices)
        if (a.z - height) * (b.z - height) < 0:
            v = a.lerp(b, (height - a.z) / (b.z - a.z))
            points.append((v.x, -v.y))
    section = np.asarray(points)
    center = (section.min(0) + section.max(0)) * .5
    offset = section - center
    angles = np.arctan2(offset[:,1], offset[:,0]) % math.tau
    order = np.argsort(angles)
    angles = angles[order]
    radii = np.linalg.norm(offset, axis=1)[order]

    def radius(angle):
        return float(np.interp(angle % math.tau, angles, radii, period=math.tau))

    return center, radius


def add_ring_faces(faces, segments, ring_count):
    for j in range(ring_count - 1):
        for i in range(segments):
            a = j * segments + i
            b = j * segments + (i + 1) % segments
            faces.append((a, a + segments, b + segments, b))


def fitted_cap(skin, coat_color, trim, red, variant):
    # The opening follows this person's finished scalp section. The first
    # ring sits inside the hairline and shares the surface of the cap wall.
    top = max(v.co.z for v in skin.data.vertices)
    base = top - .064
    center, radius = scalp_section(skin, base)
    # Height, radius scale, strength of the rounded eight-panel outline.
    profile = [
        (-.003, .978, 0), (0, 1.014, 0), (.015, 1.019, 0),
        (.022, 1.108, .41), (.031, 1.227, .93), (.042, 1.238, .99),
        (.054, 1.162, .99), (.062, 1.023, .89), (.068, .784, .64),
        (.072, .45, .37), (.074, .17, .15), (.0745, .043, 0),
    ]
    segments = 96
    vertices, colors, faces = [], [], []
    phase = [.032, -.041, 0, .025, -.045, 0][variant]
    for index, (height, scale, corner) in enumerate(profile):
        for i in range(segments):
            a = i * math.tau / segments
            panel_angle = (a - math.pi / 2 + phase) % (math.pi / 4) - math.pi / 8
            octagon = math.cos(math.pi / 8) / math.cos(panel_angle)
            seam_distance = math.pi / 8 - abs(panel_angle)
            seam = math.exp(-(seam_distance / .056) ** 2) * corner
            radius_here = radius(a) * scale * (1 + corner * (octagon - 1)) - seam * .0015
            cloth_ease = corner * (.0028 * math.sin(3 * a + phase * 18) + .0008 * math.cos(a))
            vertices.append((
                center[0] + radius_here * math.cos(a),
                base + height + cloth_ease,
                center[1] + radius_here * math.sin(a),
            ))
            panel_tone = .017 * math.cos(3 * (a - panel_angle)) * corner
            tint = (.84 if index < 3 else 1.) + panel_tone - seam * .22
            colors.append(np.array(coat_color) * tint)
    add_ring_faces(faces, segments, len(profile))
    faces.append(tuple((len(profile) - 1) * segments + i for i in range(segments - 1, -1, -1)))
    cap = mesh('Eight-panel fitted cloth cap', vertices, faces, trim)
    tint_surface(cap, 'Cap panel cloth', np.asarray(colors), .91)
    bind(cap, rigid='head')
    finish(cap)

    vertices, faces = [], []
    for a in np.linspace(-1.10, 1.10, 31):
        position = math.pi / 2 - a
        r = radius(position)
        for t in (0., .24, .72, 1.):
            reach = r * (.94 + .05 * t) + .037 * t * math.cos(a)
            vertices.append((
                center[0] + math.sin(a) * reach,
                base + .008 - .013 * t - .005 * math.sin(a) ** 2,
                center[1] + math.cos(a) * reach,
            ))
    for i in range(30):
        for j in range(3):
            a = i * 4 + j
            faces.append((a, a + 1, a + 5, a + 4))
    visor = mesh('Curved stitched cloth visor', vertices, faces, trim)
    bind(visor, rigid='head')
    visor.modifiers.new('Cloth edge thickness', 'SOLIDIFY').thickness = .0025
    finish(visor)
    bpy.context.view_layer.objects.active = visor
    bpy.ops.object.modifier_apply(modifier='Cloth edge thickness')

    outer = surface_tree(cap)
    star_y = base + .030
    star = [(center[0], star_y)]
    for i in range(10):
        angle = math.pi / 2 + i * math.pi / 5
        r = .0118 if i % 2 == 0 else .0049
        star.append((center[0] + r * math.cos(angle), star_y + r * math.sin(angle)))
    points = [(x, y, front_depth(outer, x, y) + .0008) for x, y in star]
    patch = mesh('RedStar', points, [(0, 1+i, 1+(i+1)%10) for i in range(10)], red)
    bind(patch, rigid='head')
    tree = surface_tree(skin)
    lower = min(v.co.z for v in cap.data.vertices)
    contact = [tree.find_nearest(v.co)[3] * 1000 for v in cap.data.vertices if v.co.z < lower + .002]
    return {
        'scalp_top_m': round(top, 5), 'band_base_m': round(base, 5),
        'contact_min_mm': round(min(contact), 2),
        'contact_p95_mm': round(float(np.percentile(contact, 95)), 2),
        'contact_max_mm': round(max(contact), 2),
    }

def bind(ob, ids=None, rigid=None):
    if rigid:
        g=ob.vertex_groups.new(name=rigid);g.add(list(range(len(ob.data.vertices))),1,'REPLACE')
    else:
        remap={int(old):new for new,old in enumerate(ids)}
        for bone,ws in WEIGHTS.items():
            pairs=[(remap[i],w) for i,w in ws if i in remap]
            if pairs:
                g=ob.vertex_groups.new(name=bone)
                for i,w in pairs:g.add([i],w,'REPLACE')
    mod=ob.modifiers.new('Living pose','ARMATURE');mod.object=ARM
    ob.parent=ARM
def subset(name, points, faces, mat, inflate=0, rigid=None, sub=1):
    ids=np.array(sorted(set(i for f in faces for i in f)),dtype=int)
    mapping={int(i):j for j,i in enumerate(ids)}
    ob=mesh(name, points[ids], [[mapping[i] for i in f] for f in faces],mat)
    if inflate:
        # Normal offset in rest silhouette, not separate primitive limbs.
        for vert in ob.data.vertices:vert.co += vert.normal*inflate
    bind(ob,ids,rigid)
    return finish(ob,sub)
def curve(name, pts, radius, mat, rigid='head', closed=False):
    cu=bpy.data.curves.new(name,'CURVE');cu.dimensions='3D';cu.resolution_u=8;cu.bevel_depth=radius;cu.bevel_resolution=2
    sp=cu.splines.new('POLY');sp.points.add(len(pts)-1)
    for p,v in zip(sp.points,pts):p.co=(*xyz(v),1)
    sp.use_cyclic_u=closed
    ob=bpy.data.objects.new(name,cu);bpy.context.collection.objects.link(ob);ob.data.materials.append(mat)
    bpy.context.view_layer.objects.active=ob;ob.select_set(True);bpy.ops.object.convert(target='MESH');ob.select_set(False)
    bind(ob,rigid=rigid)
    return ob
def uvball(name, center, scale, mat, rigid='head'):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=24,ring_count=12,location=xyz(center))
    ob=bpy.context.object;ob.name=name;ob.scale=(scale[0],scale[2],scale[1])
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    for p in ob.data.polygons:p.use_smooth=True
    ob.data.materials.append(mat);bind(ob,rigid=rigid);ob.select_set(False)
    return ob
def cube(name, center, scale, mat, bevel=.005, rigid='spine03'):
    bpy.ops.mesh.primitive_cube_add(size=1,location=xyz(center));ob=bpy.context.object;ob.name=name;ob.scale=(scale[0],scale[2],scale[1])
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    ob.data.materials.append(mat)
    if bevel:
        mod=ob.modifiers.new('Soft cloth edges','BEVEL');mod.width=bevel;mod.segments=3
        bpy.ops.object.modifier_apply(modifier=mod.name)
    for p in ob.data.polygons:p.use_smooth=True
    bind(ob,rigid=rigid);ob.select_set(False)
    return ob
def radial(name, profile, mat, center=(0,0,0), n=48, octagon=0, rigid='head'):
    verts=[];faces=[]
    for j,(y,rx,rz) in enumerate(profile):
        for i in range(n):
            a=i*2*math.pi/n
            fold=1 + octagon*math.cos(a*8) + .008*math.sin(a*5+j*.7)
            verts.append((center[0]+rx*math.cos(a)*fold,center[1]+y,center[2]+rz*math.sin(a)*fold))
    for j in range(len(profile)-1):
        for i in range(n):
            a=j*n+i;b=j*n+(i+1)%n;faces.append((a,a+n,b+n,b))
    faces.extend([tuple(range(n)),tuple((len(profile)-1)*n+i for i in range(n-1,-1,-1))])
    ob=mesh(name,verts,faces,mat);bind(ob,rigid=rigid);return finish(ob,1)

def map_segment(a,b,c,d):
    a,b,c,d=map(Vector,(a,b,c,d))
    q=(b-a).rotation_difference(d-c);R=np.array(q.to_matrix());s=(d-c).length/(b-a).length
    # Preserve transverse girth when a limb length is adjusted.
    direction=np.array((b-a).normalized());stretch=np.eye(3)+(s-1)*np.outer(direction,direction)
    R=R@stretch;t=np.array(c)-R@np.array(a)
    return R,t
def posed_vertices(points, transforms):
    out=np.zeros_like(points);total=np.zeros(len(points))
    for bone,ws in WEIGHTS.items():
        if not ws:continue
        ids=np.array([i for i,w in ws],dtype=int);w=np.array([w for i,w in ws])
        R,t=transforms[bone];out[ids]+=(points[ids]@R.T+t)*w[:,None];total[ids]+=w
    good=total>0
    out[good]/=total[good,None];out[~good]=points[~good]
    return out
def joint(bone, end='head'):
    return JOINTS[BONES[bone][end]]


def unit(value):
    return np.asarray(Vector(value).normalized())


# Elbow X, elbow setback from the shoulder, elbow depth,
# then wrist X, wrist setback and wrist depth. Values are scene metres.
ARM_RESTS = (
    ((-.228, .190, .067, -.133, .311, .230), (.224, .215, .065, .216, .427, .088)),
    ((-.218, .215, .063, -.204, .423, .112), (.232, .210, .043, .229, .437, .073)),
    ((-.219, .215, .062, -.210, .434, .090), (.226, .192, .079, .130, .324, .215)),
    ((-.245, .226, .042, -.244, .436, .091), (.252, .215, .059, .232, .416, .115)),
    ((-.206, .136, .094, -.104, .295, .240), (.210, .143, .087, .102, .299, .258)),
    ((-.217, .208, .077, -.178, .400, .155), (.232, .225, .052, .228, .449, .074)),
)
FOOT_RESTS = (
    ((-.128, .051), (.113, -.012)),
    ((-.113, .031), (.124, .070)),
    ((-.112, .056), (.100, .009)),
    ((-.134, .039), (.141, .078)),
    ((-.112, .390), (.109, .404)),
    ((-.106, .014), (.119, .060)),
)


def pose_hand(transforms, suffix, side, wrist, destination, forearm, seated, gesturing):
    middle = joint('finger3-1.' + suffix) - wrist
    direction = unit(middle)
    across = joint('finger2-1.' + suffix) - joint('finger5-1.' + suffix)
    thumb = unit(across - direction * np.dot(direction, across))
    palm = np.cross(direction, thumb) * side
    target = unit((side * .01, -.11, 1.0) if seated else forearm @ direction)
    if gesturing:
        target = unit(target * .65 + np.asarray((side * -.12, -.98, .16)) * .35)
    palm_guide = np.array((0, -1, -.18) if seated else (-side * .86, -.12, -.42))
    new_palm = unit(palm_guide - target * np.dot(palm_guide, target))
    new_thumb = np.cross(new_palm, target) * side
    original_frame = np.stack((direction, thumb, palm), axis=1)
    posed_frame = np.stack((target, new_thumb, new_palm), axis=1)
    hand_rotation = posed_frame @ original_frame.T
    hand_transform = (hand_rotation, destination - hand_rotation @ wrist)
    for name in BONES:
        if name.endswith('.' + suffix) and name.startswith(('wrist', 'metacarpal', 'finger')):
            transforms[name] = hand_transform
    for finger in range(1, 6):
        base = 'finger%d-1.%s' % (finger, suffix)
        start = hand_rotation @ joint(base) + hand_transform[1]
        finger_dir = unit(joint(base, 'tail') - joint(base))
        axis = Vector(hand_rotation @ np.cross(finger_dir, palm)).normalized()
        progress = 0.
        # The heavier curl of a hanging hand is eased for the two tabletop
        # gestures and the palms lying against the seated character's thighs.
        bend = .34 if seated else (.52 if gesturing else 1.)
        if finger == 1:
            bend *= .43
        for part, flex in enumerate((.16, .30, .20), 1):
            name = 'finger%d-%d.%s' % (finger, part, suffix)
            progress += bend * flex * (1 + (finger - 3) * .10)
            rotation = np.asarray(Matrix.Rotation(progress, 3, axis)) @ hand_rotation
            transforms[name] = (rotation, start - rotation @ joint(name))
            start = start + rotation @ (joint(name, 'tail') - joint(name))


def build_transforms(seated, variant):
    body_shift = np.array((0, -.365 if seated else 0., 0))
    transforms = {name: (np.eye(3), body_shift.copy()) for name in BONES}
    for index, (side, suffix) in enumerate(((-1, 'R'), (1, 'L'))):
        shoulder = joint('upperarm01.' + suffix)
        elbow = joint('lowerarm01.' + suffix)
        wrist = joint('wrist.' + suffix)
        origin = shoulder + body_shift
        if variant == 3:
            origin[0] += side * .009
        ex, eh, ez, wx, wh, wz = ARM_RESTS[variant][index]
        new_elbow = np.array((ex, origin[1] - eh, ez))
        new_wrist = np.array((wx, origin[1] - wh, wz))
        upper = map_segment(shoulder, elbow, origin, new_elbow)
        lower = map_segment(elbow, wrist, new_elbow, new_wrist)
        gesture = (variant, side) in ((0, -1), (2, 1))
        pose_hand(transforms, suffix, side, wrist, new_wrist, lower[0], seated, gesture)

        hip = joint('upperleg01.' + suffix)
        knee = joint('lowerleg01.' + suffix)
        ankle = joint('foot.' + suffix)
        fx, fz = FOOT_RESTS[variant][index]
        new_ankle = np.array((fx, .082, fz))
        new_hip = np.array((side * (.111 if variant == 3 else .103), hip[1] + body_shift[1], .004))
        new_knee = np.array((side * .104 + (fx - side * .104) * .70, .47, fz - .008))
        if seated:
            new_hip = np.array((side * .103, .525, .015))
            new_knee = np.array((fx, .490, fz))
        thigh = map_segment(hip, knee, new_hip, new_knee)
        shin = map_segment(knee, ankle, new_knee, new_ankle)
        foot = (np.eye(3), new_ankle - ankle)
        for name in BONES:
            if not name.endswith('.' + suffix):
                continue
            if name.startswith('upperarm'):
                transforms[name] = upper
            elif name.startswith('lowerarm'):
                transforms[name] = lower
            elif name.startswith('upperleg'):
                transforms[name] = thigh
            elif name.startswith('lowerleg'):
                transforms[name] = shin
            elif name.startswith(('foot', 'toe')):
                transforms[name] = foot
    return transforms

def create_armature(T):
    global ARM
    data=bpy.data.armatures.new('FigureRig');ARM=bpy.data.objects.new('FigureRig',data);bpy.context.collection.objects.link(ARM)
    bpy.context.view_layer.objects.active=ARM;ARM.select_set(True);bpy.ops.object.mode_set(mode='EDIT')
    for name,b in BONES.items():
        eb=data.edit_bones.new(name);R,t=T[name]
        eb.head=xyz(R@JOINTS[b['head']]+t);eb.tail=xyz(R@JOINTS[b['tail']]+t)
        if (eb.tail-eb.head).length<.001:eb.tail.z+=.005
    for name,b in BONES.items():
        if b['parent']:data.edit_bones[name].parent=data.edit_bones[b['parent']]
    bpy.ops.object.mode_set(mode='OBJECT');ARM.select_set(False)

def shape_person(variant):
    p = V.copy()
    x, y, z = V.T
    ax = np.abs(x)
    head = smoothstep((y - 1.417) / .043)
    widths = np.array([1.04, .97, .95, 1.10, .98, 1.015])
    depths = np.array([1.01, .98, .96, 1.05, .97, 1.0])
    jaw = gaussian((y - 1.453) / .026) * smoothstep((z - .030) / .068)
    jaw_width = [.006, -.012, -.032, .065, -.012, .026][variant]
    p[:, 0] *= 1 + (widths[variant] - 1) * head + jaw * jaw_width
    p[:, 2] *= 1 + (depths[variant] - 1) * head
    nose = gaussian(x / .024) * gaussian((y - 1.492) / .026) * smoothstep((z - .104) / .035)
    p[:, 2] += nose * [.003, .005, .002, -.004, .002, -.002][variant]
    cheek = gaussian((ax - .046) / .017) * gaussian((y - 1.487) / .023)
    p[:, 2] += cheek * smoothstep((z - .080) / .042) * [.001, -.002, -.003, .003, -.002, .002][variant]
    chin = gaussian(x / .040) * gaussian((y - 1.433) / .021) * smoothstep((z - .054) / .069)
    p[:, 1] += chin * [-.002, -.002, -.005, .003, -.001, .002][variant]
    mouth = gaussian(x / .030) * gaussian((y-1.452) / .014) * smoothstep((z-.106) / .027)
    p[:, 1] -= mouth * np.tanh((y-1.452) / .003) * [.0012, .0009, .0014, .0015, .0008, .0012][variant]
    if variant == 3:
        trunk = smoothstep((y - .79) / .12) * smoothstep((1.43 - y) / .12) * smoothstep((.258 - ax) / .075)
        p[:, 0] *= 1 + .085 * trunk
        p[:, 2] *= 1 + .075 * trunk
    return p


def add_eyes(posed, sclera, iris, pupil):
    centers = []
    for side, group in ((1, 'helper-l-eye'), (-1, 'helper-r-eye')):
        ids = sorted({i for face in GROUPS[group] for i in face})
        cx, cy, _ = np.mean(posed[ids], axis=0)
        cy += .0001
        bone = 'eye.L' if side > 0 else 'eye.R'
        ball = subset('Recessed eyeball', posed, GROUPS[group], sclera, rigid=bone, sub=2)
        tree = surface_tree(ball)
        # Follow sclera curvature with a shallow surface iris; the native
        # MakeHuman eyelid stays ahead of the parts it actually hides.
        center_depth = front_depth(tree, cx, cy)
        centers.append((cx, cy, center_depth + .00027))
        segments = 36
        verts = [centers[-1]]
        for radius in (.00235, .00565):
            for a in np.linspace(0, math.tau, segments, endpoint=False):
                x, y = cx + radius * math.cos(a), cy + radius * math.sin(a)
                verts.append((x, y, front_depth(tree, x, y) + .00033))
        faces = [(0, 1 + i, 1 + (i + 1) % segments) for i in range(segments)]
        for i in range(segments):
            j = (i + 1) % segments
            faces.append((1+i, 1+i+segments, 1+j+segments, 1+j))
        iris_ob = mesh('Iris and pupil', verts, faces, iris)
        iris_ob.data.materials.append(pupil)
        for polygon in iris_ob.data.polygons[:segments]:
            polygon.material_index = 1
        bind(iris_ob, rigid=bone)
    return centers


def add_glasses(skin, eye_centers, variant):
    metal = material('Dark narrow spectacle wire', (.068, .050, .033))
    skin_tree = surface_tree(skin)
    # Both rims are derived from the actual iris, with their outer edges
    # sloping toward the temples. Bridge and temples meet the nose and ears.
    record = []
    centers = sorted(eye_centers)
    rx = .0198 if variant == 2 else .0208
    ry = .0183 if variant == 2 else .0168
    for cx, cy, eye_depth in centers:
        side = math.copysign(1, cx)
        # Allow room at the brow and lower rim, while retaining nose support.
        rim_z = max(eye_depth + .014, front_depth(skin_tree, cx, cy + ry) + .0065)
        rim_y = cy
        def rim(angle):
            x = cx + rx * math.cos(angle)
            y = rim_y + ry * math.sin(angle)
            z = rim_z - side * (x - cx) * .18 - (y - rim_y) * .10
            return (x, y, z)
        curve('Eye-aligned spectacle rim', [rim(a) for a in np.linspace(0, math.tau, 56, endpoint=False)], .00110, metal, closed=True)
        outer = rim(0 if side > 0 else math.pi)
        ear_h = cy + .0035
        ear_x = side * (.071 if variant == 2 else .077)
        hinge = (outer[0] + side * .004, outer[1] + .003, outer[2] - .006)
        curve('Wire spectacle temple', [outer, hinge, (ear_x, ear_h, .057), (ear_x, ear_h - .002, .021), (ear_x - side * .002, ear_h - .010, .014)], .00105, metal)
        record.append({'rim_eye_alignment_mm': round((rim_y - cy)*1000, 2), 'clearance_mm': round((rim_z-eye_depth)*1000,2)})
    lx, ly, _ = centers[0]
    x_inner = abs(lx) - rx
    zy = ly + .006
    z_contact = front_depth(skin_tree, 0, zy) + .0014
    z_ends = max(centers[0][2], centers[1][2]) + .014
    curve('Wire nose bridge', [(-x_inner, ly+.003, z_ends), (-x_inner*.63, zy, (z_ends+z_contact)/2),
                               (0, zy+.001, z_contact), (x_inner*.63, zy, (z_ends+z_contact)/2),
                               (x_inner, ly+.003, z_ends)], .00113, metal)
    return record


def tailor(p, transforms, coat, pants, puttee):
    cloth = p.copy()
    forearms = {}
    for side, suffix in ((-1, 'R'), (1, 'L')):
        wrist = joint('wrist.' + suffix)
        elbow = joint('lowerarm01.' + suffix)
        forearms[side] = (wrist, unit(wrist - elbow))

    for i in {j for face in GROUPS['helper-tights'] for j in face}:
        x, y, z = p[i]
        ax = abs(x)
        if y > 1.325 and ax < .106:
            continue
        if ax > .195 and y > .96:
            # Arc-length wrinkles become folds after posing, with a smooth cuff.
            depth = .0024 * math.sin(x * 115 + y * 33) * math.cos(z * 31)
            cloth[i, 2] += depth
            cloth[i, 1] += .0021 * math.sin(x * 120 + y * 38)
        elif y < .82:
            suffix = 'L' if x > 0 else 'R'
            knee = joint('lowerleg01.' + suffix)
            ankle = joint('foot.' + suffix)
            hip = joint('upperleg01.' + suffix)
            lower_mix = float(np.clip((y-ankle[1])/(knee[1]-ankle[1]), 0, 1))
            thigh_mix = float(np.clip((y-knee[1])/(hip[1]-knee[1]), 0, 1))
            center = ankle + lower_mix * (knee - ankle) + thigh_mix * (hip - knee)
            ease = .84 + .25 * smoothstep((y - .34) / .115)
            cloth[i, 0] = center[0] + (x - center[0]) * ease
            cloth[i, 2] = center[2] + (z - center[2]) * ease
        else:
            cloth[i, 0] *= 1.08
            cloth[i, 2] = z * 1.09 + (.009 if z > .015 else -.008)
            cloth[i, 2] += .002 * math.sin(y * 92 + x * 45) * math.cos(x * 22)

    tunic_points = cloth.copy()
    x, y, z = p.T
    hem = smoothstep((.997-y)/.132) * smoothstep((.269-np.abs(x))/.062)
    tunic_points[:,0] *= 1 + .059 * hem
    tunic_points[:,2] += np.sign(z-.012) * .009 * hem

    top, bottom = [], []
    for face in GROUPS['helper-tights']:
        center = p[face].mean(0)
        x, y, _ = center
        if y > .845:
            wrist, direction = forearms[1 if x > 0 else -1]
            if abs(x) < .36 or np.dot(center - wrist, direction) < .003:
                top.append(face)
        if .064 < y < .869:
            bottom.append(face)
    posed_tunic = posed_vertices(tunic_points, transforms)
    posed_trousers = posed_vertices(cloth, transforms)
    tunic = subset('Continuous tunic and sleeves', posed_tunic, top, coat, inflate=.007, sub=1)
    trousers = subset('Continuous trousers and woven puttees', posed_trousers, bottom, pants, inflate=.006, sub=1)
    heights = np.array([v.co.z for v in trousers.data.vertices])
    wraps = smoothstep((.388 - heights) / .030)[:, None]
    color = np.asarray(pants.diffuse_color[:3])
    wrap_color = np.asarray(puttee.diffuse_color[:3])
    tint_surface(trousers, 'Woven trouser fabric', color*(1-wraps)+wrap_color*wraps, .89)
    return tunic, trousers


def add_puttee_seams(trousers, trim, variant):
    tree = surface_tree(trousers)
    for index, side in enumerate((-1, 1)):
        fx, fz = FOOT_RESTS[variant][index]
        points = []
        for a in np.linspace(0, math.tau * 6.7, 155):
            height = .118 + a / (math.tau * 6.7) * .237
            # Casting toward the leg gives the spiral the same contour as its cloth.
            direction = Vector((math.cos(a), -math.sin(a), 0))
            center = Vector((fx, -fz, height))
            hit, _, _, _ = tree.ray_cast(center + direction * .105, -direction, .12)
            if hit is not None:
                hit += direction * .00065
                points.append((hit.x, hit.z, -hit.y))
        if len(points) > 100:
            curve('Woven puttee spiral', points, .00065, trim, 'lowerleg01.' + ('L' if side > 0 else 'R'))


def add_uniform_details(tunic, trim, cloth, buttons, seated, shift):
    tree = surface_tree(tunic)
    def front(x, y):
        return front_depth(tree, x, y + shift)
    def fabric_patch(name, cx, cy, width, height, offset, mat):
        verts = []
        # The edges curve around the body and sit close to the tunic.
        for iy in range(5):
            y = cy + (iy / 4 - .5) * height
            for ix in range(5):
                x = cx + (ix / 4 - .5) * width
                depth = front(x, y)
                if depth is None:
                    return
                bulge = .0026 * math.sin(math.pi*ix/4) * math.sin(math.pi*iy/4)
                verts.append((x, y+shift, depth+offset+bulge))
        quads = []
        for j in range(4):
            for i in range(4):
                a = j * 5 + i
                quads.append((a, a+1, a+6, a+5))
        patch = mesh(name, verts, quads, mat)
        bind(patch, rigid='spine03')
        patch.modifiers.new('Folded woven edge', 'SOLIDIFY').thickness = .0024
        finish(patch)
        bpy.context.view_layer.objects.active = patch
        bpy.ops.object.modifier_apply(modifier='Folded woven edge')

    for side in (-1, 1):
        for py in (1.210, 1.066 if seated else 1.015):
            x = side * .081
            fabric_patch('Sewn patch pocket', x, py, .070, .080, .0023, cloth)
            fabric_patch('Rounded pocket flap', x, py+.030, .073, .021, .006, trim)
            z = front(x, py+.027)
            if z is not None:
                uvball('Pocket fastening', (x, py+.027+shift, z+.009), (.0031,.0031,.0020), buttons, 'spine03')

    ys = np.linspace(.907, 1.346, 21)
    points = [(0, y+shift, front(0, y)+.0015) for y in ys if front(0,y) is not None]
    curve('Front placket seam', points, .00255, trim, 'spine03')
    for y in (1.317, 1.233, 1.127, 1.021, .925):
        z = front(0,y)
        if z is not None:
            uvball('Tunic button', (0,y+shift,z+.0045), (.0050,.0050,.0025), buttons, 'spine03')


def add_shoes(shoe, variant):
    for index, side in enumerate((-1, 1)):
        x, z = FOOT_RESTS[variant][index]
        bone = 'foot.' + ('L' if side > 0 else 'R')
        verts, faces = [], []
        segments = 24
        profile = [(-.050,.025,.049),(-.034,.043,.082),(.018,.047,.089),
                   (.085,.050,.062),(.133,.044,.040),(.148,.017,.024)]
        for depth, width, rise in profile:
            for a in np.linspace(0, math.tau, segments, endpoint=False):
                verts.append((x+width*math.cos(a), .007+rise*(.46+.54*math.sin(a)), z+depth))
        for j in range(len(profile)-1):
            for i in range(segments):
                a = j * segments + i
                b = j * segments + (i+1) % segments
                faces.append((a,b,b+segments,a+segments))
        faces.extend([tuple(range(segments-1,-1,-1)),tuple((len(profile)-1)*segments+i for i in range(segments))])
        ob = mesh('Cloth shoe upper', verts, faces, shoe)
        bind(ob, rigid=bone)
        finish(ob)
        radial('Cloth shoe ankle', [(.039,.031,.031),(.063,.042,.042),(.110,.040,.038)],
               shoe, (x,0,z), 32, rigid=bone)


def add_collar(tunic, trim, red, shift):
    tree = surface_tree(tunic)
    seam = []
    for x in np.linspace(-.057,.057,25):
        height = 1.365 + .008 * (x/.057)**2 + shift
        seam.append((x,height,front_depth(tree,x,height)+.0009))
    curve('Stand collar seam', seam, .0010, trim, 'neck01')
    for side in (-1, 1):
        vertices, faces = [], []
        for j in range(5):
            t = j / 4
            for i in range(5):
                u = i / 4
                x = side * (.021 + .029 * u + .006 * t)
                y = 1.370 + .005 * u + .018 * t + shift
                depth = front_depth(tree, x, y) + .0017
                vertices.append((x,y,depth))
        for j in range(4):
            for i in range(4):
                a = j*5 + i
                face = (a,a+1,a+6,a+5)
                faces.append(face if side > 0 else face[::-1])
        ob = mesh('Sewn red collar tab', vertices, faces, red)
        bind(ob, rigid='neck01')


def frame_editable_model(seated):
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type == 'VIEW_3D':
                space = area.spaces.active
                space.region_3d.view_location = (0.,0.,.65 if seated else .84)
                space.region_3d.view_distance = 3.25
                space.region_3d.view_rotation = Vector((.68,-1.,.20)).to_track_quat('Z','Y')
                space.shading.color_type = 'MATERIAL'


def build(cfg, variant):
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    # Saved in a modelling-friendly state without accumulating .blend1 copies.
    bpy.context.preferences.filepaths.save_version = 0
    seated = bool(cfg.get('seated'))
    shift = -.365 if seated else 0.
    transforms = build_transforms(seated, variant)
    create_armature(transforms)
    p = shape_person(variant)
    posed = posed_vertices(p, transforms)
    skin_color = [(.565,.365,.254),(.521,.323,.221),(.558,.369,.265),
                  (.550,.348,.236),(.586,.376,.264),(.573,.371,.262)][variant]
    hair_color = [(.032,.026,.021),(.037,.028,.022),(.039,.032,.026),
                  (.043,.036,.029),(.038,.030,.024),(.032,.027,.022)][variant]
    coat_color = np.asarray(cfg['coat']) * np.array([.57,.59,.59])
    coat = material('Coarse grey cloth', coat_color, True)
    trim = material('Folded grey cloth', coat_color * .80, True)
    pants = material('Trousers', coat_color * .73, True)
    puttee = material('Woven leg strips', (.295,.277,.228), True)
    shoe = material('Dark cloth shoes', (.048,.044,.039), True)
    red = material('Red woven cloth', (.38,.043,.032), True)
    button = material('Dull jacket buttons', (.107,.088,.065))
    skin = material('Matte skin', skin_color)
    sclera = material('Warm sclera', (.49,.435,.361))
    iris = material('Brown iris', (.083,.054,.032))
    pupil = material('Dark pupil', (.018,.013,.010))
    for eye_material, roughness in ((sclera,.48),(iris,.45),(pupil,.41)):
        eye_material.node_tree.nodes.get('Principled BSDF').inputs['Roughness'].default_value = roughness

    skinfaces = []
    for face in GROUPS['body']:
        cx, cy, cz = p[face].mean(0)
        if (cy > 1.374 and abs(cx) < .118) or (abs(cx) > .426 and cy < 1.058 and cz > .098):
            skinfaces.append(face)
    skin_ob = subset('AnatomicalSkin', posed, skinfaces, skin, sub=1)
    centers = add_eyes(posed, sclera, iris, pupil)
    tint_face(skin_ob, cfg, variant, shift, skin_color, hair_color, centers)
    spectacles = add_glasses(skin_ob, centers, variant) if cfg.get('glasses') else None
    cap = fitted_cap(skin_ob, coat_color, trim, red, variant) if cfg.get('cap') else None

    tunic, trousers = tailor(p, transforms, coat, pants, puttee)
    add_shoes(shoe, variant)
    add_puttee_seams(trousers, trim, variant)
    add_collar(tunic, trim, red, shift)
    add_uniform_details(tunic, trim, coat, button, seated, shift)
    if seated:
        wood = material('Plain timber', (.20,.12,.067))
        cube('Chair seat', (0,.438,-.025), (.43,.035,.40), wood, .006, 'root')
        for x in (-.18,.18):
            for z in (-.19,.14):
                cube('Chair leg', (x,.214,z), (.035,.428,.035), wood, .003, 'root')
            cube('Chair back upright', (x,.69,-.19), (.033,.52,.033), wood, .003, 'root')
        for y in (.64,.85):
            cube('Chair back rail', (0,y,-.19), (.37,.046,.03), wood, .003, 'root')

    person = cfg['person_id']
    bpy.ops.export_scene.gltf(
        filepath=str(OUT / f'{person}.glb'), export_format='GLB',
        export_yup=True, export_animations=False, export_skins=True,
    )
    bpy.ops.object.select_all(action='DESELECT')
    bpy.context.view_layer.objects.active = ARM
    ARM.select_set(True)
    frame_editable_model(seated)
    bpy.ops.wm.save_as_mainfile(filepath=str(EDIT / f'{person}.blend'), compress=True)
    meshes = [ob.data for ob in bpy.context.scene.objects if ob.type == 'MESH']
    stats = {
        'person': person, 'vertices': sum(len(m.vertices) for m in meshes),
        'triangles': sum(len(poly.vertices)-2 for m in meshes for poly in m.polygons),
        'bones': len(BONES), 'seated': seated, 'cap_fit': cap, 'spectacles': spectacles,
    }
    print('FIGURE_BUILT', json.dumps(stats))
    return stats

def build_all():
    data = json.loads((ROOT / 'data/prototype/gouba_meeting.json').read_text(encoding='utf8'))
    configs = data['figures_v10'].values()
    stats = [build(cfg, index) for index, cfg in enumerate(configs)]
    (OUT / 'build_stats.json').write_text(json.dumps(stats, indent=2) + '\n', encoding='utf8')


if __name__ == '__main__':
    build_all()
