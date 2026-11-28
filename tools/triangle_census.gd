extends "res://tools/room_look_check.gd"

# Where the triangles are: every visible mesh in the game, totalled by what
# it's part of (the nearest node with a script, or a named group under the
# grounds), biggest first, plus the meshes with the most triangles each and
# how many shadow-casting lights there are. Run (not headless) with APPDATA
# pointing at a copy of a save with an account:
#   godot res://tools/triangle_census.tscn


func _ready() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	for i in 10:
		if Player.find(get_tree(), 0) != null:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.5).timeout
	await _pick_accounts()
	await get_tree().create_timer(2.0).timeout
	var by_owner := {}
	var shadow := {}
	var biggest := []
	var total := 0
	for node in _find(main, func(n): return n is MeshInstance3D and n.is_visible_in_tree() and n.mesh != null):
		var tris := _triangles(node.mesh)
		total += tris
		var key := _owner_name(node)
		by_owner[key] = by_owner.get(key, 0) + tris
		if node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			shadow[key] = shadow.get(key, 0) + tris
		biggest.append([tris, str(node.get_path()).replace(str(main.get_path()), ""), node.mesh.get_class()])
	for node in _find(main, func(n): return n is MultiMeshInstance3D and n.is_visible_in_tree() and n.multimesh != null and n.multimesh.mesh != null):
		var count: int = node.multimesh.visible_instance_count if node.multimesh.visible_instance_count >= 0 else node.multimesh.instance_count
		var tris: int = _triangles(node.multimesh.mesh) * count
		total += tris
		var key := _owner_name(node) + " (multimesh)"
		by_owner[key] = by_owner.get(key, 0) + tris
	print("CENSUS total %dk triangles in the scene (not just in view)" % (total / 1000))
	var keys := by_owner.keys()
	keys.sort_custom(func(a, b): return by_owner[a] > by_owner[b])
	for key in keys.slice(0, 30):
		print("CENSUS %7dk  shadow %7dk  %s" % [by_owner[key] / 1000, shadow.get(key, 0) / 1000, key])
	biggest.sort_custom(func(a, b): return a[0] > b[0])
	for b in biggest.slice(0, 25):
		print("CENSUS mesh %6dk  %s  %s" % [b[0] / 1000, b[2], b[1]])
	var lights := _find(main, func(n): return n is Light3D and n.is_visible_in_tree())
	print("CENSUS lights %d, casting shadows %d: %s" % [lights.size(), lights.filter(func(l): return l.shadow_enabled).size(), ", ".join(lights.filter(func(l): return l.shadow_enabled).map(func(l): return "%s %s" % [l.get_class(), l.name]))])
	# The woods: each kind's triangles and how many there are.
	var kinds := {}
	for forest in _find(main, func(n): return n is WoodForest):
		for holder in forest.get_children(true):
			for multi in holder.get_children():
				if multi is MultiMeshInstance3D:
					var mm: MultiMesh = multi.multimesh
					var row: Array = kinds.get(mm.mesh, [0, _triangles(mm.mesh), multi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, 0])
					row[0] += mm.instance_count
					row[3] += 1
					kinds[mm.mesh] = row
	var total_woods := 0
	for mesh in kinds:
		var row: Array = kinds[mesh]
		total_woods += row[0] * row[1]
		print("CENSUS woods part %5d tris x %4d = %6dk  shadow %s  batches %d  %s" % [row[1], row[0], row[0] * row[1] / 1000, row[2], row[3], mesh.resource_name])
	print("CENSUS woods total %dk triangles" % (total_woods / 1000))
	# What the first chef's view really draws: the main pass and the shadows,
	# and how much each part of the world adds (hidden one at a time).
	var sun: DirectionalLight3D = main.get_node("Sun")
	var rid := RID()
	var base := await _drawn(rid)
	sun.shadow_enabled = false
	var unshadowed := await _drawn(rid)
	sun.shadow_enabled = true
	print("CENSUS drawn a frame (every view): %dk triangles in %d calls; without the sun's shadows %dk in %d calls" % [base[0] / 1000, base[1], unshadowed[0] / 1000, unshadowed[1]])
	var parts := main.get_children().filter(func(n): return n is Node3D and n.visible)
	for holder in ["RestaurantGrounds", "RestaurantRoom", "Furniture"]:
		for part in main.get_node(holder).get_children().filter(func(n): return n is Node3D and n.visible):
			parts.append(part)
	for part in main.get_node("RestaurantRoom").find_children("*", "Node3D", true, false):
		if part.get_parent() != main.get_node("RestaurantRoom") and part.get_child_count() > 0 and part.visible and part.get_parent().get_parent() == main.get_node("RestaurantRoom"):
			parts.append(part)
	var rows := []
	for part in parts:
		part.visible = false
		var now := await _drawn(rid)
		part.visible = true
		rows.append([base[0] - now[0], 0, base[1] - now[1], str(part.get_path()).replace(str(main.get_path()) + "/", "")])
	rows.sort_custom(func(a, b): return a[0] + a[1] > b[0] + b[1])
	for r in rows.slice(0, 40):
		print("CENSUS hide %-40s  triangles -%dk  calls -%d" % [r[3], r[0] / 1000, r[2]])
	get_tree().quit()


func _drawn(rid: RID) -> Array:
	for i in 4:
		await RenderingServer.frame_post_draw
	return [int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)), int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))]


func _triangles(mesh: Mesh) -> int:
	var tris := 0
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		tris += (index.size() if index.size() > 0 else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return tris


func _owner_name(node: Node) -> String:
	var n := node.get_parent()
	while n != null and n != main:
		if n.get_script() != null:
			return "%s (%s)" % [String(n.get_script().resource_path).get_file(), n.name]
		n = n.get_parent()
	return "(no script) " + String(node.get_parent().name)
