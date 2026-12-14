class_name Atmosphere
extends RefCounted
## Time-of-day x weather presets → one parameter dictionary (key light, sky,
## ambient, fog, floodlights, wet pitch, rain). Pure data, so tests can check
## it without a renderer; StadiumBuilder applies it to the scene.

const TIMES := ["day", "sunset", "night"]
const WEATHERS := ["clear", "cloudy", "rain", "fog"]
const TIME_NAMES := ["Day", "Sunset", "Night"]
const WEATHER_NAMES := ["Clear", "Cloudy", "Rain", "Fog"]


## Unit vector pointing toward a light at elevation / azimuth (degrees);
## azimuth 180 = behind the main stand (-Z), 90 = +X end.
static func dir_from(elev_deg: float, az_deg: float) -> Vector3:
	var el := deg_to_rad(elev_deg)
	var az := deg_to_rad(az_deg)
	return Vector3(cos(el) * sin(az), sin(el), cos(el) * cos(az)).normalized()


static func params(time: String, weather: String) -> Dictionary:
	if not time in TIMES:
		time = "day"
	if not weather in WEATHERS:
		weather = "clear"
	var p := {"time": time, "weather": weather}
	match time:
		"day":
			p["key_dir"] = dir_from(55.0, 200.0)
			p["key_color"] = Color(1.0, 0.96, 0.88)
			p["key_energy"] = 1.35
			p["sun_dir"] = p["key_dir"]
			p["sun_visible"] = true
			p["sky_top"] = Color(0.11, 0.3, 0.68)
			p["sky_horizon"] = Color(0.68, 0.76, 0.86)
			p["sky_ground"] = Color(0.18, 0.19, 0.2)
			p["sun_color"] = Color(1.0, 0.95, 0.85)
			p["halo"] = 0.35
			p["cloud_cover"] = 0.18
			p["ambient_energy"] = 0.9
			p["exposure"] = 1.0
			p["floodlights"] = 0.0
			p["stars"] = 0.0
			p["moon"] = 0.0
			p["fog_density"] = 0.0005
			p["fog_color"] = Color(0.66, 0.74, 0.86)
		"sunset":
			p["key_dir"] = dir_from(24.0, 232.0)
			p["key_color"] = Color(1.0, 0.77, 0.55)   # warm, not saturated: stands kept readable
			p["key_energy"] = 1.3
			p["sun_dir"] = dir_from(9.0, 232.0)
			p["sun_visible"] = true
			p["sky_top"] = Color(0.17, 0.22, 0.44)
			p["sky_horizon"] = Color(0.98, 0.6, 0.36)
			p["sky_ground"] = Color(0.14, 0.11, 0.12)
			p["sun_color"] = Color(1.0, 0.62, 0.32)
			p["halo"] = 1.3
			p["cloud_cover"] = 0.32
			p["ambient_energy"] = 0.95
			p["exposure"] = 1.0
			p["floodlights"] = 0.65
			p["stars"] = 0.0
			p["moon"] = 0.0
			p["fog_density"] = 0.0005
			p["fog_color"] = Color(0.74, 0.62, 0.58)
		"night":
			# The key light stands in for the combined floodlight banks: high,
			# slightly toward the broadcast side so faces are lit on camera.
			p["key_dir"] = dir_from(62.0, 20.0)
			p["key_color"] = Color(0.94, 0.96, 1.0)
			p["key_energy"] = 1.2
			p["sun_dir"] = Vector3(0, -1, 0)
			p["sun_visible"] = false
			p["sky_top"] = Color(0.008, 0.012, 0.03)
			p["sky_horizon"] = Color(0.07, 0.075, 0.11)
			p["sky_ground"] = Color(0.03, 0.03, 0.04)
			p["sun_color"] = Color(0.5, 0.55, 0.7)
			p["halo"] = 0.0
			p["cloud_cover"] = 0.15
			p["ambient_energy"] = 0.55
			p["exposure"] = 1.0
			p["floodlights"] = 1.0
			p["stars"] = 1.0
			p["moon"] = 1.0
			p["fog_density"] = 0.0008
			p["fog_color"] = Color(0.06, 0.07, 0.1)
	p["shadow_blur"] = 1.2
	p["night"] = 1.0 if time == "night" else (0.35 if time == "sunset" else 0.0)
	p["wetness"] = 0.0
	p["rain"] = 0.0
	match weather:
		"cloudy":
			p["cloud_cover"] = 0.78
			p["key_energy"] = float(p["key_energy"]) * (0.55 if time != "night" else 1.0)
			p["shadow_blur"] = 3.5
			p["halo"] = float(p["halo"]) * 0.4
			p["sky_top"] = (p["sky_top"] as Color).lerp(Color(0.42, 0.45, 0.5) * (0.15 if time == "night" else 1.0), 0.55)
			p["stars"] = 0.2 * float(p["stars"])
			p["moon"] = 0.3 * float(p["moon"])
		"rain":
			p["cloud_cover"] = 1.0
			p["key_energy"] = float(p["key_energy"]) * (0.4 if time != "night" else 0.95)
			p["shadow_blur"] = 5.0
			p["halo"] = 0.0
			p["sun_visible"] = false
			var grey := Color(0.36, 0.38, 0.42) * (0.12 if time == "night" else 1.0)
			p["sky_top"] = grey * 0.85
			p["sky_horizon"] = grey * 1.15
			p["stars"] = 0.0
			p["moon"] = 0.0
			p["fog_density"] = 0.0045
			p["fog_color"] = (p["sky_horizon"] as Color)
			p["wetness"] = 1.0
			p["rain"] = 1.0
			p["floodlights"] = maxf(float(p["floodlights"]), 0.75)
		"fog":
			p["cloud_cover"] = 0.9
			p["key_energy"] = float(p["key_energy"]) * (0.45 if time != "night" else 0.9)
			p["shadow_blur"] = 4.5
			p["halo"] = float(p["halo"]) * 0.3
			p["sun_visible"] = false
			p["stars"] = 0.0
			p["moon"] = 0.0
			p["fog_density"] = 0.0065 if time != "night" else 0.0055
			p["fog_color"] = Color(0.72, 0.74, 0.77) if time == "day" else ((p["sky_horizon"] as Color).lerp(Color(0.5, 0.5, 0.55), 0.4) * (0.35 if time == "night" else 1.0))
			p["sky_horizon"] = p["fog_color"]
			p["wetness"] = 0.35
			p["floodlights"] = maxf(float(p["floodlights"]), 0.7)
	return p


