# Fits the Meshy chef pieces (tools/meshy/make_chef.js) to the shared KayKit
# Rig_Medium skeleton, the way docs/character_asset_spec.md asks:
#
#   blender -b --python tools/blender/fit_chef.py -- base
#       design/chef/raw/base_body.glb -> assets/chef/base_body.glb: the body
#       reshaped onto the rig's joints, skinned (weights copied from KayKit's
#       Barbarian), split into regions (Body_Torso, Body_ArmLeft, ...), the head
#       with a "Face" surface UV'd for the face canvas.
#   blender -b --python tools/blender/fit_chef.py -- look look_boy
#       design/chef/raw/look_boy.glb (the base body dressed) -> the same reshaping,
#       its skin cut away (by the texture's colour), and what's left split into
#       assets/wardrobe/{hair,tops,bottoms,shoes}/<name>.glb, skinned from the
#       base body. Prints which body regions each piece covers.
#
# Every Meshy body is measured the same way (landmarks()), so the dressed ones
# land on the base body.
import bpy, bmesh, sys, os, json, math
import numpy as np
from mathutils import Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
RIG_FILE = os.path.join(ROOT, "design/assets/KayKit_Adventurers_2.0_FREE/Characters/gltf/Barbarian.glb")
BASE_RAW = os.path.join(ROOT, "design/chef/raw/base_body.glb")
BASE_OUT = os.path.join(ROOT, "assets/chef/base_body.glb")

WAIST_Z = 0.70      # Tops above, bottoms below (rig space); the body's torso/hips split.

# The rig's own measurements (Blender space: z up, the chef faces -y; .l is +x).
RIG = {
	"arm_z": 1.107,       # Shoulder/arm line.
	"tip_x": 0.97,        # Finger tips.
	"wrist_x": 0.75,
	"leg_x": 0.171,       # Hip joints.
	"neck_z": 1.20,       # Where the head starts (head bone at 1.241).
	"crotch_z": 0.40,
	"torso_hw": 0.36,     # Half-width of the chest under the arms.
	"arm_thick": 0.24,
	"head_w": 1.02,       # Head width (KayKit's head, about).
}


def log(*a):
	print("[fit_chef]", *a, flush=True)


def clear():
	bpy.ops.wm.read_factory_settings(use_empty=True)


def import_glb(path):
	before = set(bpy.data.objects)
	bpy.ops.import_scene.gltf(filepath=path)
	return [o for o in bpy.data.objects if o not in before]


def verts_np(obj):
	me = obj.data
	a = np.empty(len(me.vertices) * 3)
	me.vertices.foreach_get("co", a)
	return a.reshape(-1, 3)


def set_verts(obj, v):
	obj.data.vertices.foreach_set("co", v.reshape(-1))
	obj.data.update()


def apply_transform(obj):
	m = obj.matrix_world.copy()
	obj.data.transform(m)
	obj.parent = None
	obj.matrix_world.identity()


# --- Measuring a body ---------------------------------------------------------

def landmarks(v):
	"""Feet at z 0 already. Finds the crotch, arm line, neck, wrists and tips."""
	x, y, z = v[:, 0], v[:, 1], v[:, 2]
	ax = np.abs(x)
	top = z.max()
	tip = ax.max()
	far = ax > tip * 0.8
	arm_z = float(np.median(z[far]))
	mid = (ax > tip * 0.55) & (ax < tip * 0.65)
	arm_thick = float(z[mid].max() - z[mid].min()) if mid.any() else 0.2
	# The chest under the arms.
	zc = arm_z - arm_thick * 0.9
	band = np.abs(z - zc) < 0.02
	torso_hw = float(ax[band].max())
	# Crotch: the lowest point on the middle line.
	centre = (ax < 0.02) & (z > 0.05)
	crotch = float(z[centre].min())
	# Legs' centre line.
	low = z < crotch * 0.6
	leg_x = float(np.median(ax[low]))
	# Neck: the narrowest slice between the arm line and the head's middle.
	best, neck = 1e9, arm_z
	for zz in np.linspace(arm_z + arm_thick * 0.5, arm_z + (top - arm_z) * 0.45, 40):
		s = np.abs(z - zz) < 0.01
		if s.sum() < 6:
			continue
		w = ax[s & (ax < torso_hw * 1.2)].max(initial=0)
		if 0 < w < best:
			best, neck = w, float(zz)
	# Wrist: the thinnest bit of arm between 60% and 92% of the way out.
	best, wrist = 1e9, tip * 0.78
	for xx in np.linspace(tip * 0.6, tip * 0.92, 30):
		s = (np.abs(ax - xx) < 0.01) & (z < neck)
		if s.sum() < 4:
			continue
		t = z[s].max() - z[s].min()
		if t < best:
			best, wrist = t, float(xx)
	head = z > neck
	head_w = float(ax[head].max() * 2)
	return dict(top=float(top), tip_x=float(tip), arm_z=arm_z, arm_thick=arm_thick, torso_hw=torso_hw,
		crotch_z=crotch, leg_x=leg_x, neck_z=neck, wrist_x=wrist, head_w=head_w)


