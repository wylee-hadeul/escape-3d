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
var used: Array = []
var road := PackedByteArray()  # 마을: 1이면 찻길
var rng := RandomNumberGenerator.new()


func generate(th: String, seed_v: int, size_lv: int) -> void:
	theme = th
	rng.seed = seed_v
	w = 31 + 2 * min(size_lv, 4)
	h = 21 + 2 * (min(size_lv, 4) / 2)
	g = PackedByteArray()
	g.resize(w * h)
	g.fill(D.FLOOR)
	for y in h:
		for x in w:
			if x == 0 or y == 0 or x == w - 1 or y == h - 1:
				g[y * w + x] = D.WALL
	houses.clear()
	rooms.clear()
	road = PackedByteArray()
	road.resize(w * h)
	used.clear()
	match theme:
		"school": _gen_school()
		"prison": _gen_prison()
		"town": _gen_town()
		_: _gen_zoo()
	# 출구 (위쪽 벽) 바로 아래는 비운다
	if exit_cell.x <= 0:
		exit_cell = Vector2i(rng.randi_range(3, w - 4), 0)
	setc(exit_cell, D.EXIT)
	if getc(exit_cell + Vector2i(0, 1)) != D.FLOOR:
		setc(exit_cell + Vector2i(0, 1), D.FLOOR)
	# 도망자 시작: 출구에서 가장 먼 방 안 (없으면 가장 먼 칸)
	var de0 := bfs(exit_cell + Vector2i(0, 1), true)
	var best := -1
	for r in rooms:
		var c: Vector2i = r.get_center()
		if getc(c) != D.FLOOR:
			continue
		var d: int = abs(c.x - exit_cell.x) + abs(c.y - exit_cell.y)
		if d > best:
			best = d
			esc_spawn = c
	if best < 0:
		for i in w * h:
			if de0[i] > best:
				best = de0[i]
				esc_spawn = Vector2i(i % w, i / w)
	_repair()
	# 열쇠 3개
	var ds := bfs(esc_spawn, true)
	var de := bfs(exit_cell + Vector2i(0, 1), true)
	keys.clear()
	for k in 3:
		var bc := Vector2i(-1, -1)
		var bv := -1.0
		for tries in 120:
			var c := Vector2i(rng.randi_range(1, w - 2), rng.randi_range(1, h - 2))
			var i := c.y * w + c.x
			if g[i] != D.FLOOR or ds[i] < 5 or de[i] < 0:
				continue
			var v: float = min(ds[i], de[i]) + rng.randf() * 5.0
			for o in keys:
				v = min(v, float(abs(o.x - c.x) + abs(o.y - c.y)) * 1.2)
			if v > bv:
				bv = v
				bc = c
		if bc.x >= 0:
			keys.append(bc)
	# 지키는 쪽 시작
	grd_spawns.clear()
	var cand: Array = []
	for i in w * h:
		if g[i] == D.FLOOR and ds[i] >= 10:
			cand.append(Vector2i(i % w, i / w))
	cand.sort_custom(func(a, b): return de[a.y * w + a.x] < de[b.y * w + b.x])
	for i in 6:
		if cand.is_empty():
			break
		var idx: int = min(cand.size() - 1, i * cand.size() / 6)
		grd_spawns.append(cand[idx])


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


## 들어갈 수 있는 집: 테두리는 벽, 안은 바닥, 아래쪽(카메라 쪽) 가운데에 문
func _house(r: Rect2i) -> void:
	_fill(r, D.FLOOR)
	_rect_line(r, D.HOUSE)
	var door := Vector2i(r.position.x + r.size.x / 2, r.end.y - 1)
	setc(door, D.FLOOR)
	var out := door + Vector2i(0, 1)
	if out.y < h - 1 and getc(out) != D.FLOOR:
		setc(out, D.FLOOR)
	houses.append(r)
	rooms.append(Rect2i(r.position + Vector2i(1, 1), r.size - Vector2i(2, 2)))