## Applies the parameters to an Environment, key light and sky material.
static func apply(p: Dictionary, env: Environment, key: DirectionalLight3D, sky: ShaderMaterial) -> void:
	var kd: Vector3 = p["key_dir"]
	key.look_at_from_position(Vector3.ZERO, -kd, Vector3.UP if absf(kd.y) < 0.99 else Vector3.FORWARD)
	key.light_color = p["key_color"]
	key.light_energy = p["key_energy"]
	key.shadow_blur = p["shadow_blur"]
	# Floodlights shine from four corners, so at night a stand only throws a
	# faint shadow; one directional light stands in for them all, so its
	# shadow is made partial instead of a black band across the touchline.
	key.shadow_opacity = 0.45 if p["time"] == "night" else (0.85 if p["time"] == "sunset" else 1.0)
	key.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	sky.set_shader_parameter("top_color", p["sky_top"])
	sky.set_shader_parameter("horizon_color", p["sky_horizon"])
	sky.set_shader_parameter("ground_color", p["sky_ground"])
	sky.set_shader_parameter("sun_dir", p["sun_dir"])
	sky.set_shader_parameter("sun_color", p["sun_color"])
	sky.set_shader_parameter("sun_intensity", 6.0 if p["sun_visible"] else 0.0)
	sky.set_shader_parameter("halo", p["halo"])
	sky.set_shader_parameter("cloud_cover", p["cloud_cover"])
	var night := 1.0 if p["time"] == "night" else 0.0
	sky.set_shader_parameter("cloud_color", Color(1, 1, 1).lerp(Color(0.14, 0.15, 0.2), night).lerp(Color(1.0, 0.78, 0.62), 0.5 if p["time"] == "sunset" else 0.0))
	sky.set_shader_parameter("cloud_shadow", Color(0.55, 0.58, 0.66).lerp(Color(0.05, 0.055, 0.08), night))
	sky.set_shader_parameter("stars", p["stars"])
	sky.set_shader_parameter("moon", p["moon"])
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = p["ambient_energy"]
	env.ambient_light_sky_contribution = 1.0 if night < 0.5 else 0.25
	env.ambient_light_color = Color(0.32, 0.35, 0.44)
	env.tonemap_exposure = p["exposure"]
	env.fog_enabled = true
	env.fog_light_color = p["fog_color"]
	env.fog_density = p["fog_density"]
	env.fog_sky_affect = 0.15 if p["weather"] != "fog" else 0.8
	env.fog_aerial_perspective = 0.08
