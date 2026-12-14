extends SceneTree
## Loads every script under res://football27/scripts so parse/type errors surface.
func _initialize() -> void:
	var bad := 0
	var stack := ["res://football27/scripts"]
	while not stack.is_empty():
		var dir: String = stack.pop_back()
		for d in DirAccess.get_directories_at(dir):
			stack.append(dir + "/" + d)
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".gd"):
				var s := ResourceLoader.load(dir + "/" + f, "", ResourceLoader.CACHE_MODE_IGNORE) as GDScript
				if s == null or not s.can_instantiate():
					print("COMPILE FAIL ", dir + "/" + f)
					bad += 1
	print("COMPILE DONE bad=", bad)
	quit(1 if bad > 0 else 0)
