extends Node3D
## 한 판: 도망자(학생/도둑/동물)는 열쇠 3개를 모아 출구로, 지키는 쪽(선생님/경찰/사육사)은 잡아서 막는다.
## 혼자 할 때와 방장은 모든 것을 계산하고, 참가자는 자기 위치만 보내고 방장의 상태를 받아 그린다.

const D = preload("res://scripts/data.gd")
const Level = preload("res://scripts/level.gd")
const M = preload("res://scripts/models.gd")
const WorldScript = preload("res://scripts/world.gd")

const R := 0.38            # 몸 반지름
const CATCH := 1.05        # 잡히는 거리
const VIEW := 11.0         # 시야 거리
const HALF := 0.95         # 시야 반각 (라디안)


class Actor:
	extends RefCounted
	var id := 0
	var pid := ""          # 사람이면 피어 id ("local" = 혼자 하기의 나)
	var name := ""
	var team := "esc"
	var model := ""
	var pos := Vector2.ZERO
	var target_pos := Vector2.ZERO  # 참가자 화면에서 부드럽게 따라가기
	var yaw := 0.0
	var moving := false
	var node: Node3D
	var lives := 3
	var speed_t := 0.0
	var hide_t := 0.0
	var stun_t := 0.0
	var inv_t := 0.0
	var out := false
	var ai := false
	var ai_t := 0.0
	var goal := Vector2i(-1, -1)
	var dist := PackedInt32Array()
	var chase_t := 0.0
	var flee_t := 0.0
	var seen_pos := Vector2.ZERO
	var phase := 0.0
	var stuck_t := 0.0
	var last_pos := Vector2.ZERO
	var bubble: Label3D
	var bubble_t := 0.0


var main
var lv
var world
var cfg: Dictionary
var host := true            # 혼자/방장이면 true
var net_game := false
var my_pid := "local"
var me: Actor
var actors: Array = []
var by_id := {}
var keys_left: Array = []
var exit_open := false
var coins: Array = []       # [id, x, z]
var coin_id := 0
var coin_t := 3.0
var traps: Array = []       # [x, z]
var edits := {}             # "x,y" -> 값
var built: Array = []       # [cell, 남은 시간]
var time_left := 180.0
var status := "play"        # play / esc / grd
var money_t := 10.0
var radar_t := 0.0
var paused := false
var input_vec := Vector2.ZERO
var cam: Camera3D
var cam_yaw := 0.0
var snap_t := 0.0
var send_t := 0.0
var rng := RandomNumberGenerator.new()
var t := 0.0
var end_sent := false
var bot := false


func setup(c: Dictionary, m) -> void:
	main = m
	cfg = c
	host = c.get("host", true)
	net_game = c.get("net", false)
	my_pid = c.get("me", "local")
	bot = main.autoplay
	rng.seed = int(c.seed) + 77
	lv = Level.new()
	lv.generate(c.theme, int(c.seed), int(c.lv))
	world = WorldScript.new()
	add_child(world)
	world.build(lv, c.theme)
	keys_left = range(lv.keys.size())
	time_left = 170.0 + 10.0 * min(int(c.lv), 6)
	cam = Camera3D.new()
	cam.fov = 50.0
	add_child(cam)
	cam.current = true
	# 배우들
	var esc_i := 0
	var grd_i := 0
	for p in c.players:
		var a := _add_actor(int(p.id), p.team, p.model, p.name)
		a.pid = p.pid
		a.ai = p.pid == ""
		if a.team == "esc":
			a.lives = 3 if not a.ai else 1
			a.pos = _esc_spawn(esc_i)
			esc_i += 1
		else:
			a.lives = 0
			a.pos = Level.center(lv.grd_spawns[grd_i % lv.grd_spawns.size()])
			grd_i += 1
		a.target_pos = a.pos
		a.last_pos = a.pos
		if p.pid == my_pid:
			me = a
	_sync_nodes(0.0)
	_update_camera(1.0)


