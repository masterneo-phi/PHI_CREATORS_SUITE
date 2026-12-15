class_name MapCanvas
extends Control
## マップ描画キャンバス (phi.dd 地形 + phi.fd エリア + phi.od 配置)。
## チップシートがあれば実グラフィック、無ければ色+ペア文字で描く。

signal hover_changed(x: int, y: int)
signal object_picked(rec_idx: int)
signal painted
signal coord_picked(x: int, y: int)
signal pick_cancelled
signal offset_changed
signal history_changed
signal edge_picked(kind: int)

var dd: PhiDd:
	set(value):
		dd = value
		invalidate_static()
var fd: PhiFd:
	set(value):
		fd = value
		invalidate_static()
var od: PhiOd
var chip_tex: Texture2D:
	set(value):
		chip_tex = value
		invalidate_static()
var show_area := false
var show_objects := true
## 座標指定モード (他エディタからマップで座標を選ばせる)
var pick_mode := false
## 出現位置 (phi.ed) とスイッチ位置 (phi.swt) のマーカー。
## 各要素は {x, y, label}。switch_targets は動作位置 (ax, ay)。
var show_spawns := true
var show_switches := true
var spawn_points: Array = []
var switch_points: Array = []
var switch_targets: Array = []
## 選択中エリアの強調表示 (-1 = なし)
var highlight_area := -1
var mode := "terrain" ## terrain / fill / surface / area / object / height / edge
var pen_code := 0xFC
var pen_roof := false
var pen_height := 1 ## 高さペンの段数 (1/2/3/-1、0 = 消去)
var pen_area := 0
var show_edges := true ## 境界通行 (:E) の表示
var pen_edge_kind := PhiDd.EDGE_CLIFF ## 境界ペンの種類 (9=一方通行、0=消去)
var _hover_edge := {} ## {x, y, axis, fwd} 持ち主マスと通れる向き
var _last_paint_pos := Vector2.ZERO
var cell_px := 16
var offset := Vector2.ZERO ## 左上に表示するマス (小数可)
var selected_object := -1

## 静的レイヤーキャッシュ (v0.7.3): 地形・表面・高さ・エリア・
## ハイライト・格子を画像へ焼いておき、再描画は貼り付け+文字+動的
## 要素だけにする。データ編集・チップ・ズーム・表示切替で無効化する。
var _cache_tex: ImageTexture
var _cache_region := Rect2i() ## 焼いてあるセル範囲 (size 0 = 無効)
var _cache_cell_px := 0
var _cache_key := ""
var cache_builds := 0 ## 計測・テスト用カウンタ
var _surfaces_cache: Dictionary = {}
var _surfaces_dirty := true
var surfaces_builds := 0 ## 計測・テスト用カウンタ
## リサイズ/パンのデバウンス: 連続操作中はキャッシュの貼り付けだけにし、
## 落ち着いた時点で1回だけ通常描画する。
var _deferring := false
var _settle_timer: Timer

var _hover := Vector2i(-1, -1)
## Undo/Redo (第14段): 1ストローク = 押してから離すまでの変更を
## キー (d:x:y / f:x:y / t:x:y / o:idx / e:x:y:axis) ごとの旧値→新値で記録する
var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []
var _stroke: Dictionary = {}
var _stroke_active := false
var _painting := false
var _panning := false
var _pan_start := Vector2.ZERO
var _offset_start := Vector2.ZERO
var _drag_obj := -1

const CHIP_BYTE_TO_INDEX := {
	0x20: [0], 0x3A: [1], 0x2B: [2], 0x54: [1, 3], 0x5F: [4],
	0x6F: [5], 0x40: [6], 0x23: [7], 0x48: [8], 0x49: [9],
	0x3D: [10], 0x5B: [11], 0x7B: [12], 0x7C: [13], 0x78: [14],
	0x25: [15], 0x2F: [16], 0x3E: [17], 0x3F: [31], 0x73: [0],
}
## 境界の種類ごとの線の色 (一方通行は崖色+矢印)
const EDGE_COLORS := {
	PhiDd.EDGE_CLIFF: Color(0.90, 0.48, 0.16),
	PhiDd.EDGE_FENCE: Color(0.35, 0.85, 0.40),
	PhiDd.EDGE_MONSTER: Color(0.72, 0.42, 1.0),
	PhiDd.EDGE_INTELLIGENT: Color(1.0, 0.28, 0.28),
	PhiDd.EDGE_ASTRAL: Color(0.30, 0.90, 0.95),
}
const FALLBACK_COLORS := {
	0x00: Color(0.24, 0.22, 0.19), 0x10: Color(0.30, 0.45, 0.20),
	0x11: Color(0.38, 0.52, 0.24), 0x12: Color(0.16, 0.35, 0.62),
	0xD1: Color(0.10, 0.22, 0.45), 0xDC: Color(0.16, 0.32, 0.14),
	0xEC: Color(0.45, 0.45, 0.50), 0xFC: Color(0.52, 0.30, 0.22),
	0xFD: Color(0.35, 0.30, 0.28), 0x7C: Color(0.55, 0.40, 0.25),
	0xD0: Color(0.65, 0.70, 0.75), 0xDD: Color(0.60, 0.68, 0.72),
	0xC0: Color(0.40, 0.40, 0.44), 0x20: Color(0.55, 0.55, 0.55),
	0x40: Color(0.24, 0.22, 0.19), 0x80: Color(0.24, 0.22, 0.19),
	0xC2: Color(0.24, 0.22, 0.19), 0x08: Color(0.35, 0.20, 0.45),
	0x42: Color(0.45, 0.35, 0.20), 0x13: Color(0.50, 0.45, 0.30),
	0x01: Color(0.45, 0.40, 0.30), 0x6C: Color(0.45, 0.45, 0.50),
	0x79: Color(0.52, 0.30, 0.22),
}


