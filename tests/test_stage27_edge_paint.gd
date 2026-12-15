extends SceneTree
## 第27段: 境界ペイント (:E 行)。
## モデルの解釈 (正規化・連続数・一方通行の向き)・未編集時の
## バイト保持・編集時の正規形書き直し (:T 等の他行は保持) と、
## キャンバスの辺判定・ペイント・Undo/Redo・右クリック吸い取りを検証する。

var _checks := 0
var _failures := 0


func _check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		print("FAIL: ", label)


## 8x8 の dd。末尾に :T 1件と :E 3件 (崖の連続・一方通行・柵)。
func _fixture() -> PackedByteArray:
	var data := PackedByteArray()
	for y in 8:
		var row := ""
		for x in 8:
			row += "HH" if x == 0 or y == 0 or x == 7 or y == 7 else "::"
		data.append_array(row.to_ascii_buffer())
		data.append(0x0A)
	data.append_array((":T 002 002 ##\n"
			+ ":E 001 001 S = 6\n"
			+ ":E 003 002 E > 1\n"
			+ ":E 005 004 W f 2\n").to_ascii_buffer())
	return data


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Cp932.ensure_loaded()
	var data := _fixture()
	var dd := PhiDd.parse(data, 8, 8)
	# --- 解釈: 南境界の崖が東へ6マス連続 ---
	for x in range(1, 7):
		_check(dd.edge_at(x, 1, PhiDd.EDGE_AXIS_SOUTH) == PhiDd.EDGE_CLIFF,
				"cliff run at (%d,1) S" % x)
	_check(dd.edge_at(0, 1, PhiDd.EDGE_AXIS_SOUTH) == PhiDd.EDGE_NONE,
			"no cliff west of run")
	_check(dd.edge_at(1, 1, PhiDd.EDGE_AXIS_EAST) == PhiDd.EDGE_NONE,
			"east edge of (1,1) empty")
	# --- 一方通行: (3,2) 東境界、東へだけ通れる ---
	_check(dd.edge_at(3, 2, PhiDd.EDGE_AXIS_EAST)
			== PhiDd.EDGE_CLIFF | PhiDd.EDGE_ONEWAY_FWD,
			"oneway fwd at (3,2) E")
	# --- W 書きの柵は持ち主 (4,4)-(4,5) の東境界へ正規化 ---
	_check(dd.edge_at(4, 4, PhiDd.EDGE_AXIS_EAST) == PhiDd.EDGE_FENCE,
			"W fence normalized to (4,4) E")
	_check(dd.edge_at(4, 5, PhiDd.EDGE_AXIS_EAST) == PhiDd.EDGE_FENCE,
			"W fence run to (4,5) E")
	# --- 未編集往復はバイト同一 ---
	_check(dd.serialize() == data, "untouched round trip incl. :E/:T")
	_check(not dd.is_dirty(), "not dirty before edit")
	# --- 編集: 対知的境界を足すと :E は正規形、:T は保持 ---
	dd.set_edge(2, 3, PhiDd.EDGE_AXIS_SOUTH, PhiDd.EDGE_INTELLIGENT)
	_check(dd.is_dirty(), "dirty after edge edit")
	var out := dd.serialize().get_string_from_ascii()
	_check(out.contains(":T 002 002 ##\n"), ":T line preserved")
	_check(out.contains(":E 001 001 S = 6\n"), "cliff run rewritten")
	_check(out.contains(":E 002 003 S ! 1\n"), "intelligent edge written")
	_check(out.contains(":E 003 002 E > 1\n"), "oneway fwd rewritten")
	_check(out.contains(":E 004 004 E f 2\n"),
			"fence rewritten from owner side")
	# --- 書き直し結果を読み戻しても同じ境界 ---
	var dd2 := PhiDd.parse(dd.serialize(), 8, 8)
	_check(dd2.edge_at(2, 3, PhiDd.EDGE_AXIS_SOUTH)
			== PhiDd.EDGE_INTELLIGENT, "reparse intelligent")
	_check(dd2.edge_at(3, 2, PhiDd.EDGE_AXIS_EAST)
			== PhiDd.EDGE_CLIFF | PhiDd.EDGE_ONEWAY_FWD, "reparse oneway")
	# --- 逆向き一方通行 (北へだけ) の書き戻し ---
	dd.set_edge(5, 5, PhiDd.EDGE_AXIS_SOUTH,
			PhiDd.EDGE_CLIFF | PhiDd.EDGE_ONEWAY_BACK)
	out = dd.serialize().get_string_from_ascii()
	_check(out.contains(":E 005 006 N > 1\n"), "oneway back written as N")
	var dd3 := PhiDd.parse(dd.serialize(), 8, 8)
	_check(dd3.edge_at(5, 5, PhiDd.EDGE_AXIS_SOUTH)
			== PhiDd.EDGE_CLIFF | PhiDd.EDGE_ONEWAY_BACK,
			"reparse oneway back")
	# --- 全部消すと :E 行が消え、:T だけ残る ---
	for y in 8:
		for x in 8:
			dd.set_edge(x, y, PhiDd.EDGE_AXIS_EAST, PhiDd.EDGE_NONE)
			dd.set_edge(x, y, PhiDd.EDGE_AXIS_SOUTH, PhiDd.EDGE_NONE)
	out = dd.serialize().get_string_from_ascii()
	_check(not out.contains(":E "), "all edges erased: no :E lines")
	_check(out.contains(":T 002 002 ##\n"), ":T survives edge erase")

	# --- キャンバス: 辺判定とペイント ---
	var dd4 := PhiDd.parse(_fixture(), 8, 8)
	var canvas := MapCanvas.new()
	canvas.dd = dd4
	canvas.cell_px = 32
	root.add_child(canvas)
	# (2,2) の南辺近く -> 持ち主 (2,2) 南、fwd
	var e := canvas.edge_at_pos(Vector2(2.5 * 32, 2.95 * 32))
	_check(int(e["x"]) == 2 and int(e["y"]) == 2
			and int(e["axis"]) == PhiDd.EDGE_AXIS_SOUTH and bool(e["fwd"]),
			"edge_at_pos south side: %s" % str(e))
	# (2,2) の西辺近く -> 持ち主 (1,2) 東、back (西へ抜ける向き)
	e = canvas.edge_at_pos(Vector2(2.05 * 32, 2.5 * 32))
	_check(int(e["x"]) == 1 and int(e["y"]) == 2
			and int(e["axis"]) == PhiDd.EDGE_AXIS_EAST and not bool(e["fwd"]),
			"edge_at_pos west side: %s" % str(e))
	# 外周の外側の辺は対象外
	_check(canvas.edge_at_pos(Vector2(0.02 * 32, 2.5 * 32)).is_empty(),
			"outer west edge rejected")
	# 一方通行ペン: (2,2) 南辺へ引くと南へだけ通れる
	canvas.mode = "edge"
	canvas.pen_edge_kind = PhiDd.EDGE_PEN_ONEWAY
	canvas.call("_begin_stroke")
	canvas.call("_apply_edge_pos", Vector2(2.5 * 32, 2.95 * 32))
	canvas.call("_end_stroke")
	_check(dd4.edge_at(2, 2, PhiDd.EDGE_AXIS_SOUTH)
			== PhiDd.EDGE_CLIFF | PhiDd.EDGE_ONEWAY_FWD,
			"oneway painted southbound")
	_check(canvas.can_undo(), "undo available after edge paint")
	canvas.undo()
	_check(dd4.edge_at(2, 2, PhiDd.EDGE_AXIS_SOUTH) == PhiDd.EDGE_NONE,
			"undo removes painted edge")
	canvas.redo()
	_check(dd4.edge_at(2, 2, PhiDd.EDGE_AXIS_SOUTH)
			== PhiDd.EDGE_CLIFF | PhiDd.EDGE_ONEWAY_FWD,
			"redo repaints edge")
	# 消去ペン
	canvas.pen_edge_kind = PhiDd.EDGE_NONE
	canvas.call("_begin_stroke")
	canvas.call("_apply_edge_pos", Vector2(2.5 * 32, 2.95 * 32))
	canvas.call("_end_stroke")
	_check(dd4.edge_at(2, 2, PhiDd.EDGE_AXIS_SOUTH) == PhiDd.EDGE_NONE,
			"erase pen clears edge")
	# 右クリック吸い取り: 既存の崖 (1,1) 南境界
	canvas.call("_pick_edge", Vector2(1.5 * 32, 1.95 * 32))
	_check(canvas.pen_edge_kind == PhiDd.EDGE_CLIFF, "pick cliff kind")
	# 一方通行 (3,2) 東境界の吸い取り
	canvas.call("_pick_edge", Vector2(3.95 * 32, 2.5 * 32))
	_check(canvas.pen_edge_kind == PhiDd.EDGE_PEN_ONEWAY,
			"pick oneway kind")
	print("stage27: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
