extends SceneTree
## 第26段: 境界通行 (:E 行) の保持。
## phi.dd 格子の後ろの :E 行は、phi_dm.cnf が無い world でも
## 格子行と誤認されず、開いて保存し直してもバイト完全で残る。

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
	var dir := ProjectSettings.globalize_path("user://stage26_world")
	DirAccess.make_dir_recursive_absolute(dir)
	# 8x4 の格子 + :E 行2件 (:T 行なし、cnf なし)
	var dd_text := ""
	for y in 4:
		dd_text += "HHHHHHHHHHHHHHHH\n" if y == 0 or y == 3 \
				else "HH            HH\n"
	dd_text += ":E 001 001 S = 6\n:E 003 002 E > 1\n"
	var dd_bytes := dd_text.to_ascii_buffer()
	var f := FileAccess.open(dir.path_join("phi.dd"), FileAccess.WRITE)
	f.store_buffer(dd_bytes)
	f.close()
	f = FileAccess.open(dir.path_join("phi.td"), FileAccess.WRITE)
	f.store_buffer(":N EdgeTest\n:T 0\n:O O 20099 A 001 001 MSGT\n.\n".to_ascii_buffer())
	f.close()

	var proj := WorldProject.new()
	_check(proj.open(dir), "world opens")
	_check(proj.map_size == Vector2i(8, 4),
			"map size from grid only: %s" % proj.map_size)
	_check(proj.dd != null, "dd loaded")
	if proj.dd != null:
		_check(proj.dd.tail.line_count() == 2,
				":E lines in tail: %d" % proj.dd.tail.line_count())
		_check(proj.dd.serialize() == dd_bytes,
				"serialize byte-identical incl. :E lines")
		# 格子を1マス編集しても :E 行は残る
		proj.dd.set_cell(2, 1, 0x10, false)
		var out := proj.dd.serialize().get_string_from_ascii()
		_check(out.contains(":E 001 001 S = 6\n"),
				":E cliff line survives cell edit")
		_check(out.contains(":E 003 002 E > 1\n"),
				":E one-way line survives cell edit")
	print("stage26: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
