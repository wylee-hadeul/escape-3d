extends RefCounted
## 도형을 조립한 3D 캐릭터 (사람/강아지/고양이/원숭이). 다리·팔 흔들기용 노드를 meta로 넘긴다.

static var mats := {}


static func mat(c: Color, unshaded := false) -> StandardMaterial3D:
	var key := c.to_html() + ("u" if unshaded else "")
	if mats.has(key):
		return mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.85
	if c.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mats[key] = m
	return m


static func part(parent: Node3D, mesh: Mesh, c: Color, pos: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat(c)
	mi.position = pos
	mi.rotation_degrees = rot
	mi.scale = scl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b


static func ball(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 14
	s.rings = 8
	return s


static func cyl(r: float, hgt: float, r2 := -1.0) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r if r2 < 0.0 else r2
	c.bottom_radius = r
	c.height = hgt
	c.radial_segments = 10
	return c


static func cone(r: float, hgt: float) -> CylinderMesh:
	return cyl(r, hgt, 0.0)


## 다리/팔: 회전축(관절)이 위에 오도록 피벗 노드 아래에 붙인다
static func limb(parent: Node3D, pivot: Vector3, mesh: Mesh, c: Color, length: float) -> Node3D:
	var p := Node3D.new()
	p.position = pivot
	parent.add_child(p)
	part(p, mesh, c, Vector3(0, -length * 0.5, 0))
	return p


static func build(kind: String) -> Node3D:
	var root := Node3D.new()
	var body := Node3D.new()
	body.name = "Body"
	root.add_child(body)
	# 발밑 그림자
	var sh := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	sh.mesh = q
	sh.rotation_degrees = Vector3(-90, 0, 0)
	sh.position = Vector3(0, 0.02, 0)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0, 0, 0, 0.35)
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var gt := GradientTexture2D.new()
	var gr := Gradient.new()
	gr.set_color(0, Color(1, 1, 1, 1))
	gr.set_color(1, Color(1, 1, 1, 0))
	gt.gradient = gr
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	sm.albedo_texture = gt
	sh.material_override = sm
	root.add_child(sh)
	var limbs: Array = []
	match kind:
		"dog", "cat", "monkey":
			limbs = _animal(body, kind)
		_:
			limbs = _human(body, kind)
	root.set_meta("limbs", limbs)
	return root


static func _human(b: Node3D, kind: String) -> Array:
	var skin := Color("f2c7a0")
	var hair := Color("3e2723")
	var shirt := Color("1e88e5")
	var pants := Color("37474f")
	var female := kind.ends_with("_f")
	var hat := ""
	match kind:
		"student_m":
			shirt = Color("fafafa"); pants = Color("283593")
		"student_f":
			shirt = Color("fafafa"); pants = Color("c62828"); hair = Color("5d4037")
		"teacher_m":
			shirt = Color("6d4c41"); pants = Color("3e2723"); hair = Color("424242")
		"teacher_f":
			shirt = Color("7b1fa2"); pants = Color("4a148c"); hair = Color("212121")
		"police":
			shirt = Color("1565c0"); pants = Color("0d2a5c"); hat = "police"
		"thief":
			shirt = Color("ff8f00"); pants = Color("ff8f00"); hair = Color("212121"); hat = "mask"
		"keeper":
			shirt = Color("a1887f"); pants = Color("5d4037"); hat = "keeper"
		"kid_m":
			shirt = Color("43a047"); pants = Color("1565c0"); hat = "cap"
		"kid_f":
			shirt = Color("f06292"); pants = Color("7e57c2"); hair = Color("6d4c41")
		"tagger":
			shirt = Color("e53935"); pants = Color("212121"); hat = "band"
	var limbs: Array = []
	limbs.append(limb(b, Vector3(-0.13, 0.75, 0), box(0.18, 0.75, 0.2), pants, 0.75))
	limbs.append(limb(b, Vector3(0.13, 0.75, 0), box(0.18, 0.75, 0.2), pants, 0.75))
	if female and (kind.begins_with("student") or kind.begins_with("kid")):
		part(b, cyl(0.34, 0.35, 0.24), pants, Vector3(0, 0.72, 0))  # 치마
	part(b, box(0.5, 0.6, 0.3), shirt, Vector3(0, 1.08, 0))
	if kind.begins_with("student"):
		part(b, box(0.08, 0.3, 0.02), Color("c62828") if not female else Color("1a237e"), Vector3(0, 1.2, 0.16))  # 넥타이/리본
	if kind == "thief":
		for i in 3:
			part(b, box(0.52, 0.06, 0.32), Color("212121"), Vector3(0, 0.88 + i * 0.18, 0))  # 줄무늬
	if kind == "police":
		part(b, box(0.1, 0.1, 0.02), Color("fdd835"), Vector3(-0.12, 1.25, 0.16))  # 배지
	limbs.append(limb(b, Vector3(-0.33, 1.35, 0), box(0.14, 0.6, 0.16), shirt, 0.6))
	limbs.append(limb(b, Vector3(0.33, 1.35, 0), box(0.14, 0.6, 0.16), shirt, 0.6))
	part(b, ball(0.27), skin, Vector3(0, 1.62, 0))
	# 머리카락
	part(b, ball(0.29), hair, Vector3(0, 1.69, -0.04), Vector3.ZERO, Vector3(1, 0.75, 1))
	if female:
		part(b, box(0.5, 0.45, 0.16), hair, Vector3(0, 1.5, -0.18))
		part(b, ball(0.1), Color("e91e63"), Vector3(0.22, 1.82, 0))
	# 얼굴
	part(b, ball(0.045), Color("212121"), Vector3(-0.1, 1.65, 0.24))
	part(b, ball(0.045), Color("212121"), Vector3(0.1, 1.65, 0.24))
	if kind.begins_with("teacher"):
		part(b, box(0.36, 0.03, 0.02), Color("212121"), Vector3(0, 1.66, 0.27))  # 안경
	match hat:
		"police":
			part(b, cyl(0.3, 0.14), Color("0d2a5c"), Vector3(0, 1.86, 0))
			part(b, box(0.4, 0.03, 0.2), Color("0d2a5c"), Vector3(0, 1.8, 0.2))
			part(b, box(0.08, 0.08, 0.02), Color("fdd835"), Vector3(0, 1.88, 0.3))
		"mask":
			part(b, box(0.56, 0.1, 0.05), Color("212121"), Vector3(0, 1.66, 0.22))
		"cap":
			part(b, ball(0.3), Color("fdd835"), Vector3(0, 1.75, 0), Vector3.ZERO, Vector3(1, 0.6, 1))
			part(b, box(0.36, 0.04, 0.24), Color("fdd835"), Vector3(0, 1.74, 0.26))
		"band":
			part(b, cyl(0.29, 0.08), Color("fafafa"), Vector3(0, 1.74, 0))
			part(b, box(0.16, 0.2, 0.03), Color("fafafa"), Vector3(0, 1.62, -0.3))
		"keeper":
			part(b, cyl(0.42, 0.04), Color("c8b48a"), Vector3(0, 1.84, 0))
			part(b, cyl(0.25, 0.18), Color("c8b48a"), Vector3(0, 1.93, 0))
	return limbs


static func _animal(b: Node3D, kind: String) -> Array:
	var c := Color("d7a86e")
	var c2 := Color("fff3e0")
	var limbs: Array = []
	if kind == "monkey":
		c = Color("795548")
		c2 = Color("f3d3b0")
		limbs.append(limb(b, Vector3(-0.14, 0.5, 0), box(0.14, 0.5, 0.14), c, 0.5))
		limbs.append(limb(b, Vector3(0.14, 0.5, 0), box(0.14, 0.5, 0.14), c, 0.5))
		part(b, ball(0.3), c, Vector3(0, 0.72, 0), Vector3.ZERO, Vector3(1, 1.15, 0.9))
		part(b, ball(0.2), c2, Vector3(0, 0.7, 0.17), Vector3.ZERO, Vector3(1, 1.2, 0.6))
		limbs.append(limb(b, Vector3(-0.3, 0.95, 0), box(0.12, 0.7, 0.12), c, 0.7))
		limbs.append(limb(b, Vector3(0.3, 0.95, 0), box(0.12, 0.7, 0.12), c, 0.7))
		part(b, ball(0.26), c, Vector3(0, 1.17, 0))
		part(b, ball(0.17), c2, Vector3(0, 1.13, 0.15), Vector3.ZERO, Vector3(1.2, 1, 0.8))
		part(b, ball(0.1), c2, Vector3(-0.27, 1.2, 0))
		part(b, ball(0.1), c2, Vector3(0.27, 1.2, 0))
		part(b, ball(0.04), Color("212121"), Vector3(-0.08, 1.22, 0.23))
		part(b, ball(0.04), Color("212121"), Vector3(0.08, 1.22, 0.23))
		part(b, cyl(0.04, 0.6), c, Vector3(0, 0.75, -0.35), Vector3(-40, 0, 0))
		part(b, ball(0.07), c, Vector3(0, 1.0, -0.55))
		return limbs
	if kind == "cat":
		c = Color("9e9e9e")
		c2 = Color("eeeeee")
	# 네 발 동물 (강아지/고양이): 몸이 앞(+z)을 본다
	for p in [Vector3(-0.15, 0.36, 0.25), Vector3(0.15, 0.36, -0.25), Vector3(0.15, 0.36, 0.25), Vector3(-0.15, 0.36, -0.25)]:
		limbs.append(limb(b, p, box(0.12, 0.36, 0.12), c, 0.36))
	part(b, ball(0.27), c, Vector3(0, 0.5, 0), Vector3.ZERO, Vector3(0.95, 0.85, 1.6))
	part(b, ball(0.22), c2, Vector3(0, 0.45, 0.1), Vector3.ZERO, Vector3(0.9, 0.7, 1.4))
	part(b, ball(0.24), c, Vector3(0, 0.82, 0.42))
	part(b, ball(0.11), c2, Vector3(0, 0.76, 0.6), Vector3.ZERO, Vector3(1.2, 0.9, 1))
	part(b, ball(0.04), Color("212121"), Vector3(0, 0.8, 0.7))
	part(b, ball(0.04), Color("212121"), Vector3(-0.09, 0.9, 0.62))
	part(b, ball(0.04), Color("212121"), Vector3(0.09, 0.9, 0.62))
	if kind == "dog":
		part(b, box(0.1, 0.24, 0.14), Color("8d6e63"), Vector3(-0.22, 0.8, 0.4), Vector3(0, 0, 15))
		part(b, box(0.1, 0.24, 0.14), Color("8d6e63"), Vector3(0.22, 0.8, 0.4), Vector3(0, 0, -15))
		part(b, cyl(0.05, 0.3), c, Vector3(0, 0.7, -0.45), Vector3(-50, 0, 0))
	else:
		part(b, cone(0.09, 0.2), c, Vector3(-0.14, 1.06, 0.42))
		part(b, cone(0.09, 0.2), c, Vector3(0.14, 1.06, 0.42))
		part(b, cyl(0.04, 0.6), c, Vector3(0, 0.85, -0.5), Vector3(-25, 0, 0))
		for s in [-1.0, 1.0]:
			part(b, box(0.2, 0.01, 0.01), Color("424242"), Vector3(0.12 * s, 0.77, 0.66), Vector3(0, 0, 10 * s))
	return limbs
