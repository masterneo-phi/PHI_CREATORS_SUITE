extends SceneTree
## 第29段: 時間帯 (phi.fd の :D 行とスイッチ動作71)。
## :D 行の読み書き往復・未編集バイト保持・* と個別の優先・
## クエスト条件・未知値の保持、動作71 の往復、条件91+self 警告、
## マップエディタの時間帯 UI が組み立てられることを検証する。

var _checks := 0
var _failures := 0


func _check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Cp932.ensure_loaded()
	# --- :D 行の読み取りと未編集バイト保持 ---
	var fd_text := "00010203\n00010203\n" \
			+ ":E 00 00 Town\n" \
			+ ":E 01 00 Dungeon\n" \
			+ ":S 00 Town\n" \
			+ ":D * on\n" \
			+ ":D 01 off\n" \
			+ ":D 02 night z03 day\n" \
			+ ":D 03 futuremode xyz\n" \
			+ ".\n"
	var fd := PhiFd.parse(Cp932.encode(fd_text), 4, 2)
	_check(not fd.is_dirty(), "fd clean after parse")
	_check(fd.serialize() == Cp932.encode(fd_text),
			"fd unedited bytes preserved")
	_check(fd.find_d("*") >= 0, "find_d star")
	_check(fd.find_d("01") >= 0, "find_d area")
	_check(fd.find_d("0f") < 0, "find_d missing")
	# 個別指定が * に優先し、未指定エリアは * を受ける
	var t0 := fd.tod_for_code(0)
	_check(String(t0["mode"]) == "on" and String(t0["source"]) == "star",
			"star applies to unspecified area")
	var t1 := fd.tod_for_code(1)
	_check(String(t1["mode"]) == "off"
			and String(t1["source"]) == "area",
			"individual off beats star on")
	var t2 := fd.tod_for_code(2)
	_check(String(t2["mode"]) == "night"
			and String(t2["cond_var"]) == "z03"
			and String(t2["cond_mode"]) == "day",
			"quest condition parsed")
	var t3 := fd.tod_for_code(3)
	_check(bool(t3["unknown"]), "unknown :D value kept as unknown")
	_check(fd.tod_label(0) == "時間帯ON(*)", "label star: " + fd.tod_label(0))
	_check(fd.tod_label(2) == "常夜→z03で昼", "label quest: " + fd.tod_label(2))

	# 未指定 (行なし) は OFF 相当で、ラベルも空
	var fd2 := PhiFd.parse(Cp932.encode(
			"0001\n0001\n:E 00 00 Town\n.\n"), 2, 2)
	_check(String(fd2.tod_for_code(0)["mode"]) == ""
			and String(fd2.tod_for_code(0)["source"]) == "none",
			"unspecified is none")
	_check(fd2.tod_label(0) == "", "unspecified label empty")

	# --- :D 行の変更・追加・削除と dirty ---
	fd.set_tod("01", "evening")
	_check(fd.is_dirty(), "dirty after set_tod change")
	var out := Cp932.decode(fd.serialize())
	_check(out.contains(":D 01 evening\n"), "changed line written")
	_check(out.contains(":D * on\n"), "star line untouched")
	_check(out.contains(":D 03 futuremode xyz\n"),
			"unknown line preserved after edit elsewhere")
	_check(out.contains(":S 00 Town\n"), ":S line untouched")
	fd.set_tod("05", "night", "x10", "morning")
	out = Cp932.decode(fd.serialize())
	_check(out.contains(":D 05 night x10 morning\n"),
			"added quest line with x var")
	_check(out.find(":D 05") < out.find("\n."),
			"added line before terminator")
	fd.set_tod("*", "")
	out = Cp932.decode(fd.serialize())
	_check(not out.contains(":D *"), "star line deleted")
	_check(fd.find_d("*") < 0, "star gone from model")
	_check(String(fd.tod_for_code(0)["source"]) == "none",
			"area falls back to unspecified after star delete")
	fd.set_tod("02", "")
	out = Cp932.decode(fd.serialize())
	_check(not out.contains(":D 02"), "quest line deleted")
	# 書き直したものを読み戻して往復
	var fd3 := PhiFd.parse(Cp932.encode(out), 4, 2)
	_check(fd3.serialize() == Cp932.encode(out), "fd reparse round trip")
	_check(String(fd3.tod_for_code(5)["cond_var"]) == "x10",
			"x var survives round trip")
	# 新規作成直後の fd でも :D を足せる
	var fd_new := PhiFd.create_new(4, 4)
	fd_new.set_tod("*", "on")
	_check(Cp932.decode(fd_new.serialize()).contains(":D * on\n"),
			"set_tod on create_new")

	# --- 動作71 の往復 ---
	var swt_text := ":S 001 001 91 99 99 19 00 001 001 71 \"tod world night\"\n" \
			+ ":S 002 002 03 \"hi\" 002 002 71 \"tod self evening 3000\"\n" \
			+ ":S 003 003 03 \"hi\" 003 003 71 \"tod area-self 02 flow evening>night 60000 then auto\"\n" \
			+ ":S 004 004 91 99 99 06 00 004 004 71 \"tod all clock 06:00 2000\"\n" \
			+ ":S 005 005 03 \"hi\" 005 005 71 \"chip area 02 Town_Night\"\n" \
			+ ":S 006 006 03 \"hi\" 006 006 71 \"chip self auto\"\n" \
			+ ".\n"
	var swt := PhiSwt.parse(PhiRawLines.from_bytes(Cp932.encode(swt_text)))
	_check(swt.serialize() == Cp932.encode(swt_text),
			"swt dd71 unedited bytes preserved")
	for i in 6:
		var rec := swt.records[i]
		_check(String(rec["kind"]) == "S"
				and int(rec["fields"]["dd"]) == 71,
				"dd71 parsed as S %d" % i)
		_check(PhiSwt.build_line(rec) == swt_text.split("\n")[i],
				"dd71 build round trip %d" % i)
	# フォーム編集 (touch) でも引用符文字列がそのまま再生成される
	var rec1: Dictionary = swt.records[1]
	rec1["fields"]["act"] = ["\"tod self night 1000\""]
	swt.touch(rec1)
	_check(PhiSwt.build_line(rec1).contains("71 \"tod self night 1000\""),
			"dd71 form edit rebuild")

	# --- 条件91 + self/area-self 警告 ---
	var warn_text := ":S 001 001 91 99 99 19 00 001 001 71 \"tod self night\"\n" \
			+ ":S 001 001 91 99 99 19 00 001 001 71 \"tod area-self 02 night\"\n" \
			+ ":S 001 001 91 99 99 19 00 001 001 71 \"tod world night\"\n" \
			+ ":S 001 001 91 99 99 19 00 001 001 71 \"tod area 02 night\"\n" \
			+ ":S 001 001 03 \"hi\" 001 001 71 \"tod self night\"\n" \
			+ ":S 001 001 91 99 99 19 00 001 001 71 \"chip self Town_Night\"\n" \
			+ ":S 001 001 03 \"hi\" 001 001 71 \"chip world Town_Night\"\n" \
			+ ".\n"
	var wswt := PhiSwt.parse(PhiRawLines.from_bytes(Cp932.encode(warn_text)))
	_check(PhiSwt.dd71_warning(wswt.records[0]) != "",
			"warn cc91 + tod self")
	_check(PhiSwt.dd71_warning(wswt.records[1]) != "",
			"warn cc91 + tod area-self")
	_check(PhiSwt.dd71_warning(wswt.records[2]) == "",
			"no warn cc91 + tod world")
	_check(PhiSwt.dd71_warning(wswt.records[3]) == "",
			"no warn cc91 + tod area")
	_check(PhiSwt.dd71_warning(wswt.records[4]) == "",
			"no warn player trigger + tod self")
	_check(PhiSwt.dd71_warning(wswt.records[5]) != "",
			"warn cc91 + chip self")
	_check(PhiSwt.dd71_warning(wswt.records[6]) != "",
			"warn chip world")

	# --- 名前とヘルプ ---
	_check(String(HelpTexts.DD_NAMES.get(71, "")).contains("時間帯"),
			"dd71 name registered")
	_check(HelpTexts.TOD_NOTE.contains("world")
			and HelpTexts.TOD_NOTE.contains("条件91")
			and HelpTexts.TOD_NOTE.contains(":D"),
			"tod help covers world/91/:D")
	_check(HelpTexts.TOD_FD_NOTE.contains("06-09")
			and HelpTexts.TOD_FD_NOTE.contains("z03"),
			"fd help covers schedule/quest")

	# --- スイッチエディタの警告表示 ---
	var sproject := WorldProject.new()
	sproject.swt = wswt
	var seditor = load("res://scripts/swt_editor.gd").new()
	root.add_child(seditor)
	seditor.setup(sproject)
	seditor._on_selected(0) # 条件91 + tod self
	_check(seditor._warn_label != null and seditor._warn_label.visible
			and seditor._warn_label.text.contains("条件91"),
			"swt editor shows cc91+self warning")
	seditor._on_selected(2) # 条件91 + tod world
	_check(not seditor._warn_label.visible,
			"swt editor hides warning for world")
	seditor.queue_free()

	# --- マップエディタの時間帯 UI ---
	var project := WorldProject.new()
	project.create_map(16)
	var editor = load("res://scripts/map_editor.gd").new()
	root.add_child(editor)
	editor.setup(project)
	var star_check := _find_check(editor, "全エリア時間帯ON")
	_check(star_check != null, "star checkbox exists")
	if star_check != null:
		star_check.button_pressed = true
		_check(project.fd.find_d("*") >= 0,
				"star checkbox writes :D * on")
		star_check.button_pressed = false
		_check(project.fd.find_d("*") < 0,
				"star checkbox clears :D *")
	editor.queue_free()

	print("stage29: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _find_check(node: Node, text_part: String) -> CheckBox:
	if node is CheckBox and (node as CheckBox).text.contains(text_part):
		return node
	for child in node.get_children():
		var found := _find_check(child, text_part)
		if found != null:
			return found
	return null
