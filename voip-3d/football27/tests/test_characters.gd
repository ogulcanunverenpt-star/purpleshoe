extends TestBase
## Character pipeline: generated looks, the rigged GLB, its shape keys and the
## football animation clips (incl. contact timing and grounding).


func test_look_generation_is_deterministic_and_varied() -> void:
	var a := CharacterLook.generate(12345, false)
	var b := CharacterLook.generate(12345, false)
	check(a.describe() == b.describe(), "same seed -> same look")
	check(a.shape_weights() == b.shape_weights(), "same seed -> same shape weights")
	var descs := {}
	var hairs := {}
	var eth := {}
	for i in 300:
		var l := CharacterLook.generate(i * 7919 + 3, i % 11 == 0)
		descs[l.describe() + str(l.shape_weights())] = true
		hairs[l.hair] = true
		eth[l.ethnicity] = true
		check(l.height_scale >= 0.9 and l.height_scale <= 1.12, "height scale sane")
		check(l.hair == "" or l.hair in CharacterLook.HAIRS, "hair style exists in the GLB")
	check(descs.size() >= 295, "300 seeds give >=295 distinct players (%d)" % descs.size())
	check(hairs.size() >= 5, "several hairstyles used (%d)" % hairs.size())
	check(eth.size() >= 3, "several ethnic backgrounds used")
	done()


func test_avatar_meshes_and_shape_keys() -> void:
	var av := FootballerAvatar.new()
	check(av.skeleton != null, "humanoid skeleton found")
	check(av.skeleton.find_bone("Hips") >= 0 and av.skeleton.find_bone("LeftFoot") >= 0, "humanoid bone names (retargeted)")
	for m in ["Body", "Eyes", "Kit_shirt", "Kit_shorts", "Kit_socks", "Kit_boots", "Kit_shirt_long", "Kit_gloves"]:
		check(av.mesh(m) != null, "mesh %s present" % m)
	for h in CharacterLook.HAIRS:
		check(av.mesh("Hair_" + h) != null, "hair mesh %s present" % h)
	var body := av.mesh("Body").mesh as ArrayMesh
	check(body.get_blend_shape_count() >= 50, "body has the shared shape keys")
	var shirt := av.mesh("Kit_shirt").mesh as ArrayMesh
	check(shirt.get_blend_shape_count() == body.get_blend_shape_count(), "kit follows every body shape key")
	var l := CharacterLook.generate(99, false)
	av.apply_look(l)
	var applied := 0
	for k in l.shape_weights():
		var i := av.mesh("Body").find_blend_shape_by_name(k)
		if i >= 0 and absf(av.mesh("Body").get_blend_shape_value(i) - float(l.shape_weights()[k])) < 0.001:
			applied += 1
	check(applied == l.shape_weights().size(), "all look weights applied to the body (%d/%d)" % [applied, l.shape_weights().size()])
	var shown := 0
	for h in CharacterLook.HAIRS:
		if av.mesh("Hair_" + h).visible:
			shown += 1
	check(shown == (0 if l.hair == "" else 1), "exactly the chosen hairstyle is visible")
	av.free()
	done()


func test_football_clips_built_and_grounded() -> void:
	var av := FootballerAvatar.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(av)   # the mixer only applies inside the tree
	var lib := FootballerAvatar.library()
	for n in ["idle", "kick", "pass", "long", "cross", "chip", "volley", "touch", "header", "tackle", "slide", "throw_in",
			"gk_ready", "gk_dive_high", "gk_dive_low", "gk_catch", "gk_punch", "celebrate", "celebrate_point", "react_miss", "react_concede"]:
		check(lib.has_animation("fb_" + n), "clip fb_%s" % n)
		check(lib.has_animation("fb_" + n + "_m"), "mirrored clip fb_%s_m" % n)
	for n in ["ual1_Walk", "ual1_Jog_Fwd", "ual1_Sprint", "ual2_OverhandThrow"]:
		check(lib.has_animation(n), "library clip %s" % n)
	for base in FootballAnims.CONTACT:
		if lib.has_animation("fb_" + base):
			check(FootballAnims.CONTACT[base] < lib.get_animation("fb_" + base).length, "contact of %s inside the clip" % base)
	# grounded clips keep a foot on the floor at every sampled moment
	var sk := av.skeleton
	var ap := av.anim
	var rest_low := minf(sk.get_bone_global_rest(sk.find_bone("LeftToes")).origin.y, sk.get_bone_global_rest(sk.find_bone("LeftFoot")).origin.y)
	for clip in ["fb_idle", "fb_kick", "fb_kick_m", "fb_pass", "fb_tackle", "fb_gk_ready"]:
		ap.play(clip)
		var worst := 0.0
		for i in 12:
			ap.seek(ap.get_animation(clip).length * i / 12.0, true)
			var low := INF
			for f in ["LeftFoot", "RightFoot", "LeftToes", "RightToes"]:
				low = minf(low, FootballAnims.pose_global(sk, sk.find_bone(f)).origin.y)
			worst = maxf(worst, absf(low - rest_low))
		check(worst < 0.04, "%s keeps a foot on the ground (worst %.3f m)" % [clip, worst])
	# sanity: the pose really changes (guards against a mixer that never applied)
	ap.play("fb_kick")
	ap.seek(0.24, true)
	check(FootballAnims.pose_global(sk, sk.find_bone("RightFoot")).origin.y > 0.2, "backswing lifts the right foot")
	# mirrored kick swings the other leg
	ap.play("fb_kick")
	ap.seek(FootballAnims.CONTACT["kick"], true)
	var r_fwd := FootballAnims.pose_global(sk, sk.find_bone("RightFoot")).origin.z
	ap.play("fb_kick_m")
	ap.seek(FootballAnims.CONTACT["kick"], true)
	var l_fwd := FootballAnims.pose_global(sk, sk.find_bone("LeftFoot")).origin.z
	check(r_fwd > 0.2 and l_fwd > 0.2, "kicking foot is in front of the body at contact (R %.2f, L %.2f)" % [r_fwd, l_fwd])
	av.free()
	done()
