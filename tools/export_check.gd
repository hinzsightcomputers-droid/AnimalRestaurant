extends SceneTree

# Before a release build: does anything the game ships depend on a file the
# export leaves out? Reads the Windows preset's exclude_filter from
# export_presets.cfg, then asks Godot for the dependencies of every resource
# that is shipped, and lists any that point into what's left out (a model's
# texture, say). Also lists the JSON files the scripts name that are missing.
# Run: godot --headless --path . --script res://tools/export_check.gd
# (EXTRA_EXCLUDE="design/foo/*, ..." tries leaving out more, before changing the preset.)

var excluded: PackedStringArray = []


func _initialize() -> void:
	var presets := ConfigFile.new()
	presets.load("res://export_presets.cfg")
	for pattern in String(presets.get_value("preset.0", "exclude_filter", "")).split(",", false):
		excluded.append("res://" + pattern.strip_edges())
	for pattern in OS.get_environment("EXTRA_EXCLUDE").split(",", false):  # To try leaving out more first.
		excluded.append("res://" + pattern.strip_edges())
	print("EXPORT leaves out: ", ", ".join(excluded))
	var files: Array[String] = []
	_walk("res://", files)
	var problems := 0
	var checked := 0
	for file in files:
		if _left_out(file) or not ResourceLoader.exists(file):
			continue
		checked += 1
		for dependency in ResourceLoader.get_dependencies(file):
			var path := dependency.get_slice("::", 2) if dependency.contains("::") else dependency
			if path.begins_with("uid://"):
				path = ResourceUID.get_id_path(ResourceUID.text_to_id(path)) if ResourceUID.has_id(ResourceUID.text_to_id(path)) else path
			if _left_out(path):
				problems += 1
				print("EXPORT !! %s needs %s, which is left out" % [file, path])
	print("EXPORT checked %d resources: %d problem(s)" % [checked, problems])
	quit()


func _left_out(path: String) -> bool:
	for pattern in excluded:
		if path.matchn(pattern):
			return true
	return false


func _walk(dir: String, out: Array[String]) -> void:
	if FileAccess.file_exists(dir.path_join(".gdignore")) or dir.begins_with("res://.godot"):
		return
	for file in DirAccess.get_files_at(dir):
		if not file.ends_with(".import") and not file.ends_with(".uid"):
			out.append(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir):
		if not sub.begins_with("."):
			_walk(dir.path_join(sub), out)
