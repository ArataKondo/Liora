extends RefCounted
## 純粋な物性定義。シミュレーションは一切この「名前(label)」を参照しない。
## 名前を何に変えても、数値が同じなら挙動はビット単位で一致する。
class_name MaterialDef

var label: String = ""          # 表示・識別用（法則計算では未使用）
var shape: String = "bar"       # "bar" / "stalk" / "crystal" / "basin" / "blob"（幾何形状のみ）
var size: Vector3 = Vector3(0.45, 0.08, 0.08)
var base_color: Color = Color(0.6, 0.6, 0.6)

# 力学・変形・破壊
var density: float = 2.0        # 質量係数（density * volume = mass）
var elastic_modulus: float = 12.0 # 曲げ・変形への抵抗（大きいほど硬い）
var yield_strain: float = 0.25  # これを超えると永久変形（塑性）
var fracture_strain: float = 0.85 # これを超えると破断・分裂
var soften_temp: float = 0.0    # >0 のとき、この温度以上で軟化開始（℃）
var soften_factor: float = 1.0  # 軟化時の弾性率倍率（<1.0 で柔らかくなる）
var friction: float = 0.72      # 地面摩擦

# 熱・相転移・燃焼
var specific_heat: float = 1.0  # 熱容量係数（大きいほど温まりにくい）
var thermal_cond: float = 0.4   # 周囲・接触体との熱伝導率
var ambient_cooling: float = 0.045 # 空冷係数
var boil_point: float = 100.0   # 沸点（℃）
var initial_moisture: float = 0.0 # 初期水分（0..1）
var ignition_temp: float = 0.0  # >0 のとき、この温度以上で自己発熱・燃焼（℃）
var initial_fuel: float = 0.0   # 初期可燃エネルギー

# 魔力・光
var mana_cond: float = 0.5      # 魔力通しやすさ
var mana_cap: float = 2.0       # 魔力保持上限
var mana_loss: float = 0.35     # 通過・蓄積時に熱へ変換される割合
var mana_decay: float = 0.28    # 自然漏洩率（1/s）
var optical_trans: float = 0.1  # 魔力→蓄光・放射への変換率（0..1）
var light_decay: float = 0.18   # 蓄光の減衰率（1/s）

func volume() -> float:
	return maxf(0.001, size.x * size.y * size.z)

func mass() -> float:
	return maxf(0.05, density * volume() * 100.0)

func effective_modulus(temp_c: float) -> float:
	if soften_temp <= 0.0 or temp_c < soften_temp:
		return elastic_modulus
	var t := clampf((temp_c - soften_temp) / maxf(10.0, soften_temp * 0.8), 0.0, 1.0)
	return elastic_modulus * lerpf(1.0, soften_factor, t)

func to_dict() -> Dictionary:
	return {
		"label": label, "shape": shape,
		"size": [size.x, size.y, size.z],
		"color": [base_color.r, base_color.g, base_color.b, base_color.a],
		"density": density, "elastic_modulus": elastic_modulus,
		"yield_strain": yield_strain, "fracture_strain": fracture_strain,
		"soften_temp": soften_temp, "soften_factor": soften_factor,
		"friction": friction, "specific_heat": specific_heat,
		"thermal_cond": thermal_cond, "ambient_cooling": ambient_cooling,
		"boil_point": boil_point, "initial_moisture": initial_moisture,
		"ignition_temp": ignition_temp, "initial_fuel": initial_fuel,
		"mana_cond": mana_cond, "mana_cap": mana_cap, "mana_loss": mana_loss,
		"mana_decay": mana_decay, "optical_trans": optical_trans,
		"light_decay": light_decay,
	}

static func from_dict(d: Dictionary) -> MaterialDef:
	var m := MaterialDef.new()
	m.label = str(d.get("label", ""))
	m.shape = str(d.get("shape", "bar"))
	var s: Array = d.get("size", [0.45, 0.08, 0.08])
	m.size = Vector3(float(s[0]), float(s[1]), float(s[2]))
	var c: Array = d.get("color", [0.6, 0.6, 0.6, 1.0])
	m.base_color = Color(float(c[0]), float(c[1]), float(c[2]), float(c[3]))
	m.density = float(d.get("density", 2.0))
	m.elastic_modulus = float(d.get("elastic_modulus", 12.0))
	m.yield_strain = float(d.get("yield_strain", 0.25))
	m.fracture_strain = float(d.get("fracture_strain", 0.85))
	m.soften_temp = float(d.get("soften_temp", 0.0))
	m.soften_factor = float(d.get("soften_factor", 1.0))
	m.friction = float(d.get("friction", 0.72))
	m.specific_heat = float(d.get("specific_heat", 1.0))
	m.thermal_cond = float(d.get("thermal_cond", 0.4))
	m.ambient_cooling = float(d.get("ambient_cooling", 0.045))
	m.boil_point = float(d.get("boil_point", 100.0))
	m.initial_moisture = float(d.get("initial_moisture", 0.0))
	m.ignition_temp = float(d.get("ignition_temp", 0.0))
	m.initial_fuel = float(d.get("initial_fuel", 0.0))
	m.mana_cond = float(d.get("mana_cond", 0.5))
	m.mana_cap = float(d.get("mana_cap", 2.0))
	m.mana_loss = float(d.get("mana_loss", 0.35))
	m.mana_decay = float(d.get("mana_decay", 0.28))
	m.optical_trans = float(d.get("optical_trans", 0.1))
	m.light_decay = float(d.get("light_decay", 0.18))
	return m