func _free(r: Rect2i) -> bool:
	if r.position.x < 1 or r.position.y < 1 or r.end.x > w - 1 or r.end.y > h - 1:
		return false
	for u in used:
		if u.grow(1).intersects(r):
			return false
	return true


func _gen_school() -> void:
	var cx := w / 2
	var cy := h / 2
	exit_cell = Vector2i(cx, 0)
	# 복도: 가로 2칸, 세로 2칸
	var quads := [Rect2i(1, 1, cx - 1, cy - 1), Rect2i(cx + 2, 1, w - 3 - cx, cy - 1),
		Rect2i(1, cy + 2, cx - 1, h - 3 - cy), Rect2i(cx + 2, cy + 2, w - 3 - cx, h - 3 - cy)]
	var yard := rng.randi_range(2, 3)  # 아래쪽 하나는 운동장
	for qi in 4:
		var q: Rect2i = quads[qi]
		if qi == yard:
			# 운동장: 창고(집) + 나무 + 벤치
			var hw := 5
			var hr := Rect2i(q.position.x + 1 if qi == 2 else q.end.x - hw - 1, q.end.y - 5, hw, 4)
			_house(hr)
			for i in 6:
				var c := Vector2i(rng.randi_range(q.position.x, q.end.x - 1), rng.randi_range(q.position.y, q.end.y - 1))
				if getc(c) == D.FLOOR and not hr.grow(1).has_point(c):
					setc(c, D.PROP)
			rooms.append(q)
			continue
		var top := qi < 2
		# 복도 쪽 벽
		var wall_y := q.end.y - 1 if top else q.position.y
		for x in range(q.position.x, q.end.x):
			setc(Vector2i(x, wall_y), D.WALL)
		var ry0 := q.position.y if top else q.position.y + 1
		var ry1 := q.end.y - 2 if top else q.end.y - 1   # 포함
		# 교실 나누기
		var x := q.position.x
		while x < q.end.x:
			var rw := rng.randi_range(5, 7)
			if q.end.x - (x + rw) < 5:
				rw = q.end.x - x
			var rx1: int = x + rw - 1
			if rx1 < q.end.x - 1:
				for y in range(ry0, ry1 + 1):
					setc(Vector2i(rx1, y), D.WALL)
			var inner := Rect2i(x, ry0, (rx1 if rx1 < q.end.x - 1 else q.end.x) - x, ry1 - ry0 + 1)
			rooms.append(inner)
			# 문 (복도 쪽 1~2개)
			var dx := rng.randi_range(inner.position.x, inner.end.x - 1)
			setc(Vector2i(dx, wall_y), D.FLOOR)
			if inner.size.x >= 5 and rng.randf() < 0.5:
				var dx2: int = inner.end.x - 1 if dx < inner.get_center().x else inner.position.x
				setc(Vector2i(dx2, wall_y), D.FLOOR)
			# 책상 줄 (문 앞은 비운다)
			for yy in range(inner.position.y, inner.end.y):
				for xx in range(inner.position.x, inner.end.x):
					var rel := Vector2i(xx - inner.position.x, yy - inner.position.y)
					if rel.x % 2 == 1 and rel.y % 2 == (0 if top else 1) and xx < inner.end.x - 1 and abs(yy - wall_y) > 1:
						setc(Vector2i(xx, yy), D.PROP)
			# 옆 교실로 가는 뒷문
			if rx1 < q.end.x - 1 and rng.randf() < 0.45:
				setc(Vector2i(rx1, ry0 + (0 if top else ry1 - ry0)), D.FLOOR)
			x = rx1 + 1


