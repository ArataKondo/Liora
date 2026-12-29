extends RefCounted

static var texture: GradientTexture2D

static func create(parent: Node3D, diameter: float) -> Sprite3D:
	if texture == null:
		texture = GradientTexture2D.new()
		texture.width = 128
		texture.height = 128
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(0.5, 0.5)
		texture.fill_to = Vector2(1.0, 0.5)
		texture.gradient = Gradient.new()
		texture.gradient.offsets = PackedFloat32Array([0, 0.14, 0.45, 1])
		texture.gradient.colors = PackedColorArray([Color.WHITE, Color(1,1,1,0.8), Color(1,1,1,0.23), Color(1,1,1,0)])
	var sprite := Sprite3D.new()
	sprite.texture = texture
	sprite.pixel_size = diameter / 128.0
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sprite.visible = false
	parent.add_child(sprite)
	return sprite
