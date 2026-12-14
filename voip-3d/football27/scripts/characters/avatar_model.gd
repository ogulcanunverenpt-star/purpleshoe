class_name AvatarModel
extends PlayerModel
## Rigged, skinned footballer (FootballerAvatar) driven by the gameplay state.
## Same public API as the primitive PlayerModel (build / animate / on_touch /
## set_controlled) so FootballPlayer can use either.
##
## * Locomotion: idle / walk / jog / sprint loops (CC0 motion library) whose
##   playback rate is matched to the real ground speed using each clip's measured
##   foot speed, so planted feet do not skate. Moving backwards plays the cycle
##   in reverse; sideways movement turns the lower body toward the motion.
## * Actions: kicks, passes, chips, crosses, volleys, headers, tackles, slides,
##   throw-ins, keeper dives / catches / punches / throws are started so the
##   clip's contact frame (FootballAnims.CONTACT) lands on the simulation's
##   contact moment.
## * Emotes: celebrations and reactions requested by the match layer.
## * Head tracks the ball (LookAtModifier3D).

const LOCO := {"walk": "ual1_Walk", "jog": "ual1_Jog_Fwd", "sprint": "ual1_Sprint"}

static var _natural := {}     # clip -> natural ground speed (m/s at height_scale 1)
static var _ground_fix := {}  # clip -> how high the clip holds the planted foot (m)

var avatar: FootballerAvatar
var _look_target: Node3D
var _look: LookAtModifier3D
var _keeper := false
var _state := ""
var _last_action := -1
var _last_action_time := 0.0
var _foot := 1.0
var _touch_left := 0.0
var _emote := ""
var _emote_left := 0.0
var _height := 1.0
var _detail_close := true
var _detail_timer := 0.0
## Camera distance below which close-up detail (lashes, teeth, skin pores,
## knit) is switched on; far players use the cheaper setup.
const CLOSE_DETAIL_DIST := 6.0


func build(p: FootballPlayer) -> void:
	_keeper = p.role == FootballPlayer.Role.GOALKEEPER
	avatar = FootballerAvatar.new()
	add_child(avatar)
	var look := CharacterLook.from_appearance(p.appearance, _keeper, p.height_scale, p.body_mass_index) \
		if not p.appearance.is_empty() else CharacterLook.generate(hash(p.display_name), _keeper)
	avatar.apply_look(look)
	_height = look.height_scale
	var k: Dictionary = p.kit_def.duplicate() if not p.kit_def.is_empty() else {
		"primary": p.kit_primary, "secondary": p.kit_primary.darkened(0.3), "trim": p.kit_primary.darkened(0.5),
		"shorts": p.kit_shorts, "socks": p.kit_socks, "pattern": 0, "keeper": _keeper}
	k["name"] = p.display_name
	k["number"] = p.shirt_number
	avatar.apply_kit(k)
	avatar.set_detail(false)
	_detail_close = false
	if _natural.is_empty():
		_measure_loco()
	_setup_look()
	_build_marker()
	_play("fb_gk_ready" if _keeper else "fb_idle", 0.0)