def smoothstep(a, b, t):
	t = np.clip((t - a) / (b - a), 0.0, 1.0)
	return t * t * (3 - 2 * t)


def reshape(v, L):
	"""Moves a Meshy body's vertices (measured as L) onto the rig's joints."""
	x, y, z = v[:, 0].copy(), v[:, 1].copy(), v[:, 2].copy()
	ax, sgn = np.abs(x), np.sign(x)
	# Up and down: piecewise through feet, crotch, arm line, neck; the head scaled whole.
	s_head = RIG["head_w"] / L["head_w"]
	kz = [0.0, L["crotch_z"], L["arm_z"], L["neck_z"]]
	tz = [0.0, RIG["crotch_z"], RIG["arm_z"], RIG["neck_z"]]
	z_body = np.interp(z, kz, tz)
	z_new = np.where(z > L["neck_z"], RIG["neck_z"] + (z - L["neck_z"]) * s_head, z_body)
	# Across: legs to the hip joints, the body to the chest width, the head whole.
	s_leg = RIG["leg_x"] / L["leg_x"]
	# Widths keep the body's own proportions (KayKit's barbarian is burly): the
	# torso as much wider as it got taller.
	s_torso = (RIG["neck_z"] - RIG["crotch_z"]) / (L["neck_z"] - L["crotch_z"])
	t = smoothstep(L["crotch_z"] - 0.05, L["crotch_z"] + 0.12, z)
	s_body = s_leg + (s_torso - s_leg) * t
	h = smoothstep(L["neck_z"] - 0.02, L["neck_z"] + 0.06, z)
	s_xy = s_body + (s_head - s_body) * h
	x_new = x * s_xy
	y_new = y * s_xy
	# Arms: out along x through the shoulder, wrist and tips; thickness to the rig's.
	s_arm = s_torso
	hw = L["torso_hw"] * s_torso
	ax_arm = np.interp(ax, [0.0, L["torso_hw"], L["tip_x"]], [0.0, hw, RIG["tip_x"]])
	w = smoothstep(L["torso_hw"] * 0.8, L["torso_hw"] * 1.08, ax) * (z < L["neck_z"]) * (np.abs(z - L["arm_z"]) < L["arm_thick"] * 1.2)
	x_arm = sgn * ax_arm
	z_arm = RIG["arm_z"] + (z - L["arm_z"]) * s_arm
	y_arm = y * s_arm
	out = np.stack([x_new + (x_arm - x_new) * w, y_new + (y_arm - y_new) * w, z_new + (z_arm - z_new) * w], axis=1)
	return out


def load_meshy(path):
	objs = import_glb(path)
	meshes = [o for o in objs if o.type == "MESH"]
	for o in objs:
		if o.type != "MESH":
			bpy.data.objects.remove(o)
	obj = meshes[0]
	apply_transform(obj)
	# glTF arrives split along its texture seams: weld it back (UVs are per
	# corner, so they stay), or every texture island looks like a loose piece.
	bm = bmesh.new()
	bm.from_mesh(obj.data)
	bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
	bm.to_mesh(obj.data)
	bm.free()
	v = verts_np(obj)
	v[:, 2] -= v[:, 2].min()
	v[:, 0] -= (v[:, 0].max() + v[:, 0].min()) / 2  # T-pose: arms make it symmetric.
	v[:, 1] -= np.median(v[:, 1])
	set_verts(obj, v)
	return obj


