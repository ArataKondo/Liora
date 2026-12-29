extends Node3D
## 草原用の一人称身体・カメラ・両手表現。
## 数値やヒントは出さず、手元の力み・震え・指の開きだけで出力と疲労を伝える。
class_name FirstPerson

const HandFeedbackScript = preload("res://player/hand_feedback.gd")

var camera: Camera3D
var left_hand: Node3D
var right_hand: Node3D
var _left_feedback := HandFeedbackScript.new()
var _right_feedback := HandFeedbackScript.new()
var yaw := 0.0
var pitch := -0.22
var velocity := Vector3.ZERO
var grounded := true
var stride := 0.0
var sway := Vector2.ZERO
var clock := 0.0

const EYE_HEIGHT := 1.62
const MOVE_SPEED := 4.4
const SPRINT_SPEED := 7.2

func _ready() -> void:
	position = Vector3(0.0, MeadowWorld.ground_height(0.0, 0.8), 0.8)
	camera = Camera3D.new()
	camera.fov = 66.0
	camera.position = Vector3(0.0, EYE_HEIGHT, 0.0)
	camera.rotation = Vector3(pitch, 0.0, 0.0)
	add_child(camera)
	_build_hands()
	update_hands(0.0,false,false,0.0,0.55,0.0,1.0,Vector3.ZERO)


func _build_hands() -> void:
	left_hand = _make_hand(-1.0)
	right_hand = _make_hand(1.0)
	camera.add_child(left_hand)
	camera.add_child(right_hand)

func _make_hand(side: float) -> Node3D:
	var root := Node3D.new()
	var sleeve_mat := StandardMaterial3D.new()
	sleeve_mat.albedo_color = Color("373c34")
	sleeve_mat.roughness = 0.88
	var cuff_mat := StandardMaterial3D.new()
	cuff_mat.albedo_color = Color("34291e")
	cuff_mat.roughness = 0.82
	var skin_mat := StandardMaterial3D.new()
	skin_mat.albedo_color = Color("d8a07a")
	skin_mat.roughness = 0.72
	var glove_mat := StandardMaterial3D.new()
	glove_mat.albedo_color = Color("423328")
	glove_mat.roughness = 0.80

	var arm := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.036
	cm.bottom_radius = 0.056
	cm.height = 0.34
	cm.radial_segments = 32
	arm.mesh = cm
	arm.material_override = sleeve_mat
	arm.position = Vector3(side * 0.08, -0.07, 0.14)
	arm.rotation = Vector3(1.24, 0.0, side * 0.36)
	root.add_child(arm)

	var cuff := MeshInstance3D.new()
	var cfm := CylinderMesh.new()
	cfm.top_radius = 0.042
	cfm.bottom_radius = 0.044
	cfm.height = 0.042
	cfm.radial_segments = 32
	cuff.mesh = cfm
	cuff.material_override = cuff_mat
	cuff.position = Vector3(side * 0.012, -0.011, 0.018)
	cuff.rotation = Vector3(1.28, 0.0, side * 0.25)
	root.add_child(cuff)

	var palm := MeshInstance3D.new()
	var pm := SphereMesh.new()
	pm.radius = 0.048
	pm.height = 0.092
	pm.radial_segments = 12
	pm.rings = 7
	palm.mesh = pm
	palm.scale = Vector3(1.0, 0.56, 1.18)
	palm.material_override = glove_mat
	palm.position = Vector3(0.0, 0.0, -0.032)
	root.add_child(palm)

	for i in 4:
		var f := MeshInstance3D.new()
		var fm := CapsuleMesh.new()
		fm.radius = 0.0098
		fm.height = 0.080
		fm.radial_segments = 8
		f.mesh = fm
		f.material_override = glove_mat
		f.position = Vector3((i - 1.5) * 0.021, 0.006 + (0.004 if i in [1, 2] else 0.0), -0.086)
		f.name = "Finger%d" % i
		f.rotation = Vector3(1.42, 0.0, 0.0)
		root.add_child(f)
	var thumb := MeshInstance3D.new()
	var tm := CapsuleMesh.new()
	tm.radius = 0.010
	tm.height = 0.056
	tm.radial_segments = 8
	thumb.mesh = tm
	thumb.material_override = glove_mat
	thumb.position = Vector3(-side * 0.046, 0.008, -0.042)
	thumb.rotation = Vector3(1.32, side * 0.55, 0.0)
	root.add_child(thumb)
	return root

