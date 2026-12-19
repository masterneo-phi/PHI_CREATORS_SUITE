extends SceneTree
## 第30段: 新マップ許可 (:U の NM、PHIDM NEO v2.8.0 拡張)。
## NM トグルで :U 行へ NM が追加/除去され、他の :U トークンと
## 未知コード・引用符つき R "…" が保持されること、NM 済みの
## :U を開くとスイッチが ON で表示されること、未編集の往復で
## バイトが変わらないことを検証する。

var _checks := 0
var _failures := 0


func _check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		print("FAIL: ", label)


func _nm_def() -> Dictionary:
	for def in HelpTexts.U_DEFS:
		if String(def["key"]) == "new_map":
			return def
	return {}


func _initialize() -> void:
	Cp932.ensure_loaded()
	# --- 定義そのもの ---
	var def := _nm_def()
	_check(not def.is_empty(), "new_map def exists")
	_check(String(def.get("on", "")) == "NM", "new_map on=NM")
	_check(String(def.get("kind", "")) == "flag", "new_map kind=flag")
	_check(String(def.get("default", "")) == "off", "new_map default=off")

	# --- トークン単位の追加/除去 (他のトークン・未知コード保持) ---
	var tokens := UOptions.tokenize("AO WL CO ZZ9 R \"> .!\" SV")
	tokens = UOptions.set_flag(tokens, "NM", "", true)
	_check(UOptions.join(tokens) == "AO WL CO ZZ9 R \"> .!\" SV NM",
			"NM added, others kept: " + UOptions.join(tokens))
	tokens = UOptions.set_flag(tokens, "NM", "", true)
	_check(UOptions.join(tokens) == "AO WL CO ZZ9 R \"> .!\" SV NM",
			"NM not duplicated")
	tokens = UOptions.set_flag(tokens, "NM", "", false)
	_check(UOptions.join(tokens) == "AO WL CO ZZ9 R \"> .!\" SV",
			"NM removed, others kept: " + UOptions.join(tokens))

	# --- td_editor 経由: スイッチ操作で :U が書き換わる ---
	var td := PhiTd.load_file("res://tests/fixtures/realworld/phi.td")
	var fixture_bytes := FileAccess.get_file_as_bytes(
			"res://tests/fixtures/realworld/phi.td")
	_check(td.serialize() == fixture_bytes, "td unedited bytes preserved")
	var proj := WorldProject.new()
	proj.td = td
	var ed = load("res://scripts/td_editor.gd").new()
	root.add_child(ed)
	ed.setup(proj)
	var cb: CheckBox = ed._u_controls["new_map"]
	_check(cb != null, "editor has new_map checkbox")
	_check(not cb.button_pressed, "NM off initially (fixture has no NM)")
	cb.button_pressed = true
	cb.toggled.emit(true)
	var codes := String(td.find_record("U")["fields"]["codes"])
	_check(UOptions.tokenize(codes).has("NM"), "editor NM on: " + codes)
	_check(UOptions.tokenize(codes).has("AO")
			and UOptions.tokenize(codes).has("SV")
			and UOptions.tokenize(codes).has("DP0"),
			"editor keeps other tokens: " + codes)
	_check(bool(td.find_record("U").get("modified", false)),
			"editor modified flag")
	cb.button_pressed = false
	cb.toggled.emit(false)
	codes = String(td.find_record("U")["fields"]["codes"])
	_check(not UOptions.tokenize(codes).has("NM"),
			"editor NM off: " + codes)
	_check(UOptions.tokenize(codes).has("AO"), "editor keeps AO after off")

	# --- NM 済み :U を開くと ON 表示 (手書き反映の再読含む) ---
	ed._set_u_codes("AO NM WL")
	ed._refresh_u_controls()
	_check(cb.button_pressed, "NM on shown after refresh")
	ed._set_u_codes("AO WL")
	ed._refresh_u_controls()
	_check(not cb.button_pressed, "NM off shown after refresh")

	# --- バージョン表記 ---
	_check(CreatorsVersion.VERSION == "0.9.1",
			"version 0.9.1: " + CreatorsVersion.VERSION)

	print("test_stage30_nm: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
