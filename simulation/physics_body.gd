extends RefCounted
## 物質1体の永続状態。手を離した後も、温度・塑性変形・破断・水分・燃料・蓄光・魔力・運動がそのまま残る。
class_name PhysicsBody

const AMBIENT_TEMP := 18.0

var uid: int = 0
var mat: MaterialDef

# 位置・姿勢・運動
var position: Vector3 = Vector3.ZERO
var velocity: Vector3 = Vector3.ZERO
var rotation: Vector3 = Vector3.ZERO
var angular_vel: Vector3 = Vector3.ZERO

# 永続する物理状態（すべて連続値）
var temp_c: float = AMBIENT_TEMP
var mana_stored: float = 0.0
var mana_flux_recent: float = 0.0    # 直近フレームの通過強度（視覚用）
var light_stored: float = 0.0        # 蓄光エネルギー
var elastic_bend: Vector2 = Vector2.ZERO   # (x=縦反り, y=横反り) 手を離すと戻る
var plastic_bend: Vector2 = Vector2.ZERO   # 手を離しても残る永久変形
var stress_recent: float = 0.0       # 直近フレームの応力
var moisture: float = 0.0            # 0..1 残水分
var steam_rate: float = 0.0          # 直近の沸騰・蒸気発生率
var fuel: float = 0.0                # 残可燃量
var burning: bool = false
var char_amount: float = 0.0         # 0..1 焦げ・変色
var fractured: bool = false          # 破断済みフラグ

# 直近フレームの外部入力（同一物理ステップで処理）
var last_force_dir: Vector3 = Vector3.FORWARD

func setup(p_uid: int, p_mat: MaterialDef, p_pos: Vector3) -> void:
	uid = p_uid
	mat = p_mat
	position = p_pos
	moisture = p_mat.initial_moisture
	fuel = p_mat.initial_fuel
	temp_c = AMBIENT_TEMP

func mass() -> float:
	# 破断後は片割れ相当の質量
	return mat.mass() * (0.55 if fractured else 1.0)

func total_bend() -> Vector2:
	return elastic_bend + plastic_bend

func bounding_radius() -> float:
	var half := mat.size * 0.5
	return maxf(0.18, half.length())

func to_dict() -> Dictionary:
	return {
		"uid": uid,
		"mat": mat.to_dict(),
		"pos": [position.x, position.y, position.z],
		"vel": [velocity.x, velocity.y, velocity.z],
		"rot": [rotation.x, rotation.y, rotation.z],
		"ang": [angular_vel.x, angular_vel.y, angular_vel.z],
		"temp_c": temp_c,
		"mana_stored": mana_stored,
		"light_stored": light_stored,
		"elastic_bend": [elastic_bend.x, elastic_bend.y],
		"plastic_bend": [plastic_bend.x, plastic_bend.y],
		"moisture": moisture,
		"fuel": fuel,
		"burning": burning,
		"char_amount": char_amount,
		"fractured": fractured,
	}

static func from_dict(d: Dictionary) -> PhysicsBody:
	var b := PhysicsBody.new()
	b.uid = int(d.get("uid", 0))
	b.mat = MaterialDef.from_dict(d.get("mat", {}))
	var p: Array = d.get("pos", [0, 0, 0])
	var v: Array = d.get("vel", [0, 0, 0])
	var r: Array = d.get("rot", [0, 0, 0])
	var a: Array = d.get("ang", [0, 0, 0])
	b.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
	b.velocity = Vector3(float(v[0]), float(v[1]), float(v[2]))
	b.rotation = Vector3(float(r[0]), float(r[1]), float(r[2]))
	b.angular_vel = Vector3(float(a[0]), float(a[1]), float(a[2]))
	b.temp_c = float(d.get("temp_c", AMBIENT_TEMP))
	b.mana_stored = float(d.get("mana_stored", 0.0))
	b.light_stored = float(d.get("light_stored", 0.0))
	var eb: Array = d.get("elastic_bend", [0, 0])
	var pb: Array = d.get("plastic_bend", [0, 0])
	b.elastic_bend = Vector2(float(eb[0]), float(eb[1]))
	b.plastic_bend = Vector2(float(pb[0]), float(pb[1]))
	b.moisture = float(d.get("moisture", b.mat.initial_moisture))
	b.fuel = float(d.get("fuel", b.mat.initial_fuel))
	b.burning = bool(d.get("burning", false))
	b.char_amount = float(d.get("char_amount", 0.0))
	b.fractured = bool(d.get("fractured", false))
	return b
