extends SceneTree
## Native render benchmark for the meadow only; no input capture, audio, save
## files or live game process touched. Run with --resolution 1280x720.
const Meadow = preload("res://world/meadow_scene.gd")

func _initialize() -> void:
	call_deferred("run")

func sample(scene: Node3D, camera: Camera3D, label: String, position: Vector3, target: Vector3, out: String) -> void:
	camera.position = position
	camera.look_at(target)
	scene.pressure = Vector3(0.6, 0.0, -4.0)
	scene.force = 0.8
	scene.wind_time = 1.2
	scene._process(0.0)
	scene.set_process(false) # freeze wind for exactly matched screenshot/measurement
	for i in 30:
		await process_frame
	var times: Array[float] = []
	var draw_calls: Array[int] = []
	var primitives: Array[int] = []
	var prior := Time.get_ticks_usec()
	for i in 120:
		await process_frame
		var now := Time.get_ticks_usec()
		times.append(float(now - prior) / 1000.0)
		prior = now
		draw_calls.append(int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		primitives.append(int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
	times.sort()
	draw_calls.sort()
	primitives.sort()
	print("GRASS_RENDER %s median=%.3fms p95=%.3fms draws=%d triangles_or_primitives=%d" % [
		label, times[60], times[113], draw_calls[60], primitives[60]])
	if not out.is_empty():
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		if frame != null:
			frame.save_png(out.path_join(label + ".png"))

func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("native display required for grass render measurement")
		quit(1)
		return
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--bench-out="):
			out = a.substr("--bench-out=".length())
	var camera := Camera3D.new()
	camera.fov = 66.0
	root.add_child(camera)
	camera.make_current()
	print("GRASS_DEVICE ", RenderingServer.get_video_adapter_name(), " viewport=", root.size, " vsync=", DisplayServer.window_get_vsync_mode())
	var order := [true, false, false, true]
	for k in order.size():
		var scene = Meadow.new()
		scene.benchmark_single_grass = order[k]
		root.add_child(scene)
		var mode := "single" if order[k] else "tiled"
		await sample(scene, camera, mode + "_center_%d" % k, Vector3(0, 1.62, 0.8), Vector3(0, 1.3, -12), out)
		await sample(scene, camera, mode + "_edge_%d" % k, Vector3(28, 2.5, 5), Vector3(40, 1.3, -6), out)
		scene.free()
		await process_frame
	quit()
