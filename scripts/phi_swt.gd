class_name PhiSwt
extends RefCounted
## phi.swt (スイッチ) のモデル。FORMAT_SPEC §7。
##
## :S 行は「固定ヘッダ + 条件パラメータ + 動作ヘッダ + 動作パラメータ」
## の可変長文法。パラメータは CC/DD ごとの形表 (PARAM_SPECS) で
## アトム (引用符つき文字列 or 空白区切りトークン) に分解して保持し、
## 未知・解釈不能な部分は tail_raw に原文のまま残す。未編集行は
## PhiRawLines がバイトを保証するので、ここでの分解は編集 UI の
## ためのもので、往復の安全は土台が担う。原文欄で編集した行は
## fields.raw_text に編集文字列そのものを保持し、種別変換を含め
## 保存時にその文字列を書く。フォーム編集 (touch) では raw_text を
## 外し、分解済みフィールドから再生成する。

var raw_lines: PhiRawLines
var records: Array[Dictionary] = []
var struct_dirty := false ## 追加/削除などレコード列自体の変更

## アトム種別: "tok" 空白区切り / "q" 引用 (両種) / "qD" " のみ /
## "rest" 行末まで / "opt_tok" あってもなくてもよい tok
const CC_PARAMS := {
	0: [], 1: ["tok", "tok"], 2: [], 3: ["qD"], 4: ["q"], 5: ["tok"],
	6: ["tok", "tok"], 7: ["qD"], 8: ["q"], 9: ["tok"], 10: ["qD"],
	11: ["tok", "tok"], 12: ["qD"], 13: ["qD"], 14: ["q"], 15: ["tok"],
	16: ["tok", "tok"], 17: [], 18: ["q"],
	20: ["tok", "tok", "tok"], 21: ["qtok"], 22: [], 23: [], 24: [],
	25: ["tok", "tok", "tok", "tok", "tok", "tok"],
	30: ["tok"], 31: ["tok"],
	# PHIDM_NEO 独自拡張: 80=職業・性別 / 91=実時間 (月・日・時・分、
	# 各 99=任意) / 92=ペット (タイプ・状態)。条件25 の変動量形式は
	# 専用リーダ (_read_cc25) で読むため、ここの 25 は従来形の宣言。
	80: ["tok", "tok"], 91: ["tok", "tok", "tok", "tok"],
	92: ["tok", "tok"],
	# 93=プレイヤーだけ / 94=NPC だけ。パラメータは条件 06 と同形
	# (2 トークン、判定には使われない)。
	93: ["tok", "tok"], 94: ["tok", "tok"],
}
const DD_PARAMS := {
	1: ["tok"], 2: [], 3: ["qD"], 4: ["qitem"], 5: ["tok"],
	6: ["opt_tok"], 7: ["qtok"], 8: ["tok", "tok"], 9: ["tok", "tok"],
	10: ["tok", "qD"], 11: ["qD", "opt_tok"], 12: [], 13: ["tok"],
	14: ["qitem"], 15: ["qtok"], 17: ["tok"],
	18: ["tok", "tok", "tok", "opt_expr_tail"], 19: ["tok", "tok"],
	20: ["tok", "tok", "qD"], 21: ["tok", "opt_tok"], 22: ["rest"],
	23: ["tok"], 24: [], 25: ["rest"], 26: ["tok", "tok", "opt_tok"],
	29: ["tok"], 30: [], 31: [], 33: ["q"], 34: ["tok", "tok"],
	44: ["qitem"],
	45: ["tok"], 50: ["rest"], 90: ["qD"],
	# PHIDM_NEO 独自拡張: 51/52=式・代入 (JET 由来、50 と同じ rest 形)、
	# 80=職業・性別を設定、81/82=フラグを変更 (JET 由来、10 と同じ形)、
	# 92=ペット (操作・タイプ)。
	51: ["rest"], 52: ["rest"], 80: ["tok", "tok"],
	81: ["tok", "qD"], 82: ["tok", "qD"], 92: ["tok", "tok"],
	# PHIDM_NEO 独自拡張: 60=刻印記録 / 61=刻印表示 / 62=プログラム
	# 実行、63〜70=演出 (FX)。いずれも引用符つき文字列 1 つ。
	60: ["q"], 61: ["q"], 62: ["q"],
	63: ["q"], 64: ["q"], 65: ["q"], 66: ["q"], 67: ["q"], 68: ["q"],
	69: ["q"], 70: ["q"],
	# 71=時間帯・マップチップ変更。引用符つき文字列 1 つで、
	# 中身は tod / chip から始まるコマンド (HelpTexts.TOD_NOTE)。
	71: ["q"],
}
## DD16 は x の値で中間アトム数が変わるため専用処理する