func _esc_spawn(i: int) -> Vector2:
	var base: Vector2 = Level.center(lv.esc_spawn)
	# 여러 명이면 방 안에 흩어져서 시작
	var offs := [Vector2.ZERO, Vector2(0.7, 0), Vector2(-0.7, 0), Vector2(0, 0.7), Vector2(0, -0.7), Vector2(0.7, 0.7), Vector2(-0.7, -0.7), Vector2(0.7, -0.7), Vector2(-0.7, 0.7)]
	var p: Vector2 = base + offs[i % offs.size()]
	if lv._hits(p, R, false):
		return base
	return p


func _add_actor(id: int, team: String, model: String, nm: String) -> Actor:
	var a := Actor.new()
	a.id = id
	a.team = team
	a.model = model
	a.name = nm
	a.node = M.build(model)
	add_child(a.node)
	if nm != "":
		var lab := Label3D.new()
		lab.text = nm
		lab.font = main.font
		lab.font_size = 64
		lab.pixel_size = 0.006
		lab.outline_size = 14
		lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lab.position = Vector3(0, 2.35, 0)
		lab.no_depth_test = true
		lab.modulate = Color("ffeb3b") if team == "esc" else Color("ff8a80")
		a.node.add_child(lab)
	actors.append(a)
	by_id[id] = a
	return a


# ------------------------------------------------------------------ 진행

func _process(delta: float) -> void:
	t += delta
	if paused:
		_sync_nodes(delta)
		return
	radar_t = max(radar_t - delta, 0.0)
	if status == "play":
		# 돈은 가끔씩 들어온다
		money_t -= delta
		if money_t <= 0.0:
			money_t = 10.0
			main.add_money(15, "용돈")
		_move_me(delta)
		if host:
			_host_tick(delta)
		else:
			_guest_tick(delta)
	_sync_nodes(delta)
	_update_camera(delta)
	_draw_cones()
	if me != null:
		world.set_inside(Level.cell_of(me.pos))


func _move_me(delta: float) -> void:
	if me == null or me.out:
		return
	me.stun_t = max(me.stun_t - delta, 0.0)
	var v := input_vec
	if bot:
		v = _ai_dir(me, delta)
	if me.stun_t > 0.0:
		v = Vector2.ZERO
	_walk(me, v, _speed(me), delta)


func _speed(a: Actor) -> float:
	var s := 4.3 if a.team == "esc" else 4.4
	if a.ai:
		if a.team == "grd":
			s = 3.75 + 0.06 * min(int(cfg.lv), 6) if a.chase_t > 0.0 else 2.7
		else:
			s = 3.5
	if a.speed_t > 0.0:
		s *= 1.5
	return s


func _walk(a: Actor, v: Vector2, spd: float, delta: float) -> void:
	if v.length() > 1.0:
		v = v.normalized()
	a.moving = v.length() > 0.1
	if a.moving:
		a.pos = lv.move(a.pos, v * spd * delta, R, exit_open and a.team == "esc")
		var want := atan2(v.x, v.y)
		a.yaw = lerp_angle(a.yaw, want, min(1.0, delta * 12.0))


