extends Node
## Procedurally synthesised sound effects (no external audio assets):
## kicks, bounces, post, net, whistle, crowd bed and cheers, UI blips.
## All streams are generated once at startup as 16-bit mono PCM.

const RATE := 22050
const POOL_SIZE := 18
## Sounds treated as crowd (crowd volume) rather than match effects.
const CROWD_SOUNDS := ["cheer", "groan", "ooh", "applause"]
const SOUND_DIR := "res://football27/assets/audio/purpleshoe/"
## Recorded effects that replace the synthesised ones (see SOURCE_LICENSE.txt there).
const FILE_SOUNDS := {
	"whistle": "whistle.wav", "kick": "kick1.wav", "kick_hard": "kick2.wav", "bounce": "bounce.wav",
	"post": "ballhitpost.wav", "net": "net1.wav", "ooh": "ooh.wav", "applause": "applause.wav",
}
const MENU_TRACK := "Football_2v3.mp3"

var streams: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _pool_i := 0
var _crowd: AudioStreamPlayer
var _crowd_target_db := -80.0
var _crowd_active := false
var _rng := RandomNumberGenerator.new()
## Excited-crowd layer (follows set_intensity), chant loop, menu music, PA.
var _hot: AudioStreamPlayer
var _chant: AudioStreamPlayer
var _music: AudioStreamPlayer
var _pa: AudioStreamPlayer
var _intensity := 0.0
var _chant_left := 0.0
var _music_on := false
var _bg_task := -1
var _bg_streams := {}
var _bg_mutex := Mutex.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = 2027
	var t0 := Time.get_ticks_msec()
	streams["kick"] = _make_kick(0.13, 150.0, 55.0, 0.9)
	streams["kick_hard"] = _make_kick(0.2, 170.0, 50.0, 1.0)
	streams["bounce"] = _make_kick(0.08, 110.0, 70.0, 0.45)
	streams["post"] = _make_post()
	streams["net"] = _make_net()
	streams["whistle"] = _make_whistle(0.45)
	streams["whistle_long"] = _make_whistle(1.1)
	streams["cheer"] = _make_cheer(3.2)
	streams["groan"] = _make_groan(1.8)
	streams["crowd"] = _make_crowd_loop(6.0)
	streams["ui_click"] = _make_blip(1250.0, 0.05, 0.35)
	streams["ui_hover"] = _make_blip(880.0, 0.025, 0.15)
	for k in FILE_SOUNDS:
		var s := _file_stream(FILE_SOUNDS[k])
		if s != null:
			streams[k] = s
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)
	_crowd = AudioStreamPlayer.new()
	_crowd.stream = streams["crowd"]
	_crowd.volume_db = -80.0
	add_child(_crowd)
	_hot = _loop_player()
	_chant = _loop_player()
	_music = _loop_player()
	_pa = AudioStreamPlayer.new()
	add_child(_pa)
	# Heavier sounds and the music are synthesised in the background.
	_bg_task = WorkerThreadPool.add_task(_synth_background, false, "audio synthesis")
	print("[AudioBank] synthesised %d sounds in %d ms" % [streams.size(), Time.get_ticks_msec() - t0])


func _exit_tree() -> void:
	if _bg_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_bg_task)
		_bg_task = -1


func _loop_player() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.volume_db = -80.0
	add_child(p)
	return p


func _synth_background() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 727
	var made := {}
	made["ooh"] = _to_stream(AudioSynth.ooh(rng))
	made["applause"] = _to_stream(AudioSynth.applause(rng))
	made["step"] = _to_stream(AudioSynth.step(rng, 1.0))
	made["step2"] = _to_stream(AudioSynth.step(rng, 1.4))
	made["tackle"] = _to_stream(AudioSynth.tackle(rng))
	made["pa_chime"] = _to_stream(AudioSynth.pa_chime())
	made["chant"] = _to_stream(AudioSynth.chant(rng), true)
	made["crowd_hot"] = _to_stream(AudioSynth.crowd_hot(rng), true)
	made["music"] = _to_stream(AudioSynth.music(rng), true)
	_bg_mutex.lock()
	_bg_streams = made
	_bg_mutex.unlock()