static func parse(raw: PhiRawLines) -> PhiSwt:
	var sw := PhiSwt.new()
	sw.raw_lines = raw
	for i in raw.line_count():
		sw.records.append(_parse_line(raw.line_text(i)))
	return sw


static func load_file(path: String) -> PhiSwt:
	var raw := PhiRawLines.load_file(path)
	if raw == null:
		return null
	return parse(raw)


func serialize() -> PackedByteArray:
	for i in records.size():
		if bool(records[i].get("modified", false)):
			var rec: Dictionary = records[i]
			var built := build_line(rec)
			var fields: Dictionary = rec.get("fields", {})
			# 明示的に空行へ編集した場合 (raw_text="") は空行として
			# 書く。一方、原文を持たない raw 等が modified になっても
			# 元の行を消さないよう、その場合は未編集バイトを残す。
			if built != "" or fields.has("raw_text") \
					or raw_lines.line_text(i) == "":
				raw_lines.set_line_text(i, built)
	return raw_lines.to_bytes()


func touch(rec: Dictionary) -> void:
	# フォーム編集では原文欄の文字列より分解済みフィールドを優先する。
	# raw / S_partial にはフォームが無いため、原文を外して行を
	# 空にしない。
	if String(rec.get("kind", "")) in ["S", "A", "M"]:
		var fields: Dictionary = rec.get("fields", {})
		fields.erase("raw_text")
	rec["modified"] = true


## 原文欄の編集をそのままレコードへ反映する。コメント・空行・
## 終端・未知行・不完全な :S への変換も、逆に :S/:A/:M への
## 変換も受け付け、保存時は text をそのまま書く。
func set_record_text(idx: int, text: String) -> void:
	var parsed := _parse_line(text)
	var rec: Dictionary = records[idx]
	rec["kind"] = parsed["kind"]
	rec["fields"] = parsed["fields"]
	var fields: Dictionary = rec["fields"]
	fields["raw_text"] = text
	rec["modified"] = true


## 行と対応させてレコードを追加し、その番号を返す
func add_record(rec: Dictionary) -> int:
	struct_dirty = true
	rec["modified"] = true
	# ファイル終端 "." の後ろに入れるとサーバが読まないため、その前へ挿入
	var at := records.size()
	while at > 0 and raw_lines.line_text(at - 1).strip_edges() == "":
		at -= 1
	if at > 0 and raw_lines.line_text(at - 1).strip_edges() == ".":
		at -= 1
	raw_lines.lines.insert(at, PackedByteArray())
	raw_lines.eols.insert(at, "\n".to_utf8_buffer())
	raw_lines.dirty.insert(at, false)
	records.insert(at, rec)
	return at


## 行ごとレコードを削除する
func remove_record(idx: int) -> void:
	struct_dirty = true
	raw_lines.lines.remove_at(idx)
	raw_lines.eols.remove_at(idx)
	raw_lines.dirty.remove_at(idx)
	records.remove_at(idx)


static func _rec(kind: String, fields: Dictionary) -> Dictionary:
	return {"kind": kind, "fields": fields, "modified": false}


