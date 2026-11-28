extends Node
## 탈출 3D: 메뉴(배경/캐릭터/역할), 같이 하기(코드 방), 화면 UI(조이스틱/상점/미니맵), 결과.

const D = preload("res://scripts/data.gd")
const M = preload("res://scripts/models.gd")
const GameScript = preload("res://scripts/game.gd")
const NetScript = preload("res://scripts/net.gd")
const Level = preload("res://scripts/level.gd")

const TOTAL := 8
const SHORT := {"speed": "신발", "hide": "숨기", "dig": "벽 부수기", "radar": "레이더", "wall": "벽 세우기", "trap": "덫"}

enum S { TITLE, MULTI, JOIN, THEME, GENDER, ROLE, LOBBY, PLAY, SHOP, RESULT, PAUSE, CHAT }

var state := S.TITLE
var view := Vector2(1280, 720)
var font: Font
var ui: Node2D
var layer: CanvasLayer
var net
var game
var preview: Node3D
var preview_model: Node3D
var preview_cam: Camera3D
var autoplay := false
var t := 0.0

# 고른 것
var solo := true
var theme := "school"
var gender := "m"
var pick: Array = []        # [id, 이름, 팀, 모델]
# 저장
var money := 50
var levels := {}            # 테마 -> 단계
var inv := {}               # "팀:아이템" -> 개수
# 같이 하기
var code := ""
var code_input := ""
var lobby := {}             # pid -> {name, cid, cname, team, model}
var lobby_theme := ""
var guest_n := 0
var am_host := false
var force_code := ""
var pause_by := ""
var chat_log: Array = []     # [이름, 글, 남은 시간]
var chat_ret := S.PLAY
const PHRASES := {
	"esc": ["이쪽으로 와!", "열쇠 여기 있어!", "도와줘!", "조심해! 온다!", "같이 가자!", "고마워!", "ㅋㅋㅋ", "안녕!"],
	"grd": ["저쪽으로 갔어!", "출구 지켜!", "여기 숨어 있어!", "잡았다!", "같이 막자!", "좋아!", "ㅋㅋㅋ", "안녕!"],
}
# 플레이 중
var joy_finger := -1
var joy_origin := Vector2.ZERO
var joy_vec := Vector2.ZERO
var notes: Array = []       # [글, 남은 시간]
var toast := ""
var toast_t := 0.0
var result_win := false
var result_msg := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--autoplay":
			autoplay = true
	if OS.has_feature("web") and str(JavaScriptBridge.eval("location.search", true)).contains("autoplay"):
		autoplay = true
	font = load("res://fonts/Jua-Regular.ttf")
	net = NetScript.new()
	add_child(net)
	net.joined.connect(_on_joined)
	net.left.connect(_on_left)
	net.received.connect(_on_msg)
	_build_preview()
	layer = CanvasLayer.new()
	add_child(layer)
	ui = Node2D.new()
	layer.add_child(ui)
	ui.draw.connect(_draw_ui)
	ui.set_process_input(true)
	load_save()
	if autoplay:
		var ap = load("res://scripts/autoplay.gd").new()
		ap.main = self
		add_child(ap)
	get_viewport().size_changed.connect(_on_resize)
	_on_resize()


func _on_resize() -> void:
	view = ui.get_viewport_rect().size


# ------------------------------------------------------------------ 저장

func load_save() -> void:
	var cf := ConfigFile.new()
	if cf.load(_save_path()) != OK:
		return
	money = cf.get_value("p", "money", 50)
	levels = cf.get_value("p", "levels", {})
	inv = cf.get_value("p", "inv", {})


func save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("p", "money", money)
	cf.set_value("p", "levels", levels)
	cf.set_value("p", "inv", inv)
	cf.save(_save_path())


func _save_path() -> String:
	return "user://save_autoplay.cfg" if autoplay else "user://save.cfg"


func add_money(n: int, why: String) -> void:
	money += n
	notify("+%d원 (%s)" % [n, why])
	save()


func notify(s: String) -> void:
	notes.append([_josa(s), 3.0])
	if notes.size() > 4:
		notes.pop_front()
	print("[note] ", s)


func show_toast(s: String) -> void:
	toast = s
	toast_t = 2.0


static func _josa(s: String) -> String:
	s = s.replace("나(이)가", "내가")
	for p in [["(이)가", "이", "가"], ["(을)를", "을", "를"], ["(으)로", "으로", "로"]]:
		var i := s.find(p[0])
		while i > 0:
			var c := s.unicode_at(i - 1)
			var fin := (c - 0xAC00) % 28 if c >= 0xAC00 and c <= 0xD7A3 else 0
			var has: bool = fin != 0 and not (p[0] == "(으)로" and fin == 8)
			s = s.substr(0, i) + (p[1] if has else p[2]) + s.substr(i + p[0].length())
			i = s.find(p[0])
	return s


# ------------------------------------------------------------------ 메뉴용 3D 미리보기

func _build_preview() -> void:
	preview = Node3D.new()
	add_child(preview)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	preview.add_child(sun)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("9fd3f7")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.9, 0.9, 0.95)
	e.ambient_light_energy = 0.8
	env.environment = e
	env.name = "Env"
	preview.add_child(env)
	var fl := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 2.2
	pm.bottom_radius = 2.3
	pm.height = 0.2
	fl.mesh = pm
	fl.position = Vector3(0, -0.1, 0)
	fl.name = "Floor"
	fl.material_override = M.mat(Color("c9a26b"))
	preview.add_child(fl)
	preview_cam = Camera3D.new()
	preview_cam.position = Vector3(-1.7, 1.8, 5.6)
	preview_cam.fov = 40
	preview.add_child(preview_cam)
	preview_cam.look_at(Vector3(-1.7, 0.9, 0), Vector3.UP)
	preview_cam.current = true
	_set_preview_model("student_m")


