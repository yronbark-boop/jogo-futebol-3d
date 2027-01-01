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
	if is_instance_valid(camera) and is_instance_valid(player):
		camera.position = camera.position.lerp(player.position + Vector3(0, 14, 17), delta * 3.5)
		camera.look_at(player.position + Vector3(0, 0.5, -3), Vector3.UP)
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
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 4.0
	torus.outer_radius = 4.08
	ring.mesh = torus
	ring.position = Vector3(0, 0.03, 0)
	ring.material_override = _mat(white)
	add_child(ring)


func _build_stadium() -> void:
	# Multi-tier stands, roof structure and floodlights around the pitch.
	var dark := Color(0.035, 0.055, 0.085)
	var concrete := Color(0.12, 0.16, 0.2)
	var seat_colors := [Color(0.82, 0.12, 0.09), Color(0.92, 0.92, 0.86), Color(0.08, 0.22, 0.48)]
	_box(self, Vector3(34, 0.5, 48), Vector3(0, -0.55, 0), dark)
	for side in [-1.0, 1.0]:
		for tier in range(5):
			var width := 3.0 + tier * 0.45
			var y := 0.45 + tier * 0.72
			var x := side * (FIELD_X * 0.5 + 1.8 + tier * 0.42)
			_box(self, Vector3(width, 0.48, FIELD_Z + 8.0 + tier * 1.8), Vector3(x, y, 0), concrete)
			for row in range(2):
				for seat in range(32):
					var z := -FIELD_Z * 0.5 - 3.0 + seat * (FIELD_Z + 6.0) / 31.0
					var color: Color = seat_colors[(seat + tier * 7 + row * 3) % seat_colors.size()]
					_box(self, Vector3(0.34, 0.32, 0.42), Vector3(x - side * 0.35, y + 0.36 + row * 0.18, z), color)
		_box(self, Vector3(0.22, 5.0, FIELD_Z + 12.0), Vector3(side * 16.2, 3.0, 0), dark)
		_box(self, Vector3(5.0, 0.22, FIELD_Z + 14.0), Vector3(side * 14.0, 5.5, 0), Color(0.07, 0.1, 0.14))
	for end in [-1.0, 1.0]:
		for tier in range(4):
			var z := end * (FIELD_Z * 0.5 + 2.0 + tier * 0.55)
			var y := 0.45 + tier * 0.72
			_box(self, Vector3(FIELD_X + 8.0 + tier * 1.8, 0.48, 3.0), Vector3(0, y, z), concrete)
			for seat in range(22):
				var x := -FIELD_X * 0.5 - 3.0 + seat * (FIELD_X + 6.0) / 21.0
				_box(self, Vector3(0.42, 0.32, 0.34), Vector3(x, y + 0.36, z - end * 0.35), seat_colors[(seat + tier) % seat_colors.size()])
	for side in [-1.0, 1.0]:
		for end in [-1.0, 1.0]:
			var tower_pos := Vector3(side * 17.5, 10.0, end * 21.5)
			_box(self, Vector3(0.45, 20.0, 0.45), tower_pos, Color(0.16, 0.19, 0.22))
			var lamp := _box(self, Vector3(2.2, 0.7, 0.35), tower_pos + Vector3(-side * 0.5, 9.6, -end * 0.5), Color(0.9, 0.95, 1.0))
			var light := SpotLight3D.new()
			light.position = tower_pos + Vector3(-side * 0.5, 9.2, -end * 0.5)
			light.rotation_degrees = Vector3(-65, side * -25, 0)
			light.light_color = Color(0.78, 0.86, 1.0)
			light.light_energy = 2.2
			light.spot_range = 42.0
			light.spot_angle = 48.0
			add_child(light)
	var ad_colors := [Color(0.02, 0.32, 0.42), Color(0.82, 0.16, 0.06), Color(0.88, 0.72, 0.12)]
	for i in range(12):
		var x := -FIELD_X * 0.5 + i * FIELD_X / 11.0
		_box(self, Vector3(1.8, 0.65, 0.12), Vector3(x, 0.45, -FIELD_Z * 0.5 - 0.45), ad_colors[i % ad_colors.size()])
		_box(self, Vector3(1.8, 0.65, 0.12), Vector3(x, 0.45, FIELD_Z * 0.5 + 0.45), ad_colors[(i + 1) % ad_colors.size()])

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
	var torso := MeshInstance3D.new()
	var torso_mesh := CapsuleMesh.new()
	torso_mesh.radius = 0.43
	torso_mesh.height = 1.35
	torso.mesh = torso_mesh
	torso.position = Vector3(0, 1.25, 0)
	torso.material_override = _mat(shirt)
	parent.add_child(torso)
	var head := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.27
	head.mesh = head_mesh
	head.position = Vector3(0, 2.12, 0)
	head.material_override = _mat(skin)
	parent.add_child(head)
	for side_sign in [-1.0, 1.0]:
		var arm := MeshInstance3D.new()
		var arm_mesh := CapsuleMesh.new()
		arm_mesh.radius = 0.13
		arm_mesh.height = 0.85
		arm.mesh = arm_mesh
		arm.position = Vector3(side_sign * 0.48, 1.3, 0)
		arm.rotation.z = side_sign * -0.18
		arm.material_override = _mat(shirt)
		parent.add_child(arm)
		var leg := MeshInstance3D.new()
		var leg_mesh := CapsuleMesh.new()
		leg_mesh.radius = 0.16
		leg_mesh.height = 0.85
		leg.mesh = leg_mesh
		leg.position = Vector3(side_sign * 0.2, 0.48, 0)
		leg.material_override = _mat(shorts)
		parent.add_child(leg)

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
	mesh.mesh = sphere
	mesh.material_override = _mat(Color(0.96, 0.97, 0.9), 0.35)
	ball.add_child(mesh)
	var collision := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.42
	collision.shape = shape
	ball.add_child(collision)

func _build_camera() -> void:
	camera = Camera3D.new()
	camera.position = Vector3(0, 14, 23)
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