func _host_tick(delta: float) -> void:
	time_left -= delta
	for a in actors:
		a.speed_t = max(a.speed_t - delta, 0.0)
		a.hide_t = max(a.hide_t - delta, 0.0)
		a.inv_t = max(a.inv_t - delta, 0.0)
		if a.ai and not a.out:
			a.stun_t = max(a.stun_t - delta, 0.0)
			var v := _ai_dir(a, delta) if a.stun_t <= 0.0 else Vector2.ZERO
			_walk(a, v, _speed(a), delta)
	# 세운 벽은 잠시 뒤 사라진다
	for b in built.duplicate():
		b[1] -= delta
		if b[1] <= 0.0:
			built.erase(b)
			_set_cell(b[0], D.FLOOR)
	# 동전
	coin_t -= delta
	if coin_t <= 0.0 and coins.size() < 6:
		coin_t = 5.0
		for tries in 30:
			var c := Vector2i(rng.randi_range(1, lv.w - 2), rng.randi_range(1, lv.h - 2))
			if lv.getc(c) == D.FLOOR:
				var p: Vector2 = Level.center(c)
				coin_id += 1
				coins.append([coin_id, p.x, p.y])
				break
	for a in actors:
		if a.out:
			continue
		# 동전 줍기 (사람만)
		if not a.ai:
			for c in coins.duplicate():
				if a.pos.distance_to(Vector2(c[1], c[2])) < 0.8:
					coins.erase(c)
					_give(a, 10)
		if a.team != "esc":
			continue
		# 열쇠
		for i in keys_left.duplicate():
			if a.pos.distance_to(Level.center(lv.keys[i])) < 0.9:
				keys_left.erase(i)
				main.notify("%s(이)가 %s를 찾았다! (%d/3)" % [a.name if a.name != "" else D.THEMES[cfg.theme].esc_team, D.THEMES[cfg.theme].key, 3 - keys_left.size()])
				if keys_left.is_empty():
					exit_open = true
					main.notify("%s(이)가 열렸다! 어서 탈출해!" % D.THEMES[cfg.theme].exit_name)
		# 덫
		for tr in traps.duplicate():
			if a.pos.distance_to(Vector2(tr[0], tr[1])) < 0.6:
				traps.erase(tr)
				_stun(a, 3.0)
		# 탈출!
		if exit_open and Level.cell_of(a.pos) == lv.exit_cell:
			_end("esc", a)
			return
		# 잡힘
		if a.inv_t <= 0.0:
			for gd in actors:
				if gd.team == "grd" and not gd.out and gd.pos.distance_to(a.pos) < CATCH:
					_caught(a, gd)
					break
	if status != "play":
		return
	var alive := actors.filter(func(x): return x.team == "esc" and not x.out)
	if alive.is_empty():
		_end("grd", null)
	elif time_left <= 0.0:
		_end("grd", null)
	world.set_door(exit_open)
	world.set_keys(keys_left)
	world.set_coins(coins)
	world.set_traps(traps, me != null and me.team == "grd")
	if net_game:
		snap_t -= delta
		if snap_t <= 0.0:
			snap_t = 1.0 / 15.0
			main.net.send("*", _snapshot())


func _give(a: Actor, n: int) -> void:
	if a.pid == my_pid:
		main.add_money(n, "동전")
	elif a.pid != "":
		main.net.send(a.pid, {"t": "money", "n": n})


func _stun(a: Actor, s: float) -> void:
	a.stun_t = s
	main.notify("%s(이)가 덫에 걸렸다!" % (a.name if a.name != "" else "도망자"))
	if a.pid != "" and a.pid != my_pid:
		main.net.send(a.pid, {"t": "stun", "s": s})


func _caught(a: Actor, by: Actor) -> void:
	a.lives -= 1
	var who: String = a.name if a.name != "" else D.THEMES[cfg.theme].esc_team
	if a.lives <= 0:
		a.out = true
		main.notify("%s(이)가 잡혔다! (탈락)" % who)
	else:
		a.inv_t = 2.5
		a.pos = _esc_spawn(a.id)
		a.target_pos = a.pos
		main.notify("%s(이)가 잡혔다! 처음 자리로... (남은 목숨 %d)" % [who, a.lives])
		if a.pid != "" and a.pid != my_pid:
			main.net.send(a.pid, {"t": "tp", "x": a.pos.x, "z": a.pos.y})
	if by.ai:
		by.chase_t = 0.0
		by.goal = Vector2i(-1, -1)


func _end(winner: String, who) -> void:
	if status != "play":
		return
	status = winner
	var msg := ""
	if winner == "esc":
		msg = "%s 탈출 성공!" % (who.name if who != null and who.name != "" else D.THEMES[cfg.theme].esc_team)
	else:
		msg = "%s 승리! 아무도 못 나갔다" % D.THEMES[cfg.theme].grd_team
	if net_game:
		main.net.send("*", _snapshot())
		main.net.send("*", {"t": "end", "w": winner, "m": msg})
	main.on_game_end(winner, msg)


