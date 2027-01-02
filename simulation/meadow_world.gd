extends RefCounted
## 草原世界の純粋シミュレーション（描画・入力非依存）。
## 保存先は農村版と完全分離：user://liora_meadow_v1.json
class_name MeadowWorld

const SAVE_PATH_DEFAULT := "user://liora_meadow_v1.json"
const GRAVITY := 9.8
const CONTACT_GRID = preload("res://simulation/contact_grid.gd")
# Test/profiling counter; not a gameplay input or UI value.
var last_contact_checks: int = 0

var save_path: String = SAVE_PATH_DEFAULT
var traits: CharacterTraits = CharacterTraits.new()
var bodies: Array[PhysicsBody] = []
var circuit: CircuitGraph = CircuitGraph.new()
var next_uid: int = 1
var wind_dir: Vector3 = Vector3(0.85, 0.0, 0.52).normalized()
var wind_strength: float = 0.25
var sim_time: float = 0.0

## 地面の高さ関数（見た目と当たり判定で共通使用）
static func ground_height(x: float, z: float) -> float:
	var roll := sin(x * 0.042) * cos(z * 0.038) * 1.15 + sin((x + z) * 0.025) * 0.65
	# 実験開け地（原点付近）はゆるく平らにする
	var dist := Vector2(x, z).length()
	var flat := smoothstep(6.0, 18.0, dist)
	# 緩やかな浅いせせらぎの溝（x ≈ 15）
	var creek := exp(-pow((x - 15.5 - sin(z * 0.09) * 2.2) / 3.2, 2.0)) * 0.55
	return roll * flat - creek * smoothstep(2.0, 9.0, dist)

func init_new_meadow(rng: RandomNumberGenerator = null) -> void:
	traits.randomize_innate(rng)
	traits.fatigue = 0.0
	bodies.clear()
	circuit.clear()
	next_uid = 1
	sim_time = 0.0

	var defs := MaterialDef.meadow_defaults()
	var placements := [
		Vector3(-1.12, 0.0, -2.36),
		Vector3(-0.82, 0.0, -3.44),
		Vector3(0.07, 0.0, -3.88),
		Vector3(0.68, 0.0, -2.74),
		Vector3(1.28, 0.0, -3.48),
	]
	for i in defs.size():
		var m := defs[i]
		var p: Vector3 = placements[i]
		p.y = ground_height(p.x, p.z) + m.size.y * 0.5
		spawn_body(m, p)
		bodies.back().rotation.y = sin(i*4.1+0.7)*0.68

func spawn_body(m: MaterialDef, pos: Vector3) -> PhysicsBody:
	var b := PhysicsBody.new()
	b.setup(next_uid, m, pos)
	next_uid += 1
	bodies.append(b)
	return b

