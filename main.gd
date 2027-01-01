extends Node3D

const FIELD_X := 24.0
const FIELD_Z := 38.0
const PLAYER_SPEED := 8.0
const BALL_PUSH := 8.5

var player: CharacterBody3D
var ball: RigidBody3D
var camera: Camera3D
var hud_label: Label
var held := {"up": false, "down": false, "left": false, "right": false}
var shoot_requested := false
var score := 0
var message_time := 0.0

func _ready() -> void:
	_build_world()
	_build_field()
	_build_goals()
	_build_player()
	_build_ball()
	_build_camera()
	_build_ui()
	_update_hud()

func _physics_process(delta: float) -> void:
	var direction := Vector2.ZERO
	direction.x = float(held["right"]) - float(held["left"])
	direction.y = float(held["down"]) - float(held["up"])
	if direction.length() < 0.1:
		direction = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	direction = direction.normalized()
	player.velocity.x = direction.x * PLAYER_SPEED
	player.velocity.z = direction.y * PLAYER_SPEED
	player.velocity.y -= 22.0 * delta
	player.move_and_slide()
	player.position.x = clampf(player.position.x, -FIELD_X * 0.5 + 1.0, FIELD_X * 0.5 - 1.0)
	player.position.z = clampf(player.position.z, -FIELD_Z * 0.5 + 1.0, FIELD_Z * 0.5 - 1.0)
	if direction.length() > 0.1:
		player.rotation.y = atan2(direction.x, direction.y)
	if shoot_requested:
		_shoot_ball()
		shoot_requested = false
	if message_time > 0.0:
		message_time -= delta
		if message_time <= 0.0:
			_update_hud()
	camera.position = camera.position.lerp(player.position + Vector3(0, 13, 15), delta * 4.0)
	camera.look_at(player.position + Vector3(0, 0.5, -3), Vector3.UP)
	if ball.position.y < -3.0:
		_reset_ball()

func _build_world() -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.035, 0.07, 0.11)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.86, 1.0)
	env.ambient_light_energy = 0.8
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -25, 0)
	sun.light_energy = 1.4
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

func _build_field() -> void:
	_box(self, Vector3(FIELD_X, 0.3, FIELD_Z), Vector3(0, -0.2, 0), Color(0.08, 0.39, 0.17))
	for i in range(8):
		var stripe_color := Color(0.1, 0.43, 0.19) if i % 2 == 0 else Color(0.08, 0.37, 0.15)
		_box(self, Vector3(FIELD_X, 0.015, FIELD_Z / 8.0), Vector3(0, -0.035, -FIELD_Z / 2.0 + FIELD_Z / 16.0 + i * FIELD_Z / 8.0), stripe_color)
	var white := Color(0.92, 0.95, 0.88)
	_box(self, Vector3(FIELD_X, 0.025, 0.12), Vector3(0, 0.0, 0), white)
	_box(self, Vector3(0.12, 0.025, FIELD_Z), Vector3(-FIELD_X / 2.0, 0.0, 0), white)
	_box(self, Vector3(0.12, 0.025, FIELD_Z), Vector3(FIELD_X / 2.0, 0.0, 0), white)
	_box(self, Vector3(FIELD_X, 0.025, 0.12), Vector3(0, 0.0, -FIELD_Z / 2.0), white)
	_box(self, Vector3(FIELD_X, 0.025, 0.12), Vector3(0, 0.0, FIELD_Z / 2.0), white)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 4.0
	torus.outer_radius = 4.08
	ring.mesh = torus
	ring.position = Vector3(0, 0.03, 0)
	ring.material_override = _mat(white)
	add_child(ring)

func _build_goals() -> void:
	for z_side: float in [-1.0, 1.0]:
		var z := z_side * (FIELD_Z / 2.0 + 0.9)
		var goal_color := Color(0.95, 0.95, 0.9)
		_box(self, Vector3(0.18, 2.5, 0.18), Vector3(-3.2, 1.25, z), goal_color)
		_box(self, Vector3(0.18, 2.5, 0.18), Vector3(3.2, 1.25, z), goal_color)
		_box(self, Vector3(6.4, 0.18, 0.18), Vector3(0, 2.5, z), goal_color)
		_box(self, Vector3(6.4, 2.5, 0.06), Vector3(0, 1.25, z + z_side * 0.8), Color(0.7, 0.82, 0.85, 0.35))

func _build_player() -> void:
	player = CharacterBody3D.new()
	player.position = Vector3(0, 1.0, 8)
	add_child(player)
	var body := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.48
	capsule.height = 1.8
	body.mesh = capsule
	body.material_override = _mat(Color(0.08, 0.32, 0.95))
	player.add_child(body)
	var head := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.28
	head.mesh = sphere
	head.position = Vector3(0, 0.95, 0)
	head.material_override = _mat(Color(0.85, 0.67, 0.5))
	player.add_child(head)
	var collision := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.48
	shape.height = 1.8
	collision.shape = shape
	player.add_child(collision)

func _build_ball() -> void:
	ball = RigidBody3D.new()
	ball.position = Vector3(0, 0.65, 5.8)
	ball.mass = 0.45
	ball.linear_damp = 0.8
	ball.angular_damp = 0.6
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
	panel.custom_minimum_size = Vector2(260, 60)
	layer.add_child(panel)
	hud_label = Label.new()
	hud_label.text = "FUTEBOL 3D  |  GOLS: 0"
	hud_label.add_theme_font_size_override("font_size", 22)
	panel.add_child(hud_label)
	var hint := Label.new()
	hint.text = "Arraste pelos botões para correr • CHUTE para finalizar"
	hint.position = Vector2(18, 82)
	hint.add_theme_font_size_override("font_size", 16)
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

func _shoot_ball() -> void:
	var distance := player.global_position.distance_to(ball.global_position)
	if distance > 3.0:
		_set_message("Chegue mais perto da bola para chutar!")
		return
	var forward := Vector3(sin(player.rotation.y), 0.12, cos(player.rotation.y))
	ball.apply_central_impulse(forward.normalized() * BALL_PUSH + Vector3.UP * 2.0)
	_set_message("CHUTE!")

func _set_message(value: String) -> void:
	hud_label.text = value
	message_time = 1.8

func _update_hud() -> void:
	hud_label.text = "FUTEBOL 3D  |  GOLS: " + str(score)

func _reset_ball() -> void:
	ball.linear_velocity = Vector3.ZERO
	ball.angular_velocity = Vector3.ZERO
	ball.position = Vector3(0, 0.65, 5.8)