## 引用を尊重してアトム列へ分解する。pos 以降を [atoms, rest] で返す
static func _read_atom(s: String, pos: int) -> Array:
	var i := pos
	while i < s.length() and s[i] == " ":
		i += 1
	if i >= s.length():
		return ["", i]
	if s[i] == '"' or s[i] == "'":
		var q := s[i]
		var j := i + 1
		while j < s.length() and s[j] != q:
			j += 1
		if j < s.length():
			j += 1
		return [s.substr(i, j - i), j]
	var j := i
	while j < s.length() and s[j] != " ":
		j += 1
	return [s.substr(i, j - i), j]


static func _read_atoms(s: String, pos: int, specs: Array) -> Array:
	var atoms: Array = []
	var p := pos
	for spec in specs:
		var rest := s.substr(p).lstrip(" ")
		if rest == "":
			break
		match String(spec):
			"rest":
				atoms.append(rest)
				p = s.length()
			"opt_tok":
				var a := _read_atom(s, p)
				if String(a[0]) != "":
					atoms.append(a[0])
					p = int(a[1])
			"opt_expr_tail":
				atoms.append(rest)
				p = s.length()
			_:
				var a := _read_atom(s, p)
				atoms.append(a[0])
				p = int(a[1])
	return [atoms, s.substr(p), p]


## 条件20 は `変数 OP 右辺` で、OP と右辺が連結した形 (<=03) もある
static func _read_cc20(s: String, pos: int) -> Array:
	var atoms: Array = []
	var a := _read_atom(s, pos)
	atoms.append(String(a[0]))
	var p := int(a[1])
	a = _read_atom(s, p)
	var op := String(a[0])
	atoms.append(op)
	p = int(a[1])
	const OPS := ["=", "!", "<", "<=", ">", ">=", "&", "^", "_", "l", "g"]
	if op in OPS:
		a = _read_atom(s, p)
		atoms.append(String(a[0]))
		p = int(a[1])
	return [atoms, s.substr(p).lstrip(" "), p]


## 条件25 は 6 アトム (レベル種類・式・値・状態種別・式・境界値) が
## 基本形で、状態種別 (4 つ目) が 2/3 の時だけ 7 つ目に変動量下限
## (4桁) が続く (PHIDM_NEO v2.2)。サーバのローダと同じ分岐で読む。
static func _read_cc25(s: String, pos: int) -> Array:
	var got := _read_atoms(s, pos,
			["tok", "tok", "tok", "tok", "tok", "tok"])
	var atoms: Array = got[0]
	var p := int(got[2])
	if atoms.size() >= 4 and String(atoms[3]).to_int() >= 2:
		var a := _read_atom(s, p)
		if String(a[0]) != "":
			atoms.append(String(a[0]))
			p = int(a[1])
	return [atoms, s.substr(p), p]


static func _raw_rec(line: String) -> Dictionary:
	return _rec("raw", {"raw_text": line})


static func _parse_line(line: String) -> Dictionary:
	if line.begins_with(":S "):
		return _parse_s(line)
	if line.begins_with(":A "):
		return _parse_a(line)
	if line.begins_with(":M "):
		return _parse_m(line)
	return _raw_rec(line)