## 固定タイムステップ更新：全物体・接触熱交換・回路拡散・重力・冷却・沸騰・燃焼・減衰
func step(dt: float) -> void:
	if dt <= 0.0:
		return
	sim_time += dt

	# 1. 回路の拡散と近傍物体への放出（直接操作と同じ ManaField.apply_mana()）
	var circuit_fractures := circuit.step(dt, bodies)
	for ev in circuit_fractures:
		_handle_fracture(ev.body, ev)

	# 2. 各物質の自然物理・永続変化
	for i in bodies.size():
		var b := bodies[i]
		var m := b.mat
		b.mana_flux_recent = move_toward(b.mana_flux_recent, 0.0, dt * 1.8)
		b.stress_recent = move_toward(b.stress_recent, 0.0, dt * 1.4)
		b.steam_rate = 0.0

		# 魔力の自然漏洩（わずかに熱へ落ちる）
		if b.mana_stored > 0.0:
			var leaked := b.mana_stored * m.mana_decay * dt
			b.mana_stored = maxf(0.0, b.mana_stored - leaked)
			b.temp_c += leaked * 12.0 / maxf(0.2, m.specific_heat * b.mass())

		# 蓄光の自然減衰
		if b.light_stored > 0.0:
			b.light_stored = maxf(0.0, b.light_stored * (1.0 - m.light_decay * dt))

		# 自己発熱・燃焼（燃料が残っており発火点以上）
		if m.ignition_temp > 0.0 and b.fuel > 0.0:
			if b.temp_c >= m.ignition_temp:
				b.burning = true
		if b.burning:
			if b.fuel <= 0.01 or b.moisture > 0.45:
				b.burning = false
			else:
				var burn_rate := clampf(0.18 + (b.temp_c - m.ignition_temp) * 0.0007, 0.14, 0.55)
				var consumed := minf(b.fuel, burn_rate * dt)
				b.fuel = maxf(0.0, b.fuel - consumed)
				b.char_amount = clampf(b.char_amount + consumed * 0.62, 0.0, 1.0)
				b.temp_c = minf(1200.0, b.temp_c + consumed * 190.0 / maxf(0.2, m.specific_heat * b.mass()))
				b.light_stored = maxf(b.light_stored, 0.38)
				if b.fuel <= 0.01:
					b.burning = false

		# 沸騰・蒸気圧・反動・水分減少（不可逆）
		if b.moisture > 0.0 and b.temp_c >= m.boil_point:
			var excess_t := b.temp_c - m.boil_point
			var evap := minf(b.moisture, (0.04 + excess_t * 0.0022) * dt)
			b.moisture = maxf(0.0, b.moisture - evap)
			b.steam_rate = evap / maxf(0.001, dt)
			# 気化潜熱で温度が抑えられ、蒸気噴出による反動が加わる
			b.temp_c = maxf(m.boil_point - 1.5, b.temp_c - evap * 95.0 / maxf(0.25, m.specific_heat))
			b.velocity += Vector3(0.0, b.steam_rate * 0.45, 0.0) * dt

		# 空気冷却（周囲温度へ指数減衰）
		var cooling := (b.temp_c - PhysicsBody.AMBIENT_TEMP) * m.ambient_cooling * dt
		b.temp_c -= cooling
		if b.temp_c < PhysicsBody.AMBIENT_TEMP:
			b.temp_c = PhysicsBody.AMBIENT_TEMP

		# 弾性回復（plastic_bend は決して戻らない！）
		var eff_k := clampf(2.2 + m.effective_modulus(b.temp_c) * 0.14, 1.5, 9.0)
		b.elastic_bend = b.elastic_bend.lerp(Vector2.ZERO, clampf(eff_k * dt, 0.0, 1.0))

		# 剛体運動・重力・地面接触・摩擦
		b.velocity.y -= GRAVITY * dt
		# 微風は軽い物体だけわずかに揺らす
		b.velocity += wind_dir * (wind_strength * 0.18 / maxf(0.15, b.mass())) * dt
		b.position += b.velocity * dt
		b.rotation += b.angular_vel * dt
		b.angular_vel *= maxf(0.0, 1.0 - 4.2 * dt)

		var floor_y := ground_height(b.position.x, b.position.z) + m.size.y * 0.5
		if b.position.y < floor_y:
			b.position.y = floor_y
			if b.velocity.y < 0.0:
				b.velocity.y = -b.velocity.y * 0.16 if absf(b.velocity.y) > 0.6 else 0.0
			# 接地摩擦
			var drag := maxf(0.0, 1.0 - (m.friction * 5.8) * dt)
			b.velocity.x *= drag
			b.velocity.z *= drag
			b.angular_vel *= drag

	# 3. 物体同士の接触熱伝導＆簡易反発
	_step_contacts(dt)

# The index only removes impossible contacts; it does not change the contact
# law or the existing lexicographic (i,j) update order. Corrections can move
# a body into a new cell, so refresh candidates after moving the outer body.
func _step_contacts(dt: float, force_brute: bool = false) -> void:
	last_contact_checks = 0
	var count := bodies.size()
	var grid = CONTACT_GRID.new()
	if force_brute or count < 32 or not grid.build(bodies) or grid.is_dense():
		for i in count:
			for j in range(i + 1, count):
				_resolve_contact(bodies[i], bodies[j], dt)
		return
	for i in count:
		var cursor := i + 1
		while cursor < count:
			var candidates: PackedInt32Array = grid.candidates(i, cursor)
			# Dense groups have little to gain from sorting/requerying the grid.
			# Fall back to the original loop for the rest of this outer body.
			var exhaustive := candidates.size() * 2 > count - cursor
			if exhaustive:
				candidates = PackedInt32Array(range(cursor, count))
			var refresh := false
			for j in candidates:
				cursor = j + 1
				if _resolve_contact(bodies[i], bodies[j], dt):
					var moved: bool = grid.relocate(i, bodies[i].position)
					grid.relocate(j, bodies[j].position)
					if moved and not exhaustive:
						refresh = true
						break
			if not refresh:
				break