func _ready() -> void:
	clip_contents = true # 拡大時に枠外へ描かない (第14段)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST # 拡大時もドットを保つ
	_settle_timer = Timer.new()
	_settle_timer.one_shot = true
	_settle_timer.wait_time = 0.12
	_settle_timer.timeout.connect(_on_settle)
	add_child(_settle_timer)
	resized.connect(_on_resized)


## リサイズ開始/継続: 収束タイマを張り直し、その間は軽い描画にする。
func _on_resized() -> void:
	_note_interaction()


## パンやリサイズの連続操作を記録し、収束までの再描画を軽くする。
func _note_interaction() -> void:
	_deferring = true
	if _settle_timer != null:
		_settle_timer.start()


## 連続操作が落ち着いた: 通常描画を1回だけ行う。
func _on_settle() -> void:
	_deferring = false
	queue_redraw()


## 静的レイヤーと表面辞書を無効化する (データ編集・読込・チップ変更時)。
func invalidate_static() -> void:
	_cache_region = Rect2i()
	_surfaces_dirty = true


## 表面 (:T) 辞書。キャッシュし、:T が変わるまで作り直さない。
func _surfaces() -> Dictionary:
	if _surfaces_dirty:
		surfaces_builds += 1
		_surfaces_cache = {}
		if dd != null and dd.tail != null:
			for t in dd.t_records():
				_surfaces_cache[Vector2i(int(t["x"]), int(t["y"]))] \
						= String(t["pair"])
		_surfaces_dirty = false
	return _surfaces_cache


func cell_at_pos(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / cell_px + offset.x),
			floori(p.y / cell_px + offset.y))


func _cell_rect(cx: int, cy: int) -> Rect2:
	return Rect2((cx - offset.x) * cell_px, (cy - offset.y) * cell_px,
			cell_px, cell_px)


## 表示範囲がマップの端を越えないよう offset を締める (第6段)。
func clamp_offset() -> void:
	if dd == null:
		return
	var vis_x := size.x / float(cell_px)
	var vis_y := size.y / float(cell_px)
	offset.x = clampf(offset.x, 0.0, maxf(0.0, dd.size_x - vis_x))
	offset.y = clampf(offset.y, 0.0, maxf(0.0, dd.size_y - vis_y))


func _draw() -> void:
	if dd == null:
		return
	clamp_offset()
	var font := get_theme_default_font()
	# マップ全体の輪郭 (余白枠の中で範囲が分かるように)
	var extent := Rect2(Vector2(-offset.x, -offset.y) * cell_px,
			Vector2(dd.size_x, dd.size_y) * cell_px)
	draw_rect(extent, Color(0.9, 0.9, 0.95, 0.85), false, 2.5)
	var vr := _visible_range()
	if vr.size.x <= 0 or vr.size.y <= 0:
		_draw_overlays(vr, font)
		return
	if _painting:
		# ペイント中は従来どおり直接描く (キャッシュはストローク後に焼く)
		_draw_cells_direct(vr, font)
	elif _deferring and _cache_tex != null:
		# リサイズ/パンの連続中: キャッシュの貼り付けだけ (収束時に通常描画)
		_blit_cache()
	else:
		if not _cache_valid_for(vr):
			_build_static_cache(vr)
		_blit_cache()
		_draw_labels(vr, font)
	_draw_overlays(vr, font)


## 現在の表示セル範囲 (従来 _draw の x0..y1 と同じ定義)。
func _visible_range() -> Rect2i:
	var x0 := maxi(0, floori(offset.x))
	var y0 := maxi(0, floori(offset.y))
	var x1 := mini(dd.size_x - 1, x0 + ceili(size.x / cell_px) + 1)
	var y1 := mini(dd.size_y - 1, y0 + ceili(size.y / cell_px) + 1)
	return Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1)


## キャッシュの依存キー (データ/チップ/表示フラグの同一性)。
func _current_key() -> String:
	return "%d|%d|%d|%s|%d" % [
		dd.get_instance_id() if dd != null else 0,
		fd.get_instance_id() if fd != null else 0,
		chip_tex.get_instance_id() if chip_tex != null else 0,
		show_area, highlight_area]


func _cache_valid_for(vr: Rect2i) -> bool:
	if _cache_tex == null or _cache_region.size.x <= 0:
		return false
	if _cache_cell_px != cell_px or _cache_key != _current_key():
		return false
	return vr.position.x >= _cache_region.position.x \
			and vr.position.y >= _cache_region.position.y \
			and vr.end.x <= _cache_region.end.x \
			and vr.end.y <= _cache_region.end.y


## 焼く範囲: 表示範囲 + 周囲マージン (約512px分)。画像が巨大に
## ならないよう総画素数でマージンを絞る。
func _cache_region_for(need: Rect2i) -> Rect2i:
	var bounds := Rect2i(0, 0, dd.size_x, dd.size_y)
	var margin := clampi(ceili(512.0 / float(cell_px)), 2, 96)
	var region := need.grow(margin).intersection(bounds)
	while margin > 0 and region.size.x * cell_px * region.size.y * cell_px \
			> 24000000:
		margin = margin * 3 / 4
		region = need.grow(margin).intersection(bounds)
	return region


