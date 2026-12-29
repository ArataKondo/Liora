extends RefCounted
## 自由描画する魔法陣・回路の物理グラフ。
## 決まった図形（円や星など）を認識して登録技を出すことは絶対にしない。
## 描かれた線の長さ・閉じ具合・接続・交差・物質との近接だけから
## 魔力拡散・抵抗発熱・外部放出を ManaField.apply_mana() と同一法則で計算する。
class_name CircuitGraph

var nodes: Array[Vector3] = []
var mana: Array[float] = []
var node_heat: Array[float] = []       # 導線ノードの抵抗発熱（周囲温度からの上昇分 ℃）
var edges: Array[Vector2i] = []        # (a, b) 接続ペア
var lengths: Array[float] = []
var stroke_id: Array[int] = []
var next_stroke := 1
var snap_radius := 0.073
var contact_radius := 0.92
var line_cond := 2.4
var line_cap := 2.6
var line_loss := 0.14                  # 流れるたびに失われる分（閉じると漏洩が少ない）
var emit_rate := 1.15                  # 近傍物質へ放出する係数
var last_flux := 0.0

func clear() -> void:
	nodes.clear()
	mana.clear()
	node_heat.clear()
	edges.clear()
	lengths.clear()
	stroke_id.clear()
	next_stroke = 1
	last_flux = 0.0

## 1本の自由ストロークを物理導線ノード＆エッジに変換（既存ノードが近ければ自動接続）
func add_stroke(raw_points: Array[Vector3]) -> int:
	if raw_points.size() < 2:
		return 0
	var sid := next_stroke
	next_stroke += 1
	var prev_idx := -1
	var added := 0
	for p in raw_points:
		var idx := _find_nearby_node(p, snap_radius * 0.85, sid)
		if idx == -1:
			# 既存ストロークの近くに描いたら物理的に結線される
			var snap_other := _find_nearby_node(p, snap_radius, -1)
			if snap_other != -1 and prev_idx != snap_other:
				if prev_idx != -1:
					_connect(prev_idx, snap_other)
				prev_idx = snap_other
				continue
			idx = nodes.size()
			nodes.append(p)
			mana.append(0.0)
			node_heat.append(0.0)
			stroke_id.append(sid)
			added += 1
		if prev_idx != -1 and prev_idx != idx:
			_connect(prev_idx, idx)
		prev_idx = idx
	return added

func _find_nearby_node(p: Vector3, r: float, only_stroke: int) -> int:
	var best := -1
	var best_d2 := r * r
	for i in nodes.size():
		if only_stroke != -1 and stroke_id[i] != only_stroke:
			continue
		var d2 := nodes[i].distance_squared_to(p)
		if d2 <= best_d2:
			best_d2 = d2
			best = i
	return best

func _connect(a: int, b: int) -> void:
	if a == b:
		return
	var lo := mini(a, b)
	var hi := maxi(a, b)
	for e in edges:
		if e.x == lo and e.y == hi:
			return
	edges.append(Vector2i(lo, hi))
	lengths.append(maxf(0.08, nodes[lo].distance_to(nodes[hi])))

## 任意座標に魔力を注ぐ（最寄りノードへ注入）
func inject_at(point: Vector3, power: float, dt: float) -> bool:
	if nodes.is_empty() or power <= 0.0:
		return false
	var best := -1
	var best_d2 := 1.45 * 1.45
	for i in nodes.size():
		var d2 := nodes[i].distance_squared_to(point)
		if d2 < best_d2:
			best_d2 = d2
			best = i
	if best == -1:
		return false
	mana[best] = clampf(mana[best] + power * dt * 1.35, 0.0, line_cap)
	return true