func _set_preview_model(model: String) -> void:
	if preview_model:
		preview_model.queue_free()
	preview_model = M.build(model)
	preview.add_child(preview_model)
	if model in ["dog", "cat"]:
		preview_model.scale = Vector3(1.6, 1.6, 1.6)
	elif model == "monkey":
		preview_model.scale = Vector3(1.3, 1.3, 1.3)


func _preview_theme(th: String) -> void:
	var e: Environment = preview.get_node("Env").environment
	e.background_color = D.THEMES[th].sky
	var fl: MeshInstance3D = preview.get_node("Floor")
	fl.material_override = M.mat(D.THEMES[th].floor)


func set_state(s: int) -> void:
	state = s
	print("[state] ", S.keys()[s])
	var menu := s in [S.TITLE, S.MULTI, S.JOIN, S.THEME, S.GENDER, S.ROLE, S.LOBBY]
	preview.visible = menu
	if menu:
		preview_cam.current = true


# ------------------------------------------------------------------ 진행

func _process(delta: float) -> void:
	t += delta
	toast_t = max(toast_t - delta, 0.0)
	for n in notes.duplicate():
		n[1] -= delta
		if n[1] <= 0.0:
			notes.erase(n)
	for c in chat_log.duplicate():
		c[2] -= delta
		if c[2] <= 0.0 and state != S.CHAT:
			chat_log.erase(c)
	if preview_model and preview.visible:
		preview_model.rotation.y = t * 0.8
		var limbs: Array = preview_model.get_meta("limbs")
		for i in limbs.size():
			limbs[i].rotation.x = sin(t * 6.0) * 0.5 * (1.0 if i % 2 == 0 else -1.0)
	if game and state == S.PLAY:
		var v := joy_vec
		var k := Vector2(
			float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),
			float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)) - float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)))
		if k != Vector2.ZERO:
			v = k.normalized()
		game.input_vec = v
	elif game:
		game.input_vec = Vector2.ZERO
	ui.queue_redraw()


func my_team() -> String:
	return pick[2] if not pick.is_empty() else "esc"


func cur_lv() -> int:
	return int(levels.get(theme, 0))


## 사람 목록으로 AI 수를 정해 한 판 설정을 만든다 (혼자/방장)
func _make_cfg(humans: Array) -> Dictionary:
	# 한 판은 항상 8명: 사람이 모자라면 컴퓨터가 채운다 (지키는 쪽 2~3명)
	var n_grd := humans.filter(func(h): return h.team == "grd").size()
	var lvv := cur_lv()
	var grd_target := 3 + (1 if lvv >= 2 else 0)
	var ai_grd: int = max(0, grd_target - n_grd)
	var ai_esc: int = max(0, TOTAL - humans.size() - ai_grd)
	var players: Array = []
	var id := 1
	for h in humans:
		players.append({"id": id, "pid": h.pid, "team": h.team, "model": h.model, "name": h.name})
		id += 1
	for i in ai_esc:
		players.append({"id": id, "pid": "", "team": "esc", "model": D.escaper_model(theme, i + 1), "name": ""})
		id += 1
	for i in ai_grd:
		players.append({"id": id, "pid": "", "team": "grd", "model": D.guard_model(theme, i), "name": ""})
		id += 1
	return {"theme": theme, "seed": randi() % 1000000, "lv": lvv, "players": players}


func start_solo() -> void:
	var cfg := _make_cfg([{"pid": "local", "team": pick[2], "model": pick[3], "name": "나"}])
	cfg.host = true
	cfg.net = false
	cfg.me = "local"
	_begin(cfg)


func start_net_game() -> void:
	var humans: Array = []
	for pid in lobby:
		var p: Dictionary = lobby[pid]
		if p.has("team"):
			humans.append({"pid": pid, "team": p.team, "model": p.model, "name": p.name})
	var cfg := _make_cfg(humans)
	net.send("*", {"t": "start", "cfg": cfg})
	cfg.host = true
	cfg.net = true
	cfg.me = "host"
	_begin(cfg)


func _begin(cfg: Dictionary) -> void:
	if game:
		game.queue_free()
	game = GameScript.new()
	add_child(game)
	game.setup(cfg, self)
	notes.clear()
	joy_finger = -1
	joy_vec = Vector2.ZERO
	set_state(S.PLAY)
	var th: Dictionary = D.THEMES[cfg.theme]
	if my_team() == "esc":
		notify("%s 3개를 모아 %s(으)로 탈출하세요!" % [th.key, th.exit_name])
		notify("땅 파기(G)로 땅굴을 파서 탈출할 수도 있어요. 방(집) 안에선 안 잡혀요!")
	else:
		notify("%s(을)를 잡아서 탈출을 막으세요!" % th.esc_team)


func on_game_end(winner: String, msg: String) -> void:
	result_win = winner == my_team()
	result_msg = msg
	if result_win:
		var bonus := 50
		money += bonus
		if my_team() == "esc" or solo:
			levels[theme] = cur_lv() + 1
		result_msg += "\n보너스 +%d원" % bonus
	save()
	print("[end] winner=", winner, " me=", my_team(), " win=", result_win, " msg=", msg)
	set_state(S.RESULT)


func to_menu() -> void:
	am_host = false
	if game:
		game.queue_free()
		game = null
	if not solo:
		net.leave()
		lobby.clear()
	set_state(S.TITLE)


func net_host_id() -> String:
	return "escape3d-v1-" + code


# ------------------------------------------------------------------ 같이 하기

func host_room() -> void:
	code = force_code if force_code != "" else "%04d" % randi_range(0, 9999)
	lobby.clear()
	lobby["host"] = {"name": "방장"}
	guest_n = 0
	net.host(code)