func _gen_prison() -> void:
	# 위/아래 줄: 감방 (안쪽 3칸 + 칸막이), 앞쪽은 쇠창살 + 문
	for top in [true, false]:
		var y0: int = 1 if top else h - 5
		var bars_y: int = 4 if top else h - 5
		var x := 1
		while x + 4 <= w - 1:
			var cell := Rect2i(x, (1 if top else h - 4), 3, 3)
			for y in range(cell.position.y, cell.end.y):
				setc(Vector2i(x + 3, y), D.WALL)
			for xx in range(x, x + 4):
				setc(Vector2i(xx, bars_y), D.BARS)
			setc(Vector2i(x + 3, bars_y), D.WALL)
			setc(Vector2i(x + rng.randi_range(0, 2), bars_y), D.FLOOR)  # 감방 문
			setc(Vector2i(x + rng.randi_range(0, 2), cell.position.y if top else cell.end.y - 1), D.PROP)  # 침대
			rooms.append(cell)
			x += 4
		if y0 < 0:
			pass
	var mid := Rect2i(1, 5, w - 2, h - 10)
	# 경비실(집)
	var hr := Rect2i(rng.randi_range(3, w / 2 - 7), mid.position.y + rng.randi_range(1, max(1, mid.size.y - 5)), 5, 4)
	_house(hr)
	used.append(hr)
	# 운동장 울타리 (오른쪽)
	var yr := Rect2i(w / 2 + rng.randi_range(1, 3), mid.position.y + 2, rng.randi_range(8, 10), mid.size.y - 4)
	if yr.end.x > w - 3:
		yr.size.x = w - 3 - yr.position.x
	_rect_line(yr, D.BARS)
	for i in 3:
		var side := rng.randi() % 4
		var gc := Vector2i(rng.randi_range(yr.position.x + 1, yr.end.x - 2), yr.position.y if side == 0 else yr.end.y - 1)
		if side >= 2:
			gc = Vector2i(yr.position.x if side == 2 else yr.end.x - 1, rng.randi_range(yr.position.y + 1, yr.end.y - 2))
		setc(gc, D.FLOOR)
	used.append(yr)
	# 운동장 안 벤치/탁자
	for i in 4:
		setc(Vector2i(rng.randi_range(yr.position.x + 2, yr.end.x - 3), rng.randi_range(yr.position.y + 2, yr.end.y - 3)), D.PROP)
	# 숨을 곳: 짧은 벽
	for i in 4:
		var c := Vector2i(rng.randi_range(2, w / 2), rng.randi_range(mid.position.y + 1, mid.end.y - 2))
		var hor := rng.randf() < 0.5
		for k in 3:
			var cc := c + (Vector2i(k, 0) if hor else Vector2i(0, k))
			if getc(cc) == D.FLOOR and not hr.grow(1).has_point(cc):
				setc(cc, D.WALL)
	exit_cell = Vector2i(rng.randi_range(2, w - 3), 0)
	# 출구 아래 감방 줄은 통로로
	for y in range(1, 5):
		setc(Vector2i(exit_cell.x, y), D.FLOOR)


func _gen_zoo() -> void:
	# 우리(울타리) 여러 개: 안에 동물 집 + 나무, 울타리 문 1~2개
	for i in 30:
		if rooms.size() >= 5:
			break
		var r := Rect2i(rng.randi_range(2, w - 11), rng.randi_range(3, h - 9), rng.randi_range(8, 9), rng.randi_range(6, 7))
		if not _free(r):
			continue
		used.append(r)
		_rect_line(r, D.BARS)
		var gates := rng.randi_range(1, 2)
		for k in gates:
			var side := rng.randi() % 4
			var gc := Vector2i(rng.randi_range(r.position.x + 1, r.end.x - 2), r.position.y if side == 0 else r.end.y - 1)
			if side >= 2:
				gc = Vector2i(r.position.x if side == 2 else r.end.x - 1, rng.randi_range(r.position.y + 1, r.end.y - 2))
			setc(gc, D.FLOOR)
		var inner := Rect2i(r.position.x + 1, r.position.y + 1, r.size.x - 2, r.size.y - 2)
		rooms.append(inner)
		# 동물 집 (구석)
		var hr := Rect2i(inner.position.x if rng.randf() < 0.5 else inner.end.x - 4, inner.position.y, 4, 3)
		_house(hr)
		var tc := Vector2i(rng.randi_range(inner.position.x, inner.end.x - 1), inner.end.y - 1)
		if getc(tc) == D.FLOOR:
			setc(tc, D.PROP)
	# 매점/관리소 (큰 집)
	for i in 20:
		var r := Rect2i(rng.randi_range(2, w - 8), rng.randi_range(2, h - 7), 5, 4)
		if _free(r):
			used.append(r)
			_house(r)
			break
	# 나무
	for i in w * h / 14:
		var c := Vector2i(rng.randi_range(1, w - 2), rng.randi_range(2, h - 2))
		var ok := getc(c) == D.FLOOR
		for u in used:
			if u.grow(1).has_point(c):
				ok = false
		if ok:
			setc(c, D.PROP)
	# 산울타리 몇 줄
	for i in 4:
		var c := Vector2i(rng.randi_range(2, w - 6), rng.randi_range(2, h - 3))
		for k in 4:
			var cc := c + Vector2i(k, 0)
			var ok2 := getc(cc) == D.FLOOR
			for u in used:
				if u.grow(1).has_point(cc):
					ok2 = false
			if ok2:
				setc(cc, D.WALL)


