# MeshMerge: turns a pile of little shape meshes (the placeholders and props
# built from boxes and balls: WoodPiece, CozyProp) into one mesh, so each costs
# a few draw calls instead of one per shape. That matters in 4-player split
# screen, where every call is made four times (and again for its outline and
# its shadow). Plain painted shapes all go into one surface: their colors are
# dots in one small picture (the palette), and each shape's points look at its
# own dot. Anything else (glowing, see-through, shiny metal, with a picture of
# its own) keeps a surface per material.
class_name MeshMerge
extends RefCounted

const PALETTE_SIDE := 64  # Dots along each side: 4,096 colors.

static var _palette: Image = null
static var _palette_texture: ImageTexture = null
static var _dots := {}         # Color as 8-bit rgb -> its number in the palette.
static var _plain_paints := {}  # "roughness cull" -> the shared material with the palette on it.


# Replaces every MeshInstance3D under `at` with one merged mesh, kept where
# they were (relative to `at`). Returns the merged MeshInstance3D.
static func merge(at: Node3D, cast_shadow := true) -> MeshInstance3D:
	var whole := _whole(at, at.find_children("*", "MeshInstance3D", true, false), cast_shadow)
	for child in at.get_children():
		at.remove_child(child)
		child.free()
	at.add_child(whole)
	return whole


# Merges the still, plain painted shapes under `at` and leaves the rest as it
# is: lights, labels, collisions, anything that glows or has a picture, and
# `keep` (what moves or changes later, and all that's under it). `at` can be
# half built or already in the game; call it once its shapes are in place.
static func gather(at: Node3D, keep: Array = []) -> void:
	for shadow in [true, false]:
		var shapes := at.find_children("*", "MeshInstance3D", true, false).filter(func(shape):
			return _still(shape, at, keep) and (shape.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF) == shadow)
		if shapes.size() < 2:
			continue
		var whole := _whole(at, shapes, shadow)
		for shape in shapes:
			shape.get_parent().remove_child(shape)
			shape.queue_free()
		at.add_child(whole)


# Whether gather() may take `shape`: plain, ordinary, and nothing hangs on it.
static func _still(shape: MeshInstance3D, at: Node3D, keep: Array) -> bool:
	if shape.mesh == null or shape.get_child_count() > 0 or shape.get_script() != null or shape.layers != 1 \
			or shape.skin != null or shape.transparency > 0.0 or shape.visibility_range_end > 0.0:
		return false
	for surface in shape.mesh.get_surface_count():
		if not _plain(_paint_of(shape, surface)):
			return false
	var up: Node = shape
	while up != at:
		if up in keep or up.is_queued_for_deletion() or not up is Node3D or not up.visible or up.top_level:
			return false
		up = up.get_parent()
	return true


static func _whole(at: Node3D, shapes: Array, cast_shadow: bool) -> MeshInstance3D:
	var tools := {}  # Material -> SurfaceTool
	for shape: MeshInstance3D in shapes:
		if shape.mesh == null:
			continue
		var place := shape.transform
		var up := shape.get_parent()
		while up != at:
			place = (up as Node3D).transform * place
			up = up.get_parent()
		var scale := place.basis.get_scale()
		var box := shape.mesh.get_aabb()
		MeshDetail.trim(shape.mesh, maxf(box.size.x * absf(scale.x), maxf(box.size.y * absf(scale.y), box.size.z * absf(scale.z))))
		for surface in shape.mesh.get_surface_count():
			var paint := _paint_of(shape, surface)
			var mesh := shape.mesh
			var from := surface
			if _plain(paint):
				mesh = _dotted(shape.mesh, surface, paint.albedo_color)
				from = 0
				paint = _plain_paint(paint)
			if not tools.has(paint):
				tools[paint] = SurfaceTool.new()
				tools[paint].begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[paint].append_from(mesh, from, place)
	var merged := ArrayMesh.new()
	for paint in tools:
		tools[paint].commit(merged)
		merged.surface_set_material(merged.get_surface_count() - 1, paint)
	var whole := MeshInstance3D.new()
	whole.name = "Merged"
	whole.mesh = merged
	if not cast_shadow:
		whole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return whole