# --- The rig and its weights ----------------------------------------------------

def load_rig():
	objs = import_glb(RIG_FILE)
	rig = next(o for o in objs if o.type == "ARMATURE")
	donors = []
	for o in objs:
		if o.type == "MESH" and o.name in ("Barbarian_Body", "Barbarian_ArmLeft", "Barbarian_ArmRight", "Barbarian_LegLeft", "Barbarian_LegRight", "Barbarian_Head"):
			donors.append(o)
		elif o.type == "MESH":
			bpy.data.objects.remove(o)
	return rig, donors


def skin(obj, donor, rig):
	"""Copies vertex groups from `donor` (nearest face) and binds obj to rig."""
	for g in donor.vertex_groups:
		if g.name not in obj.vertex_groups:
			obj.vertex_groups.new(name=g.name)
	mod = obj.modifiers.new("dt", "DATA_TRANSFER")
	mod.object = donor
	mod.use_vert_data = True
	mod.data_types_verts = {"VGROUP_WEIGHTS"}
	mod.vert_mapping = "POLYINTERP_NEAREST"
	mod.layers_vgroup_select_src = "ALL"
	mod.layers_vgroup_select_dst = "NAME"
	bpy.context.view_layer.objects.active = obj
	bpy.ops.object.modifier_apply(modifier=mod.name)
	for g in list(obj.vertex_groups):
		if g.name in ("handslot.l", "handslot.r"):
			obj.vertex_groups.remove(g)
	# Anything the transfer missed takes the nearest donor vertex's weights.
	from mathutils.kdtree import KDTree
	kd = KDTree(len(donor.data.vertices))
	for dv in donor.data.vertices:
		if dv.groups:
			kd.insert(dv.co, dv.index)
	kd.balance()
	dnames = {g.index: g.name for g in donor.vertex_groups}
	fixed = 0
	for vert in obj.data.vertices:
		if sum(g.weight for g in vert.groups) > 1e-3:
			continue
		_, idx, _ = kd.find(vert.co)
		for g in donor.data.vertices[idx].groups:
			name = dnames.get(g.group)
			if name in obj.vertex_groups:
				obj.vertex_groups[name].add([vert.index], g.weight, "REPLACE")
		fixed += 1
	if fixed:
		log(obj.name, fixed, "vertices took their nearest weights")
	obj.parent = rig
	arm = obj.modifiers.new("Armature", "ARMATURE")
	arm.object = rig


def auto_skin(obj, rig):
	"""Binds obj to rig with Blender's automatic (heat) weights, from its own shape."""
	for b in rig.data.bones:
		b.use_deform = b.name not in ("root", "handslot.l", "handslot.r")
	bpy.ops.object.select_all(action="DESELECT")
	obj.select_set(True)
	rig.select_set(True)
	bpy.context.view_layer.objects.active = rig
	bpy.ops.object.parent_set(type="ARMATURE_AUTO")
	empty = [vv.index for vv in obj.data.vertices if not vv.groups]
	log("auto weights:", len(obj.vertex_groups), "groups,", len(empty), "vertices without weight")
	for b in rig.data.bones:
		b.use_deform = True


def join(objs, name):
	bpy.ops.object.select_all(action="DESELECT")
	copies = []
	for o in objs:
		c = o.copy()
		c.data = o.data.copy()
		bpy.context.collection.objects.link(c)
		c.modifiers.clear()
		apply_transform(c)
		copies.append(c)
	for c in copies:
		c.select_set(True)
	bpy.context.view_layer.objects.active = copies[0]
	bpy.ops.object.join()
	j = bpy.context.view_layer.objects.active
	j.name = name
	return j


def dominant_bone(obj):
	"""Per vertex, the name of the group with the most weight."""
	names = {g.index: g.name for g in obj.vertex_groups}
	out = []
	for vert in obj.data.vertices:
		best, bw = "", -1
		for g in vert.groups:
			if g.weight > bw:
				best, bw = names.get(g.group, ""), g.weight
		out.append(best)
	return out


