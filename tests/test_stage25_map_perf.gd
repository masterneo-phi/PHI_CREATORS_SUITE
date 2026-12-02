extends SceneTree
## 第25段: マップ描画の高速化 (v0.7.3) の回帰確認。
## - 静的レイヤーキャッシュが作られ、同じ表示範囲では再利用される
## - surfaces 辞書がキャッシュされ、:T 編集で作り直される
## - ペイント/undo/ズーム変更/チップ変更でキャッシュが無効化される
## - リサイズのデバウンス (_deferring) が立ち、収束で解除される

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
	var cfg_path := ProjectSettings.globalize_path("user://creators.cfg")
	if FileAccess.file_exists(cfg_path):
		DirAccess.remove_absolute(cfg_path)
	var main_scene: PackedScene = load("res://main.tscn")
	var main = main_scene.instantiate()
	root.add_child(main)
	await process_frame
	main.open_world(ProjectSettings.globalize_path(
			"res://tests/fixtures/realworld"))
	await process_frame
	main.call("_on_editor_selected", 2) # マップ
	await process_frame
	await process_frame
	var map_ed = main.get("_editors")["map"]
	var canvas = map_ed.get("_canvas")
	_check(canvas != null, "canvas exists")
	var dd = canvas.get("dd")
	_check(dd != null, "dd loaded")

	# --- 静的キャッシュの生成と再利用 ---
	var vr: Rect2i = canvas.call("_visible_range")
	_check(vr.size.x > 0 and vr.size.y > 0, "visible range sane")
	canvas.call("invalidate_static")
	_check(not bool(canvas.call("_cache_valid_for", vr)),
			"cache invalid after invalidate")
	var builds0: int = int(canvas.get("cache_builds"))
	canvas.call("_build_static_cache", vr)
	_check(int(canvas.get("cache_builds")) == builds0 + 1,
			"cache built once")
	_check(canvas.get("_cache_tex") != null, "cache texture exists")
	_check(bool(canvas.call("_cache_valid_for", vr)),
			"cache valid after build")
	var builds_after: int = int(canvas.get("cache_builds"))
	canvas.call("_build_static_cache", vr) # 明示再構築は数える
	_check(int(canvas.get("cache_builds")) == builds_after + 1,
			"explicit rebuild counted")

	# --- surfaces 辞書のキャッシュ ---
	var s1: Dictionary = canvas.call("_surfaces")
	var sb: int = int(canvas.get("surfaces_builds"))
	var s2: Dictionary = canvas.call("_surfaces")
	_check(int(canvas.get("surfaces_builds")) == sb,
			"surfaces not rebuilt on second call")
	_check(s1.size() == dd.t_records().size(),
			"surfaces size matches :T records: %d vs %d"
			% [s1.size(), dd.t_records().size()])

	# --- ペイントで無効化 (地形) ---
	canvas.set("mode", "terrain")
	canvas.set("pen_code", 3)
	canvas.set("pen_roof", false)
	canvas.call("_begin_stroke")
	canvas.call("_apply", Vector2i(5, 5))
	canvas.call("_end_stroke")
	_check(not bool(canvas.call("_cache_valid_for", vr)),
			"terrain paint invalidates cache")

	# --- :T 編集で surfaces が作り直される ---
	canvas.call("_build_static_cache", vr)
	canvas.set("mode", "surface")
	canvas.call("_begin_stroke")
	canvas.call("_apply", Vector2i(7, 7))
	canvas.call("_end_stroke")
	var sb2: int = int(canvas.get("surfaces_builds"))
	var s3: Dictionary = canvas.call("_surfaces")
	_check(int(canvas.get("surfaces_builds")) == sb2 + 1,
			"surface paint invalidates surfaces cache")
	_check(s3.has(Vector2i(7, 7)), "painted :T cell in surfaces")

	# --- undo で無効化 ---
	canvas.call("_build_static_cache", vr)
	_check(bool(canvas.call("_cache_valid_for", vr)), "cache valid again")
	canvas.call("undo")
	_check(not bool(canvas.call("_cache_valid_for", vr)),
			"undo invalidates cache")

	# --- ズーム変更で無効化 ---
	canvas.call("_build_static_cache", vr)
	var px0: int = int(canvas.get("cell_px"))
	canvas.set("cell_px", px0 + 8)
	_check(not bool(canvas.call("_cache_valid_for",
			canvas.call("_visible_range"))), "zoom change invalidates")
	canvas.set("cell_px", px0)

	# --- チップ変更で無効化 ---
	canvas.call("_build_static_cache", vr)
	var img := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	canvas.set("chip_tex", ImageTexture.create_from_image(img))
	_check(not bool(canvas.call("_cache_valid_for", vr)),
			"chip change invalidates cache")
	canvas.set("chip_tex", null)

	# --- デバウンス ---
	_check(not bool(canvas.get("_deferring")), "not deferring initially")
	canvas.call("_on_resized")
	_check(bool(canvas.get("_deferring")), "resize starts deferring")
	canvas.call("_on_settle")
	_check(not bool(canvas.get("_deferring")), "settle clears deferring")

	print("stage25 checks: ", _checks, " failures: ", _failures)
	quit(1 if _failures > 0 else 0)