## 그냥 마을: 찻길로 나뉜 블록마다 들어갈 수 있는 집, 마당 울타리, 나무, 공원
func _gen_town() -> void:
	var xs: Array = []
	var x := 9
	while x < w - 4:
		xs.append(x)
		x += 9
	var ys: Array = []
	var y := 8
	while y < h - 4:
		ys.append(y)
		y += 8
	for rx in xs:
		for yy in range(1, h - 1):
			for k in 2:
				road[yy * w + rx + k] = 1
	for ry in ys:
		for xx in range(1, w - 1):
			for k in 2:
				road[(ry + k) * w + xx] = 1
	# 블록
	var bx: Array = [1]
	for rx in xs:
		bx.append(rx + 2)
	var by: Array = [1]
	for ry in ys:
		by.append(ry + 2)
	var park := rng.randi_range(0, bx.size() * by.size() - 1)
	var bi := 0
	for i in bx.size():
		var x0: int = bx[i]
		var x1: int = (xs[i] - 1) if i < xs.size() else w - 2
		for j in by.size():
			var y0: int = by[j]
			var y1: int = (ys[j] - 1) if j < ys.size() else h - 2
			var blk := Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1)
			if bi == park or blk.size.x < 6 or blk.size.y < 5:
				# 공원: 나무와 벤치
				for k in blk.size.x * blk.size.y / 5:
					var c := Vector2i(rng.randi_range(blk.position.x, blk.end.x - 1), rng.randi_range(blk.position.y, blk.end.y - 1))
					setc(c, D.PROP)
			else:
				var hw: int = min(rng.randi_range(4, 6), blk.size.x - 1)
				var hh: int = min(rng.randi_range(4, 5), blk.size.y - 1)
				var hr := Rect2i(rng.randi_range(blk.position.x, blk.end.x - hw), blk.position.y, hw, hh)
				_house(hr)
				# 마당 울타리 (일부만)
				for xx in range(blk.position.x, blk.end.x):
					if rng.randf() < 0.55 and getc(Vector2i(xx, blk.end.y - 1)) == D.FLOOR and abs(xx - (hr.position.x + hr.size.x / 2)) > 0:
						setc(Vector2i(xx, blk.end.y - 1), D.BARS)
				for k in 2:
					var c := Vector2i(rng.randi_range(blk.position.x, blk.end.x - 1), rng.randi_range(blk.position.y, blk.end.y - 1))
					if getc(c) == D.FLOOR and not hr.grow(1).has_point(c):
						setc(c, D.PROP)
			rooms.append(blk)
			bi += 1
	# 길가에 세워 둔 차
	for k in 5:
		var c := Vector2i(rng.randi_range(2, w - 3), rng.randi_range(2, h - 3))
		if road[c.y * w + c.x] == 1 and getc(c) == D.FLOOR:
			setc(c, D.PROP)
	var ex: int = xs[rng.randi() % xs.size()] if not xs.is_empty() else w / 2
	exit_cell = Vector2i(ex, 0)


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
