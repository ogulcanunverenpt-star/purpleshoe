class_name StandMesher
extends RefCounted
## Geometry kernel for the stadium: paths around the pitch (straight sides,
## corner arcs, full rounded-rectangle rings) and a sweep that extrudes a 2-D
## cross-section (d = horizontal offset outward from the path, y = height)
## along a path. Everything in a stadium (tiers, roofs, facades, fascias) is a
## swept profile, so straight stands, quadrant corners and bowls share code.
##
## A profile is an Array of segments [Vector2 a, Vector2 b, float va, float vb]
## ordered so the outward normal is (-dy, dd): front→back for upward faces,
## bottom→top for pitch-facing faces. UV.x = arc length (m) at that offset,
## UV.y = the segment's v values (material classes, see stand.gdshader).

# ------------------------------------------------------------------ paths
## Path dictionary: pts (x,z), nrm (outward unit normals), closed.
static func side_path(side: int, half: Vector2, r: float, half_ext: float) -> Dictionary:
	var hx := half.x
	var hz := half.y
	var ext := half_ext
	if ext < 0.0:
		ext = (hx - r) if side < 2 else (hz - r)
	var pts := PackedVector2Array()
	var nrm := PackedVector2Array()
	match side:
		0:
			pts = PackedVector2Array([Vector2(-ext, -hz), Vector2(ext, -hz)])
			nrm = PackedVector2Array([Vector2(0, -1), Vector2(0, -1)])
		1:
			pts = PackedVector2Array([Vector2(ext, hz), Vector2(-ext, hz)])
			nrm = PackedVector2Array([Vector2(0, 1), Vector2(0, 1)])
		2:
			pts = PackedVector2Array([Vector2(hx, -ext), Vector2(hx, ext)])
			nrm = PackedVector2Array([Vector2(1, 0), Vector2(1, 0)])
		_:
			pts = PackedVector2Array([Vector2(-hx, ext), Vector2(-hx, -ext)])
			nrm = PackedVector2Array([Vector2(-1, 0), Vector2(-1, 0)])
	return {"pts": pts, "nrm": nrm, "closed": false}


## Quarter arc joining two sides at corner (cx, cz) = (±1, ±1), in ring order.
static func corner_path(cx: int, cz: int, half: Vector2, r: float, segs := 14) -> Dictionary:
	var c := Vector2(cx * (half.x - r), cz * (half.y - r))
	# Ring order is N → E → S → W (clockwise seen from above with +Z down):
	# corners go from the N/S normal to the E/W normal or back.
	var from_n := Vector2(0, cz)
	var to_n := Vector2(cx, 0)
	if (cx > 0 and cz > 0) or (cx < 0 and cz < 0):
		from_n = Vector2(cx, 0)
		to_n = Vector2(0, cz)
	var a0 := from_n.angle()
	var da := angle_difference(a0, to_n.angle())
	var pts := PackedVector2Array()
	var nrm := PackedVector2Array()
	for i in segs + 1:
		var a := a0 + da * float(i) / float(segs)
		var n := Vector2(cos(a), sin(a))
		pts.append(c + n * r)
		nrm.append(n)
	return {"pts": pts, "nrm": nrm, "closed": false}


## Full rounded-rectangle ring (first point repeated at the end).
static func ring_path(half: Vector2, r: float, segs := 14) -> Dictionary:
	var pts := PackedVector2Array()
	var nrm := PackedVector2Array()
	var parts := [
		side_path(0, half, r, -1.0), corner_path(1, -1, half, r, segs),
		side_path(2, half, r, -1.0), corner_path(1, 1, half, r, segs),
		side_path(1, half, r, -1.0), corner_path(-1, 1, half, r, segs),
		side_path(3, half, r, -1.0), corner_path(-1, -1, half, r, segs),
	]
	for part in parts:
		var pp: PackedVector2Array = part["pts"]
		var nn: PackedVector2Array = part["nrm"]
		for i in pp.size():
			if pts.size() > 0 and pts[pts.size() - 1].distance_to(pp[i]) < 0.01:
				nrm[nrm.size() - 1] = (nrm[nrm.size() - 1] + nn[i]).normalized()
				continue
			pts.append(pp[i])
			nrm.append(nn[i])
	pts.append(pts[0])
	nrm.append(nrm[0])
	return {"pts": pts, "nrm": nrm, "closed": true}


