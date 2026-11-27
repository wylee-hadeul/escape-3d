extends Node
## 자동 테스트 봇.
##   godot --path . -- --autoplay [--fresh] [--theme=school|prison|zoo] [--role=0..2] [--gender=f] [--rounds=N] [--time=SEC] [--shots=DIR]
## 웹: ?autoplay&host=CODE 또는 &join=CODE (&theme=..&role=..)

const D = preload("res://scripts/data.gd")

var main
var cd := 0.6
var elapsed := 0.0
var theme := "school"
var role := 0
var gender := "m"
var rounds := 1
var played := 0
var time_limit := 200.0
var shots_dir := ""
var shot_n := 0
var last_state := -1
var net_role := ""
var room := ""
var buy_t := 8.0
var shot_t := 6.0
var results: Array = []
var need := 2
var inhouse := false
var pause_t := 15.0
var paused_once := false


func _ready() -> void:
	process_priority = -10
	var args: Array = OS.get_cmdline_user_args()
	if OS.has_feature("web"):
		args = []
		for part in str(JavaScriptBridge.eval("location.search", true)).trim_prefix("?").split("&"):
			args.append("--" + part)
		time_limit = 9999.0
	for a in args:
		if a == "--fresh":
			DirAccess.remove_absolute(ProjectSettings.globalize_path("user://save_autoplay.cfg"))
			main.money = 50
			main.inv = {}
			main.levels = {}
		elif a.begins_with("--theme="):
			theme = a.substr(8)
		elif a.begins_with("--role="):
			role = int(a.substr(7))
		elif a.begins_with("--gender="):
			gender = a.substr(9)
		elif a.begins_with("--rounds="):
			rounds = int(a.substr(9))
		elif a.begins_with("--time="):
			time_limit = float(a.substr(7))
		elif a.begins_with("--shots="):
			shots_dir = a.substr(8)
			DirAccess.make_dir_recursive_absolute(shots_dir)
		elif a == "--inhouse":
			inhouse = true
		elif a.begins_with("--need="):
			need = int(a.substr(7))
		elif a.begins_with("--host="):
			net_role = "host"
			room = a.substr(7)
		elif a.begins_with("--join="):
			net_role = "join"
			room = a.substr(7)


func shot(tag: String) -> void:
	if shots_dir == "" or shot_n > 60:
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%03d_%s.png" % [shots_dir, shot_n, tag])
	shot_n += 1


func _publish() -> void:
	if not OS.has_feature("web"):
		return
	var g = main.game
	var info := {"state": main.S.keys()[main.state], "net": main.net.status, "lobby": main.lobby, "money": main.money,
		"results": results, "theme": main.theme}
	if g:
		info["time"] = g.time_left
		info["keys"] = g.keys_left.size()
		info["actors"] = g.actors.map(func(a): return [a.name, a.team, snappedf(a.pos.x, 0.1), snappedf(a.pos.y, 0.1), a.out])
	JavaScriptBridge.eval("window.__es = %s;" % JSON.stringify(info), true)


func _process(delta: float) -> void:
	elapsed += delta
	if elapsed > time_limit:
		print("[autoplay] time limit results=", results)
		get_tree().quit()
		return
	var S = main.S
	if main.state != last_state:
		last_state = main.state
		shot(S.keys()[main.state])
	if main.state == S.PLAY:
		shot_t -= delta
		if shot_t <= 0.0:
			shot_t = 12.0
			shot("play")
	cd -= delta
	if cd > 0.0:
		return
	cd = 0.4
	_publish()
	match main.state:
		S.TITLE:
			if played >= rounds:
				print("[autoplay] DONE results=", results)
				get_tree().quit()
				return
			main.press("solo" if net_role == "" else "multi")
		S.MULTI:
			main.press("host" if net_role == "host" else "join")
		S.JOIN:
			if main.net.status == "idle" or main.net.status == "error":
				main.code_input = room
				main.press("key:참가")
		S.THEME:
			main.press("theme:" + theme)
		S.GENDER:
			main.press("g:" + gender)
			main.press("next")
		S.ROLE:
			var cs := D.chars(main.theme, main.gender)
			main.press("role:%d" % min(role, cs.size() - 1))
			main.force_code = room
			main.press("go")
		S.LOBBY:
			if net_role == "host" and main.lobby.size() >= need:
				var ready := true
				for pid in main.lobby:
					if not main.lobby[pid].has("team"):
						ready = false
				if ready:
					main.press("start")
		S.CHAT:
			main.press("say:%d" % (randi() % 6))
		S.PAUSE:
			if net_role != "host":
				shot("pause")
				main.press("resume")
				cd = 3.0
		S.PLAY:
			if inhouse:
				var g = main.game
				if not g.lv.houses.is_empty() and g.bot:
					g.bot = false
					var r: Rect2i = g.lv.houses[0]
					g.me.pos = Vector2((r.position.x + r.size.x * 0.5) * 2.0, (r.position.y + 1.5) * 2.0)
					shot_t = 1.0
				return
			pause_t -= 0.4
			if pause_t <= 0.0 and not paused_once and net_role != "host":
				paused_once = true
				print("[autoplay] rest")
				main.press("rest")
				cd = 3.0
				return
			if net_role != "" and randf() < 0.02:
				main.press("talk")
				return
			buy_t -= 0.4
			if buy_t <= 0.0:
				buy_t = 9.0
				var its := D.items(main.my_team(), main.theme)
				var it: Dictionary = its[randi() % its.size()]
				if main.money >= it.price:
					main.press("shop")
					shot("shop")
					main.press("buy:" + it.id)
					main.press("close")
				for k in its:
					if main.inv.get(main.my_team() + ":" + k.id, 0) > 0 and main.game.can_use(k.id) == "":
						print("[autoplay] use ", k.id)
						main.press("use:" + k.id)
						break
		S.SHOP:
			main.press("close")
		S.RESULT:
			results.append([main.theme, main.my_team(), main.result_win, main.result_msg.split("\n")[0]])
			print("[autoplay] result ", results[-1], " money=", main.money)
			played += 1
			cd = 2.0
			if net_role == "":
				if played < rounds:
					main.press("again")
				else:
					main.press("menu")
			elif net_role == "host" and played < 50:
				main.press("again")