func join_room(c: String) -> void:
	code = c
	lobby.clear()
	lobby_theme = ""
	net.join(c)


func _on_joined(from: String) -> void:
	if net.is_host:
		guest_n += 1
		lobby[from] = {"name": "친구%d" % guest_n}
		_send_lobby()
		show_toast("친구가 들어왔어요!")
	print("[net] joined ", from)


func _on_left(from: String) -> void:
	if net.is_host:
		lobby.erase(from)
		_send_lobby()
		show_toast("친구가 나갔어요")
	else:
		show_toast("방장과 연결이 끊겼어요")
		if state in [S.PLAY, S.SHOP, S.LOBBY, S.GENDER, S.ROLE]:
			to_menu()


func _send_lobby() -> void:
	net.send("*", {"t": "lobby", "theme": theme, "players": lobby})


func _send_me() -> void:
	var d := {"t": "me", "cid": pick[0], "cname": pick[1], "team": pick[2], "model": pick[3]}
	if net.is_host:
		_lobby_set("host", d)
	else:
		net.send(net_host_id(), d)


func _lobby_set(pid: String, d: Dictionary) -> void:
	if not lobby.has(pid):
		return
	for k in ["cid", "cname", "team", "model"]:
		lobby[pid][k] = d[k]
	_send_lobby()


func _on_msg(from: String, d: Dictionary) -> void:
	var tt: String = d.get("t", "")
	if net.is_host:
		match tt:
			"me":
				_lobby_set(from, d)
			"pause":
				set_pause(bool(d.on), lobby.get(from, {}).get("name", "친구"))
			"chat":
				_broadcast_chat(from, str(d.s).substr(0, 40))
			_:
				if game and state in [S.PLAY, S.SHOP]:
					game.on_guest_msg(from, d)
		return
	match tt:
		"lobby":
			lobby = d.players
			if lobby_theme != d.theme:
				lobby_theme = d.theme
				theme = d.theme
				_preview_theme(theme)
				if state in [S.JOIN, S.MULTI, S.LOBBY, S.ROLE, S.GENDER]:
					set_state(S.GENDER if theme == "school" else S.ROLE)
					_pick_default()
		"start":
			var cfg: Dictionary = d.cfg
			cfg.host = false
			cfg.net = true
			cfg.me = net.my_id
			theme = cfg.theme
			_begin(cfg)
		"money":
			add_money(int(d.n), str(d.get("w", "동전")))
		"chat":
			var mine := false
			if game and int(d.a) >= 0 and game.me != null and game.me.id == int(d.a):
				mine = true
			show_chat(str(d.n), int(d.a), str(d.s), mine)
		"pause":
			if game and state in [S.PLAY, S.SHOP, S.PAUSE]:
				game.paused = bool(d.on)
				set_state(S.PAUSE if d.on else S.PLAY)
				pause_by = d.get("by", "")
		_:
			if game:
				game.on_host_msg(d)


func _pick_default() -> void:
	var cs := D.chars(theme, gender)
	pick = cs[0]
	_set_preview_model(pick[3])


# ------------------------------------------------------------------ 버튼