# --- The base body -------------------------------------------------------------

REGION_OF = {
	"upperarm.l": "ArmLeft", "lowerarm.l": "ArmLeft", "wrist.l": "HandLeft", "hand.l": "HandLeft",
	"upperarm.r": "ArmRight", "lowerarm.r": "ArmRight", "wrist.r": "HandRight", "hand.r": "HandRight",
	"upperleg.l": "LegLeft", "lowerleg.l": "LegLeft", "foot.l": "Feet", "toes.l": "Feet",
	"upperleg.r": "LegRight", "lowerleg.r": "LegRight", "foot.r": "Feet", "toes.r": "Feet",
	"head": "Head",
}


def split_regions(obj, wrist_x, ankle_z):
	"""Separates obj into Body_<Region> objects by each face's main bone (the head
	from the neck up, hands past the wrist, feet below the ankle)."""
	bone = dominant_bone(obj)
	v = verts_np(obj)
	me = obj.data
	bm = bmesh.new()
	bm.from_mesh(me)
	regions = {}
	for f in bm.faces:
		c = sum((Vector(v[l.vert.index]) for l in f.loops), Vector()) / len(f.loops)
		votes = {}
		for l in f.loops:
			r = REGION_OF.get(bone[l.vert.index], "Torso")
			votes[r] = votes.get(r, 0) + 1
		r = max(votes, key=votes.get)
		if c.z > RIG["neck_z"] - 0.06 and abs(c.x) < RIG["torso_hw"] * 1.6 and r in ("Torso", "Head"):
			r = "Head"
		elif r == "Head":
			r = "Torso"
		if r in ("ArmLeft", "ArmRight", "HandLeft", "HandRight"):
			side = "Left" if c.x > 0 else "Right"
			r = ("Hand" if abs(c.x) > wrist_x else "Arm") + side
		if r == "Torso" and c.z < WAIST_Z:
			r = "Hips"
		if r in ("LegLeft", "LegRight", "Feet"):
			r = "Feet" if c.z < ankle_z else ("LegLeft" if c.x > 0 else "LegRight")
		regions.setdefault(r, []).append(f.index)
	bm.free()
	made = {}
	for r, faces in regions.items():
		c = obj.copy()
		c.data = obj.data.copy()
		bpy.context.collection.objects.link(c)
		c.name = "Body_" + r
		c.data.name = c.name
		keep = set(faces)
		bm = bmesh.new()
		bm.from_mesh(c.data)
		bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context="FACES")
		bm.to_mesh(c.data)
		bm.free()
		made[r] = c
	bpy.data.objects.remove(obj)
	return made


def make_face(head, face_bottom, face_top):
	"""(See below.) The Face surface is the whole front of the head, so its edge is
	round the sides where hair covers it; the canvas square sits in the middle."""
	return _make_face(head, face_bottom, face_top)


def _make_face(head, face_bottom, face_top):
	"""Gives the head a "Face" surface over its front, UV'd as the face canvas:
	a square from face_top down to face_bottom, centred on x 0 (u left to right
	as you look at the chef, v top to bottom)."""
	me = head.data
	me.materials.clear()
	skin = bpy.data.materials.new("Skin")
	face = bpy.data.materials.new("Face")
	me.materials.append(skin)
	me.materials.append(face)
	size = face_top - face_bottom
	uv = me.uv_layers.active or me.uv_layers.new()
	bm = bmesh.new()
	bm.from_mesh(me)
	uvl = bm.loops.layers.uv.active
	for f in bm.faces:
		c = f.calc_center_median()
		front = f.normal.y < -0.05 and c.y < 0.0
		f.material_index = 1 if front else 0
		for l in f.loops:
			co = l.vert.co
			# Looking at the chef (they face -y), their right (-x) is on our left.
			l[uvl].uv = ((co.x + size / 2) / size, (co.z - face_bottom) / size) if front else (-1.0, -1.0)
	bm.to_mesh(me)
	bm.free()


