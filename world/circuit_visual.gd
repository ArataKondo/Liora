extends Node3D
class_name CircuitVisual

var mesh_inst: MeshInstance3D
var previous: CircuitGraph
var edge_count := -1

func _ready() -> void:
	mesh_inst = MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.96
	mat.albedo_texture = preload("res://assets/diff.jpg")
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mesh_inst.material_override = mat
	mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh_inst)

func sync(graph: CircuitGraph) -> void:
	if previous == graph and edge_count == graph.edges.size(): return
	previous = graph
	edge_count = graph.edges.size()
	if edge_count == 0:
		mesh_inst.mesh = null
		return
	var adj := {}
	for e in graph.edges:
		for k in [e.x,e.y]:
			if not adj.has(k): adj[k] = []
			adj[k].append(e.y if k == e.x else e.x)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for e in graph.edges:
		var a := graph.nodes[e.x]
		var b := graph.nodes[e.y]
		var u := a.lerp(b,0.5)
		for idx in [e.x,e.y]:
			var p := graph.nodes[idx]
			if adj[idx].size() != 2:
				_strip(st,p,u)
	for key in adj:
		var v: Array = adj[key]
		if v.size()!=2: continue
		var p := graph.nodes[key]
		var a := p.lerp(graph.nodes[v[0]],0.5)
		var b := p.lerp(graph.nodes[v[1]],0.5)
		var prev := a
		for j in range(1,9):
			var t := j/8.0
			var point := a.lerp(p,t).lerp(p.lerp(b,t),t)
			_strip(st,prev,point)
			prev=point
	mesh_inst.mesh = st.commit()

func _strip(st: SurfaceTool,a: Vector3,b: Vector3) -> void:
	var d := (b-a).normalized()
	var side := d.cross(Vector3.UP).normalized()
	var colors := [Color("c9ae88"),Color("796344"),Color("63523c"),Color("ad926d"),Color("d7c194")]
	for j in 4:
		for idx in [0,2,1,0,3,2]:
			var k: int = j + (1 if idx in [1,2] else 0)
			var p := (a-d*0.003 if idx<2 else b+d*0.003)+side*((k-2)*0.010)
			p.y = MeadowWorld.ground_height(p.x,p.z) + (0.009 if k in [1,3] else 0.004)
			st.set_color(colors[k])
			st.set_uv(Vector2(p.x,p.z)/1.8)
			st.set_normal((Vector3.UP+side*(k-2)*0.35).normalized())
			st.add_vertex(p)