func buttons() -> Array:
	var out: Array = []
	var v := view
	var cx := v.x * 0.5
	match state:
		S.TITLE:
			out.append(_b("solo", Rect2(60, v.y - 290, 420, 100), "혼자 하기", Color("e53935")))
			out.append(_b("multi", Rect2(60, v.y - 170, 420, 100), "같이 하기 (코드)", Color("1e88e5")))
		S.MULTI:
			out.append(_b("host", Rect2(60, 220, 420, 100), "방 만들기", Color("e53935")))
			out.append(_b("join", Rect2(60, 340, 420, 100), "방 참가 (코드 입력)", Color("1e88e5")))
			out.append(_b("back", Rect2(60, 470, 200, 70), "뒤로", Color("546e7a")))
		S.JOIN:
			if net.status != "connecting" and net.status != "joined":
				var keys := ["1", "2", "3", "4", "5", "6", "7", "8", "9", "지우기", "0", "참가"]
				for i in 12:
					var col := Color("455a64")
					if keys[i] == "참가":
						col = Color("43a047") if code_input.length() == 4 else Color("9e9e9e")
					out.append(_b("key:" + keys[i], Rect2(60 + (i % 3) * 140, 250 + (i / 3) * 105, 130, 95), keys[i], col))
			out.append(_b("back", Rect2(v.x - 220, 30, 180, 70), "뒤로", Color("546e7a")))
		S.THEME:
			for i in 4:
				var th: String = D.THEME_ORDER[i]
				out.append(_b("theme:" + th, Rect2(40, 130 + i * 130, 480, 118), "", D.THEMES[th].floor.darkened(0.2)))
			out.append(_b("back", Rect2(v.x - 220, 30, 180, 70), "뒤로", Color("546e7a")))
		S.GENDER:
			out.append(_b("g:m", Rect2(40, 220, 230, 160), "남자", Color("1e88e5")))
			out.append(_b("g:f", Rect2(290, 220, 230, 160), "여자", Color("ec407a")))
			out.append(_b("next", Rect2(40, v.y - 140, 480, 100), "다음", Color("43a047")))
			if solo:
				out.append(_b("back", Rect2(v.x - 220, 30, 180, 70), "뒤로", Color("546e7a")))
		S.ROLE:
			var cs := D.chars(theme, gender)
			for i in cs.size():
				var c: Array = cs[i]
				var col := Color("f9a825") if c[2] == "esc" else Color("c62828")
				if not pick.is_empty() and pick[0] == c[0]:
					col = col.lightened(0.25)
				out.append(_b("role:%d" % i, Rect2(40, 150 + i * 120, 480, 105), c[1], col))
			out.append(_b("go", Rect2(40, v.y - 140, 480, 100), "시작!" if solo else "이걸로 할래!", Color("43a047")))
			if solo or am_host:
				out.append(_b("back", Rect2(v.x - 220, 30, 180, 70), "뒤로", Color("546e7a")))
		S.LOBBY:
			if net.is_host:
				out.append(_b("start", Rect2(40, v.y - 140, 480, 100), "게임 시작!", Color("43a047")))
			out.append(_b("change", Rect2(40, v.y - 260, 230, 90), "캐릭터 바꾸기", Color("8e24aa")))
			out.append(_b("talk", Rect2(290, v.y - 260, 230, 90), "말하기", Color("ec407a")))
			out.append(_b("leave", Rect2(v.x - 220, 30, 180, 70), "나가기", Color("546e7a")))
		S.PLAY:
			out.append(_b("shop", Rect2(v.x - 190, v.y - 150, 160, 120), "상점", Color("f9a825")))
			out.append(_b("rest", Rect2(v.x - 190, v.y - 260, 160, 90), "쉬기", Color("26a69a")))
			if game and game.me != null and game.me.team == "esc" and not game.me.out:
				out.append(_b("dig", Rect2(v.x - 340, v.y - 270, 140, 100), "그만 파기" if game.me.digging else "땅 파기", Color("6d4c41") if not game.me.digging else Color("d84315")))
			if not solo:
				out.append(_b("talk", Rect2(v.x - 190, v.y - 370, 160, 90), "말하기", Color("ec407a")))
			var i := 0
			for it in D.items(my_team(), theme):
				var n: int = inv.get(my_team() + ":" + it.id, 0)
				if n <= 0:
					continue
				out.append(_b("use:" + it.id, Rect2(v.x - 190 - (i + 1) * 150, v.y - 140, 140, 110), SHORT.get(it.id, it.id) + " x%d" % n, Color("5e35b1")))
				i += 1
		S.SHOP:
			var items := D.items(my_team(), theme)
			for k in items.size():
				out.append(_b("buy:" + items[k].id, Rect2(cx + 230, 150 + k * 115, 180, 90), "%d원" % items[k].price, Color("43a047") if money >= items[k].price else Color("9e9e9e")))
			out.append(_b("close", Rect2(cx - 120, v.y - 110, 240, 80), "닫기", Color("546e7a")))
		S.CHAT:
			var ph: Array = PHRASES[my_team()]
			for i in ph.size():
				out.append(_b("say:%d" % i, Rect2(cx - 470 + (i % 4) * 237, v.y - 330 + (i / 4) * 95, 225, 82), ph[i], Color("ad1457")))
			out.append(_b("type", Rect2(cx - 470, v.y - 140, 460, 82), "직접 쓰기", Color("6a1b9a")))
			out.append(_b("chat_close", Rect2(cx + 10, v.y - 140, 460, 82), "닫기", Color("546e7a")))
		S.PAUSE:
			out.append(_b("resume", Rect2(cx - 250, v.y * 0.55, 240, 100), "계속하기", Color("43a047")))
			out.append(_b("menu", Rect2(cx + 10, v.y * 0.55, 240, 100), "그만하기", Color("546e7a")))
		S.RESULT:
			if solo or net.is_host:
				out.append(_b("again", Rect2(cx - 250, v.y - 200, 240, 100), "다시 하기", Color("43a047")))
			out.append(_b("menu", Rect2(cx + 10, v.y - 200, 240, 100), "처음으로", Color("546e7a")))
	return out


func _b(id: String, r: Rect2, label: String, col: Color) -> Dictionary:
	return {"id": id, "rect": r, "label": label, "col": col}


func press(id: String) -> void:
	match id:
		"solo":
			solo = true
			set_state(S.THEME)
		"multi":
			solo = false
			set_state(S.MULTI)
		"host":
			am_host = true
			set_state(S.THEME)
		"join":
			am_host = false
			code_input = ""
			set_state(S.JOIN)
		"back":
			match state:
				S.MULTI, S.THEME:
					if state == S.THEME and not solo:
						set_state(S.MULTI)
					else:
						set_state(S.TITLE)
				S.JOIN:
					net.leave()
					set_state(S.MULTI)
				S.GENDER:
					set_state(S.THEME)
				S.ROLE:
					set_state(S.GENDER if theme == "school" else S.THEME)
		"next":
			set_state(S.ROLE)
			_pick_default()
		"go":
			if pick.is_empty():
				return
			if solo:
				start_solo()
			else:
				if am_host and net.status == "idle":
					host_room()
				_send_me()
				set_state(S.LOBBY)
		"start":
			var ready := true
			for pid in lobby:
				if not lobby[pid].has("team"):
					ready = false
			if not ready:
				show_toast("아직 캐릭터를 고르는 친구가 있어요")
				return
			start_net_game()
		"change":
			set_state(S.GENDER if theme == "school" else S.ROLE)
		"leave", "menu":
			to_menu()
		"shop":
			set_state(S.SHOP)
			if solo:
				game.paused = true
		"rest":
			_req_pause(true)
		"dig":
			if game:
				game.set_dig(not game.me.digging)
		"talk":
			chat_ret = state
			set_state(S.CHAT)
		"chat_close":
			set_state(chat_ret)
		"type":
			_type_chat()
		"resume":
			_req_pause(false)
		"close":
			set_state(S.PLAY)
			game.paused = false
		"again":
			if solo:
				start_solo()
			else:
				start_net_game()
		_:
			if id.begins_with("theme:"):
				theme = id.substr(6)
				_preview_theme(theme)
				if theme == "school":
					set_state(S.GENDER)
					_set_preview_model("student_" + gender)
				else:
					set_state(S.ROLE)
					_pick_default()
			elif id.begins_with("g:"):
				gender = id.substr(2)
				_set_preview_model("student_" + gender)
			elif id.begins_with("role:"):
				pick = D.chars(theme, gender)[int(id.substr(5))]
				_set_preview_model(pick[3])
			elif id.begins_with("key:"):
				var k := id.substr(4)
				if k == "지우기":
					code_input = code_input.substr(0, max(0, code_input.length() - 1))
				elif k == "참가":
					if code_input.length() == 4:
						join_room(code_input)
				elif code_input.length() < 4:
					code_input += k
			elif id.begins_with("say:"):
				send_chat(PHRASES[my_team()][int(id.substr(4))])
				set_state(chat_ret)
			elif id.begins_with("buy:"):
				_buy(id.substr(4))
			elif id.begins_with("use:"):
				_use(id.substr(4))