## Point on a path offset outward by d (polyline parameter i + f).
static func offset_point(path: Dictionary, i: int, d: float) -> Vector2:
	var p: Vector2 = path["pts"][i]
	var n: Vector2 = path["nrm"][i]
	return p + n * d


## Evenly spaced samples along the path offset by d: Array of
## [Vector2 position, Vector2 outward normal, float arc length].
static func samples(path: Dictionary, d: float, spacing: float, start := 0.0) -> Array:
	var pts: PackedVector2Array = path["pts"]
	var nrm: PackedVector2Array = path["nrm"]
	var out: Array = []
	var arc := 0.0
	var next := start
	for i in pts.size() - 1:
		var a := pts[i] + nrm[i] * d
		var b := pts[i + 1] + nrm[i + 1] * d
		var seg := a.distance_to(b)
		if seg < 1e-4:
			continue
		while next <= arc + seg:
			var f := (next - arc) / seg
			out.append([a.lerp(b, f), nrm[i].lerp(nrm[i + 1], f).normalized(), next])
			next += spacing
		arc += seg
	return out


static func path_length(path: Dictionary, d: float) -> float:
	var pts: PackedVector2Array = path["pts"]
	var nrm: PackedVector2Array = path["nrm"]
	var l := 0.0
	for i in pts.size() - 1:
		l += (pts[i] + nrm[i] * d).distance_to(pts[i + 1] + nrm[i + 1] * d)
	return l


# ------------------------------------------------------------------ sweep
static func new_acc() -> Dictionary:
	return {"v": PackedVector3Array(), "n": PackedVector3Array(), "uv": PackedVector2Array(), "t": PackedFloat32Array(), "i": PackedInt32Array()}


## Appends triangle (a, b, c) wound so its front face points along `want`.
## Godot's front faces wind clockwise: cross(b-a, c-a) points away from the viewer.
static func _tri(v: PackedVector3Array, idx: PackedInt32Array, a: int, b: int, c: int, want: Vector3) -> void:
	if (v[b] - v[a]).cross(v[c] - v[a]).dot(want) > 0.0:
		idx.append(a)
		idx.append(c)
		idx.append(b)
	else:
		idx.append(a)
		idx.append(b)
		idx.append(c)


