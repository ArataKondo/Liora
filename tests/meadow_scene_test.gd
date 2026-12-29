extends SceneTree
const Scene = preload("res://main.tscn")
var failed := false

func expect(ok: bool, msg: String) -> void:
	if not ok:
		push_error("FAILED: " + msg)
		failed = true

func _initialize() -> void:
	call_deferred("run_tests")

func run_tests() -> void:
	var game = Scene.instantiate()
	var save := "user://liora_meadow_scene_test_%d.json" % Time.get_ticks_usec()
	game.world.save_path = save
	root.add_child(game)
	await process_frame
	await process_frame
	# 原則6：通常画面にはパネル・ボタン・数値・誘導文字がない
	expect(not game.pause_panel.visible, "no menu on launch")
	expect(game.world.bodies.size() == 5, "5 initial meadow materials")
	expect(game.world.save_path != "user://liora_experiment_v1.json", "independent save path")
	# 回路の自由描画ノード追加と描画更新
	var stroke: Array[Vector3] = [Vector3(-1.5, 0.0, -3.2), Vector3(-1.1, 0.0, -3.2), Vector3(-0.7, 0.0, -3.2)]
	game.world.circuit.add_stroke(stroke)
	game.world.circuit.inject_at(stroke[0], 1.5, 0.25)
	for i in 10:
		game.world.step(0.05)
	game._sync_all_visuals(0.05)
	expect(game.circuit_vis.mesh_inst.mesh != null, "circuit rendered")
	# 一時停止・リセット
	game._set_paused(true)
	expect(game.pause_panel.visible and not game.dot.visible, "pause panel toggles cleanly")
	game._reset_meadow()
	expect(not game.paused and game.world.circuit.edges.is_empty(), "reset clears circuit and resumes")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save))
	print("Liora-Meadow scene tests ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
