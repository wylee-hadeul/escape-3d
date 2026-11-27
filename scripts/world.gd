extends Node3D
## 맵을 3D로 짓는다: 바닥, 벽(MultiMesh), 쇠창살/울타리, 책상/나무, 출구 문, 열쇠, 동전, 덫, 시야 부채꼴.

const D = preload("res://scripts/data.gd")
const M = preload("res://scripts/models.gd")
const Level = preload("res://scripts/level.gd")

const WALL_H := 1.3

var lv
var th: Dictionary
var theme := ""
var wall_mm: MultiMeshInstance3D
var top_mm: MultiMeshInstance3D
var built_mm: MultiMeshInstance3D
var bars_root: Node3D
var props_root: Node3D
var door: Node3D
var door_open := false
var key_nodes := {}      # 인덱스 -> Node3D
var coin_nodes := {}     # id -> Node3D
var trap_nodes: Array = []
var cones: MeshInstance3D
var cone_mesh: ImmediateMesh
var t := 0.0


func build(level, theme_id: String) -> void:
	lv = level
	theme = theme_id
	th = D.THEMES[theme_id]
	for c in get_children():
		c.queue_free()
	key_nodes.clear()
	coin_nodes.clear()
	trap_nodes.clear()
	# 빛
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 1.0 if theme != "prison" else 0.8
	add_child(sun)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = th.sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.85, 0.85, 0.9)
	e.ambient_light_energy = 0.75 if theme != "prison" else 0.6
	env.environment = e
	add_child(env)
	# 바닥 (체크무늬 2색)
	var fl := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(lv.w * D.S, lv.h * D.S)
	fl.mesh = pm
	fl.position = Vector3(lv.w * D.S * 0.5, 0, lv.h * D.S * 0.5)
	fl.material_override = _floor_mat()
	add_child(fl)
	# 바깥 땅
	var out := MeshInstance3D.new()
	var om := PlaneMesh.new()
	om.size = Vector2(lv.w * D.S + 80, lv.h * D.S + 80)
	out.mesh = om
	out.position = Vector3(lv.w * D.S * 0.5, -0.02, lv.h * D.S * 0.5)
	out.material_override = M.mat(Color(th.wall).darkened(0.35))
	add_child(out)
	wall_mm = _mm(M.box(D.S, WALL_H, D.S), th.wall)
	top_mm = _mm(M.box(D.S, 0.12, D.S), th.wall_top)
	built_mm = _mm(M.box(D.S * 0.95, WALL_H * 0.8, D.S * 0.95), Color("b5533c"))
	bars_root = Node3D.new()
	add_child(bars_root)
	props_root = Node3D.new()
	add_child(props_root)
	rebuild()
	for hr in lv.houses:
		_house(hr)
	_build_door()
	for i in lv.keys.size():
		var k := _key_mesh()
		var p: Vector2 = Level.center(lv.keys[i])
		k.position = Vector3(p.x, 0.9, p.y)
		add_child(k)
		key_nodes[i] = k
	cone_mesh = ImmediateMesh.new()
	cones = MeshInstance3D.new()
	cones.mesh = cone_mesh
	var cm := StandardMaterial3D.new()
	cm.albedo_color = Color(1.0, 0.9, 0.2, 0.28)
	cm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cm.cull_mode = BaseMaterial3D.CULL_DISABLED
	cones.material_override = cm
	add_child(cones)


func _floor_mat() -> StandardMaterial3D:
	var img := Image.create(lv.w, lv.h, false, Image.FORMAT_RGB8)
	for y in lv.h:
		for x in lv.w:
			img.set_pixel(x, y, th.floor if (x + y) % 2 == 0 else th.floor2)
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.roughness = 0.9
	return m


func _mm(mesh: Mesh, c: Color) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mmi.multimesh = mm
	mmi.material_override = M.mat(c)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mmi


## 벽이 바뀌면 다시 짓는다 (부수기/세우기)
func rebuild() -> void:
	var walls: Array = []
	var built: Array = []
	for y in lv.h:
		for x in lv.w:
			var v: int = lv.g[y * lv.w + x]
			if v == D.WALL:
				walls.append(Vector2i(x, y))
			elif v == D.BUILT:
				built.append(Vector2i(x, y))
	_fill(wall_mm, walls, WALL_H * 0.5)
	_fill(top_mm, walls, WALL_H + 0.06)
	_fill(built_mm, built, WALL_H * 0.4)
	for c in bars_root.get_children():
		c.queue_free()
	for c in props_root.get_children():
		c.queue_free()
	for y in lv.h:
		for x in lv.w:
			var v: int = lv.g[y * lv.w + x]
			if v == D.BARS:
				_bars(Vector2i(x, y))
			elif v == D.PROP:
				_prop(Vector2i(x, y))


