extends RefCounted
## 테마/역할/아이템 데이터

## 칸 종류
const FLOOR := 0
const WALL := 1
const BARS := 2      # 쇠창살/울타리: 못 지나가지만 너머가 보인다
const PROP := 3      # 책상/나무: 못 지나가지만 너머가 보인다
const EXIT := 4      # 출구 (열쇠를 다 모으면 열림)
const BUILT := 5     # 지키는 쪽이 세운 벽 (잠시 뒤 사라짐)
const HOUSE := 6     # 집/창고/경비실 (못 지나가고 안 보임, 못 부숨)

const S := 2.0       # 한 칸 크기 (m)

const THEMES := {
	"school": {
		"name": "학교", "desc": "학생은 몰래 탈출, 선생님은 막기",
		"floor": Color("c9a26b"), "floor2": Color("bf9760"), "wall": Color("f1e6cf"), "wall_top": Color("6d9c6a"),
		"bars": Color("8d6e63"), "prop": Color("8d5a3b"), "exit": Color("43a047"), "sky": Color("9fd3f7"),
		"key": "교문 열쇠", "lunch": "급식실", "exit_name": "교문", "esc_team": "학생", "grd_team": "선생님",
	},
	"prison": {
		"name": "감옥", "desc": "도둑은 몰래 빠져나가고, 경찰은 막기",
		"floor": Color("8a8f96"), "floor2": Color("7f848b"), "wall": Color("5a5f66"), "wall_top": Color("3e4349"),
		"bars": Color("2b2b2b"), "prop": Color("6b5b4b"), "exit": Color("f9a825"), "sky": Color("4a5560"),
		"key": "감방 열쇠", "lunch": "식당", "exit_name": "탈출구", "esc_team": "도둑", "grd_team": "경찰",
	},
	"town": {
		"name": "그냥 마을", "desc": "동네에서 술래를 피해 마을 밖으로",
		"floor": Color("9ccc65"), "floor2": Color("93c25c"), "wall": Color("bcaaa4"), "wall_top": Color("8d6e63"),
		"bars": Color("fafafa"), "prop": Color("2e7d32"), "exit": Color("ef6c00"), "sky": Color("a5d8ff"),
		"key": "보물 열쇠", "lunch": "분식집", "exit_name": "마을 입구", "esc_team": "아이", "grd_team": "술래",
	},
	"zoo": {
		"name": "동물원", "desc": "동물이 되어 사육사를 피해 탈출",
		"floor": Color("7cb342"), "floor2": Color("72a83c"), "wall": Color("3f7d3a"), "wall_top": Color("2e6b2a"),
		"bars": Color("8d6e4b"), "prop": Color("2e7d32"), "exit": Color("ef6c00"), "sky": Color("a5d8ff"),
		"key": "우리 열쇠", "lunch": "매점", "exit_name": "정문", "esc_team": "동물", "grd_team": "사육사",
	},
}
const THEME_ORDER := ["school", "prison", "zoo", "town"]

## 고를 수 있는 캐릭터: [id, 이름, 팀(esc/grd), 모델]
static func chars(theme: String, gender: String) -> Array:
	match theme:
		"school":
			var g := "남" if gender == "m" else "여"
			return [["student", "%s학생" % g, "esc", "student_" + gender], ["teacher", "%s선생님" % g, "grd", "teacher_" + gender]]
		"prison":
			return [["thief", "도둑", "esc", "thief"], ["police", "경찰", "grd", "police"]]
		"town":
			return [["kid_m", "남자아이", "esc", "kid_m"], ["kid_f", "여자아이", "esc", "kid_f"], ["tagger", "술래", "grd", "tagger"]]
		"zoo":
			return [["dog", "강아지", "esc", "dog"], ["cat", "고양이", "esc", "cat"], ["monkey", "원숭이", "esc", "monkey"]]
	return []


static func guard_model(theme: String, i: int) -> String:
	match theme:
		"school": return "teacher_m" if i % 2 == 0 else "teacher_f"
		"prison": return "police"
		"zoo": return "keeper"
		"town": return "tagger"
	return "police"


static func escaper_model(theme: String, i: int) -> String:
	match theme:
		"school": return "student_m" if i % 2 == 0 else "student_f"
		"prison": return "thief"
		"zoo": return ["dog", "cat", "monkey"][i % 3]
		"town": return "kid_m" if i % 2 == 0 else "kid_f"
	return "thief"


## 상점 아이템 (팀별). 이름은 테마마다 조금씩 다르다
static func items(team: String, theme: String) -> Array:
	if team == "esc":
		var dig_name: String = {"school": "망치 (벽 부수기)", "prison": "숟가락 삽 (벽 뚫기)", "zoo": "땅파기 (벽 뚫기)", "town": "삽 (담 뚫기)"}[theme]
		var hide_name: String = {"school": "투명 망토", "prison": "어둠 숨기", "zoo": "나뭇잎 위장", "town": "상자 숨기"}[theme]
		return [
			{"id": "speed", "name": "빠른 신발", "price": 30, "desc": "6초 동안 빨라져요"},
			{"id": "hide", "name": hide_name, "price": 50, "desc": "6초 동안 안 보여요"},
			{"id": "dig", "name": dig_name, "price": 40, "desc": "앞의 벽을 없애 길을 만들어요"},
		]
	return [
		{"id": "speed", "name": "빠른 신발", "price": 30, "desc": "6초 동안 빨라져요"},
		{"id": "radar", "name": "CCTV" if theme != "zoo" else "망원경", "price": 40, "desc": "8초 동안 도망자 위치가 보여요"},
		{"id": "wall", "name": "벽 세우기", "price": 40, "desc": "앞에 벽을 세워 길을 막아요"},
		{"id": "trap", "name": "덫 놓기", "price": 30, "desc": "밟으면 3초 동안 못 움직여요"},
	]