def smooth_face(obj, z_lo, z_hi, half_w, passes=12):
	"""Irons the front of the face flat-ish (the game draws the features)."""
	bm = bmesh.new()
	bm.from_mesh(obj.data)
	sel = [vv for vv in bm.verts if vv.co.y < 0 and z_lo < vv.co.z < z_hi and abs(vv.co.x) < half_w]
	for _ in range(passes):
		bmesh.ops.smooth_vert(bm, verts=sel, factor=0.6, use_axis_x=False, use_axis_y=True, use_axis_z=False)
	bm.to_mesh(obj.data)
	bm.free()


def export(path, objs, rig):
	os.makedirs(os.path.dirname(path), exist_ok=True)
	for pb in rig.pose.bones:
		pb.custom_shape = None  # KayKit's bone display shape would export as a mesh.
	for o in list(bpy.data.objects):
		if o.type == "MESH" and o.name.startswith("Icosphere"):
			bpy.data.objects.remove(o)
	bpy.ops.object.select_all(action="DESELECT")
	rig.select_set(True)
	for o in objs:
		o.select_set(True)
	bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_animations=False,
		export_def_bones=False, export_apply=True, export_yup=True, export_materials="EXPORT",
		export_image_format="JPEG", export_jpeg_quality=88)
	log("wrote", path)


def build_base():
	clear()
	rig, donors = load_rig()
	donor = join(donors, "Donor")
	for d in donors:
		bpy.data.objects.remove(d)
	log("kaykit landmarks", json.dumps({k: round(val, 3) for k, val in landmarks(verts_np(donor)).items()}))
	body = load_meshy(BASE_RAW)
	v = verts_np(body)
	L = landmarks(v)
	log("base landmarks", json.dumps({k: round(val, 3) for k, val in L.items()}))
	v = reshape(v, L)
	set_verts(body, v)
	L2 = landmarks(v)
	log("after reshape", json.dumps({k: round(val, 3) for k, val in L2.items()}))
	head_top = float(v[:, 2].max())
	# The face: the chin is the neck line; the face canvas is a square whose eyes
	# (v 0.52) sit a little under the head's middle.
	chin = RIG["neck_z"] + 0.02
	# Big chibi eyes like the sheet's: the canvas a bit wider than the head, its
	# eye line (v 0.52) 40% of the way up from the chin.
	canvas = RIG["head_w"] * 1.08
	eye_z = chin + (head_top - chin) * 0.40
	face_top = eye_z + 0.52 * canvas
	face_bottom = face_top - canvas
	bpy.data.objects.remove(donor)
	auto_skin(body, rig)
	parts = split_regions(body, RIG["wrist_x"] - 0.01, 0.16)
	for name, part in parts.items():
		if name == "Head":
			make_face(part, face_bottom, face_top)
		else:
			part.data.materials.clear()
			part.data.materials.append(bpy.data.materials.get("Skin") or bpy.data.materials.new("Skin"))
	log("regions", {k: len(p.data.polygons) for k, p in parts.items()})
	log("face canvas", round(chin, 3), round(face_top, 3), "head top", round(head_top, 3))
	export(BASE_OUT, list(parts.values()), rig)


# --- A dressed body -> wardrobe pieces ----------------------------------------------

BOOT_Z = 0.16       # Shoes below.
CHIN_Z = 1.24       # Hair above (and whatever hangs from it).
SKIN_DISTANCE = 0.11
SLOT_FOLDER = {"hair": "hair", "top": "tops", "bottom": "bottoms", "shoes": "shoes", "hat": "hats", "glasses": "glasses", "face_accessory": "accessories"}


def part_entry(look_id):
	with open(os.path.join(ROOT, "design/chef/parts.json")) as fh:
		for part in json.load(fh)["parts"]:
			if part["id"] == look_id:
				return part
	return {}


def head_box(points):
	lo, hi = points.min(axis=0), points.max(axis=0)
	return (lo + hi) / 2, hi[0] - lo[0]


