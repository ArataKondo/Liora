extends SceneTree
## Pixel comparison of the native ABBA benchmark screenshots, no visual changes
## or external packages; pass the local screenshot directory as --bench-out=.
func _initialize() -> void:
	call_deferred("run")

func compare(a_path: String, b_path: String) -> void:
	var a := Image.load_from_file(a_path)
	var b := Image.load_from_file(b_path)
	assert(a != null and b != null and a.get_size() == b.get_size())
	a.convert(Image.FORMAT_RGB8)
	b.convert(Image.FORMAT_RGB8)
	var x := a.get_data()
	var y := b.get_data()
	var differences := 0
	var difference_sum := 0
	var max_difference := 0
	for i in x.size():
		var d := absi(int(x[i]) - int(y[i]))
		if d > 0:
			differences += 1
		difference_sum += d
		max_difference = maxi(max_difference, d)
	print("IMAGE_COMPARE %s vs %s changed_channels=%.5f%% mean_abs_channel_delta=%.5f/255 max=%d" % [
		a_path.get_file(), b_path.get_file(), 100.0 * differences / x.size(),
		float(difference_sum) / x.size(), max_difference])

func run() -> void:
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--bench-out="):
			out = a.substr("--bench-out=".length())
	if out.is_empty():
		push_error("pass --bench-out=<screenshot directory>")
		quit(1)
		return
	for view in ["center", "edge"]:
		var reference := out.path_join("single_" + view + "_0.png")
		compare(reference, out.path_join("single_" + view + "_3.png"))
		compare(reference, out.path_join("tiled_" + view + "_1.png"))
	quit()
