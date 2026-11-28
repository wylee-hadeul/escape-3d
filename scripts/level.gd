extends RefCounted
## 미로 맵 데이터 (같은 시드면 누구에게나 똑같은 맵). 길찾기(BFS)와 시야(직선 검사).

const D = preload("res://scripts/data.gd")

var w := 0
var h := 0
var g := PackedByteArray()
var theme := "school"
var exit_cell := Vector2i.ZERO
var esc_spawn := Vector2i.ZERO
var grd_spawns: Array = []
var keys: Array = []          # Vector2i
var houses: Array = []        # Rect2i (집/창고/경비실/동물 집)
var rooms: Array = []         # Rect2i (교실/감방/우리 안쪽)
var lunch := Rect2i()         # 점심시간에 밥이 나오는 집 (급식실/식당/매점/분식집)
var used: Array = []
var road := PackedByteArray()  # 마을: 1이면 찻길
var deco := PackedByteArray()  # PROP 모양 (DK_*)
var safe := PackedByteArray()  # 1이면 집 안 (안 잡힘)
var house_kinds: Array = []    # 집 종류: lunch/class/bed/shed/guard/animal/home
var esc_spawns: Array = []     # 도망자 시작 자리 (흩어짐)
var patrol: Array = []         # 밤 순찰길 (집 문 앞)

const DK_TREE := 1
const DK_DESK := 2
const DK_BED := 3
const DK_TABLE := 4
const DK_ROCK := 5
const DK_CAR := 6
const DK_BENCH := 7
const DK_BUSH := 8
const DK_CRATE := 9
var rng := RandomNumberGenerator.new()


func generate(th: String, seed_v: int, size_lv: int) -> void:
	theme = th
	rng.seed = seed_v
	# 넓게 트인 벌판 맵 (건물/나무/바위가 띄엄띄엄)
	w = 45 + 2 * min(size_lv, 4)
	h = 31 + 2 * (min(size_lv, 4) / 2)
	g = PackedByteArray()
	g.resize(w * h)
	g.fill(D.FLOOR)
	deco = PackedByteArray()
	deco.resize(w * h)
	for y in h:
		for x in w:
			if x == 0 or y == 0 or x == w - 1 or y == h - 1:
				g[y * w + x] = D.WALL
	houses.clear()
	house_kinds.clear()
	rooms.clear()
	lunch = Rect2i()
	road = PackedByteArray()
	road.resize(w * h)
	used.clear()
	exit_cell = Vector2i(rng.randi_range(4, w - 5), 0)
	used.append(Rect2i(exit_cell.x - 2, 0, 5, 4))  # 출구 앞은 비운다
	match theme:
		"school": _gen_school()
		"prison": _gen_prison()
		"town": _gen_town()
		_: _gen_zoo()
	_scatter()
	setc(exit_cell, D.EXIT)
	for k in range(1, 3):
		setc(exit_cell + Vector2i(0, k), D.FLOOR)
	esc_spawn = Vector2i(w / 2, h - 3)
	_repair()
	if lunch.size.x == 0 and not houses.is_empty():
		var li := rng.randi() % houses.size()
		lunch = houses[li]
		house_kinds[li] = "lunch"
	# 집 안 = 안전한 곳
	safe = PackedByteArray()
	safe.resize(w * h)
	for r in houses:
		for y in range(r.position.y + 1, r.end.y - 1):
			for x in range(r.position.x + 1, r.end.x - 1):
				safe[y * w + x] = 1
	# 도망자 시작: 각자 자기 방에서, 맵 여기저기 흩어져서
	var de := bfs(exit_cell + Vector2i(0, 1), true)
	var maxd := 0
	for i in w * h:
		maxd = max(maxd, de[i])
	esc_spawns.clear()
	var beds: Array = []
	for i in houses.size():
		if house_kinds[i] in ["bed", "animal", "home"]:
			beds.append(houses[i])
	beds.sort_custom(func(p, q): return de[p.get_center().y * w + p.get_center().x] > de[q.get_center().y * w + q.get_center().x])
	for r in beds:
		var c := _free_in(r.grow(-1))
		if c.x >= 0 and de[c.y * w + c.x] > maxd * 0.3 and esc_spawns.size() < 6:
			esc_spawns.append(c)
	var pool: Array = []
	for i in w * h:
		if g[i] == D.FLOOR and de[i] > maxd * 0.45:
			pool.append(Vector2i(i % w, i / w))
	esc_spawns.append_array(_spread(pool, 8 - esc_spawns.size(), esc_spawns))
	if esc_spawns.is_empty():
		esc_spawns.append(Vector2i(w / 2, h - 3))
	esc_spawn = esc_spawns[0]
	var ds := bfs_multi(esc_spawns)
	# 열쇠 3개
	keys.clear()
	for k in 3:
		var bc := Vector2i(-1, -1)
		var bv := -1.0
		for tries in 160:
			var c := Vector2i(rng.randi_range(1, w - 2), rng.randi_range(1, h - 2))
			var i := c.y * w + c.x
			if g[i] != D.FLOOR or ds[i] < 8 or de[i] < 6 or safe[i] == 1:
				continue
			# 모든 도망자에게서 멀리
			var v: float = ds[i] * 1.5 + min(de[i], 14) * 0.3 + rng.randf() * 4.0
			for o in keys:
				v = min(v, float(abs(o.x - c.x) + abs(o.y - c.y)) * 1.2)
			if v > bv:
				bv = v
				bc = c
		if bc.x >= 0:
			keys.append(bc)
	# 지키는 쪽 시작: 도망자들과 떨어진 곳에 흩어져서
	var cand: Array = []
	for i in w * h:
		if g[i] == D.FLOOR and ds[i] >= 9 and safe[i] == 0:
			cand.append(Vector2i(i % w, i / w))
	grd_spawns.clear()
	for k in keys:
		var best_c := Vector2i(-1, -1)
		var bd := 1e9
		for c in cand:
			var d: float = Vector2(c - k).length()
			if d >= 3.0 and d < bd:
				bd = d
				best_c = c
		if best_c.x >= 0:
			grd_spawns.append(best_c)
	grd_spawns.append_array(_spread(cand, 6 - grd_spawns.size(), grd_spawns + esc_spawns))
	if grd_spawns.is_empty():
		grd_spawns.append(exit_cell + Vector2i(0, 2))
	# 밤 순찰길: 집 문 앞
	patrol.clear()
	for r in houses:
		var out := Vector2i(r.position.x + r.size.x / 2, r.end.y)
		if getc(out) == D.FLOOR:
			patrol.append(out)
	patrol.shuffle()