func _set_cell(c: Vector2i, v: int) -> void:
	lv.setc(c, v)
	edits["%d,%d" % [c.x, c.y]] = v
	world.rebuild()
	for a in actors:
		if a.ai:
			a.ai_t = 0.0


# ------------------------------------------------------------------ 아이템

func front_cell(a: Actor) -> Vector2i:
	var dv := Vector2(sin(a.yaw), cos(a.yaw))
	var d := Vector2i(int(sign(dv.x)), 0) if abs(dv.x) > abs(dv.y) else Vector2i(0, int(sign(dv.y)))
	return Level.cell_of(a.pos) + d


## 쓸 수 있는지 먼저 확인 (안 되면 이유)
func can_use(k: String) -> String:
	if me == null or me.out:
		return "지금은 쓸 수 없어요"
	match k:
		"dig":
			if not lv.breakable(front_cell(me)):
				return "앞에 부술 벽이 없어요 (벽을 바라보세요)"
		"wall":
			var c := front_cell(me)
			if lv.getc(c) != D.FLOOR:
				return "앞이 비어 있어야 해요"
			for a in actors:
				if Level.cell_of(a.pos) == c:
					return "앞에 누가 있어요"
	return ""


func use_item(k: String) -> void:
	if k == "radar":
		radar_t = 8.0
		return
	if host:
		_apply(me, k)
	else:
		main.net.send(main.net_host_id(), {"t": "use", "k": k, "x": me.pos.x, "z": me.pos.y, "y": me.yaw})
		if k == "speed":
			me.speed_t = 6.0
		elif k == "hide":
			me.hide_t = 6.0


func _apply(a: Actor, k: String) -> void:
	match k:
		"speed":
			a.speed_t = 6.0
		"hide":
			a.hide_t = 6.0
		"dig":
			var c := front_cell(a)
			if lv.breakable(c):
				_set_cell(c, D.FLOOR)
				for b in built.duplicate():
					if b[0] == c:
						built.erase(b)
		"wall":
			var c2 := front_cell(a)
			if lv.getc(c2) == D.FLOOR:
				_set_cell(c2, D.BUILT)
				built.append([c2, 20.0])
		"trap":
			traps.append([a.pos.x, a.pos.y])


# ------------------------------------------------------------------ 인공지능

func _ai_dir(a: Actor, delta: float) -> Vector2:
	a.ai_t -= delta
	a.chase_t = max(a.chase_t - delta, 0.0)
	a.flee_t = max(a.flee_t - delta, 0.0)
	var cell := Level.cell_of(a.pos)
	if a.team == "grd":
		_ai_guard_think(a, cell)
	else:
		_ai_esc_think(a, cell)
	if a.goal.x < 0 or a.dist.is_empty():
		return Vector2.ZERO
	# 막혔으면 새 목표
	if a.pos.distance_to(a.last_pos) < 0.02:
		a.stuck_t += delta
		if a.stuck_t > 1.2:
			a.stuck_t = 0.0
			a.goal = Vector2i(-1, -1)
			a.ai_t = 0.0
	else:
		a.stuck_t = 0.0
	a.last_pos = a.pos
	if cell == a.goal:
		var to := Level.center(a.goal) - a.pos
		if a.team == "grd" and a.chase_t > 0.0:
			return (a.seen_pos - a.pos).limit_length(1.0) if a.pos.distance_to(a.seen_pos) > 0.2 else Vector2.ZERO
		if to.length() < 0.3:
			a.goal = Vector2i(-1, -1)
			return Vector2.ZERO
		return to.normalized()
	var nxt: Vector2i = lv.next_step(cell, a.dist)
	if nxt == cell:
		a.goal = Vector2i(-1, -1)
		return Vector2.ZERO
	var tgt := Level.center(nxt)
	# 칸 가운데로 맞춰 모서리에 걸리지 않게
	var cc := Level.center(cell)
	var dvec := tgt - a.pos
	if nxt.x != cell.x and abs(a.pos.y - cc.y) > 0.25:
		dvec = Vector2(0, cc.y - a.pos.y)
	elif nxt.y != cell.y and abs(a.pos.x - cc.x) > 0.25:
		dvec = Vector2(cc.x - a.pos.x, 0)
	return dvec.normalized()


