extends Node3D
## 1体の PhysicsBody を幾何形状と永続状態だけから描画する。
## 名前タグ・ヒント・発光ビーコンは一切出さず、熱色・曲げ・水量・炎・蒸気・蓄光で状態を伝える。
class_name SpecimenVisual

var body: PhysicsBody
var mat_main: StandardMaterial3D
var seg_left: Node3D
var seg_right: Node3D
var water_disc: MeshInstance3D
var flame_mesh: MeshInstance3D

var glow_light: OmniLight3D
const SoftLight = preload("res://world/soft_light.gd")
var agitation := 0.0
var wisps: Array[Sprite3D] = []

var original_width: float
var clock := 0.0

func setup(p_body: PhysicsBody) -> void:
	body = p_body
	original_width = body.mat.size.x
	mat_main = StandardMaterial3D.new()
	mat_main.albedo_color = body.mat.base_color
	if body.mat.shape in ["bar","basin","stalk","blob"]:
		var grain := FastNoiseLite.new()
		grain.seed = body.uid*87
		grain.frequency = 0.045
		grain.fractal_octaves = 5
		var tex := NoiseTexture2D.new()
		tex.noise = grain
		tex.width = 256
		tex.height = 256
		tex.seamless = true
		var palette := Gradient.new()
		palette.offsets = PackedFloat32Array([0.0,0.32,0.55,0.82,1.0])
		palette.colors = PackedColorArray([Color("42332a"),Color("927860"),Color("e9dbbb"),Color("fff9e6"),Color("a99075")])
		tex.color_ramp = palette
		mat_main.albedo_texture = tex
		mat_main.normal_enabled = true
		mat_main.normal_texture = preload("res://assets/nor_gl.jpg")
		mat_main.normal_scale = 0.21
		mat_main.uv1_triplanar = true
		mat_main.uv1_scale = Vector3(0.65,7,7) if body.mat.shape in ["bar","stalk"] else Vector3.ONE*2.1
		mat_main.roughness_texture = preload("res://assets/rough.jpg")
	mat_main.roughness = 0.22 if body.mat.optical_trans > 0.6 else (0.34 if body.mat.mana_cond > 0.75 else 0.78)
	mat_main.metallic = 0.72 if body.mat.mana_cond > 0.78 and body.mat.optical_trans < 0.2 else 0.04
	if body.mat.optical_trans > 0.65:
		mat_main.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat_main.albedo_color.a = 0.58
		mat_main.roughness = 0.09

	_build_shape()
	_build_effects()
	sync(0.016)

