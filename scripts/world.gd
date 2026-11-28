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
var meal_nodes := {}     # id -> Node3D (점심시간 식판)
var hole_nodes := {}     # id -> Node3D (땅굴 구멍)
var trap_nodes: Array = []
var cones: MeshInstance3D
var cone_mesh: ImmediateMesh
var t := 0.0
var sun: DirectionalLight3D
var e: Environment
var night_k := 0.0       # 0 낮 ~ 1 밤
var night_on := false
var day_sun := 1.0
var day_amb := 0.75
var cone_mat: StandardMaterial3D
var my_light: OmniLight3D


func build(level, theme_id: String) -> void:
	lv = level
	theme = theme_id
	th = D.THEMES[theme_id]
	for c in get_children():
		c.queue_free()
	key_nodes.clear()
	coin_nodes.clear()
	meal_nodes.clear()
	hole_nodes.clear()
	house_nodes.clear()
	inside_idx = -1
	trap_nodes.clear()
	# 빛
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 1.0 if theme != "prison" else 0.8
	day_sun = sun.light_energy
	add_child(sun)
	var env := WorldEnvironment.new()
	e = Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = th.sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.85, 0.85, 0.9)
	e.ambient_light_energy = 0.75 if theme != "prison" else 0.6
	day_amb = e.ambient_light_energy
	night_k = 0.0
	night_on = false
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
	for i in lv.houses.size():
		_house(lv.houses[i], lv.house_kinds[i])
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
	cone_mat = cm
	add_child(cones)
	my_light = OmniLight3D.new()
	my_light.omni_range = 7.0
	my_light.light_energy = 0.0
	my_light.light_color = Color(1.0, 0.95, 0.8)
	add_child(my_light)


func _floor_mat() -> StandardMaterial3D:
	var img := Image.create(lv.w, lv.h, false, Image.FORMAT_RGB8)
	for y in lv.h:
		for x in lv.w:
			var col: Color = th.floor if (x + y) % 2 == 0 else th.floor2
			if lv.road.size() > 0 and lv.road[y * lv.w + x] == 1:
				col = Color("616161") if (x + y) % 2 == 0 else Color("5c5c5c")
			for hr in lv.houses:
				if Rect2i(hr.position + Vector2i(1, 1), hr.size - Vector2i(2, 2)).has_point(Vector2i(x, y)):
					col = Color("c8a27a") if (x + y) % 2 == 0 else Color("bd9670")
			img.set_pixel(x, y, col)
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
	var hgt := WALL_H if theme == "prison" else (0.8 if theme == "town" else 1.1)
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
	var k: int = lv.deco[c.y * lv.w + c.x]
	var r := (c.x * 7 + c.y * 13) % 4
	match k:
		Level.DK_DESK:
			M.part(n, M.box(1.3, 0.1, 0.9), Color("a1714f"), Vector3(0, 0.75, -0.2))
			M.part(n, M.box(1.1, 0.7, 0.7), Color("757575"), Vector3(0, 0.35, -0.2))
			M.part(n, M.box(0.6, 0.5, 0.08), Color("a1714f"), Vector3(0, 0.75, 0.75))
			M.part(n, M.box(0.6, 0.45, 0.5), Color("616161"), Vector3(0, 0.22, 0.5))
			M.part(n, M.box(0.35, 0.05, 0.25), Color("fafafa"), Vector3(0.25, 0.82, -0.2))
		Level.DK_BED:
			M.part(n, M.box(1.7, 0.35, 0.9), Color("546e7a"), Vector3(0, 0.3, 0))
			M.part(n, M.box(1.6, 0.14, 0.85), Color("eceff1"), Vector3(0, 0.54, 0))
		Level.DK_TABLE:
			M.part(n, M.box(1.4, 0.1, 1.0), Color("8d6e63"), Vector3(0, 0.75, 0))
			M.part(n, M.box(0.2, 0.7, 0.2), Color("5d4037"), Vector3(0, 0.35, 0))
			M.part(n, M.box(1.4, 0.08, 0.35), Color("8d6e63"), Vector3(0, 0.42, 0.75))
			M.part(n, M.box(1.4, 0.08, 0.35), Color("8d6e63"), Vector3(0, 0.42, -0.75))
		Level.DK_ROCK:
			M.part(n, M.ball(0.85), Color("9e9e9e") if r % 2 == 0 else Color("8d8d8d"), Vector3(0, 0.35, 0), Vector3(0, r * 40, 0), Vector3(1.0, 0.75, 0.85))
			M.part(n, M.ball(0.5), Color("bdbdbd"), Vector3(0.45, 0.25, 0.3))
		Level.DK_CAR:
			var cols := [Color("e53935"), Color("1e88e5"), Color("fdd835"), Color("fafafa")]
			var cc: Color = cols[r]
			M.part(n, M.box(1.0, 0.5, 1.8), cc, Vector3(0, 0.45, 0))
			M.part(n, M.box(0.9, 0.4, 1.0), Color("90caf9"), Vector3(0, 0.88, -0.1))
			for p in [Vector3(-0.5, 0.2, 0.6), Vector3(0.5, 0.2, 0.6), Vector3(-0.5, 0.2, -0.6), Vector3(0.5, 0.2, -0.6)]:
				M.part(n, M.cyl(0.2, 0.15), Color("212121"), p, Vector3(0, 0, 90))
		Level.DK_BENCH:
			M.part(n, M.box(1.4, 0.1, 0.5), Color("8d6e63"), Vector3(0, 0.45, 0))
			M.part(n, M.box(1.4, 0.4, 0.1), Color("8d6e63"), Vector3(0, 0.7, -0.25))
			M.part(n, M.box(0.1, 0.45, 0.4), Color("424242"), Vector3(-0.6, 0.22, 0))
			M.part(n, M.box(0.1, 0.45, 0.4), Color("424242"), Vector3(0.6, 0.22, 0))
		Level.DK_BUSH:
			M.part(n, M.ball(0.8), Color("2e7d32"), Vector3(0, 0.5, 0), Vector3.ZERO, Vector3(1.1, 0.8, 1.1))
			M.part(n, M.ball(0.5), Color("43a047"), Vector3(0.35, 0.75, 0.2))
		Level.DK_CRATE:
			M.part(n, M.box(1.3, 1.0, 1.3), Color("a1887f"), Vector3(0, 0.5, 0), Vector3(0, r * 20, 0))
			M.part(n, M.box(1.34, 0.12, 1.34), Color("6d4c41"), Vector3(0, 0.75, 0), Vector3(0, r * 20, 0))
		_:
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