## 静的レイヤーを画像へ焼く。従来 _draw のセル描画と同じ順序・合成で
## 地形→屋根→表面枠→高さ→エリア→ハイライト→格子 を重ねる。
## 文字 (ペア/段数/エリアコード) だけは焼かず _draw_labels で描く。
func _build_static_cache(need: Rect2i) -> void:
	cache_builds += 1
	var region := _cache_region_for(need)
	var img := Image.create_empty(region.size.x * cell_px,
			region.size.y * cell_px, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var surfaces := _surfaces()
	var chip_img: Image = null
	if chip_tex != null:
		var raw := chip_tex.get_image()
		if raw != null:
			chip_img = raw.duplicate()
			chip_img.convert(Image.FORMAT_RGBA8)
			chip_img.resize(16 * cell_px, 3 * cell_px,
					Image.INTERPOLATE_NEAREST)
	var tiles := _make_bake_tiles()
	for cy in range(region.position.y, region.end.y):
		for cx in range(region.position.x, region.end.x):
			_bake_cell(img, chip_img, tiles, surfaces, cx, cy,
					(cx - region.position.x) * cell_px,
					(cy - region.position.y) * cell_px)
	if _cache_tex != null and _cache_tex.get_width() == img.get_width() \
			and _cache_tex.get_height() == img.get_height():
		_cache_tex.update(img)
	else:
		_cache_tex = ImageTexture.create_from_image(img)
	_cache_region = region
	_cache_cell_px = cell_px
	_cache_key = _current_key()


## 焼き付け用タイル (単色 Image 群)。solid は色ごとに遅延生成する。
func _make_bake_tiles() -> Dictionary:
	var disc := Image.create_empty(7, 7, false, Image.FORMAT_RGBA8)
	disc.fill(Color(0, 0, 0, 0))
	for y in 7:
		for x in 7:
			var dx := x - 3
			var dy := y - 3
			if dx * dx + dy * dy <= 9:
				disc.set_pixel(x, y, Color(1, 0.9, 0.3, 0.95))
	var grid_h := Image.create_empty(cell_px, 1, false, Image.FORMAT_RGBA8)
	grid_h.fill(Color(0, 0, 0, 0.18))
	var grid_v := Image.create_empty(1, cell_px, false, Image.FORMAT_RGBA8)
	grid_v.fill(Color(0, 0, 0, 0.18))
	var surf_h := Image.create_empty(cell_px, 1, false, Image.FORMAT_RGBA8)
	surf_h.fill(Color(0.2, 0.9, 0.9))
	var surf_v := Image.create_empty(1, cell_px, false, Image.FORMAT_RGBA8)
	surf_v.fill(Color(0.2, 0.9, 0.9))
	var hl_h := Image.create_empty(cell_px, 1, false, Image.FORMAT_RGBA8)
	hl_h.fill(Color(1.0, 0.9, 0.2, 0.9))
	var hl_v := Image.create_empty(1, cell_px, false, Image.FORMAT_RGBA8)
	hl_v.fill(Color(1.0, 0.9, 0.2, 0.9))
	return {"disc": disc, "grid_h": grid_h, "grid_v": grid_v,
		"surf_h": surf_h, "surf_v": surf_v, "hl_h": hl_h, "hl_v": hl_v,
		"solid": {}}


func _solid_tile(tiles: Dictionary, col: Color) -> Image:
	var solids: Dictionary = tiles["solid"]
	if not solids.has(col):
		var t := Image.create_empty(cell_px, cell_px, false,
				Image.FORMAT_RGBA8)
		t.fill(col)
		solids[col] = t
	return solids[col]


## 画像端で切りながら blend する (チップの上方向のはみ出し用)。
func _blend_clipped(img: Image, src_img: Image, src: Rect2i,
		dst_pos: Vector2i) -> void:
	var d := Rect2i(dst_pos, src.size)
	var clipped := d.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	if clipped.size.x <= 0 or clipped.size.y <= 0:
		return
	img.blend_rect(src_img,
			Rect2i(src.position + (clipped.position - dst_pos),
					clipped.size),
			clipped.position)


## 枠線を Image へ stamp する (x, y, sz の正方形に rings 本の輪)。
func _stamp_outline(img: Image, ht: Image, vt: Image, x: int, y: int,
		sz: int, rings: int) -> void:
	for r in rings:
		var ix := x + r
		var iy := y + r
		var isz := sz - r * 2
		if isz <= 0:
			return
		img.blend_rect(ht, Rect2i(0, 0, isz, 1), Vector2i(ix, iy))
		img.blend_rect(ht, Rect2i(0, 0, isz, 1),
				Vector2i(ix, iy + isz - 1))
		img.blend_rect(vt, Rect2i(0, 0, 1, isz), Vector2i(ix, iy))
		img.blend_rect(vt, Rect2i(0, 0, 1, isz),
				Vector2i(ix + isz - 1, iy))


func _bake_cell(img: Image, chip_img: Image, tiles: Dictionary,
		surfaces: Dictionary, cx: int, cy: int, px: int, py: int) -> void:
	var code := dd.code_at(cx, cy)
	if chip_img != null:
		var disp := String(PhiDd.CODE_TO_DISP.get(code, " "))
		var byte := disp.unicode_at(0) if disp != "" else 0x20
		var indices: Array = CHIP_BYTE_TO_INDEX.get(byte, [0])
		var half := int(0.5 * cell_px)
		var full_h := int(1.5 * cell_px)
		for k in indices.size():
			var idx := int(indices[k])
			var src := Rect2i((idx % 16) * cell_px, (idx / 16) * full_h,
					cell_px, full_h)
			if k == 0:
				src.position.y += half
				src.size.y = cell_px
				_blend_clipped(img, chip_img, src, Vector2i(px, py))
			else:
				_blend_clipped(img, chip_img, src,
						Vector2i(px, py - half))
	else:
		img.fill_rect(Rect2i(px, py, cell_px, cell_px),
				FALLBACK_COLORS.get(code, Color(0.3, 0.3, 0.3)))
	if dd.roof_at(cx, cy):
		img.blend_rect(tiles["disc"], Rect2i(0, 0, 7, 7),
				Vector2i(px + cell_px - 7, py + 1))
	if surfaces.has(Vector2i(cx, cy)):
		_stamp_outline(img, tiles["surf_h"], tiles["surf_v"],
				px + 1, py + 1, cell_px - 2, 2)
	var h := dd.height_at(cx, cy)
	if h != 0:
		var tint := Color(1, 1, 1, 0.13 * h) if h > 0 \
				else Color(0, 0, 0, 0.30)
		img.blend_rect(_solid_tile(tiles, tint),
				Rect2i(0, 0, cell_px, cell_px), Vector2i(px, py))
	if show_area and fd != null:
		var ac := fd.code_at(cx, cy)
		var col := Color.from_hsv(fmod(ac * 0.618, 1.0), 0.55, 0.9, 0.35)
		img.blend_rect(_solid_tile(tiles, col),
				Rect2i(0, 0, cell_px, cell_px), Vector2i(px, py))
	if highlight_area >= 0 and fd != null \
			and fd.code_at(cx, cy) == highlight_area:
		img.blend_rect(_solid_tile(tiles, Color(1.0, 0.95, 0.35, 0.38)),
				Rect2i(0, 0, cell_px, cell_px), Vector2i(px, py))
		_stamp_outline(img, tiles["hl_h"], tiles["hl_v"], px, py,
				cell_px, 2)
	img.blend_rect(tiles["grid_h"], Rect2i(0, 0, cell_px, 1),
			Vector2i(px, py))
	img.blend_rect(tiles["grid_h"], Rect2i(0, 0, cell_px, 1),
			Vector2i(px, py + cell_px - 1))
	img.blend_rect(tiles["grid_v"], Rect2i(0, 0, 1, cell_px),
			Vector2i(px, py))
	img.blend_rect(tiles["grid_v"], Rect2i(0, 0, 1, cell_px),
			Vector2i(px + cell_px - 1, py))


## キャッシュを現在の offset/cell_px で貼る。
func _blit_cache() -> void:
	if _cache_tex == null or _cache_cell_px != cell_px:
		return
	var dst := Rect2((Vector2(_cache_region.position) - offset) * cell_px,
			Vector2(_cache_region.size) * cell_px)
	draw_texture_rect_region(_cache_tex, dst,
			Rect2(Vector2.ZERO, _cache_region.size * _cache_cell_px))


## 焼けない文字だけを描く (フォールバックのペア文字・段数・エリアコード)。
## 従来 _draw と同じ位置・順序 (ペア→段数→エリア)。
func _draw_labels(vr: Rect2i, font: Font) -> void:
	if cell_px < 16:
		return
	var pair_mode := chip_tex == null
	var area_mode := show_area and fd != null
	for cy in range(vr.position.y, vr.end.y):
		for cx in range(vr.position.x, vr.end.x):
			var rect := _cell_rect(cx, cy)
			if pair_mode:
				var pair := String(PhiDd.CODE_TO_PAIR.get(
						dd.code_at(cx, cy), "  "))
				draw_string(font, rect.position + Vector2(3, cell_px - 4),
						pair, HORIZONTAL_ALIGNMENT_LEFT, -1, 12,
						Color(1, 1, 1, 0.75))
			var h := dd.height_at(cx, cy)
			if h != 0:
				var label := "+%d" % h if h > 0 else "-1"
				var col := Color(1, 1, 0.85, 0.95) if h > 0 \
						else Color(0.65, 0.9, 1, 0.95)
				draw_string(font, rect.position + Vector2(2, 11), label,
						HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col)
			if area_mode:
				draw_string(font, rect.position + Vector2(2, 13),
						"%02x" % fd.code_at(cx, cy),
						HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
						Color(1, 1, 1, 0.9))


## 従来 _draw のセル描画そのまま (ペイント中の直接描画用)。
func _draw_cells_direct(vr: Rect2i, font: Font) -> void:
	var x0 := vr.position.x
	var y0 := vr.position.y
	var x1 := vr.end.x - 1
	var y1 := vr.end.y - 1
	var surfaces := _surfaces()
	for cy in range(y0, y1 + 1):
		for cx in range(x0, x1 + 1):
			var rect := _cell_rect(cx, cy)
			var code := dd.code_at(cx, cy)
			_draw_terrain(rect, code, dd.roof_at(cx, cy), font)
			if surfaces.has(Vector2i(cx, cy)):
				draw_rect(Rect2(rect.position + Vector2(1, 1),
						rect.size - Vector2(2, 2)), Color(0.2, 0.9, 0.9),
						false, 1.5)
			var h := dd.height_at(cx, cy)
			if h != 0:
				_draw_height(rect, h, font)
			if show_area and fd != null:
				var ac := fd.code_at(cx, cy)
				var col := Color.from_hsv(fmod(ac * 0.618, 1.0), 0.55, 0.9, 0.35)
				draw_rect(rect, col)
				if cell_px >= 16:
					draw_string(font, rect.position + Vector2(2, 13),
							"%02x" % ac, HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
							Color(1, 1, 1, 0.9))
			if highlight_area >= 0 and fd != null \
					and fd.code_at(cx, cy) == highlight_area:
				draw_rect(rect, Color(1.0, 0.95, 0.35, 0.38))
				draw_rect(rect, Color(1.0, 0.9, 0.2, 0.9), false, 1.5)
			draw_rect(rect, Color(0, 0, 0, 0.18), false, 1.0)
## 動的要素 (オブジェクト・マーカー・ホバー)。静的層の上に描く。
func _draw_overlays(vr: Rect2i, font: Font) -> void:
	var x0 := vr.position.x
	var y0 := vr.position.y
	var x1 := vr.end.x - 1
	var y1 := vr.end.y - 1
	if show_edges:
		_draw_edges(x0, x1, y0, y1)
	if show_objects and od != null:
		for i in od.records.size():
			var rec := od.records[i]
			if String(rec["kind"]) != "O":
				continue
			var f: Dictionary = rec["fields"]
			var ox := int(f["x"])
			var oy := int(f["y"])
			if ox < x0 or ox > x1 or oy < y0 or oy > y1 or ox < 0:
				continue
			var rect := _cell_rect(ox, oy)
			var center := rect.get_center()
			var r := cell_px * 0.36
			var pts := PackedVector2Array([
					center + Vector2(0, -r), center + Vector2(r, 0),
					center + Vector2(0, r), center + Vector2(-r, 0)])
			draw_colored_polygon(pts, Color(1.0, 0.62, 0.15, 0.92))
			if i == selected_object:
				draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2],
						pts[3], pts[0]]), Color.WHITE, 2.0)
			if cell_px >= 24:
				draw_string(font, rect.position + Vector2(1, cell_px - 3),
						String(f["gname"]).substr(0, 4),
						HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)
	if show_spawns:
		for p in spawn_points:
			_draw_point_mark(int(p["x"]), int(p["y"]), x0, x1, y0, y1,
					Color(1.0, 0.25, 0.3, 0.95), String(p.get("label", "")),
					font, true)
	if show_switches:
		for p in switch_points:
			_draw_point_mark(int(p["x"]), int(p["y"]), x0, x1, y0, y1,
					Color(0.25, 0.85, 1.0, 0.95), String(p.get("label", "")),
					font, false)
		for p in switch_targets:
			var tx := int(p["x"])
			var ty := int(p["y"])
			if tx < x0 or tx > x1 or ty < y0 or ty > y1:
				continue
			var rect := _cell_rect(tx, ty)
			draw_circle(rect.get_center(), maxf(2.0, cell_px * 0.14),
					Color(0.25, 0.85, 1.0, 0.8))
	if _hover.x >= 0:
		if pick_mode:
			draw_rect(_cell_rect(_hover.x, _hover.y), Color(1, 0.3, 1, 0.95),
					false, 2.5)
		else:
			draw_rect(_cell_rect(_hover.x, _hover.y), Color(1, 1, 1, 0.85),
					false, 1.5)