## 이미 고른 곳들과 최대한 멀리 떨어진 칸을 n개 고른다
func _spread(pool: Array, n: int, have: Array) -> Array:
	var out: Array = []
	if pool.is_empty():
		return out
	var chosen: Array = have.duplicate()
	for k in n:
		var best := Vector2i(-1, -1)
		var bv := -1.0
		for tries in 220:
			var c: Vector2i = pool[rng.randi() % pool.size()]
			var v := 1e9
			for o in chosen:
				v = min(v, Vector2(c - o).length())
			if chosen.is_empty():
				v = rng.randf()
			if v > bv:
				bv = v
				best = c
		if best.x >= 0:
			out.append(best)
			chosen.append(best)
	return out


func _free_in(r: Rect2i) -> Vector2i:
	var c := r.get_center()
	if getc(c) == D.FLOOR:
		return c
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if getc(Vector2i(x, y)) == D.FLOOR:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func is_safe(c: Vector2i) -> bool:
	return inside(c) and safe.size() > 0 and safe[c.y * w + c.x] == 1


func bfs_multi(froms: Array) -> PackedInt32Array:
	var dist := PackedInt32Array()
	dist.resize(w * h)
	dist.fill(-1)
	var q: Array = []
	for f in froms:
		if walkable(f):
			dist[f.y * w + f.x] = 0
			q.append(f)
	var qi := 0
	while qi < q.size():
		var c: Vector2i = q[qi]
		qi += 1
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if not inside(n) or dist[n.y * w + n.x] >= 0 or not walkable(n):
				continue
			dist[n.y * w + n.x] = dist[c.y * w + c.x] + 1
			q.append(n)
	return dist


# ------------------------------------------------------------------ 테마별 배치

func _rect_line(r: Rect2i, v: int) -> void:
	for x in range(r.position.x, r.end.x):
		setc(Vector2i(x, r.position.y), v)
		setc(Vector2i(x, r.end.y - 1), v)
	for y in range(r.position.y, r.end.y):
		setc(Vector2i(r.position.x, y), v)
		setc(Vector2i(r.end.x - 1, y), v)


func _fill(r: Rect2i, v: int) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			setc(Vector2i(x, y), v)