func _fill(mmi: MultiMeshInstance3D, cells: Array, y: float) -> void:
	var mm := mmi.multimesh
	mm.instance_count = cells.size()
	for i in cells.size():
		var c: Vector2i = cells[i]
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3((c.x + 0.5) * D.S, y, (c.y + 0.5) * D.S)))


func _bars(c: Vector2i) -> void:
	var n := Node3D.new()
	n.position = Vector3((c.x + 0.5) * D.S, 0, (c.y + 0.5) * D.S)
	var hs := int(_solid(c + Vector2i(-1, 0))) + int(_solid(c + Vector2i(1, 0)))
	var vs := int(_solid(c + Vector2i(0, -1))) + int(_solid(c + Vector2i(0, 1)))
	var hor: bool = hs >= vs
	n.rotation_degrees.y = 0 if hor else 90
	var col: Color = th.bars
	var hgt := WALL_H if theme == "prison" else 1.1
	for i in 5:
		M.part(n, M.cyl(0.05 if theme == "prison" else 0.08, hgt), col, Vector3(-0.8 + i * 0.4, hgt * 0.5, 0))
	M.part(n, M.box(D.S, 0.1, 0.1), col, Vector3(0, hgt, 0))
	if theme == "zoo":
		M.part(n, M.box(D.S, 0.1, 0.08), col, Vector3(0, hgt * 0.5, 0))
	bars_root.add_child(n)


func _solid(c: Vector2i) -> bool:
	var v: int = lv.getc(c)
	return v == D.WALL or v == D.BARS or v == D.HOUSE


func _prop(c: Vector2i) -> void:
	var n := Node3D.new()
	n.position = Vector3((c.x + 0.5) * D.S, 0, (c.y + 0.5) * D.S)
	match theme:
		"school":  # 책상 + 의자 (학교 운동장이면 나무)
			if _in_house_yard(c):
				_tree(n)
			else:
				M.part(n, M.box(1.3, 0.1, 0.9), Color("a1714f"), Vector3(0, 0.75, -0.2))
				M.part(n, M.box(1.1, 0.7, 0.7), Color("757575"), Vector3(0, 0.35, -0.2))
				M.part(n, M.box(0.6, 0.5, 0.08), Color("a1714f"), Vector3(0, 0.75, 0.75))
				M.part(n, M.box(0.6, 0.45, 0.5), Color("616161"), Vector3(0, 0.22, 0.5))
				M.part(n, M.box(0.35, 0.05, 0.25), Color("fafafa"), Vector3(0.25, 0.82, -0.2))
		"prison":  # 감방은 침대, 밖은 탁자
			if c.y <= 3 or c.y >= lv.h - 4:
				M.part(n, M.box(1.7, 0.35, 0.9), Color("546e7a"), Vector3(0, 0.3, 0))
				M.part(n, M.box(1.6, 0.14, 0.85), Color("eceff1"), Vector3(0, 0.54, 0))
				M.part(n, M.box(0.45, 0.14, 0.65), Color("fafafa"), Vector3(-0.55, 0.66, 0))
			else:
				M.part(n, M.box(1.4, 0.1, 1.0), Color("8d6e63"), Vector3(0, 0.75, 0))
				M.part(n, M.box(0.2, 0.7, 0.2), Color("5d4037"), Vector3(0, 0.35, 0))
				M.part(n, M.box(1.4, 0.08, 0.35), Color("8d6e63"), Vector3(0, 0.42, 0.75))
				M.part(n, M.box(1.4, 0.08, 0.35), Color("8d6e63"), Vector3(0, 0.42, -0.75))
		"zoo":
			_tree(n)
	props_root.add_child(n)


func _tree(n: Node3D) -> void:
	M.part(n, M.cyl(0.18, 1.2), Color("6d4c41"), Vector3(0, 0.6, 0))
	M.part(n, M.ball(0.75), Color("388e3c"), Vector3(0, 1.6, 0))
	M.part(n, M.ball(0.5), Color("43a047"), Vector3(0.3, 2.0, 0.2))


