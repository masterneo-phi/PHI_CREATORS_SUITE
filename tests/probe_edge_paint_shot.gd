extends SceneTree
## スクリーンショット用プローブ: 境界通行の試作ワールドを
## マップエディタで開き、境界ペンの UI と境界線を撮影する。


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Cp932.ensure_loaded()
	root.size = Vector2i(1900, 1300)
	var main_scene: PackedScene = load("res://main.tscn")
	var main = main_scene.instantiate()
	root.add_child(main)
	await process_frame
	main.open_world("/tmp/edge_world")
	await create_timer(1.5).timeout
	main.call("_on_editor_selected", 2)
	await create_timer(1.0).timeout
	var map_editor = main.get("_editors")["map"]
	map_editor.call("_set_tool", "edge")
	(map_editor._tool_buttons["edge"] as Button).button_pressed = true
	map_editor._canvas.cell_px = 48
	map_editor._canvas.offset = Vector2.ZERO
	map_editor._canvas.queue_redraw()
	await create_timer(1.5).timeout
	var img := root.get_texture().get_image()
	if img != null:
		img.save_png("/home/hatch/workspace/your_files/PCS境界ペイント_20261215.png")
		print("saved edge paint shot")
	quit(0)
