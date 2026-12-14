class_name SaveStore
extends RefCounted
## Save slots for long-running modes (tournament, career).
##
## File format (user://saves/<slot>.f27): a JSON envelope
##   {magic, format, kind, label, saved_at, checksum, data}
## where `data` is the mode's payload serialised to a JSON string and
## `checksum` its SHA-256. Writing is atomic (temp file + rename) and the
## previous good file is kept as <slot>.f27.bak. Reading verifies the magic,
## checksum and JSON; a damaged file falls back to the backup (reported as
## "recovered") and the damaged file is kept as <slot>.f27.corrupt.
## Payload versions: every mode stamps its own `version`; `migrate()` upgrades
## older payloads step by step.
##
## Slots: "<kind>_auto" (autosave) and "<kind>_1" .. "<kind>_3" (manual).

const MAGIC := "F27SAVE"
const FORMAT := 1
const EXT := ".f27"
const MANUAL_SLOTS := 3
## Current payload versions per mode (see migrate()).
const VERSIONS := {"tournament": 2, "career": 1}
const LEGACY_TOURNAMENT := "user://tournament.json"

## Folder of the save files (tests point this elsewhere).
static var root := "user://saves"


static func slot_name(kind: String, n: int) -> String:
	return "%s_%s" % [kind, "auto" if n <= 0 else str(n)]


static func slots(kind: String) -> Array:
	var out := [slot_name(kind, 0)]
	for i in range(1, MANUAL_SLOTS + 1):
		out.append(slot_name(kind, i))
	return out


static func path(slot: String) -> String:
	return "%s/%s%s" % [root, slot, EXT]


static func exists(slot: String) -> bool:
	return FileAccess.file_exists(path(slot)) or FileAccess.file_exists(path(slot) + ".bak")


static func checksum(text: String) -> String:
	return text.sha256_text()


## Writes `payload` (stamped with the mode's current version) atomically.
static func write(slot: String, kind: String, label: String, payload: Dictionary) -> Error:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(root))
	var p := payload.duplicate()
	p["version"] = int(VERSIONS.get(kind, 1))
	var data := JSON.stringify(p, "", false, true)
	var env := {"magic": MAGIC, "format": FORMAT, "kind": kind, "label": label,
		"saved_at": Time.get_datetime_string_from_system(false, true), "checksum": checksum(data), "data": data}
	var final_path := path(slot)
	var tmp := final_path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(env, "\t", false))
	f.flush()
	f.close()
	# Verify what landed on disk before replacing the previous save.
	if not _parse_envelope(FileAccess.get_file_as_string(tmp)).get("ok", false):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
		return ERR_FILE_CORRUPT
	var g_final := ProjectSettings.globalize_path(final_path)
	if FileAccess.file_exists(final_path):
		var g_bak := g_final + ".bak"
		if FileAccess.file_exists(final_path + ".bak"):
			DirAccess.remove_absolute(g_bak)
		DirAccess.rename_absolute(g_final, g_bak)
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), g_final)


## {ok, kind, label, saved_at, payload, recovered, error}
static func read(slot: String) -> Dictionary:
	var main := path(slot)
	var res := _read_file(main)
	if res.get("ok", false):
		return res
	var bak := _read_file(main + ".bak")
	if bak.get("ok", false):
		# Keep the damaged file for inspection, restore the backup.
		var g := ProjectSettings.globalize_path(main)
		if FileAccess.file_exists(main):
			if FileAccess.file_exists(main + ".corrupt"):
				DirAccess.remove_absolute(g + ".corrupt")
			DirAccess.rename_absolute(g, g + ".corrupt")
		DirAccess.copy_absolute(g + ".bak", g)
		bak["recovered"] = true
		bak["error"] = str(res.get("error", ""))
		return bak
	if not FileAccess.file_exists(main) and not FileAccess.file_exists(main + ".bak"):
		return {"ok": false, "error": "empty"}
	return {"ok": false, "error": str(res.get("error", "unreadable")), "corrupt": true}


static func _read_file(p: String) -> Dictionary:
	if not FileAccess.file_exists(p):
		return {"ok": false, "error": "missing"}
	return _parse_envelope(FileAccess.get_file_as_string(p))


static func _parse_envelope(text: String) -> Dictionary:
	var j := JSON.new()
	if j.parse(text) != OK or not j.data is Dictionary:
		return {"ok": false, "error": "not a save file (JSON error)"}
	var env: Dictionary = j.data
	if str(env.get("magic", "")) != MAGIC:
		return {"ok": false, "error": "not a FOOTBALL 27 save"}
	if int(env.get("format", 0)) > FORMAT:
		return {"ok": false, "error": "made by a newer version of the game"}
	var data := str(env.get("data", ""))
	if checksum(data) != str(env.get("checksum", "")):
		return {"ok": false, "error": "checksum mismatch (file damaged)"}
	var pj := JSON.new()
	if pj.parse(data) != OK or not pj.data is Dictionary:
		return {"ok": false, "error": "payload unreadable"}
	var kind := str(env.get("kind", ""))
	var payload := migrate(kind, pj.data)
	if payload.is_empty():
		return {"ok": false, "error": "payload version not supported"}
	return {"ok": true, "kind": kind, "label": str(env.get("label", "")), "saved_at": str(env.get("saved_at", "")),
		"payload": payload, "recovered": false}


## Upgrades an older payload to the current version ({} = unsupported).
static func migrate(kind: String, payload: Dictionary) -> Dictionary:
	var p := payload.duplicate(true)
	var v := int(p.get("version", 1))
	var want := int(VERSIONS.get(kind, 1))
	if v > want:
		return {}
	if kind == "tournament":
		if v < 2:
			# v1 (league only): every fixture is a league fixture in group 0.
			p["format"] = "league"
			p["groups"] = [p.get("teams", [])]
			for f: Dictionary in p.get("fixtures", []):
				f["stage"] = "league"
				f["group"] = 0
			v = 2
	p["version"] = v
	return p


## Slot summaries for a save screen: {slot, n, state: empty|ok|recovered|corrupt, label, saved_at}.
static func list(kind: String) -> Array:
	var out := []
	var i := 0
	for s in slots(kind):
		var info := {"slot": s, "n": i, "state": "empty", "label": "", "saved_at": ""}
		if exists(s):
			var r := read(s)
			if r.get("ok", false):
				info["state"] = "recovered" if r.get("recovered", false) else "ok"
				info["label"] = r["label"]
				info["saved_at"] = r["saved_at"]
			else:
				info["state"] = "corrupt"
				info["label"] = str(r.get("error", ""))
		out.append(info)
		i += 1
	return out


static func remove(slot: String) -> void:
	for suffix in ["", ".bak", ".tmp", ".corrupt"]:
		var p: String = path(slot) + str(suffix)
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


## Imports the pre-slot tournament file (user://tournament.json) once.
static func import_legacy_tournament() -> void:
	if not FileAccess.file_exists(LEGACY_TOURNAMENT) or exists(slot_name("tournament", 0)):
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(LEGACY_TOURNAMENT))
	if d is Dictionary:
		var p: Dictionary = d
		p["version"] = 1
		var migrated := migrate("tournament", p)
		if not migrated.is_empty():
			write(slot_name("tournament", 0), "tournament", str(p.get("name", "Tournament")), migrated)
	DirAccess.rename_absolute(ProjectSettings.globalize_path(LEGACY_TOURNAMENT), ProjectSettings.globalize_path(LEGACY_TOURNAMENT + ".migrated"))
