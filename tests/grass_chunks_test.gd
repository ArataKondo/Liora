extends SceneTree
## Check that frustum batching preserves every transform and uses the same
## physical environmental feedback shader, with a margin for vertex movement.
const Meadow = preload("res://world/meadow_scene.gd")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var tiled = Meadow.new()
	tiled.benchmark_single_grass = false
	var single = Meadow.new()
	single.benchmark_single_grass = true
	root.add_child(tiled)
	root.add_child(single)
	var rng_a := RandomNumberGenerator.new()
	var rng_b := RandomNumberGenerator.new()
	rng_a.seed = 2388
	rng_b.seed = 2388
	# Match the five random draws per blade before layout.
	for i in 45:
		rng_a.randf()
		rng_b.randf()
	var grouped: Dictionary = tiled._grass_groups(rng_a, false)
	var flat: Dictionary = single._grass_groups(rng_b, true)
	var before: Array = flat[Vector2i.ZERO]
	var unique := {}
	for key in grouped:
		for t: Transform3D in grouped[key]:
			assert(Vector2i(floori(t.origin.x / Meadow.GRASS_CHUNK_SIZE), floori(t.origin.z / Meadow.GRASS_CHUNK_SIZE)) == key)
			unique[t] = unique.get(t, 0) + 1
	for t in before:
		assert(unique.get(t, 0) > 0)
		unique[t] -= 1
	for count in unique.values():
		assert(count == 0)
	assert(tiled.grass_chunks.size() == grouped.size())
	assert(single.grass_chunks.size() == 1)
	var instances := 0
	for chunk in tiled.grass_chunks:
		instances += chunk.multimesh.visible_instance_count
		assert(chunk.multimesh.custom_aabb.size.x > 0.0)
		assert(chunk.material_override == tiled.grass_material)
	assert(instances == before.size())
	assert(single.grass_chunks[0].multimesh.visible_instance_count == instances)
	assert(tiled.grass_material.shader.code == single.grass_material.shader.code)
	tiled.pressure = Vector3(2.4, 0.0, -3.0)
	tiled.force = 0.7
	tiled._process(0.1)
	assert(tiled.grass_material.get_shader_parameter("pressure") == tiled.pressure)
	assert(is_equal_approx(float(tiled.grass_material.get_shader_parameter("force")), 0.7))
	print("GRASS_CHUNKS PASS instances=%d chunks=%d" % [instances, tiled.grass_chunks.size()])
	tiled.free()
	single.free()
	quit()