func _set_goal(a: Actor, c: Vector2i) -> void:
	a.goal = c
	a.dist = lv.bfs(c, a.team == "esc" and exit_open)


func can_see(gd: Actor, e: Actor) -> bool:
	if e.out or e.hide_t > 0.0 or e.inv_t > 0.0:
		return false
	var d := gd.pos.distance_to(e.pos)
	if d > VIEW:
		return false
	if d > 2.2:
		var dir := Vector2(sin(gd.yaw), cos(gd.yaw))
		if dir.angle_to(e.pos - gd.pos) > HALF or dir.angle_to(e.pos - gd.pos) < -HALF:
			return false
	return lv.los(gd.pos, e.pos)


func _ai_guard_think(a: Actor, cell: Vector2i) -> void:
	# 보이면 쫓는다
	var best: Actor = null
	var bd := 1e9
	for e in actors:
		if e.team == "esc" and can_see(a, e):
			var d := a.pos.distance_to(e.pos)
			if d < bd:
				bd = d
				best = e
	if best != null:
		a.chase_t = 4.0
		a.seen_pos = best.pos
		var bc := Level.cell_of(best.pos)
		if bc != a.goal or a.ai_t <= 0.0:
			_set_goal(a, bc)
			a.ai_t = 0.3
		return
	if a.chase_t > 0.0:
		return  # 마지막으로 본 곳까지 간다
	if a.goal.x >= 0 and a.ai_t > 0.0:
		return
	# 순찰: 열쇠/출구 근처를 자주 돈다
	a.ai_t = 6.0
	var c := Vector2i(-1, -1)
	var r := rng.randf()
	if r < 0.35 and not keys_left.is_empty():
		var k: Vector2i = lv.keys[keys_left[rng.randi() % keys_left.size()]]
		c = _near_floor(k, 3)
	elif r < 0.5:
		c = _near_floor(lv.exit_cell + Vector2i(0, 1), 3)
	if c.x < 0:
		c = _near_floor(Vector2i(rng.randi_range(1, lv.w - 2), rng.randi_range(1, lv.h - 2)), 4)
	if c.x >= 0:
		_set_goal(a, c)


func _near_floor(c: Vector2i, r: int) -> Vector2i:
	for tries in 20:
		var n := c + Vector2i(rng.randi_range(-r, r), rng.randi_range(-r, r))
		if lv.getc(n) == D.FLOOR:
			return n
	return Vector2i(-1, -1)