def texture_colours(obj):
	"""Each face's colour in its texture (RGB, 0..1), or None without one."""
	me = obj.data
	img = None
	for m in me.materials:
		if m and m.node_tree:
			for n in m.node_tree.nodes:
				if n.type == "TEX_IMAGE" and n.image:
					img = n.image
	if img is None:
		return None
	w, h = img.size
	px = np.empty(w * h * 4, dtype=np.float32)
	img.pixels.foreach_get(px)
	px = px.reshape(h, w, 4)
	uv = np.empty(len(me.loops) * 2)
	me.uv_layers.active.data.foreach_get("uv", uv)
	uv = uv.reshape(-1, 2)
	out = np.zeros((len(me.polygons), 3))
	for p in me.polygons:
		cols = []
		for li in p.loop_indices:
			u, v = uv[li]
			cols.append(px[int((v % 1.0) * (h - 1)), int((u % 1.0) * (w - 1)), :3])
		# The middle of the face too (corners can sit on a seam).
		mu, mv = uv[list(p.loop_indices)].mean(axis=0)
		cols.append(px[int((mv % 1.0) * (h - 1)), int((mu % 1.0) * (w - 1)), :3])
		out[p.index] = np.median(np.array(cols), axis=0)
	return out


def islands(bm):
	"""Connected groups of faces (by shared edges), as lists of face indices."""
	seen = set()
	groups = []
	for f in bm.faces:
		if f.index in seen:
			continue
		stack, group = [f], []
		seen.add(f.index)
		while stack:
			g = stack.pop()
			group.append(g.index)
			for e in g.edges:
				for n in e.link_faces:
					if n.index not in seen:
						seen.add(n.index)
						stack.append(n)
		groups.append(group)
	return groups


def keep_faces(obj, keep, name):
	c = obj.copy()
	c.data = obj.data.copy()
	bpy.context.collection.objects.link(c)
	c.name = name
	c.data.name = name
	bm = bmesh.new()
	bm.from_mesh(c.data)
	bm.faces.ensure_lookup_table()
	bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context="FACES")
	bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
	bm.to_mesh(c.data)
	bm.free()
	return c


def push_out(piece, donor, gap=0.014, reach=0.12):
	"""Moves the piece's vertices that are inside the body (or closer than gap)
	out to gap above its skin, so skin can't poke through."""
	from mathutils.bvhtree import BVHTree
	bm = bmesh.new()
	bm.from_mesh(donor.data)
	bm.normal_update()
	tree = BVHTree.FromBMesh(bm)
	moved = 0
	for vert in piece.data.vertices:
		loc, normal, _, d = tree.find_nearest(vert.co, reach)
		if loc is None:
			continue
		out = (vert.co - loc).dot(normal)
		if out < gap:
			vert.co = vert.co + normal * (gap - out)
			moved += 1
	bm.free()
	piece.data.update()
	return moved


def coverage(piece, regions):
	"""How much of each base body region (0..1) the piece covers: rays out from
	the skin along its normal that hit the piece within a few cm."""
	from mathutils.bvhtree import BVHTree
	bm = bmesh.new()
	bm.from_mesh(piece.data)
	tree = BVHTree.FromBMesh(bm)
	bm.free()
	out = {}
	for name, region in regions.items():
		me = region.data
		hits = total = 0
		for i, vert in enumerate(me.vertices):
			if i % 3:
				continue
			total += 1
			n = vert.normal
			loc, _, _, _ = tree.ray_cast(vert.co - n * 0.06, n, 0.18)
			if loc is not None:
				hits += 1
		out[name] = hits / max(total, 1)
	return out


REGION_NAMES = {"Torso": "torso", "Hips": "hips", "ArmLeft": "arm_left", "ArmRight": "arm_right", "LegLeft": "leg_left", "LegRight": "leg_right", "Feet": "feet"}


