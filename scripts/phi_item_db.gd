class_name PhiItemDb
extends RefCounted
## アイテム・魔法データベース (第28段)。
##
## アイテム定義 (:I) と魔法定義 (:M) は phi.ed / phi.crt / phi.swt の
## 中に散らばっていて、単独のデータベースファイルはサーバ側に無い。
## ここでは PCS 側のカタログとして定義を集め、テキストファイルで
## 他の作者と渡し合ってマージできる形にする。
##
## 交換ファイル形式 (CP932 / LF、人が読める):
##   # PHI ITEM/MAGIC DATABASE v1
##   # :I アイテム定義 / :M 魔法定義。# 行はコメント
##   :I <アイテムデータ>
##   :M <魔法データ>
##   .
## 取り込みはこの形式のほか、phi.ed (:I/:M の確率付き) と
## phi.crt (:P/:F 生成物) をそのまま渡されても定義だけ拾う。
##
## マージ規則:
##   - 同じ種類・同じ定義 (空白の違いを除く) は重複として飛ばす
##   - 同じ種類・同じ名前で定義が違うものは衝突。policy で
##     "keep" (既存優先) / "overwrite" (取り込み優先) /
##     "both" (両方残す) を選ぶ

const USER_PATH := "user://item_magic_db.txt"
const HEADER := "# PHI ITEM/MAGIC DATABASE v1\n" \
		+ "# :I アイテム定義 / :M 魔法定義。PHI CREATORS SUITE で" \
		+ "インポートしてマージできます。\n"

var entries: Array[Dictionary] = [] ## {kind, data, source}


# ------------------------------------------------------------ 正規化・鍵

## 定義文字列を比較用に正規化する。分解できれば組み立て直し
## (名前の詰め物・空白の揺れを吸収)、できなければ空白を畳む。
static func normalize(kind: String, data: String) -> String:
	var d := ItemForm.parse_item_data(data) if kind == "I" \
			else ItemForm.parse_spell_data(data)
	if not d.is_empty():
		return ItemForm.build_item_data(d) if kind == "I" \
				else ItemForm.build_spell_data(d)
	return " ".join(data.strip_edges().split(" ", false))


static func entry_name(kind: String, data: String) -> String:
	var d := ItemForm.parse_item_data(data) if kind == "I" \
			else ItemForm.parse_spell_data(data)
	if not d.is_empty():
		return String(d["name"])
	var dd := data.find("  ")
	return data.substr(0, dd).strip_edges() if dd >= 0 \
			else data.strip_edges()


func _dup_key(e: Dictionary) -> String:
	return String(e["kind"]) + "\n" + normalize(String(e["kind"]),
			String(e["data"]))


func _name_key(e: Dictionary) -> String:
	return String(e["kind"]) + "\n" + entry_name(String(e["kind"]),
			String(e["data"]))


## 定義として妥当か。アイテムは型番4桁16進・重さ・属性1文字、
## 魔法は効果番号2桁・属性1文字まで見る (パターンの混入防止)。
static func looks_valid(kind: String, data: String) -> bool:
	if kind == "I":
		var d := ItemForm.parse_item_data(data)
		if d.is_empty() or String(d["name"]) == "":
			return false
		var t := String(d["type"])
		if t.length() != 4:
			return false
		for c in t:
			if not (c in "0123456789abcdefABCDEF-"):
				return false
		return String(d["fn"]).length() == 1
	var s := ItemForm.parse_spell_data(data)
	if s.is_empty() or String(s["name"]) == "":
		return false
	return String(s["effect"]).length() == 2 \
			and String(s["fn"]).length() == 1


func add_entry(kind: String, data: String, source: String = "") -> bool:
	data = data.strip_edges()
	if not looks_valid(kind, data):
		return false
	entries.append({"kind": kind, "data": normalize(kind, data),
			"source": source})
	return true


# ------------------------------------------------------------ マージ