## Background sounds become available once synthesised (checked per frame).
func _collect_background() -> void:
	if _bg_task < 0 or not WorkerThreadPool.is_task_completed(_bg_task):
		return
	WorkerThreadPool.wait_for_task_completion(_bg_task)
	_bg_task = -1
	_bg_mutex.lock()
	for k in _bg_streams:
		if FILE_SOUNDS.has(k) and streams.has(k):
			continue # recorded file takes precedence over the synthesised fallback
		streams[k] = _bg_streams[k]
	_bg_mutex.unlock()
	_hot.stream = streams["crowd_hot"]
	_chant.stream = streams["chant"]
	var menu_track := _file_stream(MENU_TRACK)
	if menu_track != null:
		(menu_track as AudioStreamMP3).loop = true
	_music.stream = menu_track if menu_track != null else streams["music"]
	if _music_on:
		set_music(true)


## Loads a shipped audio file, or null when it is not in the project.
func _file_stream(file: String) -> AudioStream:
	var path := SOUND_DIR + file
	if not ResourceLoader.exists(path):
		return null
	return load(path) as AudioStream


func ready_sound(sound: String) -> bool:
	return streams.has(sound)


## Danger level of play 0..1 (ball near goal, shots): mixes in the excited layer.
func set_intensity(x: float) -> void:
	_intensity = clampf(x, 0.0, 1.0)


## Supporters' chant for `secs` (goal celebrations).
func chant(secs: float) -> void:
	_chant_left = maxf(_chant_left, secs)


func set_music(on: bool) -> void:
	_music_on = on
	if on and _music.stream != null and not _music.playing:
		_music.volume_db = -40.0
		_music.play()


## PA chime (stadium announcements).
func pa_chime() -> void:
	if not streams.has("pa_chime"):
		return
	_pa.stream = streams["pa_chime"]
	_pa.volume_db = -8.0 + linear_to_db(maxf(_vol("effects"), 0.0001))
	_pa.play()


func _vol(kind: String) -> float:
	var gs := get_node_or_null("/root/GameSettings")
	if gs == null:
		return 0.7
	# master volume is applied on the master bus
	match kind:
		"crowd":
			return float(gs.crowd_volume)
		"music":
			return float(gs.music_volume)
		"menu":
			return float(gs.menu_volume)
	return float(gs.effects_volume)


