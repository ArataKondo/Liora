extends SceneTree
func _initialize() -> void:
	call_deferred("test")

func test() -> void:
	var game = preload("res://main.tscn").instantiate()
	game.world.save_path = "user://visual_test_%s.json" % Time.get_ticks_usec()
	root.add_child(game)
	await process_frame
	var b: PhysicsBody = game.world.bodies[3]
	var v: SpecimenVisual = game.visuals[b.uid]
	assert(not v.mat_main.emission_enabled and v.agitation < 0.1)
	var y := v.water_disc.position.y
	b.moisture = 0.4
	game.world.apply_direct_mana(b, Vector3.DOWN, 0.7, 0.7, Vector3.ZERO, 0.016)
	v.sync(0.016)
	assert(v.water_disc.position.y < y and v.agitation > 0.0 and not v.mat_main.emission_enabled)
	b.steam_rate = 0.25
	v.sync(0.016)
	assert(v.wisps[0].visible)
	b.steam_rate = 0.0
	b.mana_flux_recent = 0.0
	b.light_stored = 0.0
	b.temp_c = 650.0
	v.sync(0.016)
	assert(v.mat_main.emission_enabled and not v.wisps[0].visible)
	b.temp_c = 18.0
	v.sync(0.016)
	assert(not v.mat_main.emission_enabled)
	game.player.update_hands(0.016,true,false,0.6,0.5,0.0,0.8,b.position)
	assert(not game.dot.visible)
	var graph := CircuitGraph.new()
	for i in 8:
		graph.add_stroke([Vector3.ZERO,Vector3.RIGHT.rotated(Vector3.UP,i*PI/4)*0.4])
	graph.mana[0]=1.0
	graph.step(0.05,[])
	assert(graph.total_mana()<=1.00001)
	var w := MeadowWorld.new()
	w.init_new_meadow()
	w.bodies[0].position=Vector3.ZERO
	w.bodies[1].position=Vector3(0.8,0,0)
	w.pressure_at(Vector3.ZERO,Vector3.DOWN,1.0,1.0,0.016)
	assert(w.bodies[1].velocity.length()==0.0)
	w.pressure_at(Vector3.ZERO,Vector3.DOWN,1.0,0.25,0.016)
	assert(w.bodies[1].velocity.length()>0.0)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(game.world.save_path))
	print("Response tests passed")
	quit()