# ------------------------------------------------------------------ 말하기

func _type_chat() -> void:
	if not OS.has_feature("web"):
		show_toast("직접 쓰기는 웹에서 돼요")
		return
	var r = JavaScriptBridge.eval("(function(){var s=window.prompt('하고 싶은 말을 쓰세요 (40자)','');return s===null?'':s;})()", true)
	var txt := str(r).strip_edges()
	set_state(chat_ret)
	if txt != "":
		send_chat(txt)


func send_chat(txt: String) -> void:
	txt = txt.substr(0, 40)
	if net.is_host:
		_broadcast_chat("host", txt)
	else:
		net.send(net_host_id(), {"t": "chat", "s": txt})


## 방장: 모두에게 전한다 (누가 말했는지와 캐릭터 번호 붙여서)
func _broadcast_chat(pid: String, txt: String) -> void:
	var nm: String = lobby.get(pid, {}).get("name", "친구")
	var aid := -1
	if game:
		for a in game.actors:
			if a.pid == pid:
				aid = a.id
	net.send("*", {"t": "chat", "n": nm, "a": aid, "s": txt})
	show_chat(nm, aid, txt, pid == "host")


func show_chat(nm: String, aid: int, txt: String, mine: bool) -> void:
	chat_log.append([nm + ("(나)" if mine else ""), txt, 9.0])
	if chat_log.size() > 6:
		chat_log.pop_front()
	if game and aid >= 0:
		game.bubble(aid, txt)
	print("[chat] ", nm, ": ", txt)


## 쉬기: 혼자면 바로, 같이 하면 모두 같이 멈춘다
func _req_pause(on: bool) -> void:
	if solo or net.is_host:
		set_pause(on, "나")
	else:
		net.send(net_host_id(), {"t": "pause", "on": on})


func set_pause(on: bool, who: String) -> void:
	if game == null or not state in [S.PLAY, S.SHOP, S.PAUSE]:
		return
	game.paused = on
	joy_finger = -1
	joy_vec = Vector2.ZERO
	set_state(S.PAUSE if on else S.PLAY)
	pause_by = who
	if not solo and net.is_host:
		net.send("*", {"t": "pause", "on": on, "by": who})


func _buy(k: String) -> void:
	for it in D.items(my_team(), theme):
		if it.id == k:
			if money < it.price:
				show_toast("돈이 모자라요!")
				return
			money -= it.price
			var key := my_team() + ":" + k
			inv[key] = inv.get(key, 0) + 1
			show_toast("%s 샀어요!" % it.name)
			save()


func _use(k: String) -> void:
	var key := my_team() + ":" + k
	if inv.get(key, 0) <= 0 or game == null:
		return
	var why: String = game.can_use(k)
	if why != "":
		show_toast(why)
		return
	inv[key] -= 1
	game.use_item(k)
	save()
	var names := {"speed": "빨라졌다!", "hide": "몸을 숨겼다!", "dig": "벽을 부숴 길을 만들었다!", "wall": "벽을 세웠다!", "trap": "덫을 놓았다!", "radar": "도망자 위치가 보인다!"}
	notify(names.get(k, ""))


# ------------------------------------------------------------------ 입력

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if state == S.JOIN and event.keycode >= KEY_0 and event.keycode <= KEY_9:
			press("key:%d" % (event.keycode - KEY_0))
		elif event.keycode in [KEY_ENTER, KEY_T] and state in [S.PLAY, S.LOBBY] and not solo:
			press("talk")
		elif event.keycode == KEY_G and state == S.PLAY and game and game.me != null:
			game.set_dig(not game.me.digging)
		elif event.keycode in [KEY_P, KEY_ESCAPE] and state in [S.PLAY, S.PAUSE]:
			_req_pause(state == S.PLAY)
		elif state == S.PLAY and event.keycode >= KEY_1 and event.keycode <= KEY_4:
			var its := D.items(my_team(), theme)
			var i: int = event.keycode - KEY_1
			if i < its.size():
				_use(its[i].id)
		return
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return
	var p: Vector2 = ui.make_input_local(event).position
	if event is InputEventScreenTouch:
		if event.pressed:
			for b in buttons():
				if b.rect.has_point(p):
					press(b.id)
					return
			if state == S.PLAY and p.x < view.x * 0.55 and joy_finger < 0:
				joy_finger = event.index
				joy_origin = p
				joy_vec = Vector2.ZERO
		elif event.index == joy_finger:
			joy_finger = -1
			joy_vec = Vector2.ZERO
	elif event.index == joy_finger:
		var off := p - joy_origin
		if off.length() > 90.0:
			joy_origin = p - off.normalized() * 90.0
			off = p - joy_origin
		joy_vec = off / 90.0 if off.length() > 10.0 else Vector2.ZERO


# ------------------------------------------------------------------ 그리기

func _txt(p: Vector2, s: String, size := 32, col := Color.WHITE, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0, outline := true) -> void:
	if outline:
		ui.draw_string_outline(font, p, s, align, w, size, 8, Color(0, 0, 0, 0.75))
	ui.draw_string(font, p, s, align, w, size, col)