func look(relative: Vector2, sens: float = 0.0022) -> void:
	yaw -= relative.x * sens
	pitch = clampf(pitch - relative.y * sens, -1.25, 1.25)
	rotation.y = yaw
	camera.rotation.x = pitch
	sway = sway.lerp(relative * 0.0007, 0.4)

func jump() -> void:
	if grounded:
		velocity.y = 5.0
		grounded = false

func move(dt: float, fatigue_ratio: float = 0.0, carry_load: float = 0.0) -> void:
	var inp := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		inp.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		inp.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		inp.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		inp.x += 1.0
	var f_ratio := clampf(fatigue_ratio, 0.0, 1.0)
	var c_ratio := clampf(carry_load, 0.0, 1.0)
	var move_scale := clampf(1.0 - f_ratio * 0.24 - c_ratio * 0.30, 0.45, 1.0)
	var sprint_scale := clampf(1.0 - f_ratio * 0.42 - c_ratio * 0.45, 0.35, 1.0)
	var spd := (SPRINT_SPEED * sprint_scale) if Input.is_key_pressed(KEY_SHIFT) else (MOVE_SPEED * move_scale)
	var dir := (basis * Vector3(inp.x, 0.0, inp.y)).normalized()
	velocity.x = dir.x * spd
	velocity.z = dir.z * spd
	velocity.y -= 14.0 * dt
	position += velocity * dt
	position.x = clampf(position.x, -56.0, 56.0)
	position.z = clampf(position.z, -56.0, 56.0)
	var gy := MeadowWorld.ground_height(position.x, position.z)
	if position.y <= gy:
		position.y = gy
		velocity.y = 0.0
		grounded = true
	if inp.length_squared() > 0.01 and grounded:
		stride += dt * (9.5 if spd > MOVE_SPEED else 6.8)
	sway = sway.lerp(Vector2.ZERO, clampf(dt * 8.0, 0.0, 1.0))

func update_hands(dt: float, channeling: bool, draw_mode: bool, power_ratio: float, focus: float, fatigue_ratio: float, precision: float, target_world: Vector3) -> void:
	clock += dt
	var f_ratio := clampf(fatigue_ratio, 0.0, 1.0)
	var bob_x := sin(stride) * 0.011
	var bob_y := cos(stride * 2.0) * 0.008
	var jitter := (1.0 - precision) * 0.007 + f_ratio * 0.014
	var tx := sin(clock * 31.0) * jitter if channeling else 0.0
	var ty := cos(clock * 27.0) * jitter if channeling else 0.0
	left_hand.position = Vector3(-0.24 + bob_x - sway.x, -0.34 + bob_y + sway.y, -0.34)
	left_hand.rotation = Vector3(0.0, -0.14, 0.18)
	right_hand.position = Vector3((0.18 if channeling or draw_mode else 0.24) - bob_x - sway.x + tx, -0.34 + bob_y + sway.y + ty + (0.082 if channeling or draw_mode else 0.0), -0.34 - (0.06 if channeling else 0.0))
	right_hand.rotation = Vector3(0.08 if channeling else (0.28 if draw_mode else 0.0), 0.14, -0.18 + tx * 2.0)

	var finger_spread := 0.055 + (1.0 - focus) * 0.22
	for i in 4:
		var left_digit := left_hand.get_node("Finger%d" % i) as MeshInstance3D
		left_digit.rotation.y = (float(i) - 1.5) * finger_spread
		left_digit.rotation.x = 1.17
		var digit := right_hand.get_node("Finger%d" % i) as MeshInstance3D
		digit.rotation.y = (1.5 - float(i)) * finger_spread
		digit.rotation.x = 1.22 + power_ratio * 0.35 if channeling else 1.17

func apply_hand_feedback(dt: float, palm: Vector2, release: Vector2) -> void:
	# 両腕を構えてから、手首と指に左右独立の動きを重ねる。
	for i in 2:
		var hand := left_hand if i == 0 else right_hand
		var side := -1 if i == 0 else 1
		var feedback := _left_feedback if i == 0 else _right_feedback
		var charge := clampf(palm[i], 0.0, 1.0)
		var tension := sqrt(charge)
		var push := clampf(release[i], 0.0, 1.0)
		hand.position += Vector3(-side * 0.065 * tension, 0.105 * tension + 0.06 * push, -0.15 * push)
		hand.rotation.z = -side * (0.18 + 0.26 * tension)
		feedback.apply(hand, side, charge, push, dt)

func reset_hand_feedback() -> void:
	_left_feedback.reset()
	_right_feedback.reset()