## other の全件をマージし、結果報告を返す。
## {added, duplicate, overwritten, conflicts: [名前...]}
func merge(other: PhiItemDb, policy: String = "keep") -> Dictionary:
	var report := {"added": 0, "duplicate": 0, "overwritten": 0,
			"conflicts": []}
	var by_dup := {}
	var by_name := {}
	for i in entries.size():
		by_dup[_dup_key(entries[i])] = i
		if not by_name.has(_name_key(entries[i])):
			by_name[_name_key(entries[i])] = i
	for e in other.entries:
		var dk := _dup_key(e)
		if by_dup.has(dk):
			report["duplicate"] = int(report["duplicate"]) + 1
			continue
		var nk := _name_key(e)
		if by_name.has(nk) and policy != "both":
			(report["conflicts"] as Array).append(
					entry_name(String(e["kind"]), String(e["data"])))
			if policy == "overwrite":
				var at := int(by_name[nk])
				by_dup.erase(_dup_key(entries[at]))
				entries[at] = e.duplicate()
				by_dup[dk] = at
				report["overwritten"] = int(report["overwritten"]) + 1
			continue
		if by_name.has(nk):
			(report["conflicts"] as Array).append(
					entry_name(String(e["kind"]), String(e["data"])))
		entries.append(e.duplicate())
		by_dup[dk] = entries.size() - 1
		if not by_name.has(nk):
			by_name[nk] = entries.size() - 1
		report["added"] = int(report["added"]) + 1
	return report


# ------------------------------------------------------------ 入出力

func serialize() -> PackedByteArray:
	var out := HEADER
	for e in entries:
		out += ":" + String(e["kind"]) + " " \
				+ normalize(String(e["kind"]), String(e["data"])) + "\n"
	out += ".\n"
	return Cp932.encode(out)


## 交換ファイル・phi.ed・phi.crt のどれでも定義を拾う。
## 拾えた件数は entries.size()、形式不明の行は読み飛ばす。
static func parse_bytes(data: PackedByteArray,
		source: String = "") -> PhiItemDb:
	var db := PhiItemDb.new()
	var text := Cp932.decode(data)
	for raw_line in text.split("\n"):
		var line := raw_line.strip_edges(false, true) # 右の CR 等を落とす
		if line == "" or line.begins_with("#"):
			continue
		if line == ".":
			continue
		if line.length() < 3 or line[0] != ":":
			continue
		var letter := line[1]
		var rest := line.substr(2).lstrip(" ")
		match letter:
			"I", "M":
				# phi.ed 形式は先頭に確率トークン (2桁) が付く。
				# 確率を名前の一部と誤読しないよう、2桁数字で
				# 始まる場合は外した方を先に試す。
				var sp := rest.find(" ")
				var head := rest.substr(0, sp) if sp > 0 else ""
				if head.length() == 2 and head.is_valid_int() and sp > 0:
					if db.add_entry(letter,
							rest.substr(sp + 1).lstrip(" "), source):
						continue
				db.add_entry(letter, rest, source)
			"P", "F":
				# phi.crt の生成物はアイテム定義
				db.add_entry("I", rest, source)
	return db


static func load_file(path: String) -> PhiItemDb:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	return parse_bytes(f.get_buffer(f.get_length()), path.get_file())


func save_file(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(serialize())
	f.close()
	return true


## PCS 側カタログ (user://) の読み書き。無ければ空。
static func load_user() -> PhiItemDb:
	if FileAccess.file_exists(USER_PATH):
		var db := load_file(USER_PATH)
		if db != null:
			return db
	return PhiItemDb.new()


func save_user() -> bool:
	return save_file(USER_PATH)


# ------------------------------------------------------------ world から収集

## 開いている world の定義を全部拾う。
## phi.ed の :I/:M、phi.crt の :P/:F、phi.swt の引用文字列中の
## アイテム定義 (動作14 の出現アイテム等)。
static func collect_from_project(project: WorldProject) -> PhiItemDb:
	var db := PhiItemDb.new()
	if project.ed != null:
		for rec in project.ed.records:
			if String(rec["kind"]) != "sub":
				continue
			var f: Dictionary = rec["fields"]
			var letter := String(f.get("letter", ""))
			if letter in ["I", "M"]:
				db.add_entry(letter, String(f.get("data", "")), "phi.ed")
	if project.crt != null:
		for rec in project.crt.records:
			if String(rec["kind"]) in ["P", "F"]:
				db.add_entry("I",
						String(rec["fields"].get("rest", "")).lstrip(" "),
						"phi.crt")
	if project.swt != null:
		for i in project.swt.raw_lines.line_count():
			var line := project.swt.raw_lines.line_text(i)
			var pos := 0
			while true:
				var q1 := line.find("\"", pos)
				if q1 < 0:
					break
				var q2 := line.find("\"", q1 + 1)
				if q2 < 0:
					break
				var inner := line.substr(q1 + 1, q2 - q1 - 1)
				db.add_entry("I", inner, "phi.swt")
				pos = q2 + 1
	return db