func _panel(r: Rect2, col := Color(0, 0, 0, 0.55)) -> void:
	ui.draw_rect(r, col)


func _button(b: Dictionary) -> void:
	var r: Rect2 = b.rect
	ui.draw_rect(Rect2(r.position + Vector2(0, 6), r.size), b.col.darkened(0.45))
	ui.draw_rect(r, b.col)
	ui.draw_rect(Rect2(r.position, Vector2(r.size.x, r.size.y * 0.35)), Color(1, 1, 1, 0.12))
	if b.label != "":
		var fs := 44 if r.size.y >= 95 else (34 if r.size.y >= 70 else 28)
		if b.label.length() > 7 and r.size.x < 200:
			fs = 26
		_txt(Vector2(r.position.x, r.position.y + r.size.y * 0.5 + fs * 0.36), b.label, fs, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)


func _draw_ui() -> void:
	var v := view
	match state:
		S.TITLE:
			_txt(Vector2(60, 140), "탈출 3D", 110, Color("ffeb3b"))
			_txt(Vector2(64, 200), "학교 / 감옥 / 동물원에서 몰래 빠져나가기!", 32)
			_txt(Vector2(60, 250), "가진 돈 %d원" % money, 30, Color("fff59d"))
		S.MULTI:
			_txt(Vector2(60, 140), "같이 하기", 80, Color("ffeb3b"))
			_txt(Vector2(64, 190), "방을 만들고 코드를 친구에게 알려 주세요 (최대 8명)", 28)
		S.JOIN:
			_txt(Vector2(60, 110), "친구 방 코드 4자리", 50, Color("ffeb3b"))
			_panel(Rect2(60, 140, 410, 90))
			for i in 4:
				var ch: String = code_input[i] if i < code_input.length() else "_"
				_txt(Vector2(60 + i * 102, 210), ch, 64, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 102)
			if net.status == "connecting":
				_txt(Vector2(60, 320), "연결하는 중...", 48)
			elif net.status == "joined":
				_txt(Vector2(60, 320), "연결됐어요! 방장이 배경을 고르는 중...", 36)
			elif net.status == "error":
				_txt(Vector2(560, 300), "연결 실패: " + net.error, 30, Color("ff8a80"))
		S.THEME:
			_txt(Vector2(40, 100), "배경을 고르세요", 64, Color("ffeb3b"))
		S.GENDER:
			_txt(Vector2(40, 120), "학교: 남자, 여자 중에 고르세요", 48, Color("ffeb3b"))
			var sel := Rect2(40, 220, 230, 160) if gender == "m" else Rect2(290, 220, 230, 160)
			ui.draw_rect(sel.grow(8), Color("ffeb3b"), false, 8.0)
		S.ROLE:
			_txt(Vector2(40, 110), "%s: 누가 될까요?" % D.THEMES[theme].name, 52, Color("ffeb3b"))
			var cs := D.chars(theme, gender)
			for i in cs.size():
				var r := Rect2(40, 150 + i * 120, 480, 105)
				if not pick.is_empty() and pick[0] == cs[i][0]:
					ui.draw_rect(r.grow(6), Color("ffeb3b"), false, 8.0)
			if theme == "zoo":
				_txt(Vector2(560, v.y - 60), "동물원은 동물만 될 수 있어요! 사육사를 피해 도망쳐요", 26)
		S.LOBBY:
			_draw_lobby()
		S.PLAY, S.SHOP:
			_draw_hud()
			if state == S.SHOP:
				_draw_shop()
		S.PAUSE:
			_draw_hud()
			ui.draw_rect(Rect2(Vector2.ZERO, v), Color(0, 0, 0, 0.6))
			_txt(Vector2(0, v.y * 0.35), "쉬는 중...", 110, Color("80cbc4"), HORIZONTAL_ALIGNMENT_CENTER, v.x)
			var sub := "푹 쉬고 다시 해요!"
			if not solo:
				sub = "%s(이)가 쉬기를 눌렀어요. 모두 멈췄어요" % pause_by
			_txt(Vector2(0, v.y * 0.35 + 70), _josa(sub), 36, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, v.x)
		S.RESULT:
			_draw_hud()
			ui.draw_rect(Rect2(Vector2.ZERO, v), Color(0, 0, 0, 0.55))
			_txt(Vector2(0, 220), "승리!" if result_win else "패배...", 120, Color("ffeb3b") if result_win else Color("90caf9"), HORIZONTAL_ALIGNMENT_CENTER, v.x)
			var lines := result_msg.split("\n")
			for i in lines.size():
				_txt(Vector2(0, 300 + i * 50), lines[i], 40, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, v.x)
			if not solo and not net.is_host:
				_txt(Vector2(0, v.y - 230), "방장이 다시 시작하면 같이 시작해요", 28, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, v.x)
	if state == S.CHAT:
		if chat_ret == S.LOBBY:
			_draw_lobby()
		else:
			_draw_hud()
		ui.draw_rect(Rect2(0, v.y - 360, v.x, 360), Color(0, 0, 0, 0.6))
		_txt(Vector2(v.x * 0.5 - 470, v.y - 345), "무슨 말을 할까요?", 30, Color("f8bbd0"))
	if not solo and state in [S.PLAY, S.LOBBY, S.CHAT, S.SHOP]:
		var y0 := 330.0 if state != S.LOBBY else 330.0
		var x0 := 24.0 if state != S.LOBBY else 40.0
		for i in chat_log.size():
			var c: Array = chat_log[i]
			var a: float = clamp(c[2], 0.0, 1.0) if state != S.CHAT else 1.0
			var line := "%s: %s" % [c[0], c[1]]
			var tw := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
			ui.draw_rect(Rect2(x0 - 8, y0 - 26 + i * 38, tw + 16, 34), Color(0, 0, 0, 0.45 * a))
			_txt(Vector2(x0, y0 + i * 38), line, 26, Color(1, 0.9, 0.95, a), HORIZONTAL_ALIGNMENT_LEFT, -1, false)
	for b in buttons():
		_button(b)
	# 역할 칸 위 글자/테마 카드 글자는 버튼 위에 다시
	if state == S.THEME:
		for i in 4:
			var th: Dictionary = D.THEMES[D.THEME_ORDER[i]]
			var r := Rect2(40, 130 + i * 130, 480, 118)
			_txt(r.position + Vector2(24, 56), th.name, 50)
			_txt(r.position + Vector2(24, 98), th.desc, 24)
	if state == S.ROLE:
		var cs := D.chars(theme, gender)
		for i in cs.size():
			var r := Rect2(40, 150 + i * 120, 480, 105)
			var team_txt := "몰래 탈출하기" if cs[i][2] == "esc" else "탈출 못 하게 막기"
			_txt(Vector2(r.position.x, r.end.y - 12), team_txt, 22, Color(1, 1, 1, 0.9), HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 20)
	if toast_t > 0.0:
		var tw := font.get_string_size(toast, HORIZONTAL_ALIGNMENT_LEFT, -1, 34).x + 60
		var tr := Rect2((v.x - tw) * 0.5, v.y * 0.42, tw, 64)
		ui.draw_rect(tr, Color(0, 0, 0, 0.8))
		_txt(tr.position + Vector2(0, 45), toast, 34, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, tw)


