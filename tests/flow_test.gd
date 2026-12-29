extends SceneTree
func _initialize():
	var f = preload("res://simulation/hand_flow.gd").new()
	var t := CharacterTraits.new()
	var dt := 1.0/60
	for i in 60:
		f.advance(t,true,true,1,dt)
	assert(f.palm.x>0 and f.palm.x==f.palm.y)
	var charged: Vector2 = f.palm
	assert(f.advance(t,false,false,1,0.0)==Vector2.ZERO)
	assert(f.palm == charged and f.pulse == Vector2.ZERO)
	var shot: Vector2 = f.advance(t,false,true,1,dt)
	assert(shot.x>0 and shot.y==0 and f.palm.y>0)
	f.cancel(t)
	assert(is_equal_approx(t.reserve+f.released,t.capacity))
	assert(f.advance(t,true,true,1,dt)==Vector2.ZERO)
	assert(f.advance(t,false,false,1,dt)==Vector2.ZERO)
	for i in 3600:
		var o: Vector2 = f.advance(t,i%100<70,i%150<80,1,dt)
		assert(o.x+o.y<=t.output_cap+0.0001)
		assert(t.reserve>=0)
		assert(abs(t.reserve+f.palm.x+f.palm.y+f.pulse.x+f.pulse.y+f.released-f.generated-t.capacity)<0.001)
	assert(is_equal_approx(CharacterTraits.from_dict(t.to_dict()).reserve,t.reserve))
	print("flow passed")
	quit()