func _ai_esc_think(a: Actor, cell: Vector2i) -> void:
	if a.ai_t > 0.0 and a.goal.x >= 0:
		return
	a.ai_t = 0.4
	# 가까운 지키는 쪽이 보이면 도망
	var threat: Actor = null
	for gd in actors:
		if gd.team == "grd" and not gd.out and gd.pos.distance_to(a.pos) < 8.0 and lv.los(gd.pos, a.pos):
			threat = gd
	if threat != null and a.inv_t <= 0.0:
		var dg: PackedInt32Array = lv.bfs(Level.cell_of(threat.pos), exit_open)
		var dm: PackedInt32Array = lv.bfs(cell, exit_open)
		var best := cell
		var bv := -1e9
		for i in lv.w * lv.h:
			if dm[i] < 0 or dm[i] > 7:
				continue
			var v: float = dg[i] * 1.0 - dm[i] * 0.35
			if exit_open and Vector2i(i % lv.w, i / lv.w) == lv.exit_cell:
				v += 100.0
			if v > bv:
				bv = v
				best = Vector2i(i % lv.w, i / lv.w)
		_set_goal(a, best)
		a.flee_t = 1.5
		return
	if a.flee_t > 0.0 and a.goal.x >= 0:
		return
	var tgt := Vector2i(-1, -1)
	if keys_left.is_empty():
		tgt = lv.exit_cell
	else:
		var dm2: PackedInt32Array = lv.bfs(cell, exit_open)
		var bd := 1 << 30
		for i in keys_left:
			var k: Vector2i = lv.keys[i]
			var d: int = dm2[k.y * lv.w + k.x]
			if d >= 0 and d < bd:
				bd = d
				tgt = k
	if tgt.x < 0:
		tgt = _near_floor(cell, 5)
	if tgt.x >= 0:
		_set_goal(a, tgt)


# ------------------------------------------------------------------ 네트워크

func _snapshot() -> Dictionary:
	var arr: Array = []
	for a in actors:
		var fl := 0
		if a.out: fl |= 1
		if a.hide_t > 0.0: fl |= 2
		if a.inv_t > 0.0: fl |= 4
		if a.speed_t > 0.0: fl |= 8
		if a.stun_t > 0.0: fl |= 16
		arr.append([a.id, snappedf(a.pos.x, 0.01), snappedf(a.pos.y, 0.01), snappedf(a.yaw, 0.01), 1 if a.moving else 0, fl, a.lives])
	return {"t": "s", "a": arr, "k": keys_left, "o": exit_open, "c": coins, "tr": traps, "e": edits, "tm": snappedf(time_left, 0.1)}


func _guest_tick(delta: float) -> void:
	for a in actors:
		if a != me:
			a.pos = a.pos.lerp(a.target_pos, min(1.0, delta * 12.0))
			if a.pos.distance_to(a.target_pos) > 4.0:
				a.pos = a.target_pos
	me.speed_t = max(me.speed_t - delta, 0.0)
	me.hide_t = max(me.hide_t - delta, 0.0)
	time_left -= delta
	send_t -= delta
	if send_t <= 0.0:
		send_t = 1.0 / 15.0
		main.net.send(main.net_host_id(), {"t": "p", "x": snappedf(me.pos.x, 0.01), "z": snappedf(me.pos.y, 0.01), "y": snappedf(me.yaw, 0.01), "m": 1 if me.moving else 0})


## 방장이 받는 메시지
func on_guest_msg(from: String, d: Dictionary) -> void:
	var a: Actor = null
	for x in actors:
		if x.pid == from:
			a = x
	if a == null:
		return
	match d.t:
		"p":
			if a.out:
				return
			a.pos = Vector2(float(d.x), float(d.z))
			a.yaw = float(d.y)
			a.moving = int(d.m) == 1
		"use":
			a.pos = Vector2(float(d.x), float(d.z))
			a.yaw = float(d.y)
			_apply(a, d.k)


## 참가자가 받는 메시지
func on_host_msg(d: Dictionary) -> void:
	match d.t:
		"s":
			for row in d.a:
				var a: Actor = by_id.get(int(row[0]))
				if a == null:
					continue
				var fl := int(row[5])
				a.out = fl & 1 != 0
				a.lives = int(row[6])
				a.inv_t = 1.0 if fl & 4 != 0 else 0.0
				if a == me:
					if fl & 2 == 0:
						me.hide_t = min(me.hide_t, 0.0)
					continue
				a.target_pos = Vector2(float(row[1]), float(row[2]))
				a.yaw = float(row[3])
				a.moving = int(row[4]) == 1
				a.hide_t = 1.0 if fl & 2 != 0 else 0.0
				a.speed_t = 1.0 if fl & 8 != 0 else 0.0
			keys_left = d.k.map(func(x): return int(x))
			exit_open = d.o
			coins = d.c
			traps = d.tr
			time_left = float(d.tm)
			var changed := false
			for key in d.e:
				var p: PackedStringArray = key.split(",")
				var c := Vector2i(int(p[0]), int(p[1]))
				if lv.getc(c) != int(d.e[key]):
					lv.setc(c, int(d.e[key]))
					changed = true
			if changed:
				world.rebuild()
			world.set_door(exit_open)
			world.set_keys(keys_left)
			world.set_coins(coins)
			world.set_traps(traps, me.team == "grd")
		"tp":
			me.pos = Vector2(float(d.x), float(d.z))
		"stun":
			me.stun_t = float(d.s)
		"end":
			status = d.w
			main.on_game_end(d.w, d.m)


