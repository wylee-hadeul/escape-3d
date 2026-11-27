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
var rng := RandomNumberGenerator.new()


func generate(th: String, seed_v: int, size_lv: int) -> void:
	theme = th
	rng.seed = seed_v
	var cw: int = 7 + min(size_lv, 6)
	var ch: int = 5 + min(size_lv, 5) / 2
	w = cw * 2 + 1
	h = ch * 2 + 1
	g = PackedByteArray()
	g.resize(w * h)
	g.fill(D.WALL)
	# 미로 (구멍 파기)
	var stack: Array = [Vector2i(1, 1)]
	setc(Vector2i(1, 1), D.FLOOR)
	while not stack.is_empty():
		var c: Vector2i = stack[-1]
		var opts: Array = []
		for d in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2)]:
			var n: Vector2i = c + d
			if n.x > 0 and n.y > 0 and n.x < w - 1 and n.y < h - 1 and getc(n) == D.WALL:
				opts.append(d)
		if opts.is_empty():
			stack.pop_back()
			continue
		var dd: Vector2i = opts[rng.randi() % opts.size()]
		setc(c + dd / 2, D.FLOOR)
		setc(c + dd, D.FLOOR)
		stack.append(c + dd)
	# 고리(돌아가는 길)를 많이 만들어 숨바꼭질이 되게
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			var c := Vector2i(x, y)
			if getc(c) != D.WALL:
				continue
			var hor := getc(c + Vector2i(-1, 0)) == D.FLOOR and getc(c + Vector2i(1, 0)) == D.FLOOR
			var ver := getc(c + Vector2i(0, -1)) == D.FLOOR and getc(c + Vector2i(0, 1)) == D.FLOOR
			if (hor or ver) and rng.randf() < 0.22:
				setc(c, D.FLOOR)
	# 넓은 방 몇 개
	for i in 3 + size_lv / 2:
		var rx := 1 + rng.randi_range(0, (w - 6) / 2) * 2
		var ry := 1 + rng.randi_range(0, (h - 6) / 2) * 2
		for y in range(ry, min(ry + 3, h - 1)):
			for x in range(rx, min(rx + 4, w - 1)):
				setc(Vector2i(x, y), D.FLOOR)
	# 출구 (위쪽 벽)
	exit_cell = Vector2i(1 + rng.randi_range(0, (w - 3) / 2) * 2, 0)
	setc(exit_cell, D.EXIT)
	# 도망자 시작: 출구에서 가장 먼 곳
	var dist := bfs(exit_cell + Vector2i(0, 1), true)
	var best := -1
	for i in w * h:
		if dist[i] > best:
			best = dist[i]
			esc_spawn = Vector2i(i % w, i / w)
	# 테마 장식 (길은 막지 않는다)
	_decorate()
	# 열쇠 3개: 시작점과 출구에서 떨어진 곳, 서로 떨어지게
	var ds := bfs(esc_spawn, true)
	var de := bfs(exit_cell + Vector2i(0, 1), true)
	keys.clear()
	for k in 3:
		var bc := Vector2i(-1, -1)
		var bv := -1.0
		for tries in 80:
			var c := Vector2i(rng.randi_range(1, w - 2), rng.randi_range(1, h - 2))
			var i := c.y * w + c.x
			if g[i] != D.FLOOR or ds[i] < 4:
				continue
			var v: float = min(ds[i], de[i]) + rng.randf() * 4.0
			for o in keys:
				v = min(v, float(abs(o.x - c.x) + abs(o.y - c.y)) * 1.2)
			if v > bv:
				bv = v
				bc = c
		if bc.x >= 0:
			keys.append(bc)
	# 지키는 쪽 시작: 출구 근처 + 중간
	grd_spawns.clear()
	var cand: Array = []
	for i in w * h:
		if g[i] == D.FLOOR and ds[i] >= 9:
			cand.append(Vector2i(i % w, i / w))
	cand.sort_custom(func(a, b): return de[a.y * w + a.x] < de[b.y * w + b.x])
	for i in 6:
		if cand.is_empty():
			break
		var idx: int = min(cand.size() - 1, i * cand.size() / 6)
		grd_spawns.append(cand[idx])


func _decorate() -> void:
	var tries := w * h / 10
	for i in tries:
		var c := Vector2i(rng.randi_range(1, w - 2), rng.randi_range(1, h - 2))
		var cur := getc(c)
		if theme == "prison" or theme == "zoo":
			# 벽 일부를 쇠창살/울타리로 (너머가 보임)
			if cur == D.WALL and rng.randf() < 0.6:
				var hor := getc(c + Vector2i(-1, 0)) == D.WALL and getc(c + Vector2i(1, 0)) == D.WALL
				var ver := getc(c + Vector2i(0, -1)) == D.WALL and getc(c + Vector2i(0, 1)) == D.WALL
				if hor != ver:
					setc(c, D.BARS)
		if cur == D.FLOOR and c != esc_spawn and rng.randf() < 0.45:
			# 책상/나무: 막다른 곳을 만들지 않게 연결이 유지될 때만
			var free := 0
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if getc(c + d) == D.FLOOR:
					free += 1
			if free < 3:
				continue
			setc(c, D.PROP)
			if not _connected():
				setc(c, D.FLOOR)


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
