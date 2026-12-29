extends RefCounted

# One supply shared across the body, both palms and their outgoing pulses.
var palm := Vector2.ZERO
var pulse := Vector2.ZERO
var held := [false,false]
var locked := false
var released := 0.0
var generated := 0.0

func cancel(t) -> void:
	t.reserve += palm.x+palm.y+pulse.x+pulse.y
	palm = Vector2.ZERO
	pulse = Vector2.ZERO
	held = [false,false]
	locked = true

func advance(t, left: bool, right: bool, ratio: float, dt: float) -> Vector2:
	if dt <= 0.0:
		return Vector2.ZERO
	if locked:
		locked = left or right
		return Vector2.ZERO
	var requested := [left,right]
	var need := Vector2.ZERO
	var out := Vector2.ZERO
	for i in 2:
		if held[i] and not requested[i]:
			pulse[i] += palm[i]
			palm[i] = 0
		held[i] = requested[i]
		if held[i]:
			need[i] = minf(1.0-palm[i],t.effective_output(ratio)*dt*(1.0-0.7*palm[i]))
	var rate: float = t.effective_output(ratio)
	var amount := minf(t.reserve,minf(rate*dt,need.x+need.y))
	if amount>0:
		palm += need * (amount/(need.x+need.y))
		t.reserve = maxf(0,t.reserve-amount)
		t.exert(amount/dt,dt)
	elif not left and not right:
		t.recover(dt)
		var gain := minf(maxf(0,t.capacity-t.reserve-pulse.x-pulse.y),t.mana_recovery*dt*0.35)
		t.reserve += gain
		generated += gain
	var total := pulse.x+pulse.y
	if total>0:
		out = pulse * minf(1.0, t.output_cap*dt/total)
		pulse -= out
		released += out.x+out.y
	return out/dt