# ------------------------------------------------------------------ 그리기

func _sync_nodes(delta: float) -> void:
	for a in actors:
		var n: Node3D = a.node
		n.visible = not a.out
		if a.hide_t > 0.0:
			# 숨은 도망자: 지키는 쪽에게는 안 보이고, 같은 편에게는 깜빡깜빡
			if me != null and me.team == "grd" and a.team == "esc":
				n.visible = false
			else:
				n.visible = not a.out and int(t * 8.0) % 3 != 0
		if a.inv_t > 0.0 and int(t * 10.0) % 2 == 0:
			n.visible = false
		n.position = Vector3(a.pos.x, 0, a.pos.y)
		n.rotation.y = a.yaw
		if a.moving and a.stun_t <= 0.0:
			a.phase += delta * (14.0 if a.speed_t > 0.0 else 10.0)
		else:
			a.phase = lerp(a.phase, round(a.phase / PI) * PI, min(1.0, delta * 10.0))
		var sw := sin(a.phase) * 0.7
		var limbs: Array = n.get_meta("limbs")
		for i in limbs.size():
			var l: Node3D = limbs[i]
			l.rotation.x = sw * (1.0 if i % 2 == 0 else -1.0)
		if a.bubble:
			a.bubble_t -= delta
			a.bubble.visible = a.bubble_t > 0.0
		var body: Node3D = n.get_node("Body")
		body.position.y = abs(sin(a.phase)) * 0.06
		body.rotation.z = sin(t * 30.0) * 0.15 if a.stun_t > 0.0 else 0.0


func _update_camera(delta: float) -> void:
	var focus := Vector2(lv.w * D.S * 0.5, lv.h * D.S * 0.5)
	if me != null:
		focus = me.pos
		if me.out:
			for a in actors:
				if a.team == "esc" and not a.out:
					focus = a.pos
					break
	var want := Vector3(focus.x, 0, focus.y)
	var off := Vector3(0, 15.0, 7.0)
	var tgt := want + off
	cam.position = cam.position.lerp(tgt, min(1.0, delta * 6.0))
	cam.look_at(cam.position - off, Vector3.UP)


func _draw_cones() -> void:
	var g: Array = []
	for a in actors:
		if a.team == "grd" and not a.out:
			g.append([a.pos, a.yaw, VIEW, HALF])
	world.draw_cones(g)


## 말풍선 (머리 위 4초)
func bubble(aid: int, txt: String) -> void:
	var a: Actor = by_id.get(aid)
	if a == null:
		return
	if a.bubble == null:
		a.bubble = Label3D.new()
		a.bubble.font = main.font
		a.bubble.font_size = 72
		a.bubble.pixel_size = 0.006
		a.bubble.outline_size = 20
		a.bubble.outline_modulate = Color(0.15, 0.0, 0.1)
		a.bubble.modulate = Color.WHITE
		a.bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		a.bubble.no_depth_test = true
		a.bubble.position = Vector3(0, 3.3, 0)
		a.node.add_child(a.bubble)
	a.bubble.text = txt
	a.bubble_t = 4.5


## 미니맵/HUD에서 쓰는 정보
func esc_alive() -> int:
	return actors.filter(func(x): return x.team == "esc" and not x.out).size()
