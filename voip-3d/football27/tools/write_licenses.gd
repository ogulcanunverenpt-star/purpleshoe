extends SceneTree
## Writes Godot's own licence text and third-party copyright notices (from the
## engine itself) next to the exported build: required by the MIT licence.
##   godot --headless -s res://football27/tools/write_licenses.gd -- --out=build/FOOTBALL27/GODOT_LICENSE.txt

func _initialize() -> void:
	var out := "build/FOOTBALL27/GODOT_LICENSE.txt"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	var lines := PackedStringArray()
	lines.append("FOOTBALL27.exe is the unmodified Godot Engine %s runtime (https://godotengine.org)." % Engine.get_version_info()["string"])
	lines.append("")
	lines.append(Engine.get_license_text())
	lines.append("")
	lines.append("==== Third-party components included in Godot ====")
	for c: Dictionary in Engine.get_copyright_info():
		lines.append("")
		lines.append("- " + str(c["name"]))
		for part: Dictionary in c["parts"]:
			lines.append("  Files: %s" % ", ".join(PackedStringArray(part["files"])))
			lines.append("  Copyright: %s" % "; ".join(PackedStringArray(part["copyright"])))
			lines.append("  License: %s" % str(part["license"]))
	lines.append("")
	lines.append("==== Licence texts ====")
	var li := Engine.get_license_info()
	for k in li:
		lines.append("")
		lines.append("--- " + str(k) + " ---")
		lines.append(str(li[k]))
	var f := FileAccess.open(ProjectSettings.globalize_path("res://football27/" + out) if not out.contains(":") else out, FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
	print("LICENSES WRITTEN ", out)
	quit()