func _draw_lobby() -> void:
	var v := view
	_txt(Vector2(40, 100), "방 코드", 40, Color("ffeb3b"))
	_txt(Vector2(200, 105), code if code != "" else "....", 80, Color.WHITE)
	_txt(Vector2(40, 150), "배경: %s" % D.THEMES[theme].name, 32)
	_txt(Vector2(40, 195), "친구에게 코드를 알려 주세요 (최대 8명)", 26)
	_txt(Vector2(40, 235), "지금 %d명" % lobby.size(), 34, Color("a5d6a7"))
	if net.status == "connecting":
		_txt(Vector2(40, 280), "방을 여는 중...", 30, Color("fff59d"))
	elif net.status == "error":
		_txt(Vector2(40, 280), "연결 문제: " + net.error, 30, Color("ff8a80"))
	var i := 0
	for pid in lobby:
		var p: Dictionary = lobby[pid]
		var r := Rect2(v.x - 600, 150 + i * 62, 560, 56)
		_panel(r)
		var me_mark := " (나)" if (net.is_host and pid == "host") or (not net.is_host and pid == net.my_id) else ""
		_txt(r.position + Vector2(16, 40), p.name + me_mark, 32, Color("fff59d"))
		var role_txt: String = p.get("cname", "고르는 중...")
		_txt(r.position + Vector2(220, 40), role_txt, 32, Color("ffcc80") if p.get("team", "") == "esc" else Color("ff8a80"))
		i += 1
	if not net.is_host:
		_txt(Vector2(40, v.y - 60), "방장이 시작하길 기다리는 중...", 30)


func _draw_hud() -> void:
	if game == null:
		return
	var v := view
	var th: Dictionary = D.THEMES[game.cfg.theme]
	# 위쪽 정보
	_panel(Rect2(0, 0, v.x, 64), Color(0, 0, 0, 0.45))
	var tl: int = max(0, int(ceil(game.time_left)))
	_txt(Vector2(20, 46), "%d:%02d" % [tl / 60, tl % 60], 40, Color("ff8a80") if tl < 30 else Color.WHITE)
	_txt(Vector2(128, 44), "밤" if game.night else "낮", 30, Color("b39ddb") if game.night else Color("ffe082"))
	var kx := 190.0
	_txt(Vector2(kx, 44), th.key, 28)
	for k in 3:
		var got: bool = k < 3 - game.keys_left.size()
		ui.draw_circle(Vector2(kx + 150 + k * 40, 32), 15, Color("ffca28") if got else Color(1, 1, 1, 0.25))
	if game.exit_open:
		_txt(Vector2(kx + 290, 44), "%s 열림!" % th.exit_name, 30, Color("a5d6a7"))
	_txt(Vector2(v.x - 470, 44), "돈 %d원" % money, 32, Color("fff59d"))
	if game.me != null:
		var team_name: String = th.esc_team if game.me.team == "esc" else th.grd_team
		if game.me.team == "esc":
			var hearts := ""
			for i in max(0, game.me.lives):
				hearts += "♥"
			_txt(Vector2(v.x - 300, 44), "%s %s" % [team_name, hearts if not game.me.out else "탈락(관전)"], 30, Color("ff8a80"))
		else:
			_txt(Vector2(v.x - 300, 44), "%s  남은 도망자 %d" % [team_name, game.esc_alive()], 28, Color("ff8a80"))
	_draw_minimap()
	if game.lunch_left > 0.0:
		var br := Rect2(v.x * 0.5 - 270, v.y - 96, 540, 52)
		_panel(br, Color(1.0, 0.6, 0.1, 0.85))
		_txt(br.position + Vector2(0, 37), "점심시간! %s에 밥이 있어요  %d초" % [th.lunch, int(ceil(game.lunch_left))], 28, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, br.size.x)
	# 알림
	for i in notes.size():
		var n: Array = notes[i]
		var a: float = min(1.0, n[1])
		_txt(Vector2(24, 110 + i * 38), n[0], 28, Color(1, 1, 1, a))
	# 조이스틱
	if state == S.PLAY:
		if joy_finger >= 0:
			ui.draw_circle(joy_origin, 90, Color(1, 1, 1, 0.15))
			ui.draw_circle(joy_origin + joy_vec * 90.0, 40, Color(1, 1, 1, 0.45))
		else:
			ui.draw_circle(Vector2(170, v.y - 160), 90, Color(1, 1, 1, 0.08))
			ui.draw_circle(Vector2(170, v.y - 160), 40, Color(1, 1, 1, 0.2))
			_txt(Vector2(80, v.y - 40), "왼쪽을 끌어서 움직여요", 24, Color(1, 1, 1, 0.6))
	if game.me != null and game.me.digging:
		var hl: Array = game.hole_near(game.me.pos)
		var pr: float = hl[3] if not hl.is_empty() else 0.0
		var bw := 420.0
		var bp := Vector2(v.x * 0.5 - bw * 0.5, v.y * 0.62)
		_panel(Rect2(bp - Vector2(10, 46), Vector2(bw + 20, 80)), Color(0, 0, 0, 0.55))
		_txt(bp + Vector2(0, -12), "땅굴 파는 중... %d%%" % int(pr * 100.0), 30, Color("ffcc80"), HORIZONTAL_ALIGNMENT_CENTER, bw)
		ui.draw_rect(Rect2(bp + Vector2(0, 2), Vector2(bw, 18)), Color(1, 1, 1, 0.2))
		ui.draw_rect(Rect2(bp + Vector2(0, 2), Vector2(bw * pr, 18)), Color("ff9800"))
	if game.me != null and game.me.stun_t > 0.0:
		_txt(Vector2(0, v.y * 0.6), "덫에 걸렸다!", 60, Color("ff8a80"), HORIZONTAL_ALIGNMENT_CENTER, v.x)
	if game.paused and state == S.SHOP:
		pass


