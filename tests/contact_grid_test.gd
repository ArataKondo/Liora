extends SceneTree
## Compare the accelerated path against the original lexicographic all-pairs
## traversal with the identical contact law. No save files or UI required.

var failures := 0

func _initialize() -> void:
	call_deferred("run")

func expect(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func make_world(count: int, seed: int, spacing: float) -> MeadowWorld:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var w := MeadowWorld.new()
	for i in count:
		var m := MaterialDef.new()
		m.size = Vector3.ONE * rng.randf_range(0.1, 0.65)
		m.density = rng.randf_range(0.7, 6.0)
		m.thermal_cond = rng.randf_range(0.1, 4.0)
		m.mana_cond = rng.randf_range(0.1, 1.0)
		m.mana_cap = rng.randf_range(1.0, 3.0)
		var b := w.spawn_body(m, Vector3(
			rng.randf_range(-spacing, spacing),
			rng.randf_range(-spacing, spacing),
			rng.randf_range(-spacing, spacing)))
		b.velocity = Vector3(rng.randf_range(-2.0, 2.0), rng.randf_range(-2.0, 2.0), rng.randf_range(-2.0, 2.0))
		b.temp_c = rng.randf_range(18.0, 220.0)
		b.mana_stored = rng.randf_range(0.0, m.mana_cap)
	return w

func clone_world(src: MeadowWorld) -> MeadowWorld:
	var dst := MeadowWorld.new()
	for body in src.bodies:
		dst.bodies.append(PhysicsBody.from_dict(body.to_dict()))
	return dst

func same_state(a: MeadowWorld, b: MeadowWorld) -> bool:
	for i in a.bodies.size():
		var x := a.bodies[i]
		var y := b.bodies[i]
		if x.to_dict() != y.to_dict() or x.mana_flux_recent != y.mana_flux_recent:
			return false
	return true

func compare(w: MeadowWorld, label: String, steps: int) -> void:
	var other := clone_world(w)
	for i in steps:
		w._step_contacts(1.0 / 60.0)
		other._step_contacts(1.0 / 60.0, true)
		expect(same_state(w, other), "%s diverged at step %d" % [label, i])

func run() -> void:
	# A contact correction crosses a grid boundary, creating a new contact with
	# a later index in the same outer iteration. A static candidate set misses it.
	var chain := MeadowWorld.new()
	var m := MaterialDef.new()
	m.size = Vector3.ONE * 0.4
	m.density = 1.0
	m.thermal_cond = 10.0
	chain.spawn_body(m, Vector3(0.39, 0.0, 0.0)).temp_c = 200.0
	chain.spawn_body(m, Vector3(0.45, 0.0, 0.0))
	chain.spawn_body(m, Vector3(-0.03, 0.0, 0.0))
	for i in 40:
		chain.spawn_body(m, Vector3(10.0 + i, 0.0, 0.0))
	compare(chain, "cross-cell correction", 1)
	expect(chain.bodies[2].temp_c > PhysicsBody.AMBIENT_TEMP, "new contact after correction receives heat")
	# Randomize order, material sizes, signed coordinates, and dense clusters.
	for seed in 20:
		for spread: float in [0.2, 1.2, 10.0]:
			compare(make_world(64, seed + 11, spread), "seed %d spread %s" % [seed, spread], 6)
	# No contacts and extreme coordinate fallback.
	var sparse := make_world(128, 25, 250.0)
	compare(sparse, "sparse", 3)
	var far := make_world(40, 29, 0.8)
	far.bodies[0].position.x = 1000001.0
	compare(far, "out-of-range fallback", 3)
	print("Contact grid exact-state comparison: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