func _prop(c: Vector2i, kind: int) -> void:
	if getc(c) != D.FLOOR:
		return
	setc(c, D.PROP)
	deco[c.y * w + c.x] = kind


## 들어갈 수 있는 집: 테두리는 벽, 안은 바닥, 아래쪽(카메라 쪽) 가운데에 문
func _house(r: Rect2i, kind := "home") -> void:
	_fill(r, D.FLOOR)
	_rect_line(r, D.HOUSE)
	var door := Vector2i(r.position.x + r.size.x / 2, r.end.y - 1)
	setc(door, D.FLOOR)
	var out := door + Vector2i(0, 1)
	if out.y < h - 1 and getc(out) != D.FLOOR:
		setc(out, D.FLOOR)
	houses.append(r)
	house_kinds.append(kind)
	rooms.append(Rect2i(r.position + Vector2i(1, 1), r.size - Vector2i(2, 2)))
	if kind == "lunch":
		lunch = r
	elif kind == "class":
		# 교실: 책상 두 줄 (문 앞 길은 비운다)
		var inr := r.grow(-1)
		for yy in range(inr.position.y, min(inr.end.y - 1, inr.position.y + 2)):
			for xx in range(inr.position.x + 1, inr.end.x - 1, 2):
				_prop(Vector2i(xx, yy), DK_DESK)


## 빈 자리 찾기 (다른 건물과 gap칸 이상 떨어지게)
func _spot(sz: Vector2i, gap := 2) -> Rect2i:
	for tries in 120:
		var r := Rect2i(rng.randi_range(2, w - 2 - sz.x), rng.randi_range(2, h - 2 - sz.y), sz.x, sz.y)
		var ok := true
		for u in used:
			if u.grow(gap).intersects(r):
				ok = false
				break
		if ok:
			used.append(r)
			return r
	return Rect2i()


func _add_house(sz: Vector2i, kind: String) -> void:
	var r := _spot(sz, 2)
	if r.size.x > 0:
		_house(r, kind)


## 울타리(쇠창살) 칸막이 마당: 문 gates개
func _yard(sz: Vector2i, gates: int, inner_props: int, kind: int) -> Rect2i:
	var r := _spot(sz, 2)
	if r.size.x == 0:
		return r
	_rect_line(r, D.BARS)
	for k in gates:
		var side := rng.randi() % 4
		var gc := Vector2i(rng.randi_range(r.position.x + 1, r.end.x - 2), r.position.y if side == 0 else r.end.y - 1)
		if side >= 2:
			gc = Vector2i(r.position.x if side == 2 else r.end.x - 1, rng.randi_range(r.position.y + 1, r.end.y - 2))
		setc(gc, D.FLOOR)
	for k in inner_props:
		_prop(Vector2i(rng.randi_range(r.position.x + 2, r.end.x - 3), rng.randi_range(r.position.y + 2, r.end.y - 3)), kind)
	return r


## 벌판에 흩어진 나무/바위/덤불/짧은 벽 (숨을 곳)
func _scatter() -> void:
	var kinds: Array = {"school": [DK_TREE, DK_TREE, DK_BENCH, DK_ROCK], "prison": [DK_ROCK, DK_CRATE, DK_CRATE, DK_TREE],
		"zoo": [DK_TREE, DK_TREE, DK_BUSH, DK_ROCK], "town": [DK_TREE, DK_BUSH, DK_BENCH, DK_ROCK]}[theme]
	var n := w * h / 26
	for i in n:
		var c := Vector2i(rng.randi_range(2, w - 3), rng.randi_range(3, h - 3))
		if _near_used(c, 1):
			continue
		_prop(c, kinds[rng.randi() % kinds.size()])
		# 가끔 무더기
		if rng.randf() < 0.3:
			_prop(c + Vector2i(rng.randi_range(-1, 1), rng.randi_range(-1, 1)), kinds[rng.randi() % kinds.size()])
	# 짧은 벽 (엄폐물)
	var wall_kind := D.WALL
	for i in w * h / 160:
		var c := Vector2i(rng.randi_range(3, w - 6), rng.randi_range(4, h - 5))
		var hor := rng.randf() < 0.5
		var len := rng.randi_range(2, 4)
		var ok := true
		for k in len:
			var cc := c + (Vector2i(k, 0) if hor else Vector2i(0, k))
			if _near_used(cc, 1) or getc(cc) != D.FLOOR:
				ok = false
		if ok:
			for k in len:
				setc(c + (Vector2i(k, 0) if hor else Vector2i(0, k)), wall_kind)