## 草原に初期配置する実験素材（すべて同じクラスの値セット）
static func meadow_defaults() -> Array[MaterialDef]:
	var list: Array[MaterialDef] = []

	# 鍛えた金属の棒：熱と魔力をよく通し、大きく曲げると曲がったまま残る
	var metal := MaterialDef.new()
	metal.label = "metal_bar"
	metal.shape = "bar"
	metal.size = Vector3(0.72, 0.075, 0.09)
	metal.base_color = Color("b6734d")
	metal.density = 7.8
	metal.elastic_modulus = 16.0
	metal.yield_strain = 0.18
	metal.fracture_strain = 0.92
	metal.soften_temp = 260.0
	metal.soften_factor = 0.38
	metal.friction = 0.68
	metal.specific_heat = 0.65
	metal.thermal_cond = 0.88
	metal.ambient_cooling = 0.032
	metal.mana_cond = 0.92
	metal.mana_cap = 1.6
	metal.mana_loss = 0.42
	metal.mana_decay = 0.34
	metal.optical_trans = 0.04
	metal.light_decay = 0.9
	list.append(metal)

	# 乾いた植物の茎：軽くしなやか、曲げすぎると折れ、熱すると燃える
	var stalk := MaterialDef.new()
	stalk.label = "dry_stalk"
	stalk.shape = "stalk"
	stalk.size = Vector3(0.84, 0.065, 0.065)
	stalk.base_color = Color("c5ab5a")
	stalk.density = 0.75
	stalk.elastic_modulus = 4.8
	stalk.yield_strain = 0.22
	stalk.fracture_strain = 0.56
	stalk.friction = 0.60
	stalk.specific_heat = 0.85
	stalk.thermal_cond = 0.16
	stalk.ambient_cooling = 0.065
	stalk.initial_moisture = 0.08
	stalk.ignition_temp = 210.0
	stalk.initial_fuel = 1.2
	stalk.mana_cond = 0.36
	stalk.mana_cap = 0.8
	stalk.mana_loss = 0.62
	stalk.mana_decay = 0.50
	stalk.optical_trans = 0.02
	stalk.light_decay = 1.0
	list.append(stalk)

	# 透明な鉱石結晶：光と魔力をよく蓄えて淡く光り続け、無理に曲げると砕ける
	var crystal := MaterialDef.new()
	crystal.label = "clear_crystal"
	crystal.shape = "crystal"
	crystal.size = Vector3(0.26, 0.44, 0.26)
	crystal.base_color = Color("a6e0ef")
	crystal.density = 2.65
	crystal.elastic_modulus = 26.0
	crystal.yield_strain = 0.14
	crystal.fracture_strain = 0.24
	crystal.friction = 0.78
	crystal.specific_heat = 0.90
	crystal.thermal_cond = 0.22
	crystal.ambient_cooling = 0.04
	crystal.mana_cond = 0.58
	crystal.mana_cap = 4.2
	crystal.mana_loss = 0.12
	crystal.mana_decay = 0.08
	crystal.optical_trans = 0.92
	crystal.light_decay = 0.06
	list.append(crystal)

	# 水を溜めた浅い石皿：温まりにくいが沸騰すると蒸気と反動が起き、水が減っていく
	var basin := MaterialDef.new()
	basin.label = "water_basin"
	basin.shape = "basin"
	basin.size = Vector3(0.56, 0.18, 0.56)
	basin.base_color = Color("7b7d7c")
	basin.density = 2.8
	basin.elastic_modulus = 42.0
	basin.yield_strain = 0.30
	basin.fracture_strain = 0.45
	basin.friction = 0.90
	basin.specific_heat = 2.2
	basin.thermal_cond = 0.56
	basin.ambient_cooling = 0.038
	basin.boil_point = 100.0
	basin.initial_moisture = 1.0
	basin.mana_cond = 0.68
	basin.mana_cap = 2.2
	basin.mana_loss = 0.36
	basin.mana_decay = 0.24
	basin.optical_trans = 0.42
	basin.light_decay = 0.35
	list.append(basin)

	# 樹液の塊：温まると急激に軟らかくなり、さらに熱すると長く燃える
	var sap := MaterialDef.new()
	sap.label = "tree_sap"
	sap.shape = "blob"
	sap.size = Vector3(0.30, 0.22, 0.30)
	sap.base_color = Color("d88f37")
	sap.density = 1.12
	sap.elastic_modulus = 9.5
	sap.yield_strain = 0.16
	sap.fracture_strain = 0.65
	sap.soften_temp = 62.0
	sap.soften_factor = 0.18
	sap.friction = 0.85
	sap.specific_heat = 1.1
	sap.thermal_cond = 0.28
	sap.ambient_cooling = 0.042
	sap.ignition_temp = 175.0
	sap.initial_fuel = 2.8
	sap.mana_cond = 0.48
	sap.mana_cap = 1.8
	sap.mana_loss = 0.46
	sap.mana_decay = 0.22
	sap.optical_trans = 0.58
	sap.light_decay = 0.14
	list.append(sap)

	return list
