class_name PhiFd
extends RefCounted
## phi.fd (エリア) のモデル。FORMAT_SPEC §3。
## 格子は2桁16進の生エリアコード。未編集マスは原文2文字を保持。
## 格子の後ろのディレクティブ (:E/:S/:M/:F/:T/:D/.) は行ミラーで保持し、
## :E はエリア定義、:D は時間帯モードとして分解する (名前欄の幅も保持)。
## :D 行 (PHIDM_NEO 拡張): `:D * on` / `:D NN on|off|morning|day|
## evening|night` / `:D NN night z03 day` (クエスト条件。全体変数
## x03 も可)。未指定は OFF (従来通り) で、個別指定が * に優先する。
## 解釈できない :D 値 (将来拡張) は rest のまま保持し壊さない。

var size_x := 0
var size_y := 0
var _raw: PackedByteArray = PackedByteArray() ## 2バイト/マス
var _codes: PackedInt32Array = PackedInt32Array()
var _edited := {}
var force_dirty := false ## 新規作成直後は保存対象にする
var struct_dirty := false ## :E 追加/削除などレコード列自体の変更
var cell_width := 2 ## 1マスの桁数 (AREA_SUB 世界は3)
var records: Array[Dictionary] = []
var raw_lines: PhiRawLines

const FLAG_NAMES := {
	"R": "Resource禁止", "M": "魔法禁止", "N": "魔法効果禁止",
	"E": "Eagle Eye禁止", "Q": "Return禁止", "T": "ゲート接続禁止",
	"W": "看板書込禁止", "L": "Wizard Lock禁止", "G": "気化禁止",
	"A": "攻撃禁止", "D": "エリア魔法禁止", "X": "ddx許可",
	"C": "チャージ禁止", "O": "Remote Get禁止", "P": "Remote Put禁止",
	"7": "7x7表示禁止",
}

## :D 行の時間帯モード。固定スケジュールは朝06-09/昼09-16/
## 夕16-19/夜19-翌06 (サーバ側の規定)。
const TOD_MODES: Array[String] = ["on", "off", "morning", "day",
		"evening", "night"]
const TOD_FIXED_MODES: Array[String] = ["morning", "day", "evening",
		"night"]
const TOD_MODE_LABELS := {
	"on": "時間帯ON", "off": "時間帯OFF", "morning": "常朝",
	"day": "常昼", "evening": "常夕", "night": "常夜",
}


static func create_new(sx: int, sy: int) -> PhiFd:
	var fd := PhiFd.new()
	fd.size_x = sx
	fd.size_y = sy
	fd._raw.resize(sx * sy * 2)
	fd._codes.resize(sx * sy)
	for i in sx * sy:
		fd._raw[i * 2] = 0x30
		fd._raw[i * 2 + 1] = 0x30
	fd.raw_lines = PhiRawLines.from_bytes(
			":E 00 00 New Area\n.\n".to_utf8_buffer())
	fd.records = [_parse_directive(":E 00 00 New Area"),
			{"kind": "term", "fields": {}, "modified": false}]
	return fd


static func parse(data: PackedByteArray, sx: int, sy: int) -> PhiFd:
	var fd := PhiFd.new()
	fd.size_x = sx
	fd.size_y = sy
	var all := PhiRawLines.from_bytes(data)
	# AREA_SUB (3桁/マス) 判定: 格子行の長さが sx*3 に合う場合
	if sx > 0 and all.line_count() > 0 and all.lines[0].size() >= sx * 3:
		fd.cell_width = 3
	fd._raw.resize(sx * sy * fd.cell_width)
	fd._codes.resize(sx * sy)
	for y in sy:
		var row := PackedByteArray()
		if y < all.line_count():
			row = all.lines[y]
		for x in sx:
			var i := y * sx + x
			var w := fd.cell_width
			var code := 0
			for k in w:
				var c := 0x30
				if x * w + k < row.size():
					c = row[x * w + k]
				fd._raw[i * w + k] = c
				code = code * 16 + _hex1(c)
			fd._codes[i] = code
	fd.raw_lines = PhiRawLines.new()
	for li in range(sy, all.line_count()):
		fd.raw_lines.lines.append(all.lines[li])
		fd.raw_lines.eols.append(all.eols[li])
		fd.raw_lines.dirty.append(false)
	for i in fd.raw_lines.line_count():
		fd.records.append(_parse_directive(fd.raw_lines.line_text(i)))
	return fd


static func load_file(path: String, sx: int, sy: int) -> PhiFd:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var data := f.get_buffer(f.get_length())
	f.close()
	return parse(data, sx, sy)


static func _hex2(c1: int, c2: int) -> int:
	return _hex1(c1) * 16 + _hex1(c2)


static func _hex1(c: int) -> int:
	if c >= 0x30 and c <= 0x39:
		return c - 0x30
	if c >= 0x61 and c <= 0x66:
		return c - 0x61 + 10
	if c >= 0x41 and c <= 0x46:
		return c - 0x41 + 10
	return 0