func _near_used(c: Vector2i, gap: int) -> bool:
	for u in used:
		if u.grow(gap).has_point(c):
			return true
	return false


func _gen_school() -> void:
	_add_house(Vector2i(7, 5), "lunch")
	for i in 3:
		_add_house(Vector2i(7, 5), "class")
	for i in 5:
		_add_house(Vector2i(5, 4), "bed")
	_add_house(Vector2i(4, 4), "shed")
	# 화단/울타리 몇 개
	for i in 2:
		_yard(Vector2i(6, 5), 2, 2, DK_TREE)


func _gen_prison() -> void:
	_add_house(Vector2i(6, 5), "lunch")
	_add_house(Vector2i(5, 4), "guard")
	for i in 6:
		_add_house(Vector2i(4, 4), "bed")
	# 철조망 운동장
	for i in 2:
		_yard(Vector2i(rng.randi_range(7, 9), rng.randi_range(6, 7)), 3, 3, DK_TABLE)


func _gen_zoo() -> void:
	_add_house(Vector2i(5, 4), "lunch")
	# 우리(울타리) 안에 동물 방
	for i in 6:
		var r := _yard(Vector2i(rng.randi_range(8, 9), rng.randi_range(6, 7)), rng.randi_range(1, 2), 0, DK_TREE)
		if r.size.x == 0:
			continue
		var inner := r.grow(-1)
		rooms.append(inner)
		var hr := Rect2i(inner.position.x if rng.randf() < 0.5 else inner.end.x - 4, inner.position.y, 4, 3)
		_house(hr, "animal")
		_prop(Vector2i(rng.randi_range(inner.position.x, inner.end.x - 1), inner.end.y - 1), DK_TREE)


## 그냥 마을: 넓은 동네에 찻길 두 개, 집들, 분식집, 길가의 차
func _gen_town() -> void:
	var rx := rng.randi_range(w / 3, w * 2 / 3)
	var ry := rng.randi_range(h / 3, h * 2 / 3)
	for yy in range(1, h - 1):
		for k in 2:
			road[yy * w + rx + k] = 1
	for xx in range(1, w - 1):
		for k in 2:
			road[(ry + k) * w + xx] = 1
	used.append(Rect2i(rx, 1, 2, h - 2))
	used.append(Rect2i(1, ry, w - 2, 2))
	exit_cell = Vector2i(rx, 0)
	_add_house(Vector2i(6, 4), "lunch")
	for i in 8:
		var r := _spot(Vector2i(rng.randi_range(4, 6), rng.randi_range(4, 5)), 2)
		if r.size.x == 0:
			continue
		_house(r, "home")
		# 마당 울타리 (집 앞 일부)
		var fy := r.end.y + 1
		for xx in range(r.position.x - 1, r.end.x + 1):
			if rng.randf() < 0.5 and xx != r.position.x + r.size.x / 2 and getc(Vector2i(xx, fy)) == D.FLOOR and road[fy * w + xx] == 0:
				setc(Vector2i(xx, fy), D.BARS)
	# 길가에 세워 둔 차
	for k in 6:
		var c := Vector2i(rx + rng.randi() % 2, rng.randi_range(4, h - 3)) if k % 2 == 0 else Vector2i(rng.randi_range(2, w - 3), ry + rng.randi() % 2)
		if getc(c) == D.FLOOR and abs(c.y - ry) + abs(c.x - rx) > 3:
			_prop(c, DK_CAR)


## 못 가는 곳이 없게: 갈 수 있는 곳과 못 가는 곳 사이의 벽/물건을 하나씩 연다
func _repair() -> void:
	for it in 200:
		var dist := bfs(esc_spawn, true)
		var below := exit_cell + Vector2i(0, 1)
		var lonely := dist[below.y * w + below.x] < 0
		if not lonely:
			for i in w * h:
				if g[i] == D.FLOOR and dist[i] < 0:
					lonely = true
					break
		if not lonely:
			return
		var opened := false
		for y in range(1, h - 1):
			for x in range(1, w - 1):
				var c := Vector2i(x, y)
				var v := getc(c)
				if v != D.WALL and v != D.BARS and v != D.PROP:
					continue
				var reach := false
				var other := false
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var n: Vector2i = c + d
					if getc(n) != D.FLOOR and getc(n) != D.EXIT:
						continue
					if dist[n.y * w + n.x] >= 0:
						reach = true
					else:
						other = true
				if reach and other:
					setc(c, D.FLOOR)
					opened = true
					break
			if opened:
				break
		if not opened:
			return


