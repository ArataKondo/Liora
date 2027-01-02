extends SceneTree
## CPU-only timing of contact search. Same deterministic sparse scenes on both
## paths; no save, drawing, or full game FPS claim.
func _initialize() -> void:
	call_deferred("run")

func make_world(count: int, spacing: float = 2.0) -> MeadowWorld:
	var w := MeadowWorld.new()
	for i in count:
		var m := MaterialDef.new()
		m.size = Vector3.ONE * 0.2
		w.spawn_body(m, Vector3(float(i % 32) * spacing, 1.0, float(i / 32) * spacing))
	return w

func measure(w: MeadowWorld, brute: bool, reps: int) -> float:
	for i in 3:
		w._step_contacts(1.0 / 60.0, brute)
	var times: Array[float] = []
	for i in reps:
		var start := Time.get_ticks_usec()
		w._step_contacts(1.0 / 60.0, brute)
		times.append(float(Time.get_ticks_usec() - start) / 1000.0)
	times.sort()
	return times[times.size() / 2]

func run() -> void:
	for n in [5, 32, 64, 256, 1024]:
		var w := make_world(n)
		var reps := 15 if n > 256 else 60
		var base := measure(w, true, reps)
		var base_checks := w.last_contact_checks
		var opt := measure(w, false, reps)
		print("CONTACT_BENCH n=%d reps=%d all_pairs=%.4fms grid=%.4fms checks=%d->%d" % [
			n, reps, base, opt, base_checks, w.last_contact_checks])
	# Rebuild a dense scene outside each timed sample. Positional correction
	# would otherwise leave old and new paths with different sample histories.
	for n in [64, 256]:
		var base_times: Array[float] = []
		var opt_times: Array[float] = []
		for i in 15:
			var base_w := make_world(n, 0.04)
			var opt_w := make_world(n, 0.04)
			var start := Time.get_ticks_usec()
			base_w._step_contacts(1.0 / 60.0, true)
			base_times.append(float(Time.get_ticks_usec() - start) / 1000.0)
			start = Time.get_ticks_usec()
			opt_w._step_contacts(1.0 / 60.0)
			opt_times.append(float(Time.get_ticks_usec() - start) / 1000.0)
		base_times.sort()
		opt_times.sort()
		print("DENSE_BENCH n=%d reps=15 all_pairs=%.4fms grid=%.4fms" % [
			n, base_times[7], opt_times[7]])
	quit()