## 들어갈 수 있는 집: 벽(칸마다) + 세모 지붕 + 문 + 창문. 안에 들어가면 지붕이 사라지고 벽이 낮아진다
var house_nodes: Array = []   # [안쪽 Rect2i, 지붕 Node3D, 벽 Node3D]
var inside_idx := -1


func _house(r: Rect2i, kind := "home") -> void:
	var n := Node3D.new()
	add_child(n)
	var sz := Vector2(r.size.x * D.S, r.size.y * D.S)
	var body := Color("fff3e0")
	var roof := Color("c62828")
	var hgt := 2.2
	match theme:
		"school":
			body = Color("d7ccc8"); roof = Color("1565c0")
		"prison":
			body = Color("90a4ae"); roof = Color("37474f")
		"zoo":
			body = Color("bc8f5a"); roof = Color("e0b54a")
		"town":
			var roofs := [Color("c62828"), Color("1565c0"), Color("2e7d32"), Color("6d4c41")]
			roof = roofs[(r.position.x + r.position.y) % roofs.size()]
	var walls := Node3D.new()
	n.add_child(walls)
	var door_c := Vector2i(r.position.x + r.size.x / 2, r.end.y - 1)
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var c := Vector2i(x, y)
			if lv.getc(c) != D.HOUSE:
				continue
			var p := Vector3((x + 0.5) * D.S, hgt * 0.5, (y + 0.5) * D.S)
			M.part(walls, M.box(D.S, hgt, D.S), body, p)
			# 앞쪽 벽에 창문
			if y == r.end.y - 1 and abs(x - door_c.x) == 1:
				M.part(walls, M.box(0.9, 0.7, 0.06), Color("90caf9"), Vector3(p.x, 1.3, (y + 1) * D.S + 0.01))
	# 문틀 + 열린 문짝
	var dp := Vector3((door_c.x + 0.5) * D.S, 0, (door_c.y + 1) * D.S)
	M.part(walls, M.box(D.S, 0.5, D.S), body, Vector3(dp.x, hgt - 0.25, dp.z - D.S * 0.5))
	M.part(walls, M.box(0.12, hgt - 0.5, 0.9), Color("6d4c41"), Vector3(dp.x - D.S * 0.5 + 0.1, (hgt - 0.5) * 0.5, dp.z + 0.4))
	# 안쪽 가구 (벽에 붙여서): 침대, 탁자, 깔개
	var ix := (r.position.x + 1) * D.S
	var iy := (r.position.y + 1) * D.S
	var iw := (r.size.x - 2) * D.S
	var ih := (r.size.y - 2) * D.S
	var is_lunch: bool = r == lv.lunch
	if is_lunch:
		# 급식실: 긴 식탁 + 의자 + 배식대
		var rows := int(max(1, floor((ih - 1.0) / 2.0)))
		for k in rows:
			var tz := iy + 1.6 + k * 2.0
			M.part(n, M.box(iw - 1.4, 0.08, 0.8), Color("ffcc80"), Vector3(ix + iw * 0.5, 0.72, tz))
			M.part(n, M.box(iw - 1.8, 0.68, 0.5), Color("a1887f"), Vector3(ix + iw * 0.5, 0.34, tz))
			M.part(n, M.box(iw - 1.6, 0.4, 0.3), Color("4fc3f7"), Vector3(ix + iw * 0.5, 0.2, tz - 0.65))
			M.part(n, M.box(iw - 1.6, 0.4, 0.3), Color("4fc3f7"), Vector3(ix + iw * 0.5, 0.2, tz + 0.65))
		M.part(n, M.box(iw - 0.4, 0.9, 0.6), Color("b0bec5"), Vector3(ix + iw * 0.5, 0.45, iy + 0.3))
		for k in 3:
			M.part(n, M.cyl(0.3, 0.35), Color("eceff1"), Vector3(ix + iw * (0.3 + 0.2 * k), 1.05, iy + 0.3))
	elif kind == "class":
		M.part(n, M.box(iw * 0.6, 1.0, 0.06), Color("2e7d32"), Vector3(ix + iw * 0.5, 1.2, iy + 0.04))  # 칠판
	else:
		M.part(n, M.box(iw * 0.5, 0.02, ih * 0.5), Color("e57373") if theme != "prison" else Color("78909c"), Vector3(ix + iw * 0.5, 0.02, iy + ih * 0.55))
	if not is_lunch and kind != "class":
		M.part(n, M.box(0.9, 0.35, 1.6), Color("8d6e63"), Vector3(ix + 0.5, 0.2, iy + 0.85))
		M.part(n, M.box(0.85, 0.12, 1.5), Color("fafafa"), Vector3(ix + 0.5, 0.42, iy + 0.85))
		M.part(n, M.box(0.85, 0.14, 0.4), Color("90caf9"), Vector3(ix + 0.5, 0.52, iy + 0.3))
	if iw >= 4.0 and not is_lunch and kind != "class":
		M.part(n, M.box(1.0, 0.08, 0.6), Color("a1714f"), Vector3(ix + iw - 0.6, 0.7, iy + 0.35))
		M.part(n, M.box(0.9, 0.66, 0.5), Color("795548"), Vector3(ix + iw - 0.6, 0.33, iy + 0.35))
		M.part(n, M.ball(0.15), Color("ffca28"), Vector3(ix + iw - 0.4, 0.88, iy + 0.35))
	var roof_n := Node3D.new()
	n.add_child(roof_n)
	var pr := PrismMesh.new()
	pr.size = Vector3(sz.x + 0.4, 1.3, sz.y + 0.4)
	var rp := Vector3(r.position.x * D.S + sz.x * 0.5, hgt + 0.65, r.position.y * D.S + sz.y * 0.5)
	M.part(roof_n, pr, roof, rp)
	if theme == "town":
		M.part(roof_n, M.box(0.4, 0.9, 0.4), Color("8d6e63"), rp + Vector3(sz.x * 0.25, 0.4, 0))  # 굴뚝
	var names := {"class": "교실", "bed": {"school": "기숙사 방", "prison": "감방"}.get(theme, "방"), "shed": "창고",
		"guard": "경비실", "animal": "동물 방", "home": "집"}
	var lab := Label3D.new()
	lab.text = th.lunch if is_lunch else names.get(kind, "방")
	if is_lunch:
		lab.modulate = Color("fff59d")
	lab.font = load("res://fonts/Jua-Regular.ttf")
	lab.font_size = 64
	lab.pixel_size = 0.006
	lab.outline_size = 12
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.position = rp + Vector3(0, 1.4, 0)
	roof_n.add_child(lab)
	house_nodes.append([Rect2i(r.position + Vector2i(1, 1), r.size - Vector2i(2, 2)), roof_n, walls])