## 境界通行の線。持ち主マスの東辺・南辺へ種類の色で引く。
## 一方通行は通れる向きへ矢印を付ける。境界ペン中はホバー中の
## 辺を白く太く重ねて、どこへ引かれるか分かるようにする。
func _draw_edges(x0: int, x1: int, y0: int, y1: int) -> void:
	var w := maxf(2.0, cell_px / 7.0)
	for cy in range(maxi(0, y0 - 1), mini(dd.size_y - 1, y1) + 1):
		for cx in range(maxi(0, x0 - 1), mini(dd.size_x - 1, x1) + 1):
			for axis in [PhiDd.EDGE_AXIS_EAST, PhiDd.EDGE_AXIS_SOUTH]:
				var code := dd.edge_at(cx, cy, axis)
				if code == PhiDd.EDGE_NONE:
					continue
				var seg := _edge_segment(cx, cy, axis)
				draw_line(seg[0], seg[1], Color(0, 0, 0, 0.75), w + 2.0)
				draw_line(seg[0], seg[1],
						EDGE_COLORS.get(code & PhiDd.EDGE_KIND_MASK,
								Color.WHITE), w)
				if code & PhiDd.EDGE_ONEWAY_MASK:
					_draw_oneway_arrow(cx, cy, axis, code)
	if mode == "edge" and not _hover_edge.is_empty():
		var seg2 := _edge_segment(int(_hover_edge["x"]),
				int(_hover_edge["y"]), int(_hover_edge["axis"]))
		draw_line(seg2[0], seg2[1], Color(1, 1, 1, 0.95), w + 1.5)