static func _parse_directive(line: String) -> Dictionary:
	if line == ".":
		return {"kind": "term", "fields": {}, "modified": false}
	if line.length() >= 2 and line[0] == ":" and line[1] in "ESMFTD":
		var letter := line[1]
		if letter == "E":
			var rest := line.substr(2).lstrip(" ")
			var code_len := 2
			# AREA_SUB: コード3桁 + 空白 + 階2桁
			if rest.length() >= 7 and rest[3] == " " \
					and rest.substr(0, 3).is_valid_hex_number() \
					and rest.substr(4, 2).is_valid_int():
				code_len = 3
			var code := rest.substr(0, code_len)
			var after_code := rest.substr(code_len).lstrip(" ")
			var floor_s := after_code.substr(0, 2)
			var tail := after_code.substr(2)
			var name := ""
			var flags := ""
			var width := 0
			var idx := tail.find("  ")
			if idx >= 0:
				name = tail.substr(0, idx).lstrip(" ")
				var j := idx
				while j < tail.length() and tail[j] == " ":
					j += 1
				flags = tail.substr(j)
				width = Cp932.encode(name).size() + (j - idx)
			else:
				name = tail.lstrip(" ")
			return {"kind": "E", "fields": {"code": code,
					"floor": floor_s, "name": name, "flags": flags,
					"name_width": width}, "modified": false}
		if letter == "D":
			return _parse_tod(line)
		return {"kind": letter, "fields": {"rest": line.substr(2)},
				"modified": false}
	return {"kind": "raw", "fields": {}, "modified": false}


## :D 行の分解。書式に合わないもの (将来拡張の未知値を含む) は
## fields.unknown=true + rest 原文で保持し、再生成でも壊さない。
static func _parse_tod(line: String) -> Dictionary:
	var parts := line.substr(2).strip_edges().split(" ", false)
	var unknown := {"kind": "D", "fields": {"rest": line.substr(2),
			"unknown": true}, "modified": false}
	if parts.size() != 2 and parts.size() != 4:
		return unknown
	var target := String(parts[0])
	var mode := String(parts[1])
	if target != "*" and not _is_area_code(target):
		return unknown
	if mode not in TOD_MODES:
		return unknown
	var cond_var := ""
	var cond_mode := ""
	if parts.size() == 4:
		cond_var = String(parts[2])
		cond_mode = String(parts[3])
		if not _is_quest_var(cond_var) or cond_mode not in TOD_MODES:
			return unknown
	return {"kind": "D", "fields": {"target": target, "mode": mode,
			"cond_var": cond_var, "cond_mode": cond_mode},
			"modified": false}


static func _is_area_code(s: String) -> bool:
	if s.length() < 2 or s.length() > 3:
		return false
	for ch in s:
		if ch not in "0123456789abcdefABCDEF":
			return false
	return true


## クエスト条件の変数名 (保存変数 z03 / 全体変数 x03 の形)。
static func _is_quest_var(s: String) -> bool:
	if s.length() != 3 or s[0] not in "zx":
		return false
	return s[1] in "0123456789abcdefABCDEF" \
			and s[2] in "0123456789abcdefABCDEF"


static func build_directive(rec: Dictionary) -> String:
	var f: Dictionary = rec.get("fields", {})
	match String(rec["kind"]):
		"term":
			return "."
		"E":
			var name := String(f["name"])
			var width := int(f.get("name_width", 0))
			var nb := Cp932.encode(name).size()
			var padded := name
			while nb < width:
				padded += " "
				nb += 1
			if width == 0:
				padded += "  "
			return ":E %s %s %s%s" % [String(f["code"]), String(f["floor"]),
					padded, String(f["flags"])]
		"S", "M", "F", "T":
			return ":" + String(rec["kind"]) + String(f["rest"])
		"D":
			if bool(f.get("unknown", false)):
				return ":D" + String(f["rest"])
			var out := ":D %s %s" % [String(f["target"]),
					String(f["mode"])]
			if String(f.get("cond_var", "")) != "":
				out += " %s %s" % [String(f["cond_var"]),
						String(f["cond_mode"])]
			return out
	return ""


func touch(rec: Dictionary) -> void:
	rec["modified"] = true


func code_at(x: int, y: int) -> int:
	return _codes[y * size_x + x]


func set_cell(x: int, y: int, code: int) -> void:
	var i := y * size_x + x
	_codes[i] = code
	_edited[i] = true


## 使われている生コードの一覧 (昇順)
func used_codes() -> Array[int]:
	var seen := {}
	for c in _codes:
		seen[c] = true
	var out: Array[int] = []
	for k in seen.keys():
		out.append(int(k))
	out.sort()
	return out


## :E レコードをコードで探す (無ければ -1)
func find_e(code: int) -> int:
	var hex := ("%0" + str(cell_width) + "x") % code
	for i in records.size():
		if String(records[i]["kind"]) == "E" \
				and String(records[i]["fields"]["code"]).to_lower() == hex:
			return i
	return -1