## 物理的な拡散・循環・自然減衰・近傍物体への干渉（すべて同一の ManaField.apply_mana() を使用）
func step(dt: float, bodies: Array) -> Array[Dictionary]:
	var fractures: Array[Dictionary] = []
	if nodes.is_empty() or dt <= 0.0:
		last_flux = 0.0
		return fractures

	var n := nodes.size()
	while node_heat.size() < n:
		node_heat.append(0.0)
	var delta := PackedFloat32Array()
	delta.resize(n)
	var flux_total := 0.0
	var demand := PackedFloat64Array()
	demand.resize(n)
	var transfers: Array[float] = []

	# エッジ沿いの拡散（長さに応じて抵抗が増える）
	for e_idx in edges.size():
		var e: Vector2i = edges[e_idx]
		var seg_len: float = lengths[e_idx]
		var diff := mana[e.x] - mana[e.y]
		var f := (diff * line_cond / seg_len) * dt
		f = clampf(f, -mana[e.y] * 0.45, mana[e.x] * 0.45)
		transfers.append(f)
		demand[e.x if f > 0 else e.y] += absf(f)
	for i in edges.size():
		var e := edges[i]
		var f := transfers[i]
		var src := e.x if f > 0 else e.y
		if demand[src] > mana[src]: f *= mana[src]/demand[src]
		delta[e.x] -= f
		delta[e.y] += f
		var af := absf(f)
		flux_total += af
		var joule := af * lengths[i] * line_loss * 18.0
		node_heat[e.x] = minf(450.0, node_heat[e.x] + joule)
		node_heat[e.y] = minf(450.0, node_heat[e.y] + joule)

	for i in n:
		mana[i] = clampf(mana[i] + delta[i], 0.0, line_cap)

	# 接続次数が1（開放端）は漏れやすく、2以上（閉回路・分岐）はエネルギーが長く巡る
	var deg := PackedInt32Array()
	deg.resize(n)
	for e in edges:
		deg[e.x] += 1
		deg[e.y] += 1

	var weights := PackedFloat64Array()
	weights.resize(bodies.size())
	for i in n:
		node_heat[i] = maxf(0.0, node_heat[i] * (1.0 - 0.28 * dt))
		if mana[i] <= 0.0005:
			mana[i] = 0.0
			continue
		var end_leak := 0.34 if deg[i] <= 1 else 0.06
		var line_dissipated := mana[i] * line_loss * dt
		node_heat[i] = minf(450.0, node_heat[i] + line_dissipated * 8.0)
		mana[i] = maxf(0.0, mana[i] * (1.0 - (line_loss + end_leak) * dt))

		# 同じ時点の残量から全対象の要求量を求め、足りないときだけ比例配分する。
		var total_weight := 0.0
		for j in bodies.size():
			var body: PhysicsBody = bodies[j]
			var radius := contact_radius + body.bounding_radius()
			var distance := body.position.distance_to(nodes[i])
			weights[j] = maxf(0.15, 1.0 - distance / radius) if distance <= radius else 0.0
			total_weight += weights[j]
		if total_weight == 0.0:
			continue
		var emitted := mana[i] * clampf(0.72 * emit_rate * total_weight * dt, 0.0, 1.0)
		mana[i] -= emitted
		var power_per_weight := emitted / dt / total_weight
		for j in bodies.size():
			var falloff := weights[j]
			if falloff == 0.0:
				continue
			var body: PhysicsBody = bodies[j]
			var offset := nodes[i] - body.position
			var dir := -offset.normalized() if offset.length_squared() > 0.0001 else Vector3.UP
			var ev := ManaField.apply_mana(body, dir, power_per_weight * falloff, 0.45 + 0.35 * falloff, offset, dt)
			if not ev.is_empty():
				ev["body"] = body
				fractures.append(ev)

	last_flux = flux_total / maxf(0.001, dt)
	return fractures

func total_mana() -> float:
	var s := 0.0
	for v in mana:
		s += v
	return s

func total_heat() -> float:
	var s := 0.0
	for v in node_heat:
		s += v
	return s

func peak_heat() -> float:
	var p := 0.0
	for v in node_heat:
		p = maxf(p, v)
	return p

func is_closed_loop_count() -> int:
	# 検証用：閉じている（全エッジの端点次数 >= 2 の）連結成分やサイクル有無の目安
	if edges.size() < 3:
		return 0
	return maxi(0, edges.size() - nodes.size() + 1)

func to_dict() -> Dictionary:
	var pts := []
	for p in nodes:
		pts.append([p.x, p.y, p.z])
	var es := []
	for e in edges:
		es.append([e.x, e.y])
	return {
		"nodes": pts,
		"mana": mana,
		"node_heat": node_heat,
		"edges": es,
		"stroke_id": stroke_id,
		"next_stroke": next_stroke,
	}

static func from_dict(d: Dictionary) -> CircuitGraph:
	var g := CircuitGraph.new()
	var pts: Array = d.get("nodes", [])
	for p in pts:
		g.nodes.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
	var m_arr: Array = d.get("mana", [])
	for v in m_arr:
		g.mana.append(float(v))
	while g.mana.size() < g.nodes.size():
		g.mana.append(0.0)
	var h_arr: Array = d.get("node_heat", [])
	for hv in h_arr:
		g.node_heat.append(float(hv))
	while g.node_heat.size() < g.nodes.size():
		g.node_heat.append(0.0)
	var es: Array = d.get("edges", [])
	for e in es:
		var a := int(e[0])
		var b := int(e[1])
		if a < g.nodes.size() and b < g.nodes.size():
			g.edges.append(Vector2i(a, b))
			g.lengths.append(maxf(0.08, g.nodes[a].distance_to(g.nodes[b])))
	var sids: Array = d.get("stroke_id", [])
	for s in sids:
		g.stroke_id.append(int(s))
	while g.stroke_id.size() < g.nodes.size():
		g.stroke_id.append(0)
	g.next_stroke = int(d.get("next_stroke", 1))
	return g