func _build_shape() -> void:
	var s := body.mat.size
	match body.mat.shape:
		"bar", "stalk":
			# 3セグメント構造：中心＋左右アーム。total_bend() に応じて実際に曲がって見える
			var center := MeshInstance3D.new()
			var cm: PrimitiveMesh = BoxMesh.new() if body.mat.shape == "bar" else CylinderMesh.new()
			if cm is BoxMesh:
				cm.size = Vector3(s.x * 0.36, s.y, s.z)
			else:
				cm.top_radius = s.y * 0.48
				cm.bottom_radius = s.y * 0.50
				cm.height = s.x * 0.36
				center.rotation.z = PI * 0.5
			center.mesh = cm
			center.material_override = mat_main
			center.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(center)

			seg_left = Node3D.new()
			seg_left.position = Vector3(-s.x * 0.17, 0.0, 0.0)
			add_child(seg_left)
			var lm := MeshInstance3D.new()
			lm.mesh = cm
			lm.position = Vector3(-s.x * 0.17, 0.0, 0.0)
			if cm is CylinderMesh:
				lm.rotation.z = PI * 0.5
			lm.material_override = mat_main
			lm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			seg_left.add_child(lm)

			seg_right = Node3D.new()
			seg_right.position = Vector3(s.x * 0.17, 0.0, 0.0)
			add_child(seg_right)
			var rm := MeshInstance3D.new()
			rm.mesh = cm
			rm.position = Vector3(s.x * 0.17, 0.0, 0.0)
			if cm is CylinderMesh:
				rm.rotation.z = PI * 0.5
			rm.material_override = mat_main
			rm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			seg_right.add_child(rm)
		"crystal":
			for i in 3:
				var prism := MeshInstance3D.new()
				var cy := CylinderMesh.new()
				cy.top_radius = 0.032
				cy.bottom_radius = s.x * (0.34 if i == 0 else 0.24)
				cy.height = s.y * (1.0 if i == 0 else 0.68)
				cy.radial_segments = 6
				cy.rings = 1
				prism.mesh = cy
				prism.material_override = mat_main
				prism.position = Vector3((i - 1) * 0.075, 0.0 if i == 0 else -0.05, 0.02 * (i % 2))
				prism.rotation = Vector3(0.1 * (i - 1), 0.5 * i, (i - 1) * 0.24)
				prism.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				add_child(prism)
		"basin":
			# Open vessel with inner wall and floor, so falling water stays visible.
			var floor_mesh := MeshInstance3D.new()
			var base := CylinderMesh.new()
			base.top_radius = s.x * 0.49
			base.bottom_radius = s.x * 0.47
			base.height = s.y * 0.16
			floor_mesh.mesh = base
			floor_mesh.position.y = -s.y * 0.42
			floor_mesh.material_override = mat_main
			add_child(floor_mesh)
			var wall := MeshInstance3D.new()
			# Revolve a closed rectangular section around the vertical axis.
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var section := [Vector2(0.45,-0.34), Vector2(0.45,0.5), Vector2(0.49,0.5), Vector2(0.49,-0.34)]
			for k in 48:
				for face in 4:
					for corner in [0, 1, 2, 0, 2, 3]:
						var angle := TAU * (k + (1 if corner in [1,2] else 0)) / 48.0
						var pt: Vector2 = section[(face + (1 if corner >= 2 else 0)) % 4]
						st.add_vertex(Vector3(cos(angle)*pt.x*s.x, pt.y*s.y, sin(angle)*pt.x*s.x))
			st.generate_normals()
			wall.mesh = st.commit()
			mat_main.cull_mode = BaseMaterial3D.CULL_DISABLED
			wall.material_override = mat_main
			add_child(wall)
			# 水面（moisture に応じて上下する）
			water_disc = MeshInstance3D.new()
			var wd := CylinderMesh.new()
			wd.top_radius = s.x * 0.43
			wd.bottom_radius = s.x * 0.40
			wd.height = 0.006
			wd.radial_segments = 48
			water_disc.mesh = wd
			var wmat := StandardMaterial3D.new()
			wmat.albedo_color = Color(0.28, 0.72, 0.88, 0.84)
			wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			wmat.roughness = 0.08
			water_disc.material_override = wmat
			add_child(water_disc)
			var liquid := ShaderMaterial.new()
			liquid.shader = Shader.new()
			liquid.shader.code = """
shader_type spatial;
uniform float agitation;
uniform float clock;
varying vec3 pos;
void vertex(){pos=VERTEX;}
void fragment(){
	vec2 p=pos.xz;
	float r=length(p);
	float ripple=sin(140.0*r-11.0*clock)+0.45*cos(95.0*length(p-vec2(0.07,0.03))-13.0*clock);
	vec3 slope=vec3(p.x,0.0,p.y)*ripple*agitation*2.6;
	NORMAL=normalize(NORMAL+(VIEW_MATRIX*MODEL_MATRIX*vec4(slope,0.0)).xyz);
	float f=pow(1.0-clamp(dot(NORMAL,VIEW),0.0,1.0),3.0);
	ALBEDO=mix(vec3(0.13,0.17,0.14),vec3(0.45,0.53,0.57),f);
	ROUGHNESS=0.08;
	SPECULAR=0.7;
}
"""
			water_disc.material_override=liquid
		_:
			var blob := MeshInstance3D.new()
			var sp := SphereMesh.new()
			sp.radius = s.x * 0.5
			sp.height = s.y
			sp.radial_segments = 36
			sp.rings = 20
			var arr := sp.get_mesh_arrays()
			var vertices: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var grain := FastNoiseLite.new()
			grain.frequency = 13.0
			for i in vertices.size():
				var v := vertices[i]
				vertices[i] = v*(1.0+0.32*grain.get_noise_3dv(v))
			arr[Mesh.ARRAY_VERTEX] = vertices
			var resin := ArrayMesh.new()
			resin.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr)
			blob.mesh = resin
			mat_main.roughness = 0.23
			blob.material_override = mat_main
			blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(blob)

func _build_effects() -> void:

	for i in 12:
		wisps.append(SoftLight.create(self, 0.34))
	# 燃焼時の炎
	flame_mesh = MeshInstance3D.new()
	var fm := CylinderMesh.new()
	fm.top_radius = 0.0
	fm.bottom_radius = 0.045
	fm.height = 0.28
	fm.radial_segments = 8
	flame_mesh.mesh = fm
	var fmat := StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.albedo_color = Color("ffdf82")
	flame_mesh.material_override = fmat
	flame_mesh.visible = false
	add_child(flame_mesh)

	# 実際の熱発光・蓄光による周囲への照らし
	glow_light = OmniLight3D.new()
	glow_light.omni_range = 2.6
	glow_light.light_energy = 0.0
	add_child(glow_light)

