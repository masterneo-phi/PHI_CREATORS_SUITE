extends HSplitContainer
## アイテム・魔法データベースエディタ (第28段)。
##
## PCS 側カタログ (user://item_magic_db.txt) にアイテム定義 (:I) と
## 魔法定義 (:M) を集める。現在の world から収集でき、交換ファイル
## (.txt) で他の作者と渡し合ってマージできる。取り込みは交換形式の
## ほか phi.ed / phi.crt を直接渡されても定義だけ拾う。
## 同名で定義が違う衝突は、既存優先 / 取り込み優先 / 両方残すを選ぶ。

var _project: WorldProject
var _db: PhiItemDb
var _list: ItemList
var _detail: VBoxContainer
var _status: Label
var _filter: LineEdit
var _kind_filter: OptionButton
var _policy: OptionButton
var _view: Array[int] = [] ## 表示中の entries index
var _sel := -1 ## 選択中の entries index

const POLICIES: Array[String] = ["keep", "overwrite", "both"]
const POLICY_LABELS: Array[String] = [
	"同名の衝突: 既存を残す", "同名の衝突: 取り込んだ方で上書き",
	"同名の衝突: 両方残す"]


func setup(project: WorldProject) -> void:
	_project = project
	_db = PhiItemDb.load_user()
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(460, 0)
	add_child(left)
	var note := Label.new()
	note.text = "アイテム (:I) と魔法 (:M) の定義カタログです。" \
			+ "world から収集したり、ファイルで渡し合ってマージできます。" \
			+ "カタログ自体はこの PC に保存され、world データには入りません。"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.modulate = Color(0.75, 0.75, 0.75)
	left.add_child(note)
	var row1 := HBoxContainer.new()
	left.add_child(row1)
	_add_button(row1, "現在の world から収集してマージ",
			_on_collect)
	_add_button(row1, "ファイルから取り込んでマージ", _on_import)
	var row2 := HBoxContainer.new()
	left.add_child(row2)
	_add_button(row2, "全件をファイルへ書き出す", func() -> void:
		_on_export(false))
	_add_button(row2, "選択分だけ書き出す", func() -> void:
		_on_export(true))
	_policy = OptionButton.new()
	for l in POLICY_LABELS:
		_policy.add_item(l)
	left.add_child(_policy)
	var row3 := HBoxContainer.new()
	left.add_child(row3)
	_kind_filter = OptionButton.new()
	for l in ["全部", "アイテムのみ", "魔法のみ"]:
		_kind_filter.add_item(l)
	_kind_filter.item_selected.connect(func(_i: int) -> void: _refresh())
	row3.add_child(_kind_filter)
	_filter = LineEdit.new()
	_filter.placeholder_text = "名前で絞り込み"
	_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filter.text_changed.connect(func(_t: String) -> void: _refresh())
	row3.add_child(_filter)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.select_mode = ItemList.SELECT_MULTI
	_list.item_selected.connect(_on_item_selected)
	left.add_child(_list)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.modulate = Color(1.0, 0.95, 0.75)
	left.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(scroll)
	split_offset = int(left.custom_minimum_size.x)
	_detail = VBoxContainer.new()
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_detail)
	_refresh()
	_set_status("カタログ %d 件 (アイテム %d / 魔法 %d)" % [
			_db.entries.size(), _count_kind("I"), _count_kind("M")])