func _resolve_contact(a: PhysicsBody, b: PhysicsBody, dt: float) -> bool:
	last_contact_checks += 1
	var diff := b.position - a.position
	var dist := diff.length()
	var min_d := (a.bounding_radius() + b.bounding_radius()) * 0.55
	if dist < min_d and dist > 0.0001:
		var n := diff / dist
		var overlap := min_d - dist
		var total_m := a.mass() + b.mass()
		a.position -= n * overlap * (b.mass() / total_m) * 0.5
		b.position += n * overlap * (a.mass() / total_m) * 0.5
		# 接触法線方向の運動量保存インパルス（接近時のみ）
		var rel_vn := (b.velocity - a.velocity).dot(n)
		if rel_vn < 0.0:
			var inv_a := 1.0 / maxf(0.1, a.mass())
			var inv_b := 1.0 / maxf(0.1, b.mass())
			var j_imp := -(1.0 + 0.22) * rel_vn / (inv_a + inv_b)
			a.velocity -= n * (j_imp * inv_a)
			b.velocity += n * (j_imp * inv_b)
		# 接触による熱交換（平衡温度を絶対に飛び越えないよう制限）
		var cap_a := maxf(0.2, a.mat.specific_heat * a.mass())
		var cap_b := maxf(0.2, b.mat.specific_heat * b.mass())
		var t_eq := (cap_a * a.temp_c + cap_b * b.temp_c) / (cap_a + cap_b)
		var max_flow := (a.temp_c - t_eq) * cap_a
		var k_th := minf(a.mat.thermal_cond, b.mat.thermal_cond) * 0.55
		var heat_flow := (a.temp_c - b.temp_c) * k_th * dt
		if absf(heat_flow) > absf(max_flow):
			heat_flow = max_flow
		a.temp_c -= heat_flow / cap_a
		b.temp_c += heat_flow / cap_b
		# 接触による蓄魔力の電位差伝導（平衡電位を飛び越えず、抵抗損失と過負荷は熱・自然蓄光へ変換）
		var cap_ma := maxf(0.05, a.mat.mana_cap)
		var cap_mb := maxf(0.05, b.mat.mana_cap)
		var pot_a := a.mana_stored / cap_ma
		var pot_b := b.mana_stored / cap_mb
		var pot_eq := (a.mana_stored + b.mana_stored) / (cap_ma + cap_mb)
		var max_mflow := (pot_a - pot_eq) * cap_ma
		var k_mana := minf(a.mat.mana_cond, b.mat.mana_cond) * 1.4
		var mflow := (pot_a - pot_b) * k_mana * minf(cap_ma, cap_mb) * dt
		if absf(mflow) > absf(max_mflow):
			mflow = max_mflow
		var abs_mflow := absf(mflow)
		if abs_mflow > 0.00001:
			var src: PhysicsBody = a if mflow > 0.0 else b
			var dst: PhysicsBody = b if mflow > 0.0 else a
			var cap_src := cap_a if mflow > 0.0 else cap_b
			var cap_dst := cap_b if mflow > 0.0 else cap_a
			src.mana_stored = maxf(0.0, src.mana_stored - abs_mflow)
			var loss_frac := clampf(0.5 * (src.mat.mana_loss + dst.mat.mana_loss) * 0.35, 0.0, 0.5)
			var lost_mana := abs_mflow * loss_frac
			var delivered := abs_mflow - lost_mana
			var raw_dst := dst.mana_stored + delivered
			var overflow := maxf(0.0, raw_dst - dst.mat.mana_cap)
			dst.mana_stored = clampf(raw_dst, 0.0, dst.mat.mana_cap)
			src.temp_c = minf(1600.0, src.temp_c + (lost_mana * 12.0) / cap_src)
			dst.temp_c = minf(1600.0, dst.temp_c + (lost_mana * 12.0 + overflow * 24.0) / cap_dst)
			if overflow > 0.0:
				dst.light_stored = clampf(dst.light_stored + overflow * dst.mat.optical_trans * 0.6, 0.0, 2.5)
			dst.mana_flux_recent = maxf(dst.mana_flux_recent, delivered / maxf(0.001, dt))
		return true
	return false

## 質量と身体筋力（traits.body_force）に応じた物理的な持ち運び力と負荷率（0..1）
func carry_load_for(body: PhysicsBody) -> float:
	if body == null:
		return 0.0
	var max_force := maxf(1.0, traits.body_force * 120.0)
	return clampf((maxf(0.1, body.mass()) * GRAVITY) / max_force, 0.0, 1.0)

func apply_carry_force(body: PhysicsBody, hold_pos: Vector3, dt: float) -> float:
	if body == null or dt <= 0.0:
		return 0.0
	var m := maxf(0.1, body.mass())
	var max_force := maxf(1.0, traits.body_force * 120.0)
	var pull := hold_pos - body.position
	var desired_force := (pull * 36.0 - body.velocity * 8.5 + Vector3.UP * GRAVITY) * m
	var applied_force := desired_force.limit_length(max_force)
	body.velocity += (applied_force / m) * dt
	body.angular_vel *= exp(-dt * 9.0)
	var load_ratio := clampf((m * GRAVITY) / max_force, 0.0, 1.0)
	var mana_density := clampf(body.mana_stored / maxf(0.05, body.mat.mana_cap), 0.0, 1.0)
	traits.exert(load_ratio * 0.45 + mana_density * 0.25, dt)
	return load_ratio

