extends "res://tools/perf_check.gd"

# What each look costs: one chef in the dining room, measured as the game is,
# then with one thing changed at a time (SSAO off, glow off, the sun's shadows
# cheaper or off, the outlines off, the 3D drawn smaller), then with
# everything cheap together. For deciding a "low" graphics setting. Run it
# like perf_check, best on a slow GPU (godot --gpu-index N picks one):
#   APPDATA=<copy> godot --gpu-index 1 --resolution 1920x1080 res://tools/perf_options.tscn


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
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
	print("window ", DisplayServer.window_get_size(), " gpu ", RenderingServer.get_video_adapter_name())
	Player.find(get_tree(), 0).global_position = Vector3(-1.5, 0.0, 0.0)
	var env: Environment = _find(main, func(n): return n is WorldEnvironment)[0].environment
	var sun: DirectionalLight3D = main.get_node("Sun")
	print("sun: mode %d  max distance %.0f  atlas %d  soft %d" % [sun.directional_shadow_mode, sun.directional_shadow_max_distance, ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size"), ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality")])
	await get_tree().create_timer(2.0).timeout
	var options := [
		["as it is", func(on): pass],
		["no SSAO", func(on): env.ssao_enabled = not on],
		["no glow", func(on): env.glow_enabled = not on],
		["shadow 30 m", func(on): sun.directional_shadow_max_distance = 30.0 if on else 100.0],
		["shadow 2 splits 30 m", func(on):
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if on else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			sun.directional_shadow_max_distance = 30.0 if on else 100.0],
		["shadow ortho 30 m", func(on):
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if on else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			sun.directional_shadow_max_distance = 30.0 if on else 100.0],
		["no shadows", func(on): sun.shadow_enabled = not on],
		["no outlines", func(on): _outlines(not on)],
		["LOD threshold 4", func(on):
			for v in _find(main, func(n): return n is SubViewport):
				v.mesh_lod_threshold = 4.0 if on else 1.0],
		["soft shadows low, atlas 2048", func(on):
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW if on else RenderingServer.SHADOW_QUALITY_SOFT_LOW)
			RenderingServer.directional_shadow_atlas_set_size(2048 if on else 4096, true)],
		["SSAO half size", func(on): RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_VERY_LOW if on else RenderingServer.ENV_SSAO_QUALITY_MEDIUM, true, 0.5, 2, 50, 300)],
		["3D at 75%", func(on): _scale(0.75 if on else 1.0, Viewport.SCALING_3D_MODE_BILINEAR)],
		["3D at 50%", func(on): _scale(0.5 if on else 1.0, Viewport.SCALING_3D_MODE_BILINEAR)],
		["3D at 75% FSR", func(on): _scale(0.75 if on else 1.0, Viewport.SCALING_3D_MODE_FSR if on else Viewport.SCALING_3D_MODE_BILINEAR)],
	]
	for option in options:
		option[1].call(true)
		await get_tree().create_timer(1.0).timeout
		await _measure(option[0], 6.0)
		option[1].call(false)
	var named := func(label: String) -> Callable:
		return options.filter(func(o): return o[0] == label)[0][1]
	for label in ["no SSAO", "no glow", "LOD threshold 4"]:
		named.call(label).call(true)
	await get_tree().create_timer(1.0).timeout
	await _measure("light effects", 6.0)
	named.call("3D at 75%").call(true)
	await get_tree().create_timer(1.0).timeout
	await _measure("  + 3D at 75%", 6.0)
	get_tree().quit()


func _scale(amount: float, mode: Viewport.Scaling3DMode) -> void:
	for v in _find(main, func(n): return n is SubViewport):
		v.scaling_3d_mode = mode
		v.scaling_3d_scale = amount


var _passes := {}

func _outlines(on: bool) -> void:
	for mesh in _find(main, func(n): return n is MeshInstance3D):
		for s in (mesh.mesh.get_surface_count() if mesh.mesh != null else 0):
			var m: Material = mesh.get_active_material(s)
			if m == null:
				continue
			if not on and m.next_pass != null:
				_passes[m] = m.next_pass
				m.next_pass = null
			elif on and _passes.has(m):
				m.next_pass = _passes[m]
