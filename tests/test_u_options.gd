extends SceneTree
## :U オプション編集の回帰テスト。
## tokenize の戻り (Array[String]) へ set_* の戻りを代入する
## td_editor と同じ形で、型不一致で落ちないことを確認する。

var _checks := 0
var _failures := 0


func _check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	Cp932.ensure_loaded()
	# 数字つき (死亡ペナルティ DP)
	var tokens := UOptions.tokenize("AO WL DP0 DR3")
	tokens = UOptions.set_int(tokens, "DP", 3, 0)
	_check(UOptions.join(tokens) == "AO WL DR3 DP3", "DP3 set: " + UOptions.join(tokens))
	tokens = UOptions.set_int(tokens, "DP", 0, 0)
	_check(UOptions.join(tokens) == "AO WL DR3", "DP0 default removed")
	# 選択式 (死亡ペナルティ率 DR)
	var options := {"10": "", "1": "DR1", "2": "DR2", "3": "DR3", "5": "DR5"}
	tokens = UOptions.set_choice(tokens, options, "DR5")
	_check(UOptions.join(tokens) == "AO WL DR5", "DR5 set: " + UOptions.join(tokens))
	tokens = UOptions.set_choice(tokens, options, "")
	_check(UOptions.join(tokens) == "AO WL", "DR default removed")
	# フラグ (リミッタ DTO/DTX、初心者 DSO/DSX)
	tokens = UOptions.set_flag(tokens, "DTO", "DTX", true)
	_check(UOptions.join(tokens) == "AO WL DTO", "DTO set")
	tokens = UOptions.set_flag(tokens, "DTO", "DTX", false)
	_check(UOptions.join(tokens) == "AO WL DTX", "DTX set")
	# td_editor 経由: スピンを動かすと :U が書き換わり modified が立つ
	var td := PhiTd.load_file("res://tests/fixtures/realworld/phi.td")
	var proj := WorldProject.new()
	proj.td = td
	var ed = load("res://scripts/td_editor.gd").new()
	root.add_child(ed)
	ed.setup(proj)
	var sp: SpinBox = ed._u_controls["death_penalty"]
	sp.value = 3
	sp.value_changed.emit(3.0)
	_check(String(td.find_record("U")["fields"]["codes"]).contains("DP3"),
			"editor DP3: " + String(td.find_record("U")["fields"]["codes"]))
	_check(bool(td.find_record("U").get("modified", false)), "editor modified")
	print("test_u_options: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