## 直接操作（手からの魔力照射）
func apply_direct_mana(body: PhysicsBody, dir: Vector3, power_ratio: float, focus: float, contact_offset: Vector3, dt: float) -> bool:
	var power := traits.effective_output(power_ratio)
	traits.exert(power, dt)
	var ev := ManaField.apply_mana(body, dir, power, focus, contact_offset, dt)
	if not ev.is_empty():
		_handle_fracture(body, ev)
		return true
	return false

func _handle_fracture(body: PhysicsBody, ev: Dictionary) -> void:
	# 2片目の破片を実際に物理生成し、両片が反対向きへ弾ける
	var shard_mat := MaterialDef.from_dict(body.mat.to_dict())
	shard_mat.size = Vector3(body.mat.size.x * 0.52, body.mat.size.y, body.mat.size.z)
	body.mat.size = shard_mat.size
	var impulse: Vector3 = ev.get("impulse", Vector3.UP * 0.6)
	var side := Vector3(impulse.z, 0.25, -impulse.x).normalized()
	if side.length_squared() < 0.01:
		side = Vector3(1.0, 0.25, 0.0).normalized()
	var shard := spawn_body(shard_mat, body.position + side * (body.mat.size.x * 0.6))
	shard.fractured = true
	shard.temp_c = body.temp_c
	shard.moisture = body.moisture * 0.5
	body.moisture *= 0.5
	shard.fuel = body.fuel * 0.5
	body.fuel *= 0.5
	shard.burning = body.burning
	shard.char_amount = body.char_amount
	shard.light_stored = body.light_stored * 0.5
	body.light_stored *= 0.5
	shard.velocity = body.velocity + side * 1.1 + Vector3.UP * 0.9
	body.velocity = body.velocity - side * 0.8 + Vector3.UP * 0.5
	shard.angular_vel = Vector3(1.8, 2.2, -1.5)
	body.angular_vel = Vector3(-1.4, -1.8, 1.2)

func save_state() -> bool:
	var b_arr := []
	for b in bodies:
		b_arr.append(b.to_dict())
	var payload := {
		"version": 1,
		"next_uid": next_uid,
		"sim_time": sim_time,
		"traits": traits.to_dict(),
		"bodies": b_arr,
		"circuit": circuit.to_dict(),
	}
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload))
	file.close()
	return true

func load_state() -> bool:
	if not FileAccess.file_exists(save_path):
		return false
	var raw := FileAccess.get_file_as_string(save_path)
	var data = JSON.parse_string(raw)
	if typeof(data) != TYPE_DICTIONARY:
		return false
	traits = CharacterTraits.from_dict(data.get("traits", {}))
	next_uid = int(data.get("next_uid", 1))
	sim_time = float(data.get("sim_time", 0.0))
	bodies.clear()
	for bd in data.get("bodies", []):
		bodies.append(PhysicsBody.from_dict(bd))
	circuit = CircuitGraph.from_dict(data.get("circuit", {}))
	return not bodies.is_empty()

# Distribute one supply over the material surfaces and conductor in range.
func pressure_at(center: Vector3, direction: Vector3, power: float, focus: float, dt: float) -> void:
	var radius := lerpf(1.35,0.13,focus)
	var weights: Array[float] = []
	var offsets: Array[Vector3] = []
	var total := 0.0
	var near_wire := INF
	for p in circuit.nodes:
		near_wire=minf(near_wire,p.distance_to(center))
	var feed := 1.0-smoothstep(0.0,radius,near_wire)
	total += feed
	for b in bodies:
		var axes := Basis.from_euler(b.rotation)
		var half := b.mat.size * 0.5
		var offset := axes * (axes.inverse()*(center-b.position)).clamp(-half,half)
		offsets.append(offset)
		var w := 1.0-smoothstep(0.0,radius,center.distance_to(b.position+offset))
		weights.append(w)
		total += w
	var unit := power/maxf(1.0,total)
	if feed>0: circuit.inject_at(center,unit*feed/1.35,dt)
	for i in weights.size():
		if weights[i]<=0: continue
		var b := bodies[i]
		var away := (b.position-center).normalized()
		var dir := direction.lerp(away,0.68*(1.0-focus)).normalized()
		var ev := ManaField.apply_mana(b,dir,unit*weights[i],focus,offsets[i],dt)
		if not ev.is_empty(): _handle_fracture(b,ev)