## :D レコードを対象 ("*" かエリアコード文字列) で探す (無ければ -1)。
## 未知形式の :D 行も、先頭トークンが対象と合えばその行を指す。
func find_d(target: String) -> int:
	for i in records.size():
		if String(records[i]["kind"]) != "D":
			continue
		var f: Dictionary = records[i]["fields"]
		if bool(f.get("unknown", false)):
			var parts := String(f["rest"]).strip_edges().split(" ", false)
			if not parts.is_empty() \
					and _tod_target_matches(String(parts[0]), target):
				return i
		elif _tod_target_matches(String(f["target"]), target):
			return i
	return -1


static func _tod_target_matches(a: String, b: String) -> bool:
	if a == "*" or b == "*":
		return a == b
	if _is_area_code(a) and _is_area_code(b):
		return a.hex_to_int() == b.hex_to_int()
	return a == b


## エリアコードの実効時間帯。個別指定が * に優先し、どちらも
## 無ければ mode="" (未指定 = OFF・従来通り)。
## 戻り値: {mode, cond_var, cond_mode, source: "area"|"star"|"none",
## unknown: bool}
func tod_for_code(code: int) -> Dictionary:
	var hex := ("%0" + str(cell_width) + "x") % code
	var di := find_d(hex)
	var source := "area"
	if di < 0:
		di = find_d("*")
		source = "star"
	if di < 0:
		return {"mode": "", "cond_var": "", "cond_mode": "",
				"source": "none", "unknown": false}
	var f: Dictionary = records[di]["fields"]
	if bool(f.get("unknown", false)):
		return {"mode": "", "cond_var": "", "cond_mode": "",
				"source": source, "unknown": true}
	return {"mode": String(f["mode"]),
			"cond_var": String(f.get("cond_var", "")),
			"cond_mode": String(f.get("cond_mode", "")),
			"source": source, "unknown": false}


## 時間帯モードを設定する。mode="" で :D 行を削除する。
## cond_var が空ならクエスト条件なし。追加は終端 "." の前へ入れる。
func set_tod(target: String, mode: String, cond_var: String = "",
		cond_mode: String = "") -> void:
	var di := find_d(target)
	if mode == "":
		if di >= 0:
			struct_dirty = true
			records.remove_at(di)
			raw_lines.lines.remove_at(di)
			raw_lines.eols.remove_at(di)
			raw_lines.dirty.remove_at(di)
		return
	if cond_var == "":
		cond_mode = ""
	var fields := {"target": target, "mode": mode,
			"cond_var": cond_var, "cond_mode": cond_mode}
	if di >= 0:
		records[di]["fields"] = fields
		touch(records[di])
		return
	struct_dirty = true
	var rec := {"kind": "D", "fields": fields, "modified": true}
	var at := records.size()
	if at > 0 and String(records[at - 1]["kind"]) == "term":
		at -= 1 # 終端 "." の前へ入れる
	records.insert(at, rec)
	raw_lines.lines.insert(at, PackedByteArray())
	raw_lines.eols.insert(at, "\n".to_utf8_buffer())
	raw_lines.dirty.insert(at, false)


## エリア一覧などに出す短い時間帯表示 (未指定なら空文字)。
func tod_label(code: int) -> String:
	var t := tod_for_code(code)
	if bool(t["unknown"]):
		return "時間帯:未知"
	if String(t["mode"]) == "":
		return ""
	var s := String(TOD_MODE_LABELS.get(String(t["mode"]), String(t["mode"])))
	if String(t["cond_var"]) != "":
		const SHORT := {"morning": "朝", "day": "昼", "evening": "夕",
				"night": "夜", "on": "ON", "off": "OFF"}
		s += "→%sで%s" % [String(t["cond_var"]),
				String(SHORT.get(String(t["cond_mode"]),
						String(t["cond_mode"])))]
	if String(t["source"]) == "star":
		s += "(*)"
	return s


func is_dirty() -> bool:
	if force_dirty or struct_dirty:
		return true
	if not _edited.is_empty():
		return true
	for rec in records:
		if bool(rec.get("modified", false)):
			return true
	if raw_lines != null:
		for d in raw_lines.dirty:
			if d:
				return true
	return false


func serialize() -> PackedByteArray:
	var out := PackedByteArray()
	for y in size_y:
		for x in size_x:
			var i := y * size_x + x
			if _edited.has(i):
				var s := ("%0" + str(cell_width) + "x") % _codes[i]
				out.append_array(s.to_ascii_buffer())
			else:
				for k in cell_width:
					out.append(_raw[i * cell_width + k])
		out.append(0x0A)
	for i in records.size():
		if bool(records[i].get("modified", false)):
			var _built := build_directive(records[i])
			if _built != "":
				raw_lines.set_line_text(i, _built)
	out.append_array(raw_lines.to_bytes())
	return out