func _draw_minimap() -> void:
	var v := view
	var lvv = game.lv
	var cs := 6.0
	var o := Vector2(v.x - lvv.w * cs - 16, 76)
	_panel(Rect2(o - Vector2(6, 6), Vector2(lvv.w * cs + 12, lvv.h * cs + 12)), Color(0, 0, 0, 0.5))
	for y in lvv.h:
		for x in lvv.w:
			var c: int = lvv.g[y * lvv.w + x]
			var col := Color(0, 0, 0, 0)
			if c == D.WALL:
				col = Color(1, 1, 1, 0.55)
			elif c == D.HOUSE:
				col = Color(0.85, 0.55, 0.35, 0.8)
			elif c == D.BARS or c == D.BUILT:
				col = Color(1, 0.8, 0.5, 0.5)
			elif c == D.EXIT:
				col = Color("66bb6a") if game.exit_open else Color("ef6c00")
			if col.a > 0.0:
				ui.draw_rect(Rect2(o + Vector2(x, y) * cs, Vector2(cs, cs)), col)
	if lvv.lunch.size.x > 0:
		var lr: Rect2i = lvv.lunch
		var lc := Color("ffb74d") if game.lunch_left > 0.0 and int(game.t * 3.0) % 2 == 0 else Color(1, 0.7, 0.3, 0.5)
		ui.draw_rect(Rect2(o + Vector2(lr.position) * cs, Vector2(lr.size) * cs), lc, false, 2.0)
	if game.me != null and game.me.team == "esc":
		for hl in game.holes:
			ui.draw_circle(o + Vector2(hl[1], hl[2]) / D.S * cs, 3.5, Color("a1887f"))
	for i in game.keys_left:
		var k: Vector2i = lvv.keys[i]
		ui.draw_circle(o + (Vector2(k) + Vector2(0.5, 0.5)) * cs, 4, Color("ffca28"))
	for a in game.actors:
		if a.out:
			continue
		var show: bool = a == game.me or (game.me != null and a.team == game.me.team)
		if game.me != null and game.me.team == "grd" and a.team == "esc" and game.radar_t > 0.0:
			show = true
		if not show:
			continue
		var p: Vector2 = o + a.pos / D.S * cs
		var col2 := Color("ffeb3b") if a.team == "esc" else Color("ff5252")
		if a == game.me:
			col2 = Color("40c4ff")
		ui.draw_circle(p, 5 if a == game.me else 4, col2)
	if game.radar_t > 0.0:
		_txt(o + Vector2(0, lvv.h * cs + 34), "레이더 %d초" % int(ceil(game.radar_t)), 24, Color("ff8a80"))


func _draw_shop() -> void:
	var v := view
	var cx := v.x * 0.5
	ui.draw_rect(Rect2(Vector2.ZERO, v), Color(0, 0, 0, 0.6))
	var pr := Rect2(cx - 440, 70, 880, v.y - 100)
	ui.draw_rect(pr, Color("263238"))
	_txt(Vector2(cx - 420, 125), "상점", 52, Color("ffeb3b"))
	_txt(Vector2(cx + 100, 125), "가진 돈 %d원" % money, 36, Color("fff59d"))
	if not solo:
		_txt(Vector2(cx - 300, 125), "(같이 할 때는 게임이 멈추지 않아요!)", 22)
	var items := D.items(my_team(), theme)
	for k in items.size():
		var it: Dictionary = items[k]
		var r := Rect2(cx - 420, 150 + k * 115, 840, 100)
		ui.draw_rect(r, Color("37474f"))
		_txt(r.position + Vector2(24, 46), it.name, 36, Color.WHITE)
		_txt(r.position + Vector2(24, 84), it.desc, 26, Color("b0bec5"))
		var n: int = inv.get(my_team() + ":" + it.id, 0)
		_txt(r.position + Vector2(480, 64), "가진 수 %d" % n, 28, Color("fff59d"))
	_txt(Vector2(cx - 420, v.y - 125), "산 물건은 오른쪽 아래 버튼으로 써요 (키보드 1~4)", 24, Color("b0bec5"))