## 持ち主マスの辺の画面上の線分 [始点, 終点]。
func _edge_segment(cx: int, cy: int, axis: int) -> Array[Vector2]:
	var r := _cell_rect(cx, cy)
	if axis == PhiDd.EDGE_AXIS_EAST:
		return [Vector2(r.end.x, r.position.y), Vector2(r.end.x, r.end.y)]
	return [Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.end.y)]


func _draw_oneway_arrow(cx: int, cy: int, axis: int, code: int) -> void:
	var seg := _edge_segment(cx, cy, axis)
	var mid := (seg[0] + seg[1]) * 0.5
	var dir := Vector2.ZERO
	if axis == PhiDd.EDGE_AXIS_EAST:
		dir = Vector2.RIGHT if code & PhiDd.EDGE_ONEWAY_FWD else Vector2.LEFT
	else:
		dir = Vector2.DOWN if code & PhiDd.EDGE_ONEWAY_FWD else Vector2.UP
	var side := Vector2(-dir.y, dir.x)
	var a := maxf(4.0, cell_px * 0.30)
	var pts := PackedVector2Array([mid + dir * a,
			mid - dir * a * 0.6 + side * a * 0.7,
			mid - dir * a * 0.6 - side * a * 0.7])
	draw_colored_polygon(pts, Color(1.0, 0.85, 0.25, 0.98))
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[0]]),
			Color(0, 0, 0, 0.8), 1.5)


