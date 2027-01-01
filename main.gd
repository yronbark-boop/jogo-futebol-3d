extends Node3D

const FIELD_X := 24.0
const FIELD_Z := 38.0
const PLAYER_SPEED := 8.0
const AI_SPEED := 5.2
const BALL_PUSH := 11.0
const BALL_LIFT := 2.4

var player: CharacterBody3D
var opponents: Array[CharacterBody3D] = []
var ball: RigidBody3D
var camera: Camera3D
var hud_label: Label
var held := {"up": false, "down": false, "left": false, "right": false}
var shoot_requested := false
var score := [0, 0]
var message_time := 0.0
var kickoff_timer := 0.0

func _ready() -> void:
	_build_world()
	_build_field()
	_build_stadium()
	_build_goals()
	_build_player()
	_build_opponents()
	_build_ball()
	_build_camera()
	_build_ui()
	_update_hud()

func _physics_process(delta: float) -> void:
	if kickoff_timer > 0.0:
		kickoff_timer -= delta
		if kickoff_timer <= 0.0:
			_reset_ball()
	_move_player(delta)
	_move_opponents(delta)
	if shoot_requested:
		_shoot_ball()
		shoot_requested = false
	if message_time > 0.0:
		message_time -= delta
		if message_time <= 0.0:
			_update_hud()
	if is_instance_valid(camera) and is_instance_valid(player) and is_instance_valid(ball):
		# Broadcast-style sideline camera: elevated, looking across the pitch,
		# never attached behind the controlled footballer.
		var focus := (player.global_position + ball.global_position) * 0.5
		focus.y = 0.0
		focus.z = clampf(focus.z, -FIELD_Z * 0.5 + 5.0, FIELD_Z * 0.5 - 5.0)
		var camera_position := focus + Vector3(43.0, 25.0, 0.0)
		camera.position = camera.position.lerp(camera_position, delta * 1.8)
		camera.look_at(focus + Vector3(0.0, 0.0, 0.0), Vector3.UP)
	if ball.position.y < -4.0:
		_reset_ball()

func _build_world() -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.035, 0.07, 0.11)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.86, 1.0)
	env.ambient_light_energy = 0.9
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -25, 0)
	sun.light_energy = 1.5
	sun.shadow_enabled = true
	add_child(sun)

func _mat(color: Color, roughness := 0.85) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	return material

