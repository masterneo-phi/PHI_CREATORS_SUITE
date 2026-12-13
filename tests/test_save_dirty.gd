extends SceneTree
## 保存不備の回帰テスト (v0.7.6 監査分)。
## 削除だけの変更が保存されること、追加が終端 "." の前に入ること、
## 書き込み失敗で modified が消えないことを確認する。

var _checks := 0
var _failures := 0


func _check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		print("FAIL: ", label)


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(Cp932.encode(text))
	f.close()


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return Cp932.decode(f.get_buffer(f.get_length()))


func _initialize() -> void:
	Cp932.ensure_loaded()
	var dir := ProjectSettings.globalize_path("user://test_save_dirty")
	DirAccess.make_dir_recursive_absolute(dir)
	_write(dir.path_join("phi.td"),
			":N Test\n:U AO\n:G 001 001 001 001 label 127.0.0.1\n.\n")
	_write(dir.path_join("phi.swt"),
			":S 001 001 01 00 0000 001 001 10 0 \"x\"\n.\n")
	_write(dir.path_join("phi.od"),
			":O 001 001 gra             FD \"a\"\n")
	var proj := WorldProject.new()
	_check(proj.open(dir), "open")
	# 削除だけ: ゲートを消して保存されること
	var gi := proj.td.record_indices("G")[0]
	proj.td.remove_record(gi)
	_check(proj.td_dirty(), "td dirty after delete only")
	var saved := proj.save_all()
	_check("phi.td" in saved, "phi.td saved after delete only")
	_check(not _read(dir.path_join("phi.td")).contains(":G"),
			"gate gone from file")
	_check(not proj.td_dirty(), "td clean after save")
	# 追加は終端 "." の前
	proj.td.add_record({"kind": "G", "fields": {"x": 2, "y": 2, "dx": 2,
			"dy": 2, "label": "", "dest": "-"}, "modified": true})
	proj.save_all()
	var td_text := _read(dir.path_join("phi.td"))
	_check(td_text.find(":G") >= 0 and td_text.find(":G") < td_text.find("\n."),
			"gate added before terminator: " + td_text)
	# swt 削除だけ
	proj.swt.remove_record(0)
	_check(proj.swt_dirty(), "swt dirty after delete only")
	saved = proj.save_all()
	_check("phi.swt" in saved, "phi.swt saved after delete only")
	# od 削除だけ
	proj.od.remove_record(0)
	_check(proj.od_dirty(), "od dirty after delete only")
	saved = proj.save_all()
	_check("phi.od" in saved, "phi.od saved after delete only")
	# 書き込み失敗: dir を存在しない場所へ向けると errors に入り dirty が残る
	proj.td.add_record({"kind": "G", "fields": {"x": 3, "y": 3, "dx": 3,
			"dy": 3, "label": "", "dest": "-"}, "modified": true})
	proj.dir = dir.path_join("no_such_dir")
	saved = proj.save_all()
	_check("phi.td" in proj.last_save_errors, "write failure reported")
	_check(proj.td_dirty(), "dirty kept after write failure")
	print("test_save_dirty: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
