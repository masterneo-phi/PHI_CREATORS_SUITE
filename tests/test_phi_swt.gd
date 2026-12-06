extends SceneTree
## phi.swt モデルのテスト: 無編集往復のバイト一致、
## レコード分類の網羅、parse→build_line の一致率の計測。

const PATHS: Array[String] = [
	"res://tests/fixtures/realworld/phi.swt",
	"res://tests/fixtures/testworld/phi.swt",
]

var _checks := 0
var _failures := 0


func _check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		print("FAIL: ", label)


func _lines_bytes(lines: Array) -> PackedByteArray:
	return Cp932.encode("\n".join(PackedStringArray(lines)) + "\n")


func _swt_from_lines(lines: Array) -> PhiSwt:
	return PhiSwt.parse(PhiRawLines.from_bytes(_lines_bytes(lines)))


func _check_lines(sw: PhiSwt, lines: Array, label: String) -> void:
	_check(sw.serialize() == _lines_bytes(lines), label)


func _test_all_lines_editable() -> void:
	var lines: Array = [
		"# コメント",
		"",
		".",
		":X unknown",
		":S 001 002 06 00",
		":S 001 002 99 alpha 003 004 16 0 \"x\"",
		":S 001 002 06 00 0000 003 004 16 0 \"通常\"",
		":A 0001 0000 0000 \"本文\"",
		":M 0001 pattern caption action",
	]
	var sw := _swt_from_lines(lines)
	_check_lines(sw, lines, "synthetic untouched round trip")
	var kinds: Array = []
	for rec in sw.records:
		kinds.append(String(rec["kind"]))
	_check(kinds == ["raw", "raw", "raw", "raw", "S_partial", "raw",
			"S", "A", "M"], "synthetic line classification")
	var unknown_fields: Dictionary = sw.records[5]["fields"]
	_check(String(unknown_fields.get("raw_text", "")) == lines[5],
			"unknown cc keeps raw text")
	_check(not unknown_fields.has("ax") and not unknown_fields.has("dd"),
			"unknown cc does not misread action header")

	# コメント -> :S は原文欄の文字列そのままで保存され、その後の
	# フォーム編集では分解済みフィールドから再生成される。
	lines[0] = ":S 1 2 06 00 0000 3 4 16 0 \"変換\""
	sw.set_record_text(0, lines[0])
	_check(String(sw.records[0]["kind"]) == "S", "comment converts to S")
	_check_lines(sw, lines, "comment to S exact text")
	var form_fields: Dictionary = sw.records[0]["fields"]
	form_fields["sx"] = 9
	sw.touch(sw.records[0])
	lines[0] = ":S 009 002 06 00 0000 003 004 16 0 \"変換\""
	_check_lines(sw, lines, "form edit after raw edit rebuilds fields")

	lines[1] = ":A 0002 0000 0000 \"空行から\""
	sw.set_record_text(1, lines[1])
	lines[2] = "# 終端をコメント化"
	sw.set_record_text(2, lines[2])
	lines[3] = ""
	sw.set_record_text(3, lines[3])
	lines[4] = ":S 001 002 03 \"合言葉\""
	sw.set_record_text(4, lines[4])
	_check(String(sw.records[4]["kind"]) == "S_partial",
			"edited incomplete S stays partial")
	lines[5] = ":S 001 002 98 beta 003 004 16 0 \"未知のまま\""
	sw.set_record_text(5, lines[5])
	_check(String(sw.records[5]["kind"]) == "raw",
			"edited unknown cc stays raw")
	lines[6] = "# Sをコメント化"
	sw.set_record_text(6, lines[6])
	lines[7] = ""
	sw.set_record_text(7, lines[7])
	_check_lines(sw, lines, "A converts to blank")
	lines[7] = ":M 0007 pat cap act"
	sw.set_record_text(7, lines[7])
	lines[8] = ":X converted"
	sw.set_record_text(8, lines[8])
	_check_lines(sw, lines, "all line kinds editable and convertible")

	# 旧形式の raw / S_partial (原文を持たない) が modified になっても
	# 保存で行を消さない。
	var legacy_lines: Array = ["# legacy", ":S 001 002 06 00"]
	var legacy := _swt_from_lines(legacy_lines)
	legacy.records[0]["fields"] = {}
	legacy.records[0]["modified"] = true
	legacy.records[1]["fields"] = {}
	legacy.records[1]["modified"] = true
	_check_lines(legacy, legacy_lines,
			"modified legacy raw lines are not erased")

	# 未知の動作番号は従来どおり tail を原文保持し、tail 編集も効く。
	var unknown_dd_lines: Array = [
		":S 001 002 06 00 0000 003 004 99 alpha beta"]
	var unknown_dd := _swt_from_lines(unknown_dd_lines)
	_check(String(unknown_dd.records[0]["kind"]) == "S",
			"unknown dd remains S")
	var dd_fields: Dictionary = unknown_dd.records[0]["fields"]
	_check(String(dd_fields.get("tail_raw", "")) == " alpha beta",
			"unknown dd keeps tail")
	dd_fields["tail_raw"] = " gamma"
	unknown_dd.touch(unknown_dd.records[0])
	unknown_dd_lines[0] = ":S 001 002 06 00 0000 003 004 99 gamma"
	_check_lines(unknown_dd, unknown_dd_lines, "unknown dd tail edit")


func _initialize() -> void:
	Cp932.ensure_loaded()
	for path in PATHS:
		var f := FileAccess.open(path, FileAccess.READ)
		_check(f != null, path + " open")
		if f == null:
			continue
		var original := f.get_buffer(f.get_length())
		f.close()
		var sw := PhiSwt.parse(PhiRawLines.from_bytes(original))
		_check(sw.serialize() == original, path + " untouched round trip")
		var kinds := {}
		var exact := 0
		var built := 0
		var substantive := 0
		for i in sw.records.size():
			var rec: Dictionary = sw.records[i]
			var kind := String(rec["kind"])
			kinds[kind] = int(kinds.get(kind, 0)) + 1
			if kind in ["S", "A", "M"]:
				built += 1
				var orig := sw.raw_lines.line_text(i)
				var rebuilt := PhiSwt.build_line(rec)
				if rebuilt == orig:
					exact += 1
				elif rebuilt != orig.rstrip(" 　"):
					substantive += 1
					if substantive <= 5:
						print("  substantive diff [", kind, "] orig: <",
								orig, ">\n    rebuilt: <", rebuilt, ">")
		print(path, ": kinds=", kinds, " exact rebuild=", exact, "/", built,
				" substantive diffs=", substantive)
		_check(substantive == 0, path + " no substantive rebuild diffs")
		_check(int(kinds.get("S_partial", 0)) == 0,
				path + " no partial :S records")
	_test_all_lines_editable()
	print("test_phi_swt: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