func sync(dt: float) -> void:
	clock += dt
	position = body.position
	rotation = body.rotation

	# 物理的曲げの反映（elastic_bend + plastic_bend）
	var bend := body.total_bend()
	if seg_left and seg_right:
		seg_left.rotation = Vector3(0.0, bend.y * 0.65, -bend.x * 0.85)
		seg_right.rotation = Vector3(0.0, -bend.y * 0.65, bend.x * 0.85)
	elif body.mat.shape == "blob":
		var soft := clampf((body.temp_c - 50.0) / 140.0, 0.0, 0.5)
		scale = Vector3(1.0 + soft * 0.45, maxf(0.45, 1.0 - soft * 0.42), 1.0 + soft * 0.45)

	scale.x = body.mat.size.x / original_width * (scale.z if body.mat.shape == "blob" else 1.0)
	# 焦げ変色
	var c := body.mat.base_color.lerp(Color("26211e"), body.char_amount * 0.85)
	if body.mat.optical_trans > 0.6:
		c = c.lerp(Color("b5b4ae"),0.84)
	if body.mat.shape == "blob": c = Color("994521").lerp(Color("261809"),body.char_amount)
	if body.mat.shape == "basin": c = Color("957663")
	if body.mat.shape == "stalk": c = Color("a8885a").lerp(Color("211910"),body.char_amount)
	mat_main.albedo_color.r = c.r
	mat_main.albedo_color.g = c.g
	mat_main.albedo_color.b = c.b

	# 黒体放射（温度）＋蓄光（透明結晶など）
	var heat_glow := clampf((body.temp_c - 510.0) / 830.0, 0.0, 1.0)
	var heat_col := Color("a8240c").lerp(Color("ff9e2f"), clampf(heat_glow * 1.4, 0.0, 1.0)).lerp(Color("fff2ba"), maxf(0.0, heat_glow - 0.55) * 2.1)
	var fire := (0.85 + 0.15 * sin(clock * 19.0)) if body.burning else 0.0
	var strength := maxf(heat_glow, fire)
	var tint := heat_col if not body.burning else Color("ff8527")
	mat_main.emission_enabled = strength > 0.005
	mat_main.emission = tint
	mat_main.emission_energy_multiplier = strength * 1.55
	glow_light.position.y = body.mat.size.y * 0.5 + 0.14
	glow_light.light_color = tint
	glow_light.light_energy = strength * 2.2
	for i in wisps.size():
		var w := wisps[i]
		w.visible = body.burning or body.steam_rate > 0.0
		if not w.visible:
			continue
		var t := fposmod(clock * (1.6 if body.burning else 0.8) + i * 0.381966, 1.0)
		var spread := 0.1 * (1.0 - t) if body.burning else 0.08 + t * 0.13
		w.position = Vector3(sin(i * 4.1 + clock * 2.0) * spread, body.mat.size.y * 0.42 + t * (0.44 if body.burning else 0.95), cos(i * 3.7) * spread)
		if body.burning:
			w.scale = Vector3(0.85, 1.75, 1.0) * (1.0 - t * 0.68)
			w.modulate = Color("fff28b").lerp(Color("ff4810"), t)
			w.modulate.a = 1.0 - t
		else:
			w.scale = Vector3.ONE * (0.55 + t * 1.3)
			w.modulate = Color(0.88, 0.96, 1.0, sin(PI*t) * minf(0.55, body.steam_rate * 3.5))

	# 水面レベル
	if water_disc:
		water_disc.visible = body.moisture > 0.02
		var rim_top := body.mat.size.y * 0.43
		var rim_bot := -body.mat.size.y * 0.25
		water_disc.position.y = lerpf(rim_bot, rim_top, body.moisture)
		agitation = maxf(agitation * exp(-dt*2.8),minf(1.0,body.mana_flux_recent+body.steam_rate*3.0+body.velocity.length()*0.35))
		water_disc.material_override.set_shader_parameter("agitation",agitation)
		water_disc.material_override.set_shader_parameter("clock",clock)
	# 燃焼炎
	flame_mesh.visible = body.burning
	if flame_mesh.visible:
		var pulse := 0.85 + 0.28 * sin(clock * 17.0 + body.uid)
		flame_mesh.position = Vector3(0.0, body.mat.size.y * 0.5 + 0.14 * pulse, 0.0)
		flame_mesh.scale = Vector3(1.0, pulse, 1.0)
		flame_mesh.rotation.z = sin(clock * 11.0 + body.uid) * 0.14

