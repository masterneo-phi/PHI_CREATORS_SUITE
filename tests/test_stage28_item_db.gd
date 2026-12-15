extends SceneTree
## 第28段: アイテム・魔法データベースのインポート/エクスポート/マージ。
## 交換形式の往復、phi.ed / phi.crt からの定義抽出、重複・同名衝突の
## 3ポリシー、world からの収集 (ed/crt/swt) を検証する。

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
	# --- 交換形式の往復 (日本語名含む) ---
	var db := PhiItemDb.new()
	_check(db.add_entry("I",
			"Blizzard Lock-Ice Mace          6202 10 w 38 00 00 01"),
			"add item")
	_check(db.add_entry("M", "Windy Beams                     04 a *"),
			"add spell")
	_check(db.add_entry("I",
			"雪解けの鍵                      0212 08 w 32 00 00 01"),
			"add jp item")
	_check(not db.add_entry("I", "ただの文章です"), "reject junk item")
	_check(not db.add_entry("M", "Windy Beams                     4 a"),
			"reject bad effect width")
	var bytes := db.serialize()
	var db2 := PhiItemDb.parse_bytes(bytes)
	_check(db2.entries.size() == 3, "round trip count %d"
			% db2.entries.size())
	_check(db2.serialize() == bytes, "round trip bytes identical")
	_check(PhiItemDb.entry_name("I", String(db2.entries[2]["data"]))
			== "雪解けの鍵", "jp name survives")

	# --- phi.ed 形式 (確率付き) と phi.crt 形式の抽出 ---
	var ed_text := ":Goblin                          01 03 50 99 01 0100 0100 0000 0000 0000 010 010 01 00 24\n" \
			+ ":R 01 00001\n:G goblin\n" \
			+ ":M 50 Fire bolt                       02 f\n" \
			+ ":I 99 Rusty sword                     3202 10 n 12 00 00 00 -\n" \
			+ ":T 99 01 がおー\n.\n"
	var from_ed := PhiItemDb.parse_bytes(Cp932.encode(ed_text), "phi.ed")
	_check(from_ed.entries.size() == 2, "ed extract count %d"
			% from_ed.entries.size())
	_check(String(from_ed.entries[0]["kind"]) == "M", "ed spell kind")
	_check(PhiItemDb.entry_name("M", String(from_ed.entries[0]["data"]))
			== "Fire bolt", "ed spell name")
	_check(PhiItemDb.entry_name("I", String(from_ed.entries[1]["data"]))
			== "Rusty sword", "ed item name")
	var crt_text := ":L 0010\n" \
			+ ":P Silver sword                    3402 08 n 20 00 00 00\n" \
			+ ":S Iron ore                        0401 20 n 01 00 00 00\n" \
			+ ":S Silver ore                      0401 20 n 01 00 00 00\n.\n"
	var from_crt := PhiItemDb.parse_bytes(Cp932.encode(crt_text))
	_check(from_crt.entries.size() == 1, "crt extract only product %d"
			% from_crt.entries.size())

	# --- マージ: 重複は空白の揺れを吸収して飛ばす ---
	var base := PhiItemDb.new()
	base.add_entry("I", "Rusty sword                     3202 10 n 12 00 00 00 -")
	base.add_entry("M", "Fire bolt                       02 f")
	var incoming := PhiItemDb.new()
	incoming.add_entry("I", "Rusty sword  3202 10 n 12 00 00 00 -")
	incoming.add_entry("I", "New shield                      1501 12 n 00 10 05 00")
	incoming.add_entry("M", "Fire bolt                       03 f")
	var r := base.merge(incoming, "keep")
	_check(int(r["added"]) == 1, "keep: added %d" % int(r["added"]))
	_check(int(r["duplicate"]) == 1, "keep: duplicate %d"
			% int(r["duplicate"]))
	_check((r["conflicts"] as Array).size() == 1, "keep: conflict 1")
	_check(base.entries.size() == 3, "keep: total 3")
	_check(String(base.entries[1]["data"]).contains(" 02 f"),
			"keep: existing spell wins")

	# --- マージ: 上書き ---
	r = base.merge(incoming, "overwrite")
	_check(int(r["overwritten"]) == 1, "overwrite: 1")
	_check(String(base.entries[1]["data"]).contains(" 03 f"),
			"overwrite: incoming spell wins")
	_check(base.entries.size() == 3, "overwrite: total still 3")

	# --- マージ: 両方残す ---
	var incoming2 := PhiItemDb.new()
	incoming2.add_entry("M", "Fire bolt                       05 f")
	r = base.merge(incoming2, "both")
	_check(int(r["added"]) == 1, "both: added")
	_check((r["conflicts"] as Array).size() == 1, "both: conflict noted")
	_check(base.entries.size() == 4, "both: total 4")
	# 両方残した後も完全一致は重複になる
	r = base.merge(incoming2, "both")
	_check(int(r["duplicate"]) == 1 and base.entries.size() == 4,
			"both: exact dup still skipped")

	# --- world からの収集 (ed / crt / swt 引用中のアイテム) ---
	var project := WorldProject.new()
	project.ed = PhiEd.parse(PhiRawLines.from_bytes(
			Cp932.encode(ed_text)))
	project.crt = PhiCrt.parse(PhiRawLines.from_bytes(
			Cp932.encode(crt_text)))
	var swt_text := ":S 010 010 06 00 0000 000 000 14 \"Quest key                       0300 02 a 01 00 00 01 -\"\n" \
			+ ":S 011 010 06 00 0000 000 000 16 0 \"ただのメッセージ\"\n.\n"
	project.swt = PhiSwt.parse(PhiRawLines.from_bytes(
			Cp932.encode(swt_text)))
	var collected := PhiItemDb.collect_from_project(project)
	_check(collected.entries.size() == 4, "collect count %d"
			% collected.entries.size())
	var names: Array[String] = []
	for e in collected.entries:
		names.append(PhiItemDb.entry_name(String(e["kind"]),
				String(e["data"])))
	_check(names.has("Quest key"), "collect swt item: %s" % str(names))
	_check(names.has("Silver sword"), "collect crt product")
	_check(names.has("Fire bolt"), "collect ed spell")

	# --- ファイル保存・読み戻し ---
	var path := "user://test_stage28_db.txt"
	_check(base.save_file(path), "save file")
	var loaded := PhiItemDb.load_file(path)
	_check(loaded != null and loaded.entries.size() == base.entries.size(),
			"load file count")
	_check(loaded.serialize() == base.serialize(), "file round trip")
	DirAccess.remove_absolute(
			ProjectSettings.globalize_path(path))

	# --- エディタ画面が組み立てられる ---
	var editor = load("res://scripts/item_db_editor.gd").new()
	root.add_child(editor)
	editor.setup(project)
	_check(editor.get_child_count() == 2, "editor builds two panes")
	editor.queue_free()

	print("stage28: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
