class_name HighlightsStore
extends RefCounted
## Saved match highlights (user://highlights/*.f27h). A file holds the match
## config (teams, kits, stadium, conditions) and the recorded clips, so the
## Replay Theatre can rebuild the scene and play them back. Automated runs
## never save. Keeps the newest MAX_FILES files.

const DIR := "user://highlights"
const EXT := "f27h"
const VERSION := 1
const MAX_FILES := 20


## Writes a highlights file; returns its path ("" on failure / nothing to save).
static func save(config: Dictionary, home: String, away: String, score: Array, clips: Array, dir := DIR) -> String:
	if clips.is_empty():
		return ""
	DirAccess.make_dir_recursive_absolute(dir)
	var cfg := {}
	for k in config:
		var v: Variant = config[k]
		if typeof(v) in [TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_BOOL, TYPE_COLOR, TYPE_STRING_NAME]:
			cfg[k] = v
	cfg.erase("replay_file")
	var stamp := Time.get_datetime_string_from_system(false, true).replace(":", "").replace("-", "").replace(" ", "_")
	var path := "%s/%s_%s_%s.%s" % [dir, stamp, home.left(3).to_lower(), away.left(3).to_lower(), EXT]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_var({"version": VERSION, "config": cfg, "home": home, "away": away, "score": [int(score[0]), int(score[1])],
		"date": Time.get_datetime_string_from_system(false, true), "clips": ReplayRecorder.pack_clips(clips)})
	f.close()
	_prune(dir)
	return path


static func load_file(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var v: Variant = f.get_var()
	f.close()
	if typeof(v) != TYPE_DICTIONARY or int((v as Dictionary).get("version", 0)) != VERSION:
		return {}
	var d: Dictionary = v
	d["clips"] = ReplayRecorder.unpack_clips(d.get("clips", []))
	d["path"] = path
	return d


## Summaries (newest first): {path, home, away, score, date, clips (count), labels}.
static func list(dir := DIR) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var names := _files(dir)
	names.reverse()
	for n in names:
		var f := FileAccess.open(dir + "/" + n, FileAccess.READ)
		if f == null:
			continue
		var v: Variant = f.get_var()
		f.close()
		if typeof(v) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = v
		var labels := []
		for c: Dictionary in d.get("clips", []):
			labels.append("%d' %s" % [int(c.get("minute", 0)), str(c.get("label", ""))])
		out.append({"path": dir + "/" + n, "home": str(d.get("home", "")), "away": str(d.get("away", "")), "score": d.get("score", [0, 0]),
			"date": str(d.get("date", "")), "clips": labels.size(), "labels": labels})
	return out


static func remove(path: String) -> void:
	if path.begins_with(DIR) or path.contains("/highlights"):
		DirAccess.remove_absolute(path)


static func _files(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	var da := DirAccess.open(dir)
	if da == null:
		return out
	for n in da.get_files():
		if n.get_extension() == EXT:
			out.append(n)
	out.sort()
	return out


static func _prune(dir: String) -> void:
	var names := _files(dir)
	while names.size() > MAX_FILES:
		DirAccess.remove_absolute(dir + "/" + names[0])
		names.remove_at(0)