static func _parse_s(line: String) -> Dictionary:
	var p := 3
	var head: Array = []
	for k in 3:
		var a := _read_atom(line, p)
		head.append(String(a[0]))
		p = int(a[1])
	if head.size() < 3 or String(head[0]) == "" \
			or String(head[1]) == "" or String(head[2]) == "" \
			or not String(head[0]).is_valid_int() \
			or not String(head[1]).is_valid_int() \
			or not String(head[2]).is_valid_int():
		return _raw_rec(line)
	var cc := String(head[2]).to_int()
	if not CC_PARAMS.has(cc):
		# 未知の条件はパラメータ長が分からないため、後続を動作
		# ヘッダと誤読せず、原文編集できる raw 行として扱う。
		return _raw_rec(line)
	var f := {"sx": String(head[0]).to_int(), "sy": String(head[1]).to_int(),
			"cc": cc}
	var got: Array
	if cc == 20:
		got = _read_cc20(line, p)
	elif cc == 25:
		got = _read_cc25(line, p)
	else:
		var specs: Array = CC_PARAMS.get(cc, [])
		got = _read_atoms(line, p, specs)
	f["cond"] = got[0]
	p = int(got[2])
	# 動作ヘッダ (ax ay dd)
	var ah: Array = []
	for k in 3:
		var a := _read_atom(line, p)
		ah.append(String(a[0]))
		p = int(a[1])
	if ah.size() < 3 or String(ah[0]) == "" or String(ah[1]) == "" \
			or String(ah[2]) == "" \
			or not String(ah[0]).is_valid_int() \
			or not String(ah[1]).is_valid_int() \
			or not String(ah[2]).is_valid_int():
		f["tail_raw"] = line.substr(3)
		f["raw_text"] = line
		return _rec("S_partial", f)
	f["ax"] = String(ah[0]).to_int()
	f["ay"] = String(ah[1]).to_int()
	var dd := String(ah[2]).to_int()
	f["dd"] = dd
	if dd == 16:
		var x := _read_atom(line, p)
		var xa: Array = [String(x[0])]
		p = int(x[1])
		var xv := String(x[0]).to_int()
		if xv == 2 or xv == 3:
			var extra := _read_atom(line, p)
			xa.append(String(extra[0]))
			p = int(extra[1])
		var txt := _read_atom(line, p)
		xa.append(String(txt[0]))
		p = int(txt[1])
		f["act"] = xa
	else:
		var dspecs: Array = DD_PARAMS.get(dd, [])
		var agot := _read_atoms(line, p, dspecs)
		f["act"] = agot[0]
		p = int(agot[2])
	var tail_full := line.substr(p)
	var tail := tail_full.lstrip(" ")
	if tail != "" and not _is_only_padding(tail):
		f["tail_raw"] = tail_full
	return _rec("S", f)


## 末尾の空白埋め (半角/全角スペース) だけかどうか
static func _is_only_padding(s: String) -> bool:
	for i in s.length():
		var c := s[i]
		if c != " " and c != "　" and c != "\t":
			return false
	return true


static func _parse_a(line: String) -> Dictionary:
	var p := 3
	var nums: Array = []
	for k in 3:
		var a := _read_atom(line, p)
		nums.append(String(a[0]))
		p = int(a[1])
	if nums.size() < 3 or String(nums[0]) == "" \
			or String(nums[1]) == "" or String(nums[2]) == "" \
			or not String(nums[0]).is_valid_int() \
			or not String(nums[1]).is_valid_int() \
			or not String(nums[2]).is_valid_int():
		return _raw_rec(line)
	var f := {"no": String(nums[0]).to_int(), "next": String(nums[1]).to_int(),
			"wait": String(nums[2]).to_int()}
	var rest := line.substr(p).lstrip(" ")
	if rest.begins_with('"') or rest.begins_with("'"):
		var a := _read_atom(line, p)
		f["tail_kind"] = 0
		f["text"] = String(a[0])
	elif rest.begins_with("x "):
		f["tail_kind"] = 1
		f["text"] = rest
	elif rest.begins_with("f "):
		f["tail_kind"] = 2
		f["text"] = rest
	elif rest.begins_with("z "):
		# 演出 (FX) ペイロード (PHIDM_NEO 拡張、設計書 §10)
		f["tail_kind"] = 3
		f["text"] = rest
	elif rest == "y" or rest.begins_with("y "):
		# Yes/No 選択 (PHIDM_NEO 拡張、MRDM 由来)。分岐先はパラメータ
		# ではなく next=はい / wait=いいえ の欄が担う
		f["tail_kind"] = 4
		f["text"] = rest
	elif rest == "s" or rest.begins_with("s "):
		# 選択肢 (PHIDM_NEO 拡張、MRDM 由来)。next=次の選択肢行、
		# wait=選択時の分岐先
		f["tail_kind"] = 5
		f["text"] = rest
	else:
		f["tail_kind"] = -1
		f["text"] = rest
	return _rec("A", f)