func play(sound: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if not streams.has(sound):
		if _bg_task < 0 and not _bg_streams.has(sound):
			push_warning("Unknown sound '%s'" % sound)
		return
	var p := _pool[_pool_i]
	_pool_i = (_pool_i + 1) % POOL_SIZE
	p.stream = streams[sound]
	var lin := _vol("menu" if sound.begins_with("ui_") else ("crowd" if sound in CROWD_SOUNDS else "effects"))
	if lin <= 0.001:
		return
	p.volume_db = volume_db + linear_to_db(lin)
	p.pitch_scale = pitch
	p.play()


func set_crowd(active: bool) -> void:
	_crowd_active = active
	var settings := get_node_or_null("/root/GameSettings")
	var vol := 0.6 if settings == null else float(settings.crowd_volume)
	_crowd_target_db = linear_to_db(maxf(vol, 0.0001)) - 8.0 if active else -80.0
	if active and not _crowd.playing:
		_crowd.play()


## Re-reads the crowd volume setting.
func refresh_music_volume() -> void:
	pass   # applied every frame in _process


func refresh_crowd_volume() -> void:
	set_crowd(_crowd_active)


func _process(dt: float) -> void:
	if _crowd == null:
		return
	_collect_background()
	_crowd.volume_db = move_toward(_crowd.volume_db, _crowd_target_db, dt * 30.0)
	# Excited layer and chant ride on the crowd level.
	var crowd_lin := _vol("crowd") if _crowd_active else 0.0
	_layer(_hot, crowd_lin * (0.15 + 0.85 * _intensity) * (1.0 if _intensity > 0.05 else 0.0), -10.0, dt)
	_chant_left = maxf(0.0, _chant_left - dt)
	_layer(_chant, crowd_lin * (1.0 if _chant_left > 0.0 else 0.0), -6.0, dt)
	_layer(_music, _vol("music") * (1.0 if _music_on else 0.0), -12.0, dt)
	if _crowd.volume_db <= -79.0 and _crowd.playing and _crowd_target_db <= -80.0:
		_crowd.stop()


func _layer(p: AudioStreamPlayer, lin: float, base_db: float, dt: float) -> void:
	if p.stream == null:
		return
	var target := base_db + linear_to_db(lin) if lin > 0.001 else -80.0
	p.volume_db = move_toward(p.volume_db, target, dt * 24.0)
	if target > -79.0 and not p.playing:
		p.play()
	elif p.playing and p.volume_db <= -79.0 and target <= -79.0:
		p.stop()


# ------------------------------------------------------------ synthesis
static func _to_stream(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = data
	if loop:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = samples.size()
	return s


func _make_kick(dur: float, f0: float, f1: float, amp: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := lerpf(f0, f1, minf(t / dur, 1.0))
		ph += TAU * f / RATE
		var env := exp(-t * 32.0)
		var click := _rng.randf_range(-1.0, 1.0) * exp(-t * 400.0) * 0.6
		out[i] = (sin(ph) * env + click) * amp
	return _to_stream(out)


func _make_post() -> AudioStreamWAV:
	var dur := 0.9
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var partials := [[520.0, 1.0], [1337.0, 0.6], [2290.0, 0.35], [3410.0, 0.2]]
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for pr in partials:
			v += sin(TAU * pr[0] * t) * pr[1] * exp(-t * (6.0 + pr[0] / 800.0))
		v += _rng.randf_range(-1.0, 1.0) * exp(-t * 300.0) * 0.5
		out[i] = v * 0.35
	return _to_stream(out)


func _make_net() -> AudioStreamWAV:
	var dur := 0.45
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var env := minf(t / 0.01, 1.0) * exp(-t * 9.0)
		lp += (_rng.randf_range(-1.0, 1.0) - lp) * 0.25
		out[i] = lp * env * 1.6
	return _to_stream(out)


func _make_whistle(dur: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := 2850.0 + sin(TAU * 38.0 * t) * 110.0
		ph += TAU * f / RATE
		var env := minf(t / 0.02, 1.0) * minf((dur - t) / 0.05, 1.0)
		var breath := _rng.randf_range(-1.0, 1.0) * 0.12
		out[i] = (sin(ph) * 0.5 + sin(ph * 2.0) * 0.12 + breath) * env * 0.6
	return _to_stream(out)


func _crowd_noise(n: int, brightness: float, out: PackedFloat32Array, gain_fn: Callable) -> void:
	var lp1 := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / RATE
		var w := _rng.randf_range(-1.0, 1.0)
		lp1 += (w - lp1) * brightness
		lp2 += (lp1 - lp2) * brightness
		# "Voices": slow random amplitude modulations at several rates.
		var mod := 0.75 + 0.15 * sin(TAU * 0.7 * t + 1.3) + 0.1 * sin(TAU * 2.3 * t)
		out[i] += (lp1 - lp2 * 0.5) * mod * float(gain_fn.call(t))


func _make_cheer(dur: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	_crowd_noise(n, 0.18, out, func(t: float) -> float:
		return minf(t / 0.25, 1.0) * clampf((dur - t) / 1.6, 0.0, 1.0) * 2.4)
	# Add a rising "roar" formant.
	for i in n:
		var t := float(i) / RATE
		out[i] += sin(TAU * (180.0 + 40.0 * minf(t, 1.0)) * t) * 0.05 * minf(t / 0.3, 1.0) * clampf((dur - t) / 1.6, 0.0, 1.0)
	return _to_stream(out)


func _make_groan(dur: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	_crowd_noise(n, 0.07, out, func(t: float) -> float:
		return minf(t / 0.15, 1.0) * clampf((dur - t) / 1.2, 0.0, 1.0) * 3.0)
	return _to_stream(out)


func _make_crowd_loop(dur: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	_crowd_noise(n, 0.11, out, func(_t: float) -> float: return 1.0)
	# Crossfade the tail into the head so the loop is seamless.
	var xf := int(0.5 * RATE)
	for i in xf:
		var a := float(i) / xf
		out[i] = out[i] * a + out[n - xf + i] * (1.0 - a)
	out = out.slice(0, n - xf)
	return _to_stream(out, true)


func _make_blip(freq: float, dur: float, amp: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		out[i] = sin(TAU * freq * t) * exp(-t * 60.0) * amp
	return _to_stream(out)