## マウス位置に一番近いマスの辺を境界として返す。
## {x, y, axis, fwd}: 持ち主マス・軸・クリックしたマスから
## その辺の外へ抜ける向きが +軸 (東/南) かどうか。
## 一方通行はこの向きにだけ通れる形で置かれる。範囲外は {}。
func edge_at_pos(p: Vector2) -> Dictionary:
	var fx := p.x / cell_px + offset.x
	var fy := p.y / cell_px + offset.y
	var c := Vector2i(floori(fx), floori(fy))
	if c.x < 0 or c.y < 0 or c.x >= dd.size_x or c.y >= dd.size_y:
		return {}
	var lx := fx - c.x
	var ly := fy - c.y
	# [辺までの距離, 持ち主x, 持ち主y, 軸, fwd]
	var cand: Array = [
		[lx, c.x - 1, c.y, PhiDd.EDGE_AXIS_EAST, false],
		[1.0 - lx, c.x, c.y, PhiDd.EDGE_AXIS_EAST, true],
		[ly, c.x, c.y - 1, PhiDd.EDGE_AXIS_SOUTH, false],
		[1.0 - ly, c.x, c.y, PhiDd.EDGE_AXIS_SOUTH, true],
	]
	cand.sort_custom(func(a: Array, b: Array) -> bool:
		return float(a[0]) < float(b[0]))
	var best: Array = cand[0]
	var ox := int(best[1])
	var oy := int(best[2])
	if ox < 0 or oy < 0 or ox >= dd.size_x or oy >= dd.size_y:
		return {}
	return {"x": ox, "y": oy, "axis": int(best[3]), "fwd": bool(best[4])}


## 境界ペンを1点へ適用する (ドラッグ中は補間して呼ばれる)。
func _apply_edge_pos(p: Vector2) -> void:
	var e := edge_at_pos(p)
	if e.is_empty():
		return
	var code := PhiDd.EDGE_NONE
	if pen_edge_kind == PhiDd.EDGE_PEN_ONEWAY:
		code = PhiDd.EDGE_CLIFF | (PhiDd.EDGE_ONEWAY_FWD if bool(e["fwd"]) \
				else PhiDd.EDGE_ONEWAY_BACK)
	elif pen_edge_kind != PhiDd.EDGE_NONE:
		code = pen_edge_kind
	_record("e:%d:%d:%d" % [int(e["x"]), int(e["y"]), int(e["axis"])],
			dd.edge_at(int(e["x"]), int(e["y"]), int(e["axis"])))
	dd.set_edge(int(e["x"]), int(e["y"]), int(e["axis"]), code)
	painted.emit()
	queue_redraw()


## 座標マーカー (出現位置=赤い菱形、スイッチ=水色の四角)。
func _draw_point_mark(px: int, py: int, x0: int, x1: int, y0: int, y1: int,
		col: Color, label: String, font: Font, diamond: bool) -> void:
	if px < x0 or px > x1 or py < y0 or py > y1:
		return
	var rect := _cell_rect(px, py)
	var center := rect.get_center()
	var r := cell_px * 0.38
	var pts: PackedVector2Array
	if diamond:
		pts = PackedVector2Array([center + Vector2(0, -r),
				center + Vector2(r, 0), center + Vector2(0, r),
				center + Vector2(-r, 0), center + Vector2(0, -r)])
	else:
		pts = PackedVector2Array([
				center + Vector2(-r, -r), center + Vector2(r, -r),
				center + Vector2(r, r), center + Vector2(-r, r),
				center + Vector2(-r, -r)])
	draw_polyline(pts, col, 2.0)
	if cell_px >= 24 and label != "":
		draw_string(font, rect.position + Vector2(1, 11), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col)


func _draw_terrain(rect: Rect2, code: int, roof: bool, font: Font) -> void:
	var disp := String(PhiDd.CODE_TO_DISP.get(code, " "))
	var byte := disp.unicode_at(0) if disp != "" else 0x20
	var indices: Array = CHIP_BYTE_TO_INDEX.get(byte, [0])
	if chip_tex != null:
		for k in indices.size():
			var idx := int(indices[k])
			var src := Rect2((idx % 16) * 32, (idx / 16) * 48, 32, 48)
			var dst := Rect2(rect.position + Vector2(0, -cell_px * 0.5),
					Vector2(cell_px, cell_px * 1.5))
			if k == 0:
				dst = Rect2(rect.position, rect.size)
				src = Rect2(src.position + Vector2(0, 16), Vector2(32, 32))
			draw_texture_rect_region(chip_tex, dst, src)
	else:
		draw_rect(rect, FALLBACK_COLORS.get(code, Color(0.3, 0.3, 0.3)))
		if cell_px >= 16:
			var pair := String(PhiDd.CODE_TO_PAIR.get(code, "  "))
			draw_string(font, rect.position + Vector2(3, cell_px - 4), pair,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.75))
	if roof:
		draw_circle(rect.position + Vector2(cell_px - 4, 4), 3.0,
				Color(1, 0.9, 0.3, 0.95))


## 高さの表示 (地形モード・見た目モード共通)。丘は白を重ねて
## 明るく、窪地は黒を重ねて暗くし、段数を小さい文字で示す。
## NeoPHI の自動生成 (段ごとの色調変更) に寄せた近似表現。
func _draw_height(rect: Rect2, h: int, font: Font) -> void:
	if h > 0:
		draw_rect(rect, Color(1, 1, 1, 0.13 * h))
	else:
		draw_rect(rect, Color(0, 0, 0, 0.30))
	if cell_px >= 16:
		var label := "+%d" % h if h > 0 else "-1"
		var col := Color(1, 1, 0.85, 0.95) if h > 0 \
				else Color(0.65, 0.9, 1, 0.95)
		draw_string(font, rect.position + Vector2(2, 11), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col)