static func _parse_m(line: String) -> Dictionary:
	var p := 3
	var a := _read_atom(line, p)
	var no_token := String(a[0])
	var f := {"no": no_token.to_int()}
	p = int(a[1])
	a = _read_atom(line, p)
	f["pattern"] = String(a[0])
	p = int(a[1])
	a = _read_atom(line, p)
	f["caption"] = String(a[0])
	p = int(a[1])
	if not no_token.is_valid_int() \
			or String(f["pattern"]) == "" or String(f["caption"]) == "":
		return _raw_rec(line)
	f["action"] = line.substr(p).lstrip(" ")
	return _rec("M", f)


static func build_line(rec: Dictionary) -> String:
	var f: Dictionary = rec.get("fields", {})
	if f.has("raw_text"):
		return String(f["raw_text"])
	match String(rec["kind"]):
		"raw":
			return String(f.get("text", ""))
		"S_partial":
			if f.has("tail_raw"):
				return ":S " + String(f["tail_raw"])
			return String(f.get("text", ""))
		"S":
			var parts: Array = [":S", "%03d" % int(f["sx"]),
					"%03d" % int(f["sy"]), "%02d" % int(f["cc"])]
			parts.append_array(Array(f.get("cond", [])))
			parts.append("%03d" % int(f["ax"]))
			parts.append("%03d" % int(f["ay"]))
			parts.append("%02d" % int(f["dd"]))
			parts.append_array(Array(f.get("act", [])))
			var out := " ".join(parts)
			if f.has("tail_raw"):
				out += String(f["tail_raw"])
			return out
		"A":
			var out := ":A %04d %04d %04d" % [int(f["no"]), int(f["next"]),
					int(f["wait"])]
			if String(f.get("text", "")) != "":
				out += " " + String(f["text"])
			return out
		"M":
			var out := ":M %04d %s %s" % [int(f["no"]), String(f["pattern"]),
					String(f["caption"])]
			if String(f.get("action", "")) != "":
				out += " " + String(f["action"])
			return out
	return ""


## 動作71 の引用符文字列をトークン列に分ける (引用符は外す)。
static func dd71_tokens(act: Array) -> Array:
	if act.is_empty():
		return []
	var s := String(act[0]).strip_edges()
	if s.length() >= 2 and (s[0] == '"' or s[0] == "'") \
			and s[s.length() - 1] == s[0]:
		s = s.substr(1, s.length() - 2)
	return s.split(" ", false)


## 動作71 の組み合わせ警告 (無ければ空文字)。保存は止めず、
## エディタが警告表示に使う。
## - 条件91 (実時間) は起動したキャラクターがいないため、
##   対象 self / area-self は無効。
## - 対象 world は tod のみ (chip では使えない)。
static func dd71_warning(rec: Dictionary) -> String:
	if String(rec.get("kind", "")) != "S":
		return ""
	var f: Dictionary = rec.get("fields", {})
	if int(f.get("dd", 0)) != 71:
		return ""
	var tokens := dd71_tokens(Array(f.get("act", [])))
	if tokens.size() < 2:
		return ""
	var cmd := String(tokens[0])
	var target := String(tokens[1])
	if cmd == "chip" and target == "world":
		return "警告: 対象 world は tod のみで、chip では使えません。"
	if int(f.get("cc", 0)) == 91 and target in ["self", "area-self"]:
		return "警告: 条件91 (実時間) は起動したキャラクターが" \
				+ "いないため、対象 %s は無効です。" % target \
				+ "area / all / world を使ってください。"
	return ""