func _in_house_yard(c: Vector2i) -> bool:
	# 학교 운동장(창고 있는 구역)의 물건은 나무
	for hr in lv.houses:
		if Rect2i(hr.position - Vector2i(12, 8), hr.size + Vector2i(24, 16)).has_point(c):
			return true
	return false


## 집: 벽 몸통 + 세모 지붕 + 문 + 창문
func _house(r: Rect2i) -> void:
	var n := Node3D.new()
	var sz := Vector2(r.size.x * D.S, r.size.y * D.S)
	n.position = Vector3(r.position.x * D.S + sz.x * 0.5, 0, r.position.y * D.S + sz.y * 0.5)
	var body := Color("fff3e0")
	var roof := Color("c62828")
	var hgt := 2.2
	match theme:
		"school":
			body = Color("d7ccc8"); roof = Color("1565c0")
		"prison":
			body = Color("90a4ae"); roof = Color("37474f")
		"zoo":
			body = Color("bc8f5a"); roof = Color("e0b54a"); hgt = 1.6 if r.size.x <= 2 else 2.2
	M.part(n, M.box(sz.x - 0.2, hgt, sz.y - 0.2), body, Vector3(0, hgt * 0.5, 0))
	var pr := PrismMesh.new()
	pr.size = Vector3(sz.x + 0.3, 1.2 if hgt > 2.0 else 0.9, sz.y + 0.3)
	M.part(n, pr, roof, Vector3(0, hgt + pr.size.y * 0.5, 0))
	# 문과 창문은 카메라 쪽(+z)
	var fz := sz.y * 0.5 - 0.08
	M.part(n, M.box(0.8, 1.4 if hgt > 2.0 else 1.0, 0.1), Color("6d4c41"), Vector3(0, (1.4 if hgt > 2.0 else 1.0) * 0.5, fz))
	if sz.x >= 5.0:
		for sx in [-1.0, 1.0]:
			M.part(n, M.box(0.7, 0.6, 0.1), Color("90caf9"), Vector3(sx * sz.x * 0.3, 1.3, fz))
			M.part(n, M.box(0.8, 0.7, 0.06), Color("fafafa"), Vector3(sx * sz.x * 0.3, 1.3, fz - 0.03))
	var names := {"school": "창고", "prison": "경비실", "zoo": "동물 집" if r.size.x <= 2 else "매점"}
	var lab := Label3D.new()
	lab.text = names.get(theme, "집")
	lab.font = load("res://fonts/Jua-Regular.ttf")
	lab.font_size = 64
	lab.pixel_size = 0.006
	lab.outline_size = 12
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.position = Vector3(0, hgt + 1.5, 0)
	n.add_child(lab)
	add_child(n)


func _build_door() -> void:
	door = Node3D.new()
	var c: Vector2 = Level.center(lv.exit_cell)
	door.position = Vector3(c.x, 0, c.y)
	add_child(door)
	var frame := M.part(door, M.box(D.S, 0.3, 0.4), th.exit.darkened(0.3), Vector3(0, WALL_H + 0.4, 0))
	frame.name = "Frame"
	M.part(door, M.box(0.2, WALL_H + 0.55, 0.4), th.exit.darkened(0.3), Vector3(-D.S * 0.5 + 0.1, (WALL_H + 0.55) * 0.5, 0))
	M.part(door, M.box(0.2, WALL_H + 0.55, 0.4), th.exit.darkened(0.3), Vector3(D.S * 0.5 - 0.1, (WALL_H + 0.55) * 0.5, 0))
	var leaf := Node3D.new()
	leaf.name = "Leaf"
	leaf.position = Vector3(-D.S * 0.5 + 0.2, 0, 0)
	door.add_child(leaf)
	M.part(leaf, M.box(D.S - 0.4, WALL_H, 0.15), th.exit, Vector3((D.S - 0.4) * 0.5, WALL_H * 0.5, 0))
	M.part(leaf, M.ball(0.07), Color("fdd835"), Vector3(D.S - 0.6, WALL_H * 0.5, 0.12))
	var lab := Label3D.new()
	lab.text = th.exit_name
	lab.font = load("res://fonts/Jua-Regular.ttf")
	lab.font_size = 96
	lab.pixel_size = 0.006
	lab.outline_size = 18
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.position = Vector3(0, WALL_H + 1.0, 0)
	lab.modulate = Color("fff59d")
	door.add_child(lab)


