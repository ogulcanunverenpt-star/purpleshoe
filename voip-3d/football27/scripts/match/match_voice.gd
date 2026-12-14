class_name MatchVoice
extends Node
## Presentation of commentary and stadium announcements.
##  * Commentary (GameSettings.commentary): 0 off, 1 on-screen captions,
##    2 captions + the system's own text-to-speech voice (DisplayServer TTS —
##    whatever voices Windows provides; no recorded or cloned voices).
##  * Stadium announcer (GameSettings.announcer): PA chime + caption, read by
##    a second system voice when voice commentary is on.
## Automated runs (--bot, --background, captures) never speak aloud: lines are
## logged instead so tests can check them.

var hud: HUD
var commentary := Commentary.new()
var clock := 0.0
## Lines said, newest last (tests / debugging).
var history: PackedStringArray = []

var _voice := ""
var _pa_voice := ""
var _silent := false
var _pa_queue: PackedStringArray = []
var _pa_busy := 0.0


func _ready() -> void:
	_silent = DebugCapture.bot or DebugCapture.args.has("background") or DebugCapture.args.has("capture") \
		or DebugCapture.args.has("capture-dir")
	if not _silent and GameSettings.commentary == 2:
		var voices := DisplayServer.tts_get_voices_for_language("en")
		if voices.size() > 0:
			_voice = voices[0]
			_pa_voice = voices[1] if voices.size() > 1 else voices[0]


func _process(dt: float) -> void:
	clock += dt
	_pa_busy = maxf(0.0, _pa_busy - dt)
	if _pa_busy <= 0.0 and not _pa_queue.is_empty():
		var text := _pa_queue[0]
		_pa_queue.remove_at(0)
		_pa_now(text)


## Commentary for a match event; returns the line ("" if quiet).
func event(ev: String, ctx := {}) -> String:
	if GameSettings.commentary == 0:
		return ""
	var line := commentary.say(ev, clock, ctx)
	if line == "":
		return ""
	history.append(line)
	if hud != null:
		hud.caption(line, "COMMENTARY")
	DebugCapture.log_event("commentary [%s] %s" % [ev, line])
	_speak(line, _voice, int(Commentary.PRIORITY.get(ev, 0)) >= 3)
	return line


## Stadium PA announcement (chime first); queued so announcements never overlap.
func pa(text: String) -> void:
	if not GameSettings.announcer:
		return
	_pa_queue.append(text)


func _pa_now(text: String) -> void:
	_pa_busy = 6.5
	AudioBank.pa_chime()
	history.append("PA: " + text)
	DebugCapture.log_event("announcer " + text)
	get_tree().create_timer(1.1).timeout.connect(func() -> void:
		if hud != null:
			hud.caption(text, "STADIUM", 5.5)
		_speak(text, _pa_voice, false))


func _speak(text: String, voice: String, interrupt: bool) -> void:
	if _silent or GameSettings.commentary != 2 or voice == "":
		return
	var vol := int(clampf(GameSettings.effects_volume * GameSettings.master_volume, 0.0, 1.0) * 100.0)
	DisplayServer.tts_speak(text, voice, vol, 1.0, 1.05, 0, interrupt)


func _exit_tree() -> void:
	if not _silent and GameSettings.commentary == 2:
		DisplayServer.tts_stop()
