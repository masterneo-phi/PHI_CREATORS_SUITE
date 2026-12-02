extends SceneTree
## 第24段: グラ探索の分離 (ed はキャラ系ルートのみ、od はチップ含む従来どおり)

var _failures := 0
var _checks := 0


func check(cond: bool, label: String) -> void:
	_checks += 1
	if cond:
		print("ok: ", label)
	else:
		_failures += 1
		printerr("FAIL: ", label)


func _initialize() -> void:
	_run.call_deferred()


func _put_bmp(path: String, bytes: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)


func _run() -> void:
	Cp932.ensure_loaded()
	var src := FileAccess.open("res://tests/fixtures/gra/elb_p02.bmp",
			FileAccess.READ)
	var bytes := src.get_buffer(src.get_length())
	var base := ProjectSettings.globalize_path("user://gra_mode_test")
	# 配置: chara ルート (hero + chara* サブの extra)、チップフォルダ
	# (チップ専用 Base) とその親の chara* サブ (side)。
	_put_bmp(base + "/chara/hero.bmp", bytes)
	_put_bmp(base + "/chara/chara_extra/extra.bmp", bytes)
	_put_bmp(base + "/parent/chip/Base.bmp", bytes)
	_put_bmp(base + "/parent/chara_side/side.bmp", bytes)
	var cfg := ConfigFile.new()
	cfg.load("user://creators.cfg")
	cfg.set_value("od", "gra_root", base + "/chara")
	cfg.set_value("chip", "dir", base + "/parent/chip")
	cfg.save("user://creators.cfg")
	# --- ライブラリ単体: ed 用 (CHARA_ONLY) ---
	var ed_lib := GraLibrary.new()
	ed_lib.scan_mode = GraLibrary.ScanMode.CHARA_ONLY
	ed_lib.setup_from_cfg()
	check(ed_lib.names.has("hero"), "ed: ルート直下のキャラグラが入る")
	check(ed_lib.names.has("extra"), "ed: chara* サブフォルダが入る")
	check(not ed_lib.names.has("Base"), "ed: チップ専用 BMP が混ざらない")
	check(not ed_lib.names.has("side"), "ed: チップ親の chara* が混ざらない")
	check(ed_lib.find_path("Base") == "", "ed: チップ側の名前は見つからない")
	check(ed_lib.find_path("hero") != "", "ed: キャラ側の名前は引ける")
	# --- ライブラリ単体: od 用 (FULL、従来どおり) ---
	var od_lib := GraLibrary.new()
	od_lib.setup_from_cfg()
	check(od_lib.names.has("Base"), "od: チップフォルダが従来どおり入る")
	check(od_lib.names.has("side"), "od: チップ親の chara* が従来どおり入る")
	check(od_lib.names.has("hero"), "od: キャラグラも入る")
	check(od_lib.names.has("extra"), "od: chara* サブフォルダも入る")
	# --- エディタ統合 ---
	var project := WorldProject.new()
	check(project.open("res://tests/fixtures/realworld"), "world を開ける")
	var ed_script: GDScript = load("res://scripts/ed_editor.gd")
	var ed = ed_script.new()
	root.add_child(ed)
	ed.setup(project)
	await process_frame
	var ed_gra = ed.get("_gra")
	check(int(ed_gra.get("scan_mode")) == GraLibrary.ScanMode.CHARA_ONLY,
			"ed エディタが CHARA_ONLY で探索する")
	check(not ed_gra.get("names").has("Base"),
			"ed エディタの一覧にチップ名が無い")
	var od_script: GDScript = load("res://scripts/od_editor.gd")
	var od = od_script.new()
	root.add_child(od)
	od.setup(project)
	await process_frame
	var od_names: Array = od.get("_gra_names")
	check(od_names.has("Base"), "od エディタの一覧にチップ名が従来どおり入る")
	# 後片付け: 設定をフィクスチャ既定へ戻す
	cfg.load("user://creators.cfg")
	cfg.set_value("od", "gra_root",
			ProjectSettings.globalize_path("res://tests/fixtures/gra"))
	cfg.erase_section_key("chip", "dir")
	cfg.save("user://creators.cfg")
	print("checks: %d, failures: %d" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