func set_door(open: bool) -> void:
	door_open = open


func _key_mesh() -> Node3D:
	var k := Node3D.new()
	var gold := Color("ffca28")
	M.part(k, M.cyl(0.16, 0.08), gold, Vector3(0, 0.25, 0), Vector3(90, 0, 0))
	M.part(k, M.box(0.08, 0.45, 0.08), gold, Vector3(0, -0.05, 0))
	M.part(k, M.box(0.16, 0.06, 0.08), gold, Vector3(0.08, -0.2, 0))
	M.part(k, M.box(0.12, 0.06, 0.08), gold, Vector3(0.06, -0.08, 0))
	var glow := M.part(k, M.ball(0.4), Color(1, 0.95, 0.4, 0.25), Vector3(0, 0.05, 0))
	glow.material_override = M.mat(Color(1, 0.95, 0.4, 0.25), true)
	return k


func set_keys(remaining: Array) -> void:
	for i in key_nodes:
		key_nodes[i].visible = remaining.has(i)


func set_coins(list: Array) -> void:
	var seen := {}
	for c in list:
		var id := int(c[0])
		seen[id] = true
		if not coin_nodes.has(id):
			var n := Node3D.new()
			M.part(n, M.cyl(0.25, 0.06), Color("ffd54f"), Vector3.ZERO, Vector3(90, 0, 0))
			M.part(n, M.box(0.1, 0.16, 0.07), Color("f9a825"), Vector3.ZERO)
			n.position = Vector3(float(c[1]), 0.6, float(c[2]))
			add_child(n)
			coin_nodes[id] = n
	for id in coin_nodes.keys():
		if not seen.has(id):
			coin_nodes[id].queue_free()
			coin_nodes.erase(id)


func set_traps(list: Array, show: bool) -> void:
	while trap_nodes.size() < list.size():
		var n := Node3D.new()
		M.part(n, M.cyl(0.45, 0.05), Color("5d4037"), Vector3(0, 0.03, 0))
		for i in 6:
			var a := i * TAU / 6.0
			M.part(n, M.cone(0.06, 0.22), Color("bdbdbd"), Vector3(cos(a) * 0.3, 0.14, sin(a) * 0.3))
		add_child(n)
		trap_nodes.append(n)
	for i in trap_nodes.size():
		var n: Node3D = trap_nodes[i]
		if i < list.size() and show:
			n.visible = true
			n.position = Vector3(float(list[i][0]), 0, float(list[i][1]))
		else:
			n.visible = false


## 지키는 쪽의 시야 부채꼴 (벽에서 잘린다)
func draw_cones(guards: Array) -> void:
	cone_mesh.clear_surfaces()
	if guards.is_empty():
		return
	cone_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for gd in guards:
		var p: Vector2 = gd[0]
		var yaw: float = gd[1]
		var rng_m: float = gd[2]
		var half: float = gd[3]
		var n := 14
		var prev := Vector2.ZERO
		for i in n + 1:
			var a := yaw - half + 2.0 * half * i / n
			var dir := Vector2(sin(a), cos(a))
			var dist := 0.4
			while dist < rng_m:
				if not lv.see_through(Level.cell_of(p + dir * dist)):
					break
				dist += 0.35
			var q := p + dir * dist
			if i > 0:
				cone_mesh.surface_add_vertex(Vector3(p.x, 0.06, p.y))
				cone_mesh.surface_add_vertex(Vector3(prev.x, 0.06, prev.y))
				cone_mesh.surface_add_vertex(Vector3(q.x, 0.06, q.y))
			prev = q
	cone_mesh.surface_end()


func _process(delta: float) -> void:
	t += delta
	for i in key_nodes:
		var k: Node3D = key_nodes[i]
		k.rotation.y = t * 2.0
		k.position.y = 0.9 + sin(t * 3.0 + i) * 0.12
	for id in coin_nodes:
		coin_nodes[id].rotation.y = t * 3.0
	if door:
		var leaf: Node3D = door.get_node("Leaf")
		var want := -1.9 if door_open else 0.0
		leaf.rotation.y = lerp(leaf.rotation.y, want, min(1.0, delta * 3.0))