static func _paint_of(shape: MeshInstance3D, surface: int) -> Material:
	if shape.material_override != null:
		return _original(shape.material_override)
	var own := shape.get_surface_override_material(surface)
	if own != null:
		return _original(own)
	return shape.mesh.material if shape.mesh is PrimitiveMesh else shape.mesh.surface_get_material(surface)


# (Already in the game, ToonStyle has put its own twin on it.)
static func _original(paint: Material) -> Material:
	var source := ToonStyle._source(paint)
	return source if source != null else paint


# --- The palette ----------------------------------------------------------------

# Just a color: nothing glowing, see-through, metal or with a picture, and
# nothing noted on it (ToonStyle's food, say) but its own toon twins.
static func _plain(paint: Material) -> bool:
	var standard := paint as StandardMaterial3D
	if standard == null or standard.next_pass != null or standard.albedo_texture != null or standard.normal_enabled \
			or standard.emission_enabled or standard.metallic > 0.0 or standard.rim_enabled or standard.clearcoat_enabled \
			or standard.albedo_color.a < 1.0 or standard.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED \
			or standard.shading_mode != BaseMaterial3D.SHADING_MODE_PER_PIXEL or standard.vertex_color_use_as_albedo \
			or standard.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED or standard.no_depth_test \
			or standard.cull_mode == BaseMaterial3D.CULL_FRONT or standard.metallic_specular != 0.5 \
			or standard.grow or standard.distance_fade_mode != BaseMaterial3D.DISTANCE_FADE_DISABLED:
		return false
	return not standard.has_meta(ToonStyle.FOOD) and not standard.has_meta(ToonStyle.SKIP)


static func _plain_paint(like: StandardMaterial3D) -> StandardMaterial3D:
	var key := "%.2f %d" % [like.roughness, like.cull_mode]
	if not _plain_paints.has(key):
		var paint := StandardMaterial3D.new()
		paint.albedo_texture = _palette_texture
		paint.roughness = like.roughness
		paint.cull_mode = like.cull_mode
		_plain_paints[key] = paint
	return _plain_paints[key]


# One surface of `mesh`, every point of it looking at `color`'s dot.
static func _dotted(mesh: Mesh, surface: int, color: Color) -> ArrayMesh:
	var arrays := mesh.surface_get_arrays(surface)
	var spots := PackedVector2Array()
	spots.resize((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
	spots.fill(_dot(color))
	arrays[Mesh.ARRAY_TEX_UV] = spots
	arrays[Mesh.ARRAY_TEX_UV2] = null
	arrays[Mesh.ARRAY_TANGENT] = null
	arrays[Mesh.ARRAY_COLOR] = null
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


# The middle of `color`'s dot in the palette (a new one is painted in).
static func _dot(color: Color) -> Vector2:
	if _palette == null:
		_palette = Image.create_empty(PALETTE_SIDE, PALETTE_SIDE, false, Image.FORMAT_RGB8)
		_palette_texture = ImageTexture.create_from_image(_palette)
	var key := color.to_html(false)
	if not _dots.has(key):
		var number := _dots.size()
		if number >= PALETTE_SIDE * PALETTE_SIDE:  # Full (never yet): the nearest one there is.
			var nearest: String = _dots.keys()[0]
			for other: String in _dots:
				var a := Color(other)
				var b := Color(nearest)
				if Vector3(a.r - color.r, a.g - color.g, a.b - color.b).length() < Vector3(b.r - color.r, b.g - color.g, b.b - color.b).length():
					nearest = other
			number = _dots[nearest]
		else:
			_palette.set_pixel(number % PALETTE_SIDE, number / PALETTE_SIDE, color)
			_palette_texture.update(_palette)
		_dots[key] = number
	var at: int = _dots[key]
	return Vector2((at % PALETTE_SIDE) + 0.5, (at / PALETTE_SIDE) + 0.5) / PALETTE_SIDE
