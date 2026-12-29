extends SceneTree
## Issue #13：回路の導線抵抗発熱・開放 vs 閉回路循環持続性・旧セーブ互換・大規模60ノード安定性の検証。

var failed := false

func expect(ok: bool, msg: String) -> void:
	if not ok:
		push_error("FAILED: " + msg)
		failed = true

func _initialize() -> void:
	call_deferred("run_tests")

func run_tests() -> void:
	var dt := 0.05

	# 1. 開放回路 vs 閉回路：同一ノード数・同一初期注入で閉回路の方が魔力保持と持続発熱が高い
	var g_open := CircuitGraph.new()
	g_open.add_stroke([
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.4, 0.0, 0.0),
		Vector3(0.8, 0.0, 0.0),
		Vector3(1.2, 0.0, 0.0),
	])
	g_open.mana[0] = 2.0

	var g_loop := CircuitGraph.new()
	g_loop.add_stroke([
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.4, 0.0, 0.0),
		Vector3(0.4, 0.0, 0.4),
		Vector3(0.0, 0.0, 0.4),
		Vector3(0.0, 0.0, 0.0),
	])
	g_loop.mana[0] = 2.0

	for _i in 80:
		g_open.step(dt, [])
		g_loop.step(dt, [])
	expect(g_loop.is_closed_loop_count() >= 1 and g_open.is_closed_loop_count() == 0, "loop topology detected cleanly")
	expect(g_loop.total_mana() > g_open.total_mana(), "closed loop retains more mana than open stroke")
	expect(g_loop.total_heat() > 0.0 and g_open.total_heat() > 0.0, "resistive heating builds during mana flow")
	expect(g_loop.total_heat() > g_open.total_heat(), "closed loop sustains more total resistive heat over time")

	# 2. 魔力が尽きた後は導線熱が自然冷却で減衰する
	var heat_after_flow := g_loop.total_heat()
	for i in g_loop.mana.size():
		g_loop.mana[i] = 0.0
	for _i in 80:
		g_loop.step(dt, [])
	expect(g_loop.total_heat() < heat_after_flow * 0.4, "circuit node_heat cools naturally once mana stops flowing")

	# 3. シリアライズ往復 & 旧セーブ（node_heatキーなし）との後方互換
	var g_rt := CircuitGraph.from_dict(g_open.to_dict())
	expect(absf(g_rt.total_heat() - g_open.total_heat()) < 0.0001, "to_dict/from_dict preserves node_heat")
	var legacy_dict := g_open.to_dict()
	legacy_dict.erase("node_heat")
	var g_legacy := CircuitGraph.from_dict(legacy_dict)
	expect(g_legacy.node_heat.size() == g_legacy.nodes.size() and g_legacy.total_heat() == 0.0, "legacy save without node_heat loads cleanly with zeros")

	# 4. 60ノード規模の閉回路での数値安定性（NaN/Inf/負値なし）
	var g_big := CircuitGraph.new()
	var ring: Array[Vector3] = []
	for k in 60:
		var ang := TAU * float(k) / 60.0
		ring.append(Vector3(cos(ang) * 2.0, 0.0, sin(ang) * 2.0))
	ring.append(ring[0])
	g_big.add_stroke(ring)
	g_big.mana[0] = 2.6
	g_big.mana[30] = 2.6
	for _i in 60:
		g_big.step(dt, [])
	var stable := true
	for i in g_big.nodes.size():
		if not is_finite(g_big.mana[i]) or g_big.mana[i] < 0.0 or not is_finite(g_big.node_heat[i]) or g_big.node_heat[i] < 0.0:
			stable = false
	expect(stable and g_big.total_mana() > 0.0 and g_big.peak_heat() > 0.0, "60-node closed circuit remains finite, non-negative, and thermally active")

	print("Liora circuit thermal tests ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
