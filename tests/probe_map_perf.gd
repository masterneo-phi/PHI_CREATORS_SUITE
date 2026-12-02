extends SceneTree
## 性能計測プローブ (スイート外): NEO 参照データ (512x512) で MapCanvas の
## 再描画コスト・リサイズ嵐・パン嵐を実測する。修正前後で同じ条件で比較する。
## 実行: godot --headless -s tests/probe_map_perf.gd

const NEO_DIR := "/home/hatch/workspace/goals/phantasmal-cube/hidden_files/fix5_work/ref_neo"
const CHIP_PATH := "/home/hatch/workspace/.zipstage/mac/chip_tofup/Base.bmp"


class CountingCanvas:
	extends MapCanvas
	var draws := 0
	var draw_msec := 0

	func _draw() -> void:
		var t0 := Time.get_ticks_msec()
		draws += 1
		super._draw()
		draw_msec += int(Time.get_ticks_msec() - t0)


func _initialize() -> void:
	_run.call_deferred()


func _redraws(c: CountingCanvas, n: int) -> void:
	for i in n:
		c.queue_redraw()
		await process_frame
		await process_frame


func _report(label: String, c: CountingCanvas, wall: int) -> void:
	var cb = c.get("cache_builds")
	var sb = c.get("surfaces_builds")
	print("PERF %s: draws=%d draw_msec=%d wall_msec=%d cache_builds=%s surfaces_builds=%s" % [
		label, c.draws, c.draw_msec, wall,
		str(cb) if cb != null else "n/a",
		str(sb) if sb != null else "n/a"])


func _run() -> void:
	Cp932.ensure_loaded()
	var dd := PhiDd.load_file(NEO_DIR.path_join("phi.dd"), 512, 512)
	var fd := PhiFd.load_file(NEO_DIR.path_join("phi.fd"), 512, 512)
	if dd == null or fd == null:
		print("PERF ERROR: NEO data load failed")
		quit(1)
		return
	print("PERF data: dd=%dx%d t_records=%d" % [dd.size_x, dd.size_y,
		dd.t_records().size()])
	var chip_tex: Texture2D = null
	var f := FileAccess.open(CHIP_PATH, FileAccess.READ)
	if f != null:
		var img := BmpLoader.decode_bmp(f.get_buffer(f.get_length()))
		f.close()
		if img != null:
			chip_tex = ImageTexture.create_from_image(BmpLoader.mask_h(img))
	print("PERF chip_tex: ", chip_tex != null)

	var c := CountingCanvas.new()
	root.add_child(c)
	c.dd = dd
	c.fd = fd
	c.size = Vector2(1600, 1000)
	await process_frame
	await process_frame

	# S1: チップなし (フォールバック描画) cell 16
	c.chip_tex = null
	c.cell_px = 16
	c.offset = Vector2.ZERO
	c.draws = 0
	c.draw_msec = 0
	var t0 := Time.get_ticks_msec()
	await _redraws(c, 20)
	_report("S1 fallback px16 redraws", c, int(Time.get_ticks_msec() - t0))

	# S2: チップあり cell 16
	c.chip_tex = chip_tex
	c.draws = 0
	c.draw_msec = 0
	t0 = Time.get_ticks_msec()
	await _redraws(c, 20)
	_report("S2 chip px16 redraws", c, int(Time.get_ticks_msec() - t0))

	# S3: チップあり cell 8 (広域表示 = セル数最大級)
	c.cell_px = 8
	c.draws = 0
	c.draw_msec = 0
	t0 = Time.get_ticks_msec()
	await _redraws(c, 20)
	_report("S3 chip px8 redraws", c, int(Time.get_ticks_msec() - t0))

	# S4: リサイズ嵐 (cell 8): サイズを連続変更し、収束後まで測る
	c.draws = 0
	c.draw_msec = 0
	t0 = Time.get_ticks_msec()
	for i in 40:
		c.size = Vector2(1200 + (i % 7) * 100, 800 + (i % 5) * 60)
		await process_frame
		await process_frame
	var settle_end := Time.get_ticks_msec() + 600
	while Time.get_ticks_msec() < settle_end:
		await process_frame
	_report("S4 chip px8 resize storm", c, int(Time.get_ticks_msec() - t0))

	# S5: パン嵐 (cell 16): offset を連続変更
	c.size = Vector2(1600, 1000)
	c.cell_px = 16
	c.offset = Vector2.ZERO
	await process_frame
	c.draws = 0
	c.draw_msec = 0
	t0 = Time.get_ticks_msec()
	for i in 40:
		c.offset = Vector2(i * 2.0, 0)
		c.queue_redraw()
		await process_frame
		await process_frame
	settle_end = Time.get_ticks_msec() + 600
	while Time.get_ticks_msec() < settle_end:
		await process_frame
	_report("S5 chip px16 pan storm", c, int(Time.get_ticks_msec() - t0))

	# S6: チップあり cell 48 (拡大表示の健全性)
	c.cell_px = 48
	c.offset = Vector2.ZERO
	c.draws = 0
	c.draw_msec = 0
	t0 = Time.get_ticks_msec()
	await _redraws(c, 20)
	_report("S6 chip px48 redraws", c, int(Time.get_ticks_msec() - t0))

	print("PERF-DONE")
	quit(0)