func _gui_input(event: InputEvent) -> void:
	if dd == null:
		return
	if pick_mode and event is InputEventMouseButton:
		var mb2 := event as InputEventMouseButton
		if mb2.button_index == MOUSE_BUTTON_LEFT and mb2.pressed:
			var c := cell_at_pos(mb2.position)
			if c.x >= 0 and c.y >= 0 and c.x < dd.size_x and c.y < dd.size_y:
				coord_picked.emit(c.x, c.y)
			return
		if mb2.button_index == MOUSE_BUTTON_RIGHT and mb2.pressed:
			pick_cancelled.emit()
			return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			offset.y -= 3
			clamp_offset()
			offset_changed.emit()
			queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			offset.y += 3
			clamp_offset()
			offset_changed.emit()
			queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_panning = mb.pressed
			_pan_start = mb.position
			_offset_start = offset
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			if mode == "edge":
				_pick_edge(mb.position)
			else:
				_pick(cell_at_pos(mb.position))
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				grab_focus()
				_begin_stroke()
				_last_paint_pos = mb.position
				if mode == "edge":
					_apply_edge_pos(mb.position)
				else:
					_apply(cell_at_pos(mb.position))
				_painting = mode in ["terrain", "area", "surface",
						"height", "edge"]
			else:
				_painting = false
				_drag_obj = -1
				_end_stroke()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _panning:
			offset = _offset_start - (mm.position - _pan_start) / cell_px
			clamp_offset()
			_note_interaction() # 連続パン中は軽い描画、収束時に通常描画
			offset_changed.emit()
			queue_redraw()
			return
		var c := cell_at_pos(mm.position)
		if c != _hover and c.x >= 0 and c.y >= 0 \
				and c.x < dd.size_x and c.y < dd.size_y:
			_hover = c
			hover_changed.emit(c.x, c.y)
			queue_redraw()
		if mode == "edge":
			var he := edge_at_pos(mm.position)
			if he != _hover_edge:
				_hover_edge = he
				queue_redraw()
		if _painting and mode == "edge":
			# 速いドラッグでも辺が途切れないよう補間して塗る
			var dist := _last_paint_pos.distance_to(mm.position)
			var steps := maxi(1, ceili(dist / maxf(2.0, cell_px / 3.0)))
			for i in range(1, steps + 1):
				_apply_edge_pos(_last_paint_pos.lerp(mm.position,
						float(i) / steps))
			_last_paint_pos = mm.position
		elif _painting:
			_apply(c)
		elif _drag_obj >= 0:
			_move_drag_obj(c)


func _pick(c: Vector2i) -> void:
	if c.x < 0 or c.y < 0 or c.x >= dd.size_x or c.y >= dd.size_y:
		return
	if mode == "area" and fd != null:
		pen_area = fd.code_at(c.x, c.y)
	elif mode == "height":
		pen_height = dd.height_at(c.x, c.y)
	else:
		pen_code = dd.code_at(c.x, c.y)
		pen_roof = dd.roof_at(c.x, c.y)
	painted.emit()
	queue_redraw()


## 境界の右クリック吸い取り (一方通行は種類だけ拾う)。
func _pick_edge(p: Vector2) -> void:
	var e := edge_at_pos(p)
	if e.is_empty():
		return
	var code := dd.edge_at(int(e["x"]), int(e["y"]), int(e["axis"]))
	if code == PhiDd.EDGE_NONE:
		pen_edge_kind = PhiDd.EDGE_NONE
	elif code & PhiDd.EDGE_ONEWAY_MASK:
		pen_edge_kind = PhiDd.EDGE_PEN_ONEWAY
	else:
		pen_edge_kind = code & PhiDd.EDGE_KIND_MASK
	edge_picked.emit(pen_edge_kind)
	painted.emit()
	queue_redraw()


func _apply(c: Vector2i) -> void:
	if c.x < 0 or c.y < 0 or c.x >= dd.size_x or c.y >= dd.size_y:
		return
	match mode:
		"terrain":
			_record_cell(c)
			dd.set_cell(c.x, c.y, pen_code, pen_roof)
		"fill":
			_fill(c, dd.code_at(c.x, c.y))
		"area":
			if fd != null:
				_record_area(c)
				fd.set_cell(c.x, c.y, pen_area)
		"surface":
			_paint_surface(c)
		"height":
			_record_cell(c)
			dd.set_height(c.x, c.y, pen_height)
		"object":
			var idx := _object_at(c)
			selected_object = idx
			_drag_obj = idx
			if idx >= 0 and od != null:
				var f: Dictionary = od.records[idx]["fields"]
				_record("o:%d" % idx, [int(f["x"]), int(f["y"])])
			object_picked.emit(idx)
	if mode in ["terrain", "fill", "area", "surface", "height"]:
		invalidate_static() # dd/fd/:T が変わったので静的層を作り直す
	painted.emit()
	queue_redraw()


func _fill(c: Vector2i, from_code: int) -> void:
	if from_code == pen_code:
		return
	var stack: Array[Vector2i] = [c]
	var seen := {}
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		if seen.has(p) or p.x < 0 or p.y < 0 or p.x >= dd.size_x \
				or p.y >= dd.size_y:
			continue
		seen[p] = true
		if dd.code_at(p.x, p.y) != from_code:
			continue
		_record_cell(p)
		dd.set_cell(p.x, p.y, pen_code, pen_roof)
		stack.append_array([p + Vector2i(1, 0), p + Vector2i(-1, 0),
				p + Vector2i(0, 1), p + Vector2i(0, -1)])