func _box(parent: Node3D, size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = pos
	instance.material_override = _mat(color)
	parent.add_child(instance)
	return instance

func _solid_box(parent: Node3D, size: Vector3, pos: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	parent.add_child(body)
	var mesh := BoxMesh.new()
	mesh.size = size
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = _mat(color)
	body.add_child(visual)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	return body

func _build_field() -> void:
	# The playing surface is a real StaticBody3D with a matching collision shape.
	_solid_box(self, Vector3(FIELD_X, 0.35, FIELD_Z), Vector3(0, -0.2, 0), Color(0.08, 0.39, 0.17))
	for i in range(8):
		var stripe_color := Color(0.1, 0.43, 0.19) if i % 2 == 0 else Color(0.08, 0.37, 0.15)
		_box(self, Vector3(FIELD_X - 0.08, 0.012, FIELD_Z / 8.0), Vector3(0, -0.018, -FIELD_Z / 2.0 + FIELD_Z / 16.0 + i * FIELD_Z / 8.0), stripe_color)
	var white := Color(0.94, 0.96, 0.9)
	_box(self, Vector3(FIELD_X, 0.025, 0.12), Vector3(0, 0.0, 0), white)
	_box(self, Vector3(0.12, 0.025, FIELD_Z), Vector3(-FIELD_X / 2.0, 0.0, 0), white)
	_box(self, Vector3(0.12, 0.025, FIELD_Z), Vector3(FIELD_X / 2.0, 0.0, 0), white)
	_box(self, Vector3(FIELD_X, 0.025, 0.12), Vector3(0, 0.0, -FIELD_Z / 2.0), white)
	_box(self, Vector3(FIELD_X, 0.025, 0.12), Vector3(0, 0.0, FIELD_Z / 2.0), white)
	_box(self, Vector3(16, 0.025, 0.12), Vector3(0, 0.01, -FIELD_Z / 2.0 + 5.5), white)
	_box(self, Vector3(16, 0.025, 0.12), Vector3(0, 0.01, FIELD_Z / 2.0 - 5.5), white)
	_box(self, Vector3(0.12, 0.025, 5.5), Vector3(-8, 0.01, -FIELD_Z / 2.0 + 2.75), white)
	_box(self, Vector3(0.12, 0.025, 5.5), Vector3(8, 0.01, -FIELD_Z / 2.0 + 2.75), white)
	_box(self, Vector3(0.12, 0.025, 5.5), Vector3(-8, 0.01, FIELD_Z / 2.0 - 2.75), white)
	_box(self, Vector3(0.12, 0.025, 5.5), Vector3(8, 0.01, FIELD_Z / 2.0 - 2.75), white)
	var spot := MeshInstance3D.new()
	var spot_mesh := CylinderMesh.new()
	spot_mesh.top_radius = 0.12
	spot_mesh.bottom_radius = 0.12
	spot_mesh.height = 0.02
	spot.mesh = spot_mesh
	spot.position = Vector3(0, 0.025, 0)
	spot.material_override = _mat(white)
	add_child(spot)
	var grass := MeshInstance3D.new()
	var grass_mesh := PlaneMesh.new()
	grass_mesh.size = Vector2(FIELD_X - 0.04, FIELD_Z - 0.04)
	grass.mesh = grass_mesh
	grass.position = Vector3(0.0, -0.006, 0.0)
	var grass_material := StandardMaterial3D.new()
	grass_material.albedo_texture = _make_grass_texture()
	grass_material.roughness = 1.0
	grass_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	grass.material_override = grass_material
	add_child(grass)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 4.0
	torus.outer_radius = 4.08
	ring.mesh = torus
	ring.position = Vector3(0, 0.03, 0)
	ring.rotation.x = PI / 2.0
	ring.material_override = _mat(white)
	add_child(ring)


func _make_grass_texture() -> Texture2D:
	# A generated high-resolution grass texture keeps the APK self-contained.
	var image := Image.create(512, 1024, false, Image.FORMAT_RGBA8)
	for y in range(1024):
		for x in range(512):
			var stripe := 1.0 if int(y / 128) % 2 == 0 else 0.88
			var grain := float((x * 17 + y * 31 + (x * y) % 19) % 29) / 29.0
			var green := (0.30 + grain * 0.10) * stripe
			image.set_pixel(x, y, Color(0.035 + grain * 0.018, green, 0.075 + grain * 0.025, 1.0))
	return ImageTexture.create_from_image(image)

func _build_stadium() -> void:
	# Stadium optimized for mobile: a small number of meshes instead of
	# hundreds of separate seat nodes during startup.
	var dark := Color(0.035, 0.055, 0.085)
	var concrete := Color(0.12, 0.16, 0.2)
	_box(self, Vector3(34, 0.5, 48), Vector3(0, -0.55, 0), dark)
	for side in [-1.0, 1.0]:
		for tier in range(5):
			var width := 3.0 + tier * 0.45
			var y := 0.45 + tier * 0.72
			var x: float = side * (FIELD_X * 0.5 + 1.8 + float(tier) * 0.42)
			_box(self, Vector3(width, 0.48, FIELD_Z + 8.0 + tier * 1.8), Vector3(x, y, 0), concrete)
		_box(self, Vector3(0.22, 5.0, FIELD_Z + 12.0), Vector3(side * 16.2, 3.0, 0), dark)
		_box(self, Vector3(5.0, 0.22, FIELD_Z + 14.0), Vector3(side * 14.0, 5.5, 0), Color(0.07, 0.1, 0.14))
	for end in [-1.0, 1.0]:
		for tier in range(4):
			var z: float = end * (FIELD_Z * 0.5 + 2.0 + float(tier) * 0.55)
			var y := 0.45 + tier * 0.72
			_box(self, Vector3(FIELD_X + 8.0 + tier * 1.8, 0.48, 3.0), Vector3(0, y, z), concrete)
	for side in [-1.0, 1.0]:
		for end in [-1.0, 1.0]:
			var tower_pos := Vector3(side * 17.5, 10.0, end * 21.5)
			_box(self, Vector3(0.45, 20.0, 0.45), tower_pos, Color(0.16, 0.19, 0.22))
			_box(self, Vector3(2.2, 0.7, 0.35), tower_pos + Vector3(-side * 0.5, 9.6, -end * 0.5), Color(0.9, 0.95, 1.0))
			var light := SpotLight3D.new()
			light.position = tower_pos + Vector3(-side * 0.5, 9.2, -end * 0.5)
			light.rotation_degrees = Vector3(-65, side * -25, 0)
			light.light_color = Color(0.78, 0.86, 1.0)
			light.light_energy = 1.5
			light.spot_range = 36.0
			light.spot_angle = 42.0
			add_child(light)
	var ad_colors := [Color(0.02, 0.32, 0.42), Color(0.82, 0.16, 0.06), Color(0.88, 0.72, 0.12)]
	for i in range(12):
		var x := -FIELD_X * 0.5 + i * FIELD_X / 11.0
		_box(self, Vector3(1.8, 0.65, 0.12), Vector3(x, 0.45, -FIELD_Z * 0.5 - 0.45), ad_colors[i % ad_colors.size()])
		_box(self, Vector3(1.8, 0.65, 0.12), Vector3(x, 0.45, FIELD_Z * 0.5 + 0.45), ad_colors[(i + 1) % ad_colors.size()])
	_build_crowd()

func _build_goals() -> void:
	for z_side: float in [-1.0, 1.0]:
		var z := z_side * (FIELD_Z / 2.0 + 0.9)
		var goal_color := Color(0.95, 0.95, 0.9)
		_box(self, Vector3(0.18, 2.5, 0.18), Vector3(-3.2, 1.25, z), goal_color)
		_box(self, Vector3(0.18, 2.5, 0.18), Vector3(3.2, 1.25, z), goal_color)
		_box(self, Vector3(6.4, 0.18, 0.18), Vector3(0, 2.5, z), goal_color)
		_box(self, Vector3(6.4, 2.5, 0.06), Vector3(0, 1.25, z + z_side * 0.8), Color(0.7, 0.82, 0.85, 0.25))
		for net_x in range(1, 13):
			_box(self, Vector3(0.025, 2.45, 0.025), Vector3(-3.1 + net_x * 0.52, 1.25, z + z_side * 0.78), Color(0.78, 0.86, 0.88, 0.55))
		for net_y in range(1, 6):
			_box(self, Vector3(6.3, 0.025, 0.025), Vector3(0, net_y * 0.4, z + z_side * 0.78), Color(0.78, 0.86, 0.88, 0.55))
		var goal_area := Area3D.new()
		goal_area.position = Vector3(0, 1.1, z_side * (FIELD_Z / 2.0 + 0.55))
		var goal_shape := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(6.1, 2.2, 1.2)
		goal_shape.shape = shape
		goal_area.add_child(goal_shape)
		goal_area.body_entered.connect(_on_goal_entered.bind(z_side))
		add_child(goal_area)

func _make_human(parent: Node3D, shirt: Color, shorts: Color, skin: Color) -> void:
	# Layered low-poly footballer: torso, jersey trim, shorts, socks, boots and face.
	var body_mat := _mat(shirt, 0.62)
	var shorts_mat := _mat(shorts, 0.72)
	var skin_mat := _mat(skin, 0.78)
	var dark_mat := _mat(Color(0.035, 0.045, 0.055), 0.7)
	var white_mat := _mat(Color(0.94, 0.94, 0.88), 0.65)
	var torso := MeshInstance3D.new()
	var torso_mesh := CapsuleMesh.new()
	torso_mesh.radius = 0.39
	torso_mesh.height = 1.25
	torso.mesh = torso_mesh
	torso.position = Vector3(0, 1.36, 0)
	torso.material_override = body_mat
	parent.add_child(torso)
	# Collar and two jersey bands.
	var collar := MeshInstance3D.new()
	var collar_mesh := TorusMesh.new()
	collar_mesh.inner_radius = 0.19
	collar_mesh.outer_radius = 0.25
	collar.mesh = collar_mesh
	collar.position = Vector3(0, 1.91, 0)
	collar.rotation.x = PI / 2.0
	collar.material_override = white_mat
	parent.add_child(collar)
	for side_sign in [-1.0, 1.0]:
		var sleeve := MeshInstance3D.new()
		var sleeve_mesh := CapsuleMesh.new()
		sleeve_mesh.radius = 0.17
		sleeve_mesh.height = 0.48
		sleeve.mesh = sleeve_mesh
		sleeve.position = Vector3(side_sign * 0.43, 1.67, 0)
		sleeve.rotation.z = side_sign * -0.95
		sleeve.material_override = body_mat
		parent.add_child(sleeve)
		var arm := MeshInstance3D.new()
		var arm_mesh := CapsuleMesh.new()
		arm_mesh.radius = 0.115
		arm_mesh.height = 0.72
		arm.mesh = arm_mesh
		arm.position = Vector3(side_sign * 0.59, 1.18, 0.01)
		arm.rotation.z = side_sign * -0.12
		arm.material_override = skin_mat
		parent.add_child(arm)
		var hand := MeshInstance3D.new()
		var hand_mesh := SphereMesh.new()
		hand_mesh.radius = 0.13
		hand.mesh = hand_mesh
		hand.position = Vector3(side_sign * 0.62, 0.78, 0.02)
		hand.material_override = skin_mat
		parent.add_child(hand)
		var leg := MeshInstance3D.new()
		var leg_mesh := CapsuleMesh.new()
		leg_mesh.radius = 0.19
		leg_mesh.height = 0.62
		leg.mesh = leg_mesh
		leg.position = Vector3(side_sign * 0.2, 0.65, 0)
		leg.material_override = shorts_mat
		parent.add_child(leg)
		var sock := MeshInstance3D.new()
		var sock_mesh := CapsuleMesh.new()
		sock_mesh.radius = 0.135
		sock_mesh.height = 0.55
		sock.mesh = sock_mesh
		sock.position = Vector3(side_sign * 0.2, 0.25, 0)
		sock.material_override = white_mat
		parent.add_child(sock)
		var boot := MeshInstance3D.new()
		var boot_mesh := BoxMesh.new()
		boot_mesh.size = Vector3(0.29, 0.16, 0.48)
		boot.mesh = boot_mesh
		boot.position = Vector3(side_sign * 0.2, 0.075, 0.13)
		boot.material_override = dark_mat
		parent.add_child(boot)
	var neck := MeshInstance3D.new()
	var neck_mesh := CylinderMesh.new()
	neck_mesh.top_radius = 0.14
	neck_mesh.bottom_radius = 0.16
	neck_mesh.height = 0.2
	neck.mesh = neck_mesh
	neck.position = Vector3(0, 2.0, 0)
	neck.material_override = skin_mat
	parent.add_child(neck)
	var head := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.28
	head_mesh.height = 0.58
	head.mesh = head_mesh
	head.position = Vector3(0, 2.27, 0)
	head.material_override = skin_mat
	parent.add_child(head)
	var hair := MeshInstance3D.new()
	var hair_mesh := SphereMesh.new()
	hair_mesh.radius = 0.285
	hair_mesh.height = 0.25
	hair.mesh = hair_mesh
	hair.position = Vector3(0, 2.43, -0.015)
	hair.material_override = dark_mat
	parent.add_child(hair)
	for eye_x in [-0.095, 0.095]:
		var eye := MeshInstance3D.new()
		var eye_mesh := SphereMesh.new()
		eye_mesh.radius = 0.027
		eye.mesh = eye_mesh
		eye.position = Vector3(eye_x, 2.29, 0.255)
		eye.material_override = dark_mat
		parent.add_child(eye)
	# A visible shirt number on the player's back.
	var number := Label3D.new()
	number.text = "10"
	number.font_size = 64
	number.pixel_size = 0.004
	number.position = Vector3(0, 1.43, -0.39)
	number.rotation.y = PI
	number.modulate = Color(1, 1, 1)
	parent.add_child(number)

func _build_crowd() -> void:
	# Instanced crowd silhouettes add stadium scale without hundreds of separate nodes.
	var crowd_mesh := CapsuleMesh.new()
	crowd_mesh.radius = 0.14
	crowd_mesh.height = 0.58
	var crowd_mat := StandardMaterial3D.new()
	crowd_mat.vertex_color_use_as_albedo = true
	crowd_mat.roughness = 0.9
	crowd_mesh.material = crowd_mat
	var positions: Array[Vector3] = []
	var colors: Array[Color] = []
	var palette := [Color(0.8, 0.12, 0.1), Color(0.92, 0.9, 0.78), Color(0.08, 0.22, 0.55), Color(0.12, 0.48, 0.3), Color(0.12, 0.13, 0.16), Color(0.85, 0.55, 0.12)]
	for side in [-1.0, 1.0]:
		for tier in range(5):
			for seat in range(40):
				var z: float = -FIELD_Z * 0.5 - 3.0 + float(seat) * (FIELD_Z + 6.0) / 39.0
				positions.append(Vector3(side * (FIELD_X * 0.5 + 1.8 + tier * 0.42) - side * 0.38, 1.0 + tier * 0.72, z))
				colors.append(palette[randi() % palette.size()])
	for end in [-1.0, 1.0]:
		for tier in range(4):
			for seat in range(28):
				var x: float = -FIELD_X * 0.5 - 3.0 + float(seat) * (FIELD_X + 6.0) / 27.0
				positions.append(Vector3(x, 1.0 + tier * 0.72, end * (FIELD_Z * 0.5 + 2.0 + tier * 0.55) - end * 0.38))
				colors.append(palette[randi() % palette.size()])
	var crowd := MultiMesh.new()
	crowd.transform_format = MultiMesh.TRANSFORM_3D
	crowd.use_colors = true
	crowd.mesh = crowd_mesh
	crowd.instance_count = positions.size()
	for i in range(positions.size()):
		crowd.set_instance_transform(i, Transform3D(Basis.IDENTITY, positions[i]))
		crowd.set_instance_color(i, colors[i])
	var crowd_instance := MultiMeshInstance3D.new()
	crowd_instance.multimesh = crowd
	add_child(crowd_instance)
func _build_player() -> void:
	player = CharacterBody3D.new()
	player.position = Vector3(0, 0.15, 9)
	add_child(player)
	_make_human(player, Color(0.08, 0.32, 0.95), Color(0.04, 0.08, 0.22), Color(0.75, 0.52, 0.36))
	var collision := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.42
	shape.height = 1.8
	collision.shape = shape
	collision.position.y = 1.0
	player.add_child(collision)

func _build_opponents() -> void:
	for spawn in [Vector3(-4, 0.15, -7), Vector3(4, 0.15, -10), Vector3(0, 0.15, -15)]:
		var rival := CharacterBody3D.new()
		rival.position = spawn
		add_child(rival)
		_make_human(rival, Color(0.85, 0.08, 0.08), Color(0.16, 0.03, 0.03), Color(0.68, 0.46, 0.32))
		var collision := CollisionShape3D.new()
		var shape := CapsuleShape3D.new()
		shape.radius = 0.42
		shape.height = 1.8
		collision.shape = shape
		collision.position.y = 1.0
		rival.add_child(collision)
		opponents.append(rival)

func _build_ball() -> void:
	ball = RigidBody3D.new()
	ball.position = Vector3(0, 0.65, 6.5)
	ball.mass = 0.45
	ball.linear_damp = 0.65
	ball.angular_damp = 0.5
	ball.continuous_cd = true
	add_child(ball)
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.42
	sphere.height = 0.84
	mesh.mesh = sphere
	mesh.material_override = _mat(Color(0.97, 0.97, 0.91), 0.32)
	ball.add_child(mesh)
	# Dark curved seam rings make the ball read more clearly as a football.
	for angle in [0.0, PI / 2.0]:
		var seam := MeshInstance3D.new()
		var seam_mesh := TorusMesh.new()
		seam_mesh.inner_radius = 0.405
		seam_mesh.outer_radius = 0.416
		seam.mesh = seam_mesh
		seam.rotation = Vector3(PI / 2.0, angle, 0)
		seam.material_override = _mat(Color(0.055, 0.065, 0.075), 0.5)
		ball.add_child(seam)
	var collision := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.42
	collision.shape = shape
	ball.add_child(collision)
func _build_camera() -> void:
	camera = Camera3D.new()
	camera.position = Vector3(43.0, 25.0, 0.0)
	camera.fov = 50.0
	camera.current = true
	add_child(camera)
	camera.look_at(Vector3.ZERO, Vector3.UP)

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := PanelContainer.new()
	panel.position = Vector2(18, 18)
	panel.custom_minimum_size = Vector2(280, 58)
	layer.add_child(panel)
	hud_label = Label.new()
	hud_label.text = "AZUL 0  x  0 VERMELHO"
	hud_label.add_theme_font_size_override("font_size", 21)
	panel.add_child(hud_label)
	var hint := Label.new()
	hint.text = "Setas ou controles na tela • CHUTE perto da bola"
	hint.position = Vector2(18, 82)
	hint.add_theme_font_size_override("font_size", 15)
	layer.add_child(hint)
	_make_control(layer, "▲", Vector2(100, -170), "up")
	_make_control(layer, "▼", Vector2(100, -65), "down")
	_make_control(layer, "◀", Vector2(35, -115), "left")
	_make_control(layer, "▶", Vector2(165, -115), "right")
	var shoot := Button.new()
	shoot.text = "CHUTE"
	shoot.position = Vector2(-175, -125)
	shoot.size = Vector2(145, 85)
	shoot.anchor_left = 1.0
	shoot.anchor_right = 1.0
	shoot.anchor_top = 1.0
	shoot.anchor_bottom = 1.0
	shoot.add_theme_font_size_override("font_size", 23)
	shoot.pressed.connect(func(): shoot_requested = true)
	layer.add_child(shoot)

func _make_control(layer: CanvasLayer, caption: String, offset: Vector2, key: String) -> void:
	var button := Button.new()
	button.text = caption
	button.size = Vector2(62, 62)
	button.anchor_left = 0.0
	button.anchor_right = 0.0
	button.anchor_top = 1.0
	button.anchor_bottom = 1.0
	button.position = Vector2(28, -28) + offset
	button.add_theme_font_size_override("font_size", 25)
	button.button_down.connect(func(): held[key] = true)
	button.button_up.connect(func(): held[key] = false)
	layer.add_child(button)

func _move_player(delta: float) -> void:
	var direction := Vector2.ZERO
	direction.x = float(held["right"]) - float(held["left"])
	direction.y = float(held["down"]) - float(held["up"])
	if direction.length() < 0.1:
		direction = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	direction = direction.normalized()
	player.velocity.x = direction.x * PLAYER_SPEED
	player.velocity.z = direction.y * PLAYER_SPEED
	player.velocity.y -= 24.0 * delta
	player.move_and_slide()
	player.position.x = clampf(player.position.x, -FIELD_X * 0.5 + 0.8, FIELD_X * 0.5 - 0.8)
	player.position.z = clampf(player.position.z, -FIELD_Z * 0.5 + 0.8, FIELD_Z * 0.5 - 0.8)
	if direction.length() > 0.1:
		player.rotation.y = atan2(direction.x, direction.y)

func _move_opponents(delta: float) -> void:
	for rival in opponents:
		var target := ball.global_position
		var direction := Vector3(target.x - rival.global_position.x, 0, target.z - rival.global_position.z)
		if direction.length() > 1.2:
			direction = direction.normalized()
			rival.velocity.x = direction.x * AI_SPEED
			rival.velocity.z = direction.z * AI_SPEED
			rival.rotation.y = atan2(direction.x, direction.z)
		else:
			rival.velocity.x = move_toward(rival.velocity.x, 0.0, AI_SPEED * delta)
			rival.velocity.z = move_toward(rival.velocity.z, 0.0, AI_SPEED * delta)
		rival.velocity.y -= 24.0 * delta
		rival.move_and_slide()
		rival.position.x = clampf(rival.position.x, -FIELD_X * 0.5 + 0.8, FIELD_X * 0.5 - 0.8)
		rival.position.z = clampf(rival.position.z, -FIELD_Z * 0.5 + 0.8, FIELD_Z * 0.5 - 0.8)

func _shoot_ball() -> void:
	var distance := player.global_position.distance_to(ball.global_position)
	if distance > 3.2:
		_set_message("Chegue mais perto da bola!")
		return
	var forward := Vector3(sin(player.rotation.y), 0.12, cos(player.rotation.y))
	ball.apply_central_impulse(forward.normalized() * BALL_PUSH + Vector3.UP * BALL_LIFT)
	_set_message("CHUTE!")

func _on_goal_entered(body: Node3D, z_side: float) -> void:
	if body != ball or kickoff_timer > 0.0:
		return
	if z_side < 0.0:
		score[0] += 1
		_set_message("GOL DO AZUL!")
	else:
		score[1] += 1
		_set_message("GOL DO VERMELHO!")
	_update_hud()
	kickoff_timer = 1.2
	_reset_ball()

func _reset_ball() -> void:
	if not is_instance_valid(ball):
		return
	ball.freeze = true
	ball.linear_velocity = Vector3.ZERO
	ball.angular_velocity = Vector3.ZERO
	ball.global_position = Vector3(0, 0.65, 6.5)
	ball.freeze = false

func _set_message(value: String) -> void:
	hud_label.text = value
	message_time = 1.8

func _update_hud() -> void:
	hud_label.text = "AZUL " + str(score[0]) + "  x  " + str(score[1]) + " VERMELHO"