## 내가 집 안에 있으면 그 집 지붕을 치워서 안이 보이게
func set_inside(c: Vector2i) -> void:
	var idx := -1
	for i in house_nodes.size():
		if house_nodes[i][0].has_point(c):
			idx = i
	if idx == inside_idx:
		return
	inside_idx = idx
	for i in house_nodes.size():
		var inside := i == idx
		house_nodes[i][1].visible = not inside
		house_nodes[i][2].scale.y = 0.3 if inside else 1.0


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


## 땅굴 구멍: 많이 팔수록 구멍이 커지고 흙더미가 쌓인다
func set_holes(list: Array) -> void:
	var seen := {}
	for hl in list:
		var id := int(hl[0])
		var pr: float = float(hl[3])
		seen[id] = true
		var n: Node3D = hole_nodes.get(id)
		if n == null:
			n = Node3D.new()
			var hole := M.part(n, M.cyl(0.5, 0.02), Color("1b120c"), Vector3(0, 0.03, 0))
			hole.name = "Hole"
			var rim := M.part(n, M.cyl(0.6, 0.015), Color("6d4c41"), Vector3(0, 0.02, 0))
			rim.name = "Rim"
			var pile := M.part(n, M.ball(0.45), Color("8d6e63"), Vector3(0.75, 0, -0.2), Vector3.ZERO, Vector3(1, 0.5, 1))
			pile.name = "Pile"
			n.position = Vector3(float(hl[1]), 0, float(hl[2]))
			add_child(n)
			hole_nodes[id] = n
		var k: float = 0.25 + pr * 0.85
		n.get_node("Hole").scale = Vector3(k, 1, k)
		n.get_node("Rim").scale = Vector3(k, 1, k)
		n.get_node("Pile").scale = Vector3(0.3 + pr, (0.3 + pr) * 0.55, 0.3 + pr)
	for id in hole_nodes.keys():
		if not seen.has(id):
			hole_nodes[id].queue_free()
			hole_nodes.erase(id)