func _paint_surface(c: Vector2i) -> void:
	_record("t:%d:%d" % [c.x, c.y], _surface_pair_at(c))
	var pair := String(PhiDd.CODE_TO_PAIR.get(pen_code, "  "))
	for t in dd.t_records():
		if int(t["x"]) == c.x and int(t["y"]) == c.y:
			dd.set_t_record(int(t["line"]), c.x, c.y, pair)
			return
	dd.add_t_record(c.x, c.y, pair)


func _object_at(c: Vector2i) -> int:
	if od == null:
		return -1
	for i in od.records.size():
		var rec := od.records[i]
		if String(rec["kind"]) != "O":
			continue
		if int(rec["fields"]["x"]) == c.x and int(rec["fields"]["y"]) == c.y:
			return i
	return -1


func _move_drag_obj(c: Vector2i) -> void:
	if od == null or _drag_obj < 0:
		return
	if c.x < 0 or c.y < 0 or c.x >= dd.size_x or c.y >= dd.size_y:
		return
	var rec := od.records[_drag_obj]
	rec["fields"]["x"] = c.x
	rec["fields"]["y"] = c.y
	od.touch(rec)
	object_picked.emit(_drag_obj)
	queue_redraw()


# --- Undo/Redo (第14段) ---------------------------------------------

func _record_cell(c: Vector2i) -> void:
	_record("d:%d:%d" % [c.x, c.y], [dd.code_at(c.x, c.y),
			dd.roof_at(c.x, c.y), dd.height_at(c.x, c.y)])


func _record_area(c: Vector2i) -> void:
	if fd != null:
		_record("f:%d:%d" % [c.x, c.y], fd.code_at(c.x, c.y))


func _surface_pair_at(c: Vector2i) -> String:
	for t in dd.t_records():
		if int(t["x"]) == c.x and int(t["y"]) == c.y:
			return String(t["pair"])
	return ""


func _begin_stroke() -> void:
	_stroke = {}
	_stroke_active = true


func _record(key: String, old_value: Variant) -> void:
	if not _stroke_active or _stroke.has(key):
		return
	_stroke[key] = {"old": old_value}


func _end_stroke() -> void:
	_stroke_active = false
	if _stroke.is_empty():
		return
	var entry := {}
	for key in _stroke.keys():
		var cur: Variant = _read_key(key)
		var old: Variant = _stroke[key]["old"]
		if old != cur:
			entry[key] = {"old": old, "new": cur}
	_stroke = {}
	if entry.is_empty():
		return
	_undo_stack.append(entry)
	if _undo_stack.size() > 100:
		_undo_stack.pop_front()
	_redo_stack.clear()
	history_changed.emit()


func _read_key(key: String) -> Variant:
	var p := key.split(":")
	match p[0]:
		"d":
			return [dd.code_at(int(p[1]), int(p[2])),
					dd.roof_at(int(p[1]), int(p[2])),
					dd.height_at(int(p[1]), int(p[2]))]
		"f":
			return fd.code_at(int(p[1]), int(p[2])) if fd != null else 0
		"t":
			return _surface_pair_at(Vector2i(int(p[1]), int(p[2])))
		"o":
			var f: Dictionary = od.records[int(p[1])]["fields"]
			return [int(f["x"]), int(f["y"])]
		"e":
			return dd.edge_at(int(p[1]), int(p[2]), int(p[3]))
	return null


func _apply_key(key: String, value: Variant) -> void:
	var p := key.split(":")
	match p[0]:
		"d":
			var v: Array = value
			dd.set_cell_full(int(p[1]), int(p[2]), int(v[0]), bool(v[1]),
					int(v[2]))
		"f":
			if fd != null:
				fd.set_cell(int(p[1]), int(p[2]), int(value))
		"t":
			var c := Vector2i(int(p[1]), int(p[2]))
			var line := -1
			for t in dd.t_records():
				if int(t["x"]) == c.x and int(t["y"]) == c.y:
					line = int(t["line"])
					break
			if String(value) == "":
				if line >= 0:
					dd.remove_t_record(line)
			elif line >= 0:
				dd.set_t_record(line, c.x, c.y, String(value))
			else:
				dd.add_t_record(c.x, c.y, String(value))
		"o":
			var rec := od.records[int(p[1])]
			var v2: Array = value
			rec["fields"]["x"] = int(v2[0])
			rec["fields"]["y"] = int(v2[1])
			od.touch(rec)
		"e":
			dd.set_edge(int(p[1]), int(p[2]), int(p[3]), int(value))


func can_undo() -> bool:
	return not _undo_stack.is_empty()


func can_redo() -> bool:
	return not _redo_stack.is_empty()


func undo() -> void:
	if _undo_stack.is_empty():
		return
	var entry: Dictionary = _undo_stack.pop_back()
	for key in entry.keys():
		_apply_key(key, entry[key]["old"])
	_redo_stack.append(entry)
	invalidate_static()
	history_changed.emit()
	painted.emit()
	queue_redraw()


func redo() -> void:
	if _redo_stack.is_empty():
		return
	var entry: Dictionary = _redo_stack.pop_back()
	for key in entry.keys():
		_apply_key(key, entry[key]["new"])
	_undo_stack.append(entry)
	invalidate_static()
	history_changed.emit()
	painted.emit()
	queue_redraw()