func _build_marker() -> void:
	ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.5
	torus.outer_radius = 0.62
	torus.rings = 32
	ring.mesh = torus
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(0.78, 1.0, 0.24)
	rmat.emission_enabled = true
	rmat.emission = Color(0.78, 1.0, 0.24)
	rmat.emission_energy_multiplier = 1.6
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = rmat
	ring.scale = Vector3(1, 0.05, 1)
	ring.position = Vector3(0, 0.03, 0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.visible = false
	add_child(ring)
	marker = Label3D.new()
	marker.text = "▼"
	marker.font_size = 64
	marker.pixel_size = 0.006
	marker.outline_size = 8
	marker.modulate = Color(0.78, 1.0, 0.24)
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.no_depth_test = true
	marker.position = Vector3(0, 2.35, 0)
	marker.visible = false
	add_child(marker)


func _setup_look() -> void:
	if avatar.skeleton == null:
		return
	_look_target = Node3D.new()
	_look_target.name = "LookTarget"
	add_child(_look_target)
	_look_target.top_level = true
	_look = LookAtModifier3D.new()
	_look.bone_name = "Head"
	_look.forward_axis = SkeletonModifier3D.BONE_AXIS_PLUS_Z
	_look.use_angle_limitation = true
	_look.symmetry_limitation = true
	_look.primary_limit_angle = deg_to_rad(110.0)
	_look.secondary_limit_angle = deg_to_rad(70.0)
	_look.duration = 0.25
	_look.influence = 0.85
	avatar.skeleton.add_child(_look)
	_look.target_node = _look.get_path_to(_look_target)


## Measures how fast a planted foot travels backwards in each in-place
## locomotion loop: that is the ground speed at which the clip shows no sliding.
func _measure_loco() -> void:
	var sk := avatar.skeleton
	var ap := avatar.anim
	var ankle := sk.find_bone("LeftFoot")
	var lf := sk.find_bone("LeftToes")   # the ball of the foot stays planted (sprints are on the forefoot)
	for key: String in LOCO:
		var clip: String = LOCO[key]
		if not ap.has_animation(clip):
			continue
		var a := ap.get_animation(clip)
		ap.play(clip)
		var n := 60
		var ys := PackedFloat32Array()
		var ankle_lo := INF
		var zs := PackedFloat32Array()
		for i in n:
			ap.seek(a.length * float(i) / n, true)
			var o := FootballAnims.pose_global(sk, lf).origin
			ys.append(o.y)
			ankle_lo = minf(ankle_lo, FootballAnims.pose_global(sk, ankle).origin.y)
			zs.append(o.z)
		var lo := INF
		var lo_i := 0
		for k in n:
			if ys[k] < lo:
				lo = ys[k]
				lo_i = k
		# contiguous stance phase around the lowest sample
		var a0 := lo_i
		var a1 := lo_i
		while ys[posmod(a0 - 1, n)] < lo + 0.06 and a1 - a0 < n - 2:
			a0 -= 1
		while ys[(a1 + 1) % n] < lo + 0.06 and a1 - a0 < n - 2:
			a1 += 1
		var dt := a.length / n
		var travel := zs[posmod(a0, n)] - zs[a1 % n]
		_natural[clip] = clampf(travel / maxf((a1 - a0) * dt, dt), 0.5, 12.0)
		# hovering ankles (feet held above the turf by the source clip) are pulled down
		_ground_fix[clip] = maxf(0.0, ankle_lo - sk.get_bone_global_rest(ankle).origin.y)
	ap.stop()


func on_touch() -> void:
	_foot = -_foot
	_touch_left = 0.3


## Celebration / reaction (fb_celebrate, fb_celebrate_point, fb_react_miss,
## fb_react_concede, ual1_Dance ...) shown while the player is standing still.
func emote(clip: String, duration: float) -> void:
	_emote = clip
	_emote_left = duration


## [clip, seconds left] (replays suspend and restore emotes).
func emote_state() -> Array:
	return [_emote, _emote_left]


func set_close_detail(close: bool) -> void:
	if close != _detail_close:
		_detail_close = close
		avatar.set_detail(close)


func _play(clip: String, blend: float, speed: float = 1.0, from: float = -1.0) -> void:
	var ap := avatar.anim
	if not ap.has_animation(clip):
		return
	ap.play(clip, blend, speed)
	if from >= 0.0:
		ap.seek(from, true)


func _kick_clip(p: FootballPlayer) -> String:
	var req := p.kick_req
	var base := "kick"
	if req != null:
		match req.kind:
			KickRequest.Kind.GROUND_PASS, KickRequest.Kind.THROUGH_PASS:
				base = "pass" if req.power < 0.75 else "kick"
			KickRequest.Kind.LOB_PASS, KickRequest.Kind.CLEARANCE:
				base = "long"
			KickRequest.Kind.CROSS:
				base = "cross"
			KickRequest.Kind.CHIP_SHOT:
				base = "chip"
			KickRequest.Kind.KNOCK_ON:
				base = "touch"
	if p.ctx != null and p.ctx.ball.state.position.y > 0.45 and base != "touch":
		base = "volley"
	# kicking foot: the side the ball is on (model right is local -X)
	var right := true
	if p.ctx != null:
		var local := p.global_transform.basis.inverse() * (p.ctx.ball.state.position - p.global_position)
		right = local.x < 0.05
	return base + ("" if right else "_m")


func animate(dt: float, p: FootballPlayer) -> void:
	if avatar == null:
		return
	if p.ctx != null and _look_target != null:
		_look_target.global_position = p.ctx.ball.state.position
	_touch_left = maxf(0.0, _touch_left - dt)
	_detail_timer -= dt
	if _detail_timer <= 0.0 and is_inside_tree():
		_detail_timer = 0.25
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			set_close_detail(cam.global_position.distance_to(global_position) < CLOSE_DETAIL_DIST)
	if _emote_left > 0.0:
		_emote_left -= dt
	var restarted := p.action != _last_action or p.action_time + 0.0001 < _last_action_time
	_last_action = p.action
	_last_action_time = p.action_time
	if p.action != FootballPlayer.Action.NONE:
		_state = "action"
		avatar.position.y = 0.0
	match p.action:
		FootballPlayer.Action.KICK:
			if restarted:
				var c := _kick_clip(p)
				var base := c.trim_suffix("_m")
				var contact: float = FootballAnims.CONTACT.get(base, 0.4)
				_play("fb_" + c, 0.06, 1.0, maxf(0.0, contact - p.kick_contact_time))
			_set_yaw(0.0, dt)
			return
		FootballPlayer.Action.TACKLE:
			if restarted:
				_play("fb_tackle" + ("" if _foot > 0.0 else "_m"), 0.06, 1.0, 0.0)
			return
		FootballPlayer.Action.SLIDE:
			if restarted:
				_play("fb_slide", 0.05, 1.0, 0.1)
			return
		FootballPlayer.Action.GETUP:
			if restarted and not _keeper:
				_play("fb_slide", 0.0, 1.0, 0.85)
			elif restarted:
				_play("ual2_LayToIdle", 0.25, 1.3, 0.0)
			return
		FootballPlayer.Action.HEADER:
			if restarted:
				_play("fb_header", 0.06, 1.0, 0.18)
			return
		FootballPlayer.Action.DIVE:
			if restarted:
				var high := p.dive_height > 1.15
				var clip := "fb_gk_dive_high" if high else "fb_gk_dive_low"
				if p.dive_side > 0.0:
					clip += "_m"
				var dur := maxf(p.action_duration, 0.2)
				var contact: float = FootballAnims.CONTACT["gk_dive_high" if high else "gk_dive_low"]
				_play(clip, 0.05, clampf(contact / dur, 0.7, 2.2), 0.0)
			return
		FootballPlayer.Action.STUMBLE:
			if restarted:
				_play("ual1_Hit_Chest", 0.08, 0.7, 0.0)
			return
		FootballPlayer.Action.THROW:
			if restarted:
				if _keeper:
					_play("ual2_OverhandThrow", 0.1, 1.6, 0.25)
				else:
					_play("fb_throw_in", 0.1, 1.0, maxf(0.0, FootballAnims.CONTACT["throw_in"] - p.kick_contact_time))
			return
	_locomotion(dt, p)


func _set_yaw(target: float, dt: float) -> void:
	avatar.rotation.y = lerp_angle(avatar.rotation.y, target, minf(1.0, dt * 10.0))


func _locomotion(dt: float, p: FootballPlayer) -> void:
	var v := Vector3(p.velocity.x, 0.0, p.velocity.z)
	var spd := v.length()
	var want := ""
	var speed := 1.0
	var yaw := 0.0
	if p.is_holding_ball_in_hands():
		want = "fb_gk_catch"
	elif _emote_left > 0.0 and _emote != "" and spd < 1.6:
		want = _emote
	elif spd < 0.35:
		want = "fb_gk_ready" if (_keeper and p.ctx != null and p.ctx.ball.held_by == null) else "fb_idle"
	else:
		var fwd := Vector3(p.facing.x, 0.0, p.facing.z).normalized()
		var rel := atan2(fwd.cross(v).y, fwd.dot(v))   # signed angle movement vs facing
		var back := absf(rel) > deg_to_rad(120.0)
		var key := "walk" if spd < 2.4 else ("jog" if spd < 5.6 else "sprint")
		if back:
			key = "walk" if spd < 3.2 else "jog"
		want = LOCO[key]
		var nat: float = _natural.get(want, 3.0) * _height
		speed = clampf(spd / nat, 0.55, 1.7)
		if back:
			speed = -speed
			yaw = 0.0
		else:
			# lower body turns toward the motion when moving sideways
			yaw = clampf(rel, -1.1, 1.1) * 0.8
		if _touch_left > 0.0 and spd < 5.0 and _touch_left > 0.28:
			_play("fb_touch" + ("" if _foot > 0.0 else "_m"), 0.06, 1.0, 0.0)
			_state = "touch"
			return
	_set_yaw(yaw, dt)
	avatar.position.y = lerpf(avatar.position.y, -float(_ground_fix.get(want, 0.0)) * _height, minf(1.0, dt * 8.0))
	if _state == "touch" and avatar.anim.is_playing() and avatar.anim.current_animation.begins_with("fb_touch"):
		return
	if want != _state:
		var blend := 0.22
		if _state in LOCO.values() and want in LOCO.values():
			blend = 0.3
		_play(want, blend, speed)
		_state = want
	elif want in LOCO.values():
		avatar.anim.play(want, -1, speed)   # same clip: only updates the rate
