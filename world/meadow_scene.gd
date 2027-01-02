extends Node3D
## 実写素材を使用したの草原環境。
## 村・NPC・道標・素材を目立たせる発光やヒント演出は一切置かない。

const GRASS_TRIALS := 29000
const GRASS_CHUNK_SIZE := 16.0
# Same transforms, mesh and material as the original meadow. Separate batches
# give the renderer a conservative AABB per region for frustum culling.
var grass_chunks: Array[MultiMeshInstance3D] = []
var grass_material: ShaderMaterial
# Keep the original batching until broader performance measurements support
# tiled adoption. --dev-grass-tiled enables the isolated candidate.
var benchmark_single_grass := true
var pressure := Vector3.ZERO
var force := 0.0
var wind_time := 0.0

func _ready() -> void:
	if OS.get_cmdline_user_args().has("--dev-grass-tiled"):
		benchmark_single_grass = false
	_setup_sky_and_light()
	_build_terrain()
	_build_creek_water()
	_build_grass()
	# Distant hills are captured by panorama


func _setup_sky_and_light() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var mat := PanoramaSkyMaterial.new()
	mat.panorama = preload("res://assets/land.hdr")
	mat.energy_multiplier = 1.24
	sky.sky_material = mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.21
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.78
	env.fog_enabled = true
	env.fog_light_color = Color("a6cfe3")
	env.fog_density = 0.002
	env.fog_sky_affect = 0.07
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.82, -0.85, 0.0)
	sun.light_color = Color("ffe9c2")
	sun.light_energy = 0.76
	sun.shadow_enabled = true
	sun.shadow_blur = 1.6
	sun.directional_shadow_max_distance = 72.0
	add_child(sun)

func _build_terrain() -> void:
	var span := 260.0
	var seg := 260
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in seg:
		for ix in seg:
			var x0 := -span * 0.5 + span * float(ix) / seg
			var x1 := -span * 0.5 + span * float(ix + 1) / seg
			var z0 := -span * 0.5 + span * float(iz) / seg
			var z1 := -span * 0.5 + span * float(iz + 1) / seg
			var p00 := Vector3(x0, MeadowWorld.ground_height(x0, z0), z0)
			var p10 := Vector3(x1, MeadowWorld.ground_height(x1, z0), z0)
			var p01 := Vector3(x0, MeadowWorld.ground_height(x0, z1), z1)
			var p11 := Vector3(x1, MeadowWorld.ground_height(x1, z1), z1)
			for tri in [[p00, p10, p11], [p00, p11, p01]]:
				for p in tri:
					st.set_uv(Vector2(p.x,p.z) / 1.8)
					st.set_color(_terrain_color(p))
					st.add_vertex(p)
	st.generate_normals()
	st.generate_tangents()
	var mat := StandardMaterial3D.new()
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.albedo_color = Color("a29986")
	mat.albedo_texture = preload("res://assets/diff.jpg")
	mat.normal_enabled = true
	mat.normal_texture = preload("res://assets/nor_gl.jpg")
	mat.roughness_texture = preload("res://assets/rough.jpg")
	mat.roughness = 0.96
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	add_child(mi)

func _terrain_color(p: Vector3) -> Color:
	var n := sin(p.x*0.41+p.z*0.18) * cos(p.z*0.48) * 0.5 + 0.5
	var pasture := Color("84974d").lerp(Color("c2bb71"),n)
	return Color("ffffff").lerp(pasture,smoothstep(1.0,5.2,Vector2(p.x,p.z+3.1).length()))

func _build_creek_water() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 52
	for i in seg:
		var z0 := -70.0 + 140.0 * float(i) / seg
		var z1 := -70.0 + 140.0 * float(i + 1) / seg
		var cx0 := 15.5 + sin(z0 * 0.09) * 2.2
		var cx1 := 15.5 + sin(z1 * 0.09) * 2.2
		var w := 2.4
		var y := -0.4
		var a := Vector3(cx0 - w, y, z0)
		var b := Vector3(cx0 + w, y, z0)
		var c := Vector3(cx1 + w, y, z1)
		var d := Vector3(cx1 - w, y, z1)
		for v in [a, b, c, a, c, d]:
			st.set_color(Color("5faec7"))
			st.add_vertex(v)
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.14,0.18,0.16,0.88)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.14
	mat.metallic = 0.08
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	add_child(mi)

