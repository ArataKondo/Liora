extends RefCounted
## Conservative spatial broadphase for the existing sphere-distance contact law.
## Each center lives in one cell; width is greater than every possible pair's
## contact threshold (0.55 * sum of bounding radii). Therefore a contact can
## only occur within the 27 adjacent cells, including the center cell.
## The caller keeps the original contact order and updates the index after
## positional correction. This does not alter forces, heat or mana transfer.

var _width := 1.0
var _cells: Dictionary = {}
var _positions: Array[Vector3i] = []

func _key(p: Vector3) -> Vector3i:
	return Vector3i(floori(p.x / _width), floori(p.y / _width), floori(p.z / _width))

func build(bodies: Array[PhysicsBody]) -> bool:
	_cells.clear()
	_positions.clear()
	var max_radius := 0.0
	var minimum := Vector3.INF
	var maximum := -Vector3.INF
	for body in bodies:
		var r := body.bounding_radius()
		var p := body.position
		# Retain the all-pairs path for unsupported/extreme data rather than
		# allowing the integer key conversion to silently drop a contact.
		if not p.is_finite() or not is_finite(r) or r > 10000.0:
			return false
		if maxf(absf(p.x), maxf(absf(p.y), absf(p.z))) > 1000000.0:
			return false
		max_radius = maxf(max_radius, r)
		minimum = minimum.min(p)
		maximum = maximum.max(p)
	_width = maxf(0.5, max_radius * 1.1 + maxf(0.0001, max_radius * 0.00001))
	# A compact occupied bounding box is a good reason to bypass the grid
	# before allocating buckets. The exact predicate only changes the search.
	var span := (maximum - minimum) / _width
	if (span.x + 1.0) * (span.y + 1.0) * (span.z + 1.0) < 6.0:
		return false
	for i in bodies.size():
		var key := _key(bodies[i].position)
		_positions.append(key)
		if not _cells.has(key):
			_cells[key] = []
		_cells[key].append(i)
	return true

# Estimate whether the grid mostly covers dense clusters. Dense scenes benefit
# little from pruning; avoid repeated cell updates/sorts and use all pairs.
# This is only an optimization decision, not a change to the contact law.
func is_dense() -> bool:
	var count := _positions.size()
	var samples := mini(count, 8)
	var candidate_count := 0
	for sample in samples:
		var i := int(float(sample) * count / samples)
		candidate_count += candidates(i, 0).size() - 1
	return candidate_count > samples * (count - 1) * 0.35

func candidates(i: int, first: int) -> PackedInt32Array:
	var center := _positions[i]
	var result := PackedInt32Array()
	for x in range(-1, 2):
		for y in range(-1, 2):
			for z in range(-1, 2):
				var key := center + Vector3i(x, y, z)
				if not _cells.has(key):
					continue
				for other in _cells[key]:
					if other >= first:
						result.append(other)
	result.sort()
	return result

func relocate(i: int, p: Vector3) -> bool:
	var old := _positions[i]
	var next := _key(p)
	if old == next:
		return false
	_cells[old].erase(i)
	if _cells[old].is_empty():
		_cells.erase(old)
	if not _cells.has(next):
		_cells[next] = []
	_cells[next].append(i)
	_positions[i] = next
	return true