## 점심시간 식판: 밥(흰 그릇) + 반찬
func set_meals(list: Array) -> void:
	var seen := {}
	for c in list:
		var id := int(c[0])
		seen[id] = true
		if not meal_nodes.has(id):
			var n := Node3D.new()
			M.part(n, M.box(0.7, 0.06, 0.5), Color("90a4ae"), Vector3.ZERO)
			M.part(n, M.cyl(0.14, 0.12), Color("fafafa"), Vector3(-0.17, 0.08, 0.08))
			M.part(n, M.ball(0.11), Color("fffde7"), Vector3(-0.17, 0.15, 0.08))
			M.part(n, M.cyl(0.14, 0.1), Color("ff7043"), Vector3(0.17, 0.07, 0.08))
			M.part(n, M.box(0.18, 0.06, 0.14), Color("66bb6a"), Vector3(-0.17, 0.06, -0.15))
			M.part(n, M.box(0.18, 0.06, 0.14), Color("ffca28"), Vector3(0.17, 0.06, -0.15))
			n.position = Vector3(float(c[1]), 0.8, float(c[2]))
			add_child(n)
			meal_nodes[id] = n
	for id in meal_nodes.keys():
		if not seen.has(id):
			meal_nodes[id].queue_free()
			meal_nodes.erase(id)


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


func set_night(on: bool) -> void:
	night_on = on


## 밤 조명: 해/주변광을 줄이고, 지키는 쪽 시야는 손전등처럼 밝게
func _update_night(delta: float) -> void:
	night_k = move_toward(night_k, 1.0 if night_on else 0.0, delta * 0.6)
	if sun == null:
		return
	sun.light_energy = lerp(day_sun, 0.05, night_k)
	e.ambient_light_energy = lerp(day_amb, 0.32, night_k)
	e.ambient_light_color = Color(0.85, 0.85, 0.9).lerp(Color(0.45, 0.5, 0.85), night_k)
	e.background_color = Color(th.sky).lerp(Color("0d1430"), night_k)
	cone_mat.albedo_color = Color(1.0, 0.9, 0.2, 0.28).lerp(Color(1.0, 0.97, 0.7, 0.42), night_k)
	my_light.light_energy = 1.4 * night_k


func _process(delta: float) -> void:
	t += delta
	_update_night(delta)
	for i in key_nodes:
		var k: Node3D = key_nodes[i]
		k.rotation.y = t * 2.0
		k.position.y = 0.9 + sin(t * 3.0 + i) * 0.12
	for id in coin_nodes:
		coin_nodes[id].rotation.y = t * 3.0
	for id in meal_nodes:
		meal_nodes[id].position.y = 0.8 + sin(t * 4.0 + id) * 0.05
	if door:
		var leaf: Node3D = door.get_node("Leaf")
		var want := -1.9 if door_open else 0.0
		leaf.rotation.y = lerp(leaf.rotation.y, want, min(1.0, delta * 3.0))