func _build_grass() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2388
	var blade := SurfaceTool.new()
	blade.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in 9:
		var ang := rng.randf_range(0,TAU)
		var outwards := Vector3(cos(ang),0,sin(ang))
		var root := outwards * rng.randf_range(0.01,0.115)
		var side := outwards.cross(Vector3.UP)*rng.randf_range(0.003,0.009)
		var h := rng.randf_range(0.12,0.35)
		var lean := rng.randf_range(0.025,0.19)
		for k in 3:
			for corner in [0,1,2,0,2,3]:
				var t := (k + (1 if corner >= 2 else 0))/3.0
				var p := root + outwards*lean*t*t + Vector3.UP*h*t
				blade.set_normal((Vector3.UP + outwards*0.4).normalized())
				blade.set_uv(Vector2(t,float(j)/9.0))
				blade.add_vertex(p+side*(1.0-t*t)*(1.0 if corner in [1,2] else -1.0))
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_disabled, world_vertex_coords;
uniform float wind_time;
uniform vec3 pressure;
uniform float force;
varying float hue;
void vertex(){
	vec2 p = MODEL_MATRIX[3].xz;
	hue=0.45+0.28*sin(p.x*0.8+p.y*0.37)+0.2*cos(p.y*1.1)+0.12*sin(UV.y*72.0+p.x*5.0);
	float t=UV.x*UV.x;
	float w = sin(dot(p,vec2(1.2,0.67))+wind_time*1.7)+0.4*sin(p.y*4.0+wind_time*3.0);
	vec2 d=VERTEX.xz-pressure.xz;
	float f=force*exp(-dot(d,d)*2.5)*t;
	VERTEX.xz+=vec2(0.035,0.016)*t*w + d*inversesqrt(dot(d,d)+0.005)*f*0.19;
	VERTEX.y-=max(0.0,VERTEX.y-MODEL_MATRIX[3].y)*f*0.72;
}
void fragment(){
	vec3 leaf=mix(vec3(0.22,0.295,0.105),vec3(0.615,0.55,0.255),clamp(hue,0.0,1.0));
	NORMAL=normalize((VIEW_MATRIX*vec4(0.0,1.0,0.0,0.0)).xyz);
 ALBEDO=leaf*(0.45+UV.x*0.64);
	ROUGHNESS=0.87;
	SPECULAR=0.13;
}
"""
	grass_material = ShaderMaterial.new()
	grass_material.shader = shader
	blade.index()
	var mesh := blade.commit()
	var groups := _grass_groups(rng, benchmark_single_grass)
	for key in groups:
		var transforms: Array = groups[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		# Preserve original allocation in the comparison configuration.
		mm.instance_count = GRASS_TRIALS if benchmark_single_grass else transforms.size()
		var bounds := AABB()
		for i in transforms.size():
			var t: Transform3D = transforms[i]
			mm.set_instance_transform(i, t)
			var item_bounds := t * mesh.get_aabb()
			bounds = item_bounds if i == 0 else bounds.merge(item_bounds)
		mm.visible_instance_count = transforms.size()
		# Vertex shader moves leaves outside their static bounds. The grass
		# shader's maximum horizontal displacement is <0.25m for force <=1.
		# Keep the full original bounds in the comparison configuration.
		if not benchmark_single_grass:
			mm.custom_aabb = bounds.grow(0.35)
		var chunk := MultiMeshInstance3D.new()
		chunk.name = "Grass_%d_%d" % [key.x, key.y]
		chunk.multimesh = mm
		chunk.material_override = grass_material
		chunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(chunk)
		grass_chunks.append(chunk)

# Keep the position RNG sequence unchanged. Only the batch assignment differs.
func _grass_groups(rng: RandomNumberGenerator, single: bool) -> Dictionary:
	var groups := {}
	for i in GRASS_TRIALS:
		var r := sqrt(rng.randf()) * (13.0 if i < 16500 else 43.0)
		var a := rng.randf_range(0,TAU)
		var x := cos(a)*r
		var z := sin(a)*r-2.0
		if absf(x-15.5-sin(z*0.09)*2.2)<2.0: continue
		var dist := Vector2(x,(z+3.1)*1.5).length()
		var field := smoothstep(1.5,3.6,dist+sin(x*3+z)*0.32)
		var size := rng.randf_range(0.52,1.35)*(0.19+field*0.92)
		var width := (1.0+smoothstep(7,26,r)*2.5)*(0.56+0.44*field)
		var b := Basis(Vector3.UP,rng.randf_range(0,TAU)).scaled(Vector3(width,size,width))
		var t := Transform3D(b,Vector3(x,MeadowWorld.ground_height(x,z)-0.012,z))
		var key := Vector2i.ZERO if single else Vector2i(floori(x / GRASS_CHUNK_SIZE), floori(z / GRASS_CHUNK_SIZE))
		if not groups.has(key):
			groups[key] = []
		groups[key].append(t)
	return groups

func _process(delta: float) -> void:
	wind_time += delta
	grass_material.set_shader_parameter("wind_time",wind_time)
	grass_material.set_shader_parameter("pressure",pressure)
	grass_material.set_shader_parameter("force",force)