## Extrudes every profile segment along the path into `acc`.
static func sweep(acc: Dictionary, path: Dictionary, segs: Array, caps := true) -> void:
	var pts: PackedVector2Array = path["pts"]
	var nrm: PackedVector2Array = path["nrm"]
	var n := pts.size()
	if n < 2:
		return
	var verts: PackedVector3Array = acc["v"]
	var norms: PackedVector3Array = acc["n"]
	var uvs: PackedVector2Array = acc["uv"]
	var idx: PackedInt32Array = acc["i"]
	var tans: PackedFloat32Array = acc["t"]
	acc.clear()   # drop the dictionary's references so appends do not copy
	for sg in segs:
		var a: Vector2 = sg[0]
		var b: Vector2 = sg[1]
		var t := b - a
		if t.length() < 1e-4:
			continue
		var n2 := Vector2(-t.y, t.x).normalized()
		var base := verts.size()
		var ua := 0.0
		var ub := 0.0
		var prev_a := Vector3.ZERO
		var prev_b := Vector3.ZERO
		for i in n:
			var p := pts[i]
			var nn := nrm[i]
			var pa := Vector3(p.x + nn.x * a.x, a.y, p.y + nn.y * a.x)
			var pb := Vector3(p.x + nn.x * b.x, b.y, p.y + nn.y * b.x)
			if i > 0:
				ua += pa.distance_to(prev_a)
				ub += pb.distance_to(prev_b)
			prev_a = pa
			prev_b = pb
			var normal := Vector3(nn.x * n2.x, n2.y, nn.y * n2.x).normalized()
			var j := i + 1 if i < n - 1 else i
			var k := j - 1
			var tg := Vector3(pts[j].x - pts[k].x, 0.0, pts[j].y - pts[k].y).normalized()
			for _r in 2:
				tans.append_array([tg.x, tg.y, tg.z, 1.0])
			verts.append(pa)
			verts.append(pb)
			norms.append(normal)
			norms.append(normal)
			uvs.append(Vector2(ua, float(sg[2])))
			uvs.append(Vector2(ub, float(sg[3])))
		for i in n - 1:
			var i0 := base + i * 2
			var i1 := base + (i + 1) * 2
			var want := (norms[i0] + norms[i1]).normalized()
			_tri(verts, idx, i0, i0 + 1, i1 + 1, want)
			_tri(verts, idx, i0, i1 + 1, i1, want)
	if caps and not bool(path["closed"]):
		var poly := PackedVector2Array()
		for sg in segs:
			poly.append(sg[0])
		var tris := Geometry2D.triangulate_polygon(poly)
		if not tris.is_empty():
			for end in [0, n - 1]:
				var p := pts[end]
				var nn := nrm[end]
				var other := pts[1] if end == 0 else pts[n - 2]
				var tangent := Vector3(p.x - other.x, 0.0, p.y - other.y).normalized()
				var vb := verts.size()
				for q in poly:
					tans.append_array([nn.x, 0.0, nn.y, 1.0])
					verts.append(Vector3(p.x + nn.x * q.x, q.y, p.y + nn.y * q.x))
					norms.append(tangent)
					uvs.append(Vector2(q.x, -3.0))
				for k in range(0, tris.size(), 3):
					_tri(verts, idx, vb + tris[k], vb + tris[k + 1], vb + tris[k + 2], tangent)
	acc["v"] = verts
	acc["n"] = norms
	acc["uv"] = uvs
	acc["t"] = tans
	acc["i"] = idx


static func to_mesh(acc: Dictionary, mat: Material, mesh: ArrayMesh = null) -> ArrayMesh:
	var m := mesh if mesh != null else ArrayMesh.new()
	if (acc["v"] as PackedVector3Array).is_empty():
		return m
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = acc["v"]
	arr[Mesh.ARRAY_NORMAL] = acc["n"]
	arr[Mesh.ARRAY_TEX_UV] = acc["uv"]
	arr[Mesh.ARRAY_TANGENT] = acc["t"]
	arr[Mesh.ARRAY_INDEX] = acc["i"]
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(m.get_surface_count() - 1, mat)
	return m


# ------------------------------------------------------------------ profiles
## Closed cross-section of one tier from StadiumStyle.layout(). v classes:
## seats ≥ 0 (row index + fraction), fascia -10-dist-from-top, back wall
## -30 + height, concrete -3, soffit -4.
static func tier_profile(t: Dictionary) -> Array:
	var d0 := float(t["d0"])
	var y0 := float(t["y0"])
	var fb := float(t["fb"])
	var rows := int(t["rows"])
	var dd := float(t["depth"])
	var rr := float(t["rise"])
	var sb := StadiumStyle.TIER_SETBACK
	var top := y0 + 0.95
	var segs: Array = []
	segs.append([Vector2(d0, fb), Vector2(d0, top), -10.0 - (top - fb), -10.0])
	segs.append([Vector2(d0, top), Vector2(d0 + sb, top), -3.0, -3.0])
	segs.append([Vector2(d0 + sb, top), Vector2(d0 + sb, y0), -3.0, -3.0])
	for k in rows:
		var x0 := d0 + sb + k * dd
		var yk := y0 + k * rr
		segs.append([Vector2(x0, yk), Vector2(x0 + dd, yk), float(k), float(k) + 0.75])
		segs.append([Vector2(x0 + dd, yk), Vector2(x0 + dd, yk + rr), float(k) + 0.75, float(k) + 1.0])
	var d_end := float(t["d_end"])
	var y_end := float(t["y_end"])
	var bh := float(t["back_h"])
	segs.append([Vector2(d_end, y_end), Vector2(d_end, y_end + bh), -30.0, -30.0 + bh])
	segs.append([Vector2(d_end, y_end + bh), Vector2(d_end + 0.4, y_end + bh), -3.0, -3.0])
	var ub := float(t["ub"])
	segs.append([Vector2(d_end + 0.4, y_end + bh), Vector2(d_end + 0.4, ub), -3.0, -3.0])
	segs.append([Vector2(d_end + 0.4, ub), Vector2(d0, fb), -4.0, -4.0])
	return segs