func _add_button(parent: Control, text: String,
		on_pressed: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(on_pressed)
	parent.add_child(b)
	return b


func _count_kind(kind: String) -> int:
	var n := 0
	for e in _db.entries:
		if String(e["kind"]) == kind:
			n += 1
	return n


func _set_status(text: String) -> void:
	_status.text = text


func _refresh(keep_sel: int = -1) -> void:
	_view.clear()
	_list.clear()
	var q := _filter.text.strip_edges().to_lower()
	var kf := _kind_filter.selected
	for i in _db.entries.size():
		var e := _db.entries[i]
		var kind := String(e["kind"])
		if kf == 1 and kind != "I":
			continue
		if kf == 2 and kind != "M":
			continue
		var name := PhiItemDb.entry_name(kind, String(e["data"]))
		if q != "" and not name.to_lower().contains(q):
			continue
		_view.append(i)
		_list.add_item(("[アイテム] " if kind == "I" else "[魔法] ")
				+ name)
	_sel = keep_sel
	if keep_sel >= 0 and _view.has(keep_sel):
		_list.select(_view.find(keep_sel))
		_show(keep_sel)
	else:
		_show(-1)


func _on_item_selected(idx: int) -> void:
	if idx >= 0 and idx < _view.size():
		_sel = _view[idx]
		_show(_sel)


func _show(entry_idx: int) -> void:
	for child in _detail.get_children():
		_detail.remove_child(child)
		child.queue_free()
	if entry_idx < 0 or entry_idx >= _db.entries.size():
		var l := Label.new()
		l.text = "左の一覧から選ぶと、ここで定義を編集できます。" \
				+ "複数選択 (Ctrl+クリック) して「選択分だけ書き出す」" \
				+ "こともできます。"
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail.add_child(l)
		return
	var e := _db.entries[entry_idx]
	var kind := String(e["kind"])
	var title := Label.new()
	title.text = ("アイテム: " if kind == "I" else "魔法: ") \
			+ PhiItemDb.entry_name(kind, String(e["data"]))
	title.add_theme_color_override("font_color", AppTheme.GOLD)
	_detail.add_child(title)
	if String(e.get("source", "")) != "":
		var src := Label.new()
		src.text = "由来: " + String(e["source"])
		src.modulate = Color(0.75, 0.75, 0.75)
		_detail.add_child(src)
	var applied := func(new_data: String) -> void:
		e["data"] = PhiItemDb.normalize(kind, new_data)
		_db.save_user()
		# 一覧の名前表示だけ追随させる (選択は保つ)
		var vi := _view.find(entry_idx)
		if vi >= 0:
			_list.set_item_text(vi,
					("[アイテム] " if kind == "I" else "[魔法] ")
					+ PhiItemDb.entry_name(kind, String(e["data"])))
	var ok := ItemForm.build_item_form(_detail, String(e["data"]), applied) \
			if kind == "I" else ItemForm.build_spell_form(
					_detail, String(e["data"]), applied)
	if not ok:
		var edit := LineEdit.new()
		edit.text = String(e["data"])
		edit.text_changed.connect(func(t: String) -> void:
			applied.call(t))
		_detail.add_child(edit)
	var row := HBoxContainer.new()
	_detail.add_child(row)
	_add_button(row, "定義行をコピー", func() -> void:
		DisplayServer.clipboard_set(":" + kind + " "
				+ String(e["data"]))
		_set_status("定義行をコピーしました"))
	if kind == "I":
		_add_button(row, "クリエイト生成物として world へ追加",
				func() -> void: _add_to_crt(entry_idx))
	_add_button(row, "カタログから削除", func() -> void:
		_db.entries.remove_at(entry_idx)
		_db.save_user()
		_refresh()
		_set_status("削除しました (残り %d 件)" % _db.entries.size()))


## 選択アイテムを phi.crt のレシピ生成物 (:P) として追加する。
## 素材は仮置きなので、クリエイトエディタで直す前提。
func _add_to_crt(entry_idx: int) -> void:
	if _project.crt == null:
		if not _project.create_file("crt"):
			_set_status("phi.crt が作れませんでした")
			return
	var data := String(_db.entries[entry_idx]["data"])
	for proto in [":P " + data,
			":S Material1                     0001 01 n 00 00 00 00",
			":S Material2                     0001 01 n 00 00 00 00", "."]:
		var rec: Dictionary
		if proto == ".":
			rec = {"kind": "term", "fields": {}, "modified": true}
		else:
			rec = {"kind": proto[1],
					"fields": {"rest": proto.substr(2)},
					"modified": true}
		_project.crt.add_record(rec)
	_set_status("phi.crt にレシピを追加しました (素材は仮置き。" \
			+ "保存ボタンで書き出されます)")


func _merge_and_report(other: PhiItemDb, what: String) -> void:
	var policy := POLICIES[_policy.selected]
	var r := _db.merge(other, policy)
	_db.save_user()
	_refresh()
	var msg := "%s: 追加 %d 件 / 重複 %d 件 / 上書き %d 件" % [
			what, int(r["added"]), int(r["duplicate"]),
			int(r["overwritten"])]
	var conflicts: Array = r["conflicts"]
	if not conflicts.is_empty():
		msg += " / 同名の衝突 %d 件 (%s)" % [conflicts.size(),
				"、".join(conflicts.slice(0, 8))]
		if conflicts.size() > 8:
			msg += " 他"
	_set_status(msg + "。カタログは %d 件です" % _db.entries.size())


func _on_collect() -> void:
	var other := PhiItemDb.collect_from_project(_project)
	if other.entries.is_empty():
		_set_status("この world からは定義が拾えませんでした")
		return
	_merge_and_report(other, "world から収集 (%d 件)" % other.entries.size())


func _file_dialog(save: bool, title: String) -> FileDialog:
	var dlg := FileDialog.new()
	dlg.transparent = true # Mac で黒く潰れないように
	dlg.access = FileDialog.ACCESS_FILESYSTEM
	dlg.file_mode = FileDialog.FILE_MODE_SAVE_FILE if save \
			else FileDialog.FILE_MODE_OPEN_FILE
	dlg.title = title
	dlg.filters = PackedStringArray([
			"*.txt ; アイテム・魔法データベース (交換形式)",
			"phi.ed ; エネミーデータ (定義だけ拾う)",
			"phi.crt ; クリエイトデータ (生成物だけ拾う)",
			"* ; すべてのファイル"])
	add_child(dlg)
	return dlg


func _on_import() -> void:
	var dlg := _file_dialog(false,
			"取り込むファイルを選択 (交換形式 / phi.ed / phi.crt)")
	dlg.file_selected.connect(func(path: String) -> void:
		var other := PhiItemDb.load_file(path)
		if other == null or other.entries.is_empty():
			_set_status("定義が拾えませんでした: " + path.get_file())
			return
		_merge_and_report(other, path.get_file() + " から取り込み"))
	dlg.popup_centered(Vector2i(900, 600))


func _on_export(selected_only: bool) -> void:
	var out := PhiItemDb.new()
	if selected_only:
		for vi in _list.get_selected_items():
			if vi >= 0 and vi < _view.size():
				out.entries.append(
						_db.entries[_view[vi]].duplicate())
		if out.entries.is_empty():
			_set_status("書き出す分を一覧で選択してください")
			return
	else:
		for e in _db.entries:
			out.entries.append(e.duplicate())
		if out.entries.is_empty():
			_set_status("カタログが空です。先に収集か取り込みをしてください")
			return
	var dlg := _file_dialog(true, "データベースの書き出し先")
	dlg.current_file = "item_magic_db.txt"
	dlg.file_selected.connect(func(path: String) -> void:
		if out.save_file(path):
			_set_status("%d 件を書き出しました: %s" % [
					out.entries.size(), path.get_file()])
		else:
			_set_status("書き出せませんでした: " + path))
	dlg.popup_centered(Vector2i(900, 600))