func _connected() -> bool:
	var dist := bfs(esc_spawn, true)
	for i in w * h:
		if g[i] == D.FLOOR and dist[i] < 0:
			return false
	return dist[(exit_cell.y + 1) * w + exit_cell.x] >= 0


func getc(c: Vector2i) -> int:
	if c.x < 0 or c.y < 0 or c.x >= w or c.y >= h:
		return D.WALL
	return g[c.y * w + c.x]


func setc(c: Vector2i, v: int) -> void:
	if c.x >= 0 and c.y >= 0 and c.x < w and c.y < h:
		g[c.y * w + c.x] = v


func walkable(c: Vector2i, exit_open := false) -> bool:
	var v := getc(c)
	return v == D.FLOOR or (v == D.EXIT and exit_open)


func see_through(c: Vector2i) -> bool:
	var v := getc(c)
	return v == D.FLOOR or v == D.BARS or v == D.PROP or v == D.EXIT


func breakable(c: Vector2i) -> bool:
	if c.x <= 0 or c.y <= 0 or c.x >= w - 1 or c.y >= h - 1:
		return false
	var v := getc(c)
	return v == D.WALL or v == D.BARS or v == D.PROP or v == D.BUILT


## 모든 칸까지의 걸음 수 (못 가면 -1)
func bfs(from: Vector2i, exit_open := false) -> PackedInt32Array:
	var dist := PackedInt32Array()
	dist.resize(w * h)
	dist.fill(-1)
	if not walkable(from, exit_open) and getc(from) != D.EXIT:
		return dist
	dist[from.y * w + from.x] = 0
	var q: Array = [from]
	var qi := 0
	while qi < q.size():
		var c: Vector2i = q[qi]
		qi += 1
		var dc := dist[c.y * w + c.x]
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if n.x < 0 or n.y < 0 or n.x >= w or n.y >= h:
				continue
			var ni := n.y * w + n.x
			if dist[ni] >= 0 or not walkable(n, exit_open):
				continue
			dist[ni] = dc + 1
			q.append(n)
	return dist


## to까지 가는 다음 칸 (to에서 거꾸로 BFS한 거리표를 쓴다)
func next_step(from: Vector2i, dist_to: PackedInt32Array) -> Vector2i:
	var best := from
	var bv: int = dist_to[from.y * w + from.x] if inside(from) else -1
	if bv < 0:
		bv = 1 << 30
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var n: Vector2i = from + d
		if not inside(n):
			continue
		var v := dist_to[n.y * w + n.x]
		if v >= 0 and v < bv:
			bv = v
			best = n
	return best


func inside(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < w and c.y < h


static func cell_of(p: Vector2) -> Vector2i:
	return Vector2i(int(floor(p.x / D.S)), int(floor(p.y / D.S)))


static func center(c: Vector2i) -> Vector2:
	return Vector2((c.x + 0.5) * D.S, (c.y + 0.5) * D.S)


## a에서 b까지 막힌 벽이 없는지 (평면 좌표, m)
func los(a: Vector2, b: Vector2) -> bool:
	var dvec := b - a
	var n := int(dvec.length() / (D.S * 0.25)) + 1
	for i in range(1, n):
		var p := a + dvec * (float(i) / n)
		if not see_through(cell_of(p)):
			return false
	return true


## 원(반지름 r)이 벽에 겹치지 않게 이동
func move(p: Vector2, v: Vector2, r: float, exit_open: bool) -> Vector2:
	var np := Vector2(p.x + v.x, p.y)
	if _hits(np, r, exit_open):
		np.x = p.x
	np.y += v.y
	if _hits(np, r, exit_open):
		np.y = p.y
	return np


func _hits(p: Vector2, r: float, exit_open: bool) -> bool:
	var c0 := cell_of(p - Vector2(r, r))
	var c1 := cell_of(p + Vector2(r, r))
	for y in range(c0.y, c1.y + 1):
		for x in range(c0.x, c1.x + 1):
			var c := Vector2i(x, y)
			if walkable(c, exit_open):
				continue
			var rect := Rect2(x * D.S, y * D.S, D.S, D.S)
			var q := Vector2(clamp(p.x, rect.position.x, rect.end.x), clamp(p.y, rect.position.y, rect.end.y))
			if q.distance_squared_to(p) < r * r:
				return true
	return false