## Cantilever / ring roof slab: front edge at d_front (higher by `rise`),
## back at d_back, underside at height h. v: top 1, back -3, underside 100 +
## distance from the front edge, front fascia 3.
static func roof_profile(d_front: float, d_back: float, h: float, rise: float, thick := 1.4) -> Array:
	var segs: Array = []
	var depth := d_back - d_front
	segs.append([Vector2(d_front, h + rise + thick), Vector2(d_back, h + thick), 1.0, 1.0])
	segs.append([Vector2(d_back, h + thick), Vector2(d_back, h), -3.0, -3.0])
	segs.append([Vector2(d_back, h), Vector2(d_front, h + rise), 100.0 + depth, 100.0])
	segs.append([Vector2(d_front, h + rise), Vector2(d_front, h + rise + thick), 3.0, 3.0])
	return segs


## Pitched (gable) roof for traditional stands.
static func gable_profile(d_front: float, d_back: float, h: float) -> Array:
	var mid := (d_front + d_back) * 0.5
	var ridge := h + clampf((d_back - d_front) * 0.16, 2.0, 5.0)
	var depth := d_back - d_front
	var segs: Array = []
	segs.append([Vector2(d_front - 0.6, h + 0.3), Vector2(mid, ridge), 1.0, 1.0])
	segs.append([Vector2(mid, ridge), Vector2(d_back + 0.4, h + 0.3), 1.0, 1.0])
	segs.append([Vector2(d_back + 0.4, h + 0.3), Vector2(d_back + 0.4, h), -3.0, -3.0])
	segs.append([Vector2(d_back + 0.4, h), Vector2(d_front - 0.6, h), 100.0 + depth, 100.0])
	segs.append([Vector2(d_front - 0.6, h), Vector2(d_front - 0.6, h + 0.3), 3.0, 3.0])
	return segs


## Outer facade wall, top → bottom so the normal faces outward; v = height.
static func facade_profile(kind: String, d: float, h: float) -> Array:
	var segs: Array = []
	if kind == "cushion":
		var pts := [Vector2(d - 4.0, h + 1.6), Vector2(d + 1.5, h * 0.82), Vector2(d + 4.5, h * 0.55),
			Vector2(d + 4.8, h * 0.3), Vector2(d + 2.6, h * 0.08), Vector2(d, 0.0)]
		for i in pts.size() - 1:
			segs.append([pts[i], pts[i + 1], (pts[i] as Vector2).y, (pts[i + 1] as Vector2).y])
		return segs
	if kind == "fins":
		var pts2 := [Vector2(d - 1.5, h + 1.0), Vector2(d + 1.2, h * 0.6), Vector2(d + 1.6, h * 0.25), Vector2(d, 0.0)]
		for i in pts2.size() - 1:
			segs.append([pts2[i], pts2[i + 1], (pts2[i] as Vector2).y, (pts2[i + 1] as Vector2).y])
		return segs
	segs.append([Vector2(d, h), Vector2(d, 0.0), h, 0.0])
	return segs