def build_look(look_id, names=None):
	"""design/chef/raw/<look_id>.glb -> wardrobe pieces. names: slot -> item id
	(default <slot>_<look name>)."""
	clear()
	# The fitted base body: its rig, its regions (for coverage), and the whole of
	# it joined (to copy weights from).
	objs = import_glb(BASE_OUT)
	rig = next(o for o in objs if o.type == "ARMATURE")
	regions = {}
	for o in objs:
		if o.type == "MESH":
			r = o.name.replace("Body_", "")
			if r in REGION_NAMES:
				regions[REGION_NAMES[r]] = o
	body_parts = [o for o in objs if o.type == "MESH"]
	donor = join(body_parts, "Donor")
	donor.parent = None
	for g in body_parts[0].vertex_groups:
		pass
	# The raw base body's measurements: every dressed body is lined up on it first.
	base = load_meshy(BASE_RAW)
	bv = verts_np(base)
	Lb = landmarks(bv)
	base_head = head_box(bv[bv[:, 2] > Lb["neck_z"]])
	bpy.data.objects.remove(base)
	head_slot = part_entry(look_id).get("head_slot", "")
	dressed = load_meshy(os.path.join(ROOT, "design/chef/raw", look_id + ".glb"))
	v = verts_np(dressed)
	Ld = landmarks(v)
	s = Lb["tip_x"] / Ld["tip_x"]
	v *= s
	v[:, 2] += Lb["arm_z"] - Ld["arm_z"] * s
	if head_slot:
		# A hat or glasses: the picture's head may be drawn a bit smaller or bigger
		# than the base body's, so its head (and what's on it) is scaled to match,
		# measured by its skin (the hat itself would make it look bigger).
		c0 = texture_colours(dressed)
		cen = np.array([pp.center[:] for pp in dressed.data.polygons]) * s
		cen[:, 2] += Lb["arm_z"] - Ld["arm_z"] * s
		hand_col = np.median(c0[np.abs(cen[:, 0]) > Lb["tip_x"] * 0.9], axis=0)
		skin_faces = (np.linalg.norm(c0 - hand_col, axis=1) < SKIN_DISTANCE) & (cen[:, 2] > Lb["neck_z"])
		idx = sorted({vi for pi in np.nonzero(skin_faces)[0] for vi in dressed.data.polygons[pi].vertices})
		if idx:
			ci, wi = head_box(v[idx])
			cb, wb = base_head
			k = wb / wi
			if abs(k - 1.0) > 0.12:  # Something over the ears (headphones) hides the skin we measure by.
				log(look_id, "head scale", round(k, 3), "too far out: kept as drawn")
				k = 1.0
			on_head = v[:, 2] > Lb["neck_z"] - 0.05
			v[on_head] = cb + (v[on_head] - ci) * k
			log(look_id, "head scaled", round(k, 3))
	v = reshape(v, Lb)
	set_verts(dressed, v)
	# Skin away: faces coloured like the hands.
	cols = texture_colours(dressed)
	me = dressed.data
	cent = np.array([p.center[:] for p in me.polygons])
	hands = np.abs(cent[:, 0]) > RIG["tip_x"] * 0.9
	skin_col = np.median(cols[hands], axis=0)
	dist = np.linalg.norm(cols - skin_col, axis=1)
	is_skin = dist < SKIN_DISTANCE
	# On the clothes only big patches of skin go (bare knees, forearms): specks of a skin-ish
	# colour in a texture would leave holes in the clothes.
	bm = bmesh.new()
	bm.from_mesh(me)
	bm.faces.ensure_lookup_table()
	seen = set()
	for f in bm.faces:
		if not is_skin[f.index] or f.index in seen:
			continue
		stack, group = [f], []
		seen.add(f.index)
		while stack:
			g = stack.pop()
			group.append(g.index)
			for e in g.edges:
				for n in e.link_faces:
					if is_skin[n.index] and n.index not in seen:
						seen.add(n.index)
						stack.append(n)
		mid = cent[group].mean(axis=0)
		on_body = mid[2] < CHIN_Z and abs(mid[0]) < RIG["tip_x"] * 0.72  # Not the head or hands: there all skin goes.
		if len(group) < 60 and on_body:
			is_skin[group] = False
	bm.free()
	log(look_id, "skin colour", np.round(skin_col, 3).tolist(), "skin faces", int(is_skin.sum()), "of", len(me.polygons))
	bm = bmesh.new()
	bm.from_mesh(me)
	bm.faces.ensure_lookup_table()
	bmesh.ops.delete(bm, geom=[f for f in bm.faces if is_skin[f.index]], context="FACES")
	bm.to_mesh(me)
	bm.free()
	# Zones. Hair: everything above the chin, and below it whatever hangs from
	# that in the hair's colour (long hair), traced outward face by face.
	cols = texture_colours(dressed)
	bm = bmesh.new()
	bm.from_mesh(me)
	bm.faces.ensure_lookup_table()
	zone = {}
	above = []
	for f in bm.faces:
		c = f.calc_center_median()
		zone[f.index] = "hair" if c.z > CHIN_Z else ("top" if c.z > WAIST_Z else ("bottom" if c.z > BOOT_Z else "shoes"))
		if c.z > CHIN_Z:
			above.append(f.index)
	if above:
		hair_col = np.median(cols[above], axis=0)
		stack = [bm.faces[i] for i in above]
		while stack:
			g = stack.pop()
			for e in g.edges:
				for n in e.link_faces:
					nc = n.calc_center_median()
					front_middle = nc.z < CHIN_Z and abs(nc.x) < 0.17 and nc.y < 0.0  # Straps and belts, not hair.
					if zone[n.index] != "hair" and not front_middle and np.linalg.norm(cols[n.index] - hair_col) < 0.07:
						zone[n.index] = "hair"
						stack.append(n)
	slots = {}
	for group in islands(bm):
		if len(group) < 25:
			continue  # Crumbs left by the skin cut.
		votes = {}
		for i in group:
			votes[zone[i]] = votes.get(zone[i], 0) + 1
		if votes.get("hair", 0) > len(group) * 0.9:
			for i in group:
				slots.setdefault("hair", []).append(i)
		else:
			for i in group:  # Each face by its zone (a shirt and trousers in one piece, hair touching a collar).
				slots.setdefault(zone[i], []).append(i)
	bm.free()
	short = look_id.replace("look_", "").replace("acc_", "")
	if head_slot and "hair" in slots:
		slots = {head_slot: slots["hair"]}  # Just the hat (or glasses): the body's left.
	made = []
	for slot, faces in slots.items():
		if len(faces) < 40:
			continue
		item = (names or {}).get(slot, "%s_%s" % (slot, short))
		piece = keep_faces(dressed, set(faces), item)
		moved = push_out(piece, donor, gap=0.03 if slot in ("top", "bottom", "shoes") else 0.014)
		skin(piece, donor, rig)
		if slot == "hair":
			piece.data.materials.clear()
			piece.data.materials.append(bpy.data.materials.new("Hair"))
		cover = coverage(piece, regions)
		# Mostly covered is enough: the rest is under cuffs, boots or a collar, and
		# skin left visible under a piece pokes through it when the chef bends.
		hides = [r for r, c in cover.items() if c > 0.7]
		log(item, slot, len(piece.data.polygons), "faces,", moved, "pushed out, covers", {r: round(c, 2) for r, c in cover.items() if c > 0.05}, "-> hides", hides)
		out = os.path.join(ROOT, "assets/wardrobe", SLOT_FOLDER[slot], item + ".glb")
		export(out, [piece], rig)
		made.append({"id": item, "slot": slot, "hides": hides, "file": os.path.relpath(out, ROOT).replace(os.sep, "/")})
		if slot == "hair":
			# Under a hat: nothing above the hat band.
			band = CHIN_Z + 0.55
			low = keep_faces(piece, {p.index for p in piece.data.polygons if p.center.z < band}, item + "_hat")
			skin(low, donor, rig) if not low.vertex_groups else None
			out = os.path.join(ROOT, "assets/wardrobe/hair", item + "_hat.glb")
			export(out, [low], rig)
			made.append({"id": item + "_hat", "slot": "hair", "hides": [], "file": os.path.relpath(out, ROOT).replace(os.sep, "/"), "hat_of": item})
			bpy.data.objects.remove(low)
		bpy.data.objects.remove(piece)
	report = os.path.join(ROOT, "design/chef/pieces", look_id + ".json")
	os.makedirs(os.path.dirname(report), exist_ok=True)
	with open(report, "w") as fh:
		json.dump(made, fh, indent=1)
	log("pieces", [m["id"] for m in made])


if __name__ == "__main__":
	args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
	if args and args[0] == "base":
		build_base()
	elif args and args[0] == "look":
		for look in args[1:]:
			build_look(look)
	else:
		log("usage: -- base | -- look <id>")
