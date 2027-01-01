extends Node3D

const FIELD_X := 72.0
const FIELD_Z := 110.0
const WALK_SPEED := 5.2
const RUN_SPEED := 9.0
const SPRINT_SPEED := 12.0
const BALL_PUSH := 11.0
const BALL_PASS_PUSH := 7.5
const BALL_LIFT := 2.4
const BALL_RADIUS := 0.22

class VirtualJoystick extends Control:
	signal vector_changed(value: Vector2)
	var value := Vector2.ZERO
	var active := false
	var active_touch_index := -1
	var mouse_active := false
	var knob_position := Vector2.ZERO
	var radius := 68.0

	func _ready() -> void:
		custom_minimum_size = Vector2(176, 176)
		mouse_filter = Control.MOUSE_FILTER_STOP
		knob_position = size * 0.5
		queue_redraw()

	func _event_local_position(point: Vector2) -> Vector2:
		return get_global_transform_with_canvas().affine_inverse() * point

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed and not active:
				active = true
				active_touch_index = event.index
				_update_stick(_event_local_position(event.position))
			elif not event.pressed and active and event.index == active_touch_index:
				_reset_stick()
		elif event is InputEventScreenDrag and active and event.index == active_touch_index:
			_update_stick(_event_local_position(event.position))
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			mouse_active = event.pressed
			if mouse_active:
				active = true
				_update_stick(get_local_mouse_position())
			else:
				_reset_stick()
		elif event is InputEventMouseMotion and mouse_active:
			_update_stick(get_local_mouse_position())

	func _reset_stick() -> void:
		active = false
		active_touch_index = -1
		mouse_active = false
		value = Vector2.ZERO
		knob_position = size * 0.5
		vector_changed.emit(value)
		queue_redraw()

	func _update_stick(point: Vector2) -> void:
		var offset := point - size * 0.5
		if offset.length() > radius:
			offset = offset.normalized() * radius
		if offset.length() < 2.5:
			offset = Vector2.ZERO
		knob_position = size * 0.5 + offset
		value = (offset / radius).limit_length(1.0)
		vector_changed.emit(value)
		queue_redraw()

	func _draw() -> void:
		var center := size * 0.5
		draw_circle(center, radius + 7.0, Color(0.04, 0.06, 0.09, 0.55))
		draw_arc(center, radius, 0.0, TAU, 64, Color(0.9, 0.94, 1.0, 0.85), 3.0, true)
		draw_circle(knob_position, 31.0, Color(0.78, 0.84, 0.93, 0.92))
		draw_arc(knob_position, 31.0, 0.0, TAU, 48, Color(1, 1, 1, 0.95), 2.0, true)

var player: CharacterBody3D
var player_left_leg: Node3D
var player_right_leg: Node3D
var player_left_arm: Node3D
var player_right_arm: Node3D
var player_left_shin: Node3D
var player_right_shin: Node3D
var player_torso: MeshInstance3D
var player_head: MeshInstance3D
var animation_clock := 0.0
var gait_phase := 0.0
var previous_horizontal_velocity := Vector3.ZERO
var smoothed_move_direction := Vector3(0, 0, -1)
var body_lean := 0.0
var lateral_lean := 0.0
var dribble_phase_gate := false
var sprint_pressed := false
var sprint_level := 1
var camera_mode := 1
var camera_buttons: Array[Button] = []
var extra_players: Array[Node3D] = []
var extra_player_count := 0
var kick_drag_start := Vector2.ZERO
var kick_drag_active := false
var kick_drag_vector := Vector2.ZERO
var shot_power := 1.0
var dribble_cooldown := 0.0
var ball: RigidBody3D
var camera: Camera3D
var hud_label: Label
var held := {"up": false, "down": false, "left": false, "right": false}
var shoot_requested := false
var pass_requested := false
var joystick_input := Vector2.ZERO
var score := [0, 0]
var message_time := 0.0
var kickoff_timer := 0.0
var player_direction := Vector3(0, 0, -1)

func _ready() -> void:
	_build_world()
	_build_field()
	_build_stadium()
	_build_goals()
	_build_player()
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
	_move_extra_players(delta)
	if dribble_cooldown > 0.0:
		dribble_cooldown -= delta
	if shoot_requested:
		_shoot_ball()
		shoot_requested = false
	if pass_requested:
		_pass_ball()
		pass_requested = false
	if message_time > 0.0:
		message_time -= delta
		if message_time <= 0.0:
			_update_hud()
	if is_instance_valid(camera) and is_instance_valid(player) and is_instance_valid(ball):
		# Elevated sideline broadcast camera: eFootball-like lateral view.
		var focus_z := lerpf(player.global_position.z, ball.global_position.z, 0.42)
		var focus := Vector3(0.0, 1.0, focus_z)
		var camera_position := Vector3(54.0, 27.0, focus_z + 4.0)
		var safe_camera_mode: int = clampi(camera_mode, 0, 2)
		var distance_scale: float = [0.72, 1.0, 1.42][safe_camera_mode]
		var desired: Vector3 = focus + (camera_position - focus) * distance_scale
		camera.global_position = camera.global_position.lerp(desired, minf(delta * 4.2, 1.0))
		camera.fov = [40.0, 46.0, 54.0][camera_mode]
		camera.look_at(focus, Vector3.UP)
	if ball.position.y < -4.0:
		_reset_ball()

func _build_world() -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.025, 0.055, 0.11)
	sky_material.sky_horizon_color = Color(0.20, 0.29, 0.38)
	sky_material.ground_bottom_color = Color(0.025, 0.035, 0.045)
	sky_material.ground_horizon_color = Color(0.13, 0.17, 0.20)
	sky_material.sun_angle_max = 18.0
	sky.sky_material = sky_material
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.72
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.12
	env.tonemap_white = 5.0
	env.glow_enabled = true
	env.glow_intensity = 0.32
	env.glow_strength = 0.65
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -32, 0)
	sun.light_color = Color(0.88, 0.92, 1.0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 140.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.shadow_bias = 0.035
	sun.shadow_normal_bias = 1.8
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
	# Full-size professional pitch: 105 m long x 68 m wide.
	_solid_box(self, Vector3(FIELD_X, 0.35, FIELD_Z), Vector3(0, -0.2, 0), Color(0.055, 0.31, 0.12))
	for i in range(10):
		var stripe_color := Color(0.10, 0.39, 0.15) if i % 2 == 0 else Color(0.075, 0.34, 0.13)
		_box(self, Vector3(FIELD_X - 0.08, 0.012, FIELD_Z / 10.0), Vector3(0, -0.018, -FIELD_Z / 2.0 + FIELD_Z / 20.0 + i * FIELD_Z / 10.0), stripe_color)
	var white := Color(0.96, 0.97, 0.92)
	# Touchlines and goal lines.
	# Strong, raised halfway line for clear visibility.
	_box(self, Vector3(FIELD_X, 0.055, 0.20), Vector3(0, 0.055, 0), white)
	_box(self, Vector3(0.12, 0.035, FIELD_Z), Vector3(-FIELD_X / 2.0, 0.0, 0), white)
	_box(self, Vector3(0.12, 0.035, FIELD_Z), Vector3(FIELD_X / 2.0, 0.0, 0), white)
	_box(self, Vector3(FIELD_X, 0.035, 0.12), Vector3(0, 0.0, -FIELD_Z / 2.0), white)
	_box(self, Vector3(FIELD_X, 0.035, 0.12), Vector3(0, 0.0, FIELD_Z / 2.0), white)
	# Penalty areas: 40.32 m wide and 16.5 m deep; goal areas: 18.32 x 5.5 m.
	for end in [-1.0, 1.0]:
		var goal_z: float = end * FIELD_Z * 0.5
		var penalty_inner_z: float = goal_z - end * 16.5
		var goal_inner_z: float = goal_z - end * 5.5
		_box(self, Vector3(40.32, 0.035, 0.12), Vector3(0, 0.015, penalty_inner_z), white)
		_box(self, Vector3(0.12, 0.035, 16.5), Vector3(-20.16, 0.015, goal_z - end * 8.25), white)
		_box(self, Vector3(0.12, 0.035, 16.5), Vector3(20.16, 0.015, goal_z - end * 8.25), white)
		_box(self, Vector3(18.32, 0.035, 0.12), Vector3(0, 0.02, goal_inner_z), white)
		_box(self, Vector3(0.12, 0.035, 5.5), Vector3(-9.16, 0.02, goal_z - end * 2.75), white)
		_box(self, Vector3(0.12, 0.035, 5.5), Vector3(9.16, 0.02, goal_z - end * 2.75), white)
		var penalty_spot := MeshInstance3D.new()
		var penalty_mesh := CylinderMesh.new()
		penalty_mesh.top_radius = 0.13
		penalty_mesh.bottom_radius = 0.13
		penalty_mesh.height = 0.025
		penalty_spot.mesh = penalty_mesh
		penalty_spot.position = Vector3(0, 0.03, goal_z - end * 11.0)
		penalty_spot.material_override = _mat(white)
		add_child(penalty_spot)
	var spot := MeshInstance3D.new()
	var spot_mesh := CylinderMesh.new()
	spot_mesh.top_radius = 0.14
	spot_mesh.bottom_radius = 0.14
	spot_mesh.height = 0.025
	spot.mesh = spot_mesh
	spot.position = Vector3(0, 0.03, 0)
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
	grass_material.roughness = 0.96
	grass.material_override = grass_material
	add_child(grass)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 9.05
	torus.outer_radius = 9.17
	ring.mesh = torus
	ring.position = Vector3(0, 0.065, 0)
	# TorusMesh is already horizontal in the XZ plane.
	ring.material_override = _mat(white)
	add_child(ring)


func _make_grass_texture() -> Texture2D:
	# A generated high-resolution grass texture keeps the APK self-contained.
	var image := Image.create(512, 1024, false, Image.FORMAT_RGBA8)
	for y in range(1024):
		for x in range(512):
			var stripe := 1.0 if int(y / 256) % 2 == 0 else 0.88
			var grain := float((x * 17 + y * 31 + (x * y) % 19) % 37) / 37.0
			var blade := float((x * 13 + y * 7) % 11) / 11.0
			var green := (0.27 + grain * 0.12 + blade * 0.035) * stripe
			image.set_pixel(x, y, Color(0.025 + grain * 0.022, green, 0.055 + grain * 0.035, 1.0))
	return ImageTexture.create_from_image(image)

func _build_stadium() -> void:
	# Larger enclosed professional-style bowl scaled around the 105 x 68 m pitch.
	var dark := Color(0.018, 0.028, 0.045)
	var concrete := Color(0.105, 0.135, 0.17)
	var upper := Color(0.075, 0.105, 0.14)
	_box(self, Vector3(FIELD_X + 30.0, 0.7, FIELD_Z + 34.0), Vector3(0, -0.65, 0), dark)
	# Five continuous seating tiers along both touchlines.
	for side in [-1.0, 1.0]:
		for tier in range(5):
			var x: float = side * (FIELD_X * 0.5 + 5.0 + float(tier) * 4.4)
			var y := 1.0 + float(tier) * 1.45
			_box(self, Vector3(5.2, 0.85, FIELD_Z + 18.0 + float(tier) * 5.0), Vector3(x, y, 0), concrete if tier < 3 else upper)
		# Tall rear wall and roof canopy over each long stand.
		_box(self, Vector3(0.8, 13.0, FIELD_Z + 42.0), Vector3(side * 59.0, 7.0, 0), dark)
		_box(self, Vector3(15.0, 1.4, FIELD_Z + 48.0), Vector3(side * 52.0, 14.0, 0), upper)
	# Curved-end stands close the bowl behind both goals.
	for end in [-1.0, 1.0]:
		for tier in range(5):
			var z: float = end * (FIELD_Z * 0.5 + 5.0 + float(tier) * 4.4)
			var y := 1.0 + float(tier) * 1.45
			_box(self, Vector3(FIELD_X + 18.0 + float(tier) * 5.0, 0.85, 5.2), Vector3(0, y, z), concrete if tier < 3 else upper)
		_box(self, Vector3(FIELD_X + 48.0, 13.0, 0.8), Vector3(0, 7.0, end * 82.0), dark)
		_box(self, Vector3(FIELD_X + 54.0, 1.4, 15.0), Vector3(0, 14.0, end * 75.0), upper)
	# Four high floodlight pylons and visible lamp banks.
	for side in [-1.0, 1.0]:
		for end in [-1.0, 1.0]:
			var tower_pos := Vector3(side * 59.0, 18.0, end * 73.0)
			_box(self, Vector3(0.8, 36.0, 0.8), tower_pos, Color(0.13, 0.16, 0.19))
			_box(self, Vector3(7.0, 1.0, 1.0), tower_pos + Vector3(-side * 1.5, 17.5, -end * 1.5), Color(0.88, 0.93, 1.0))
			var light := SpotLight3D.new()
			light.position = tower_pos + Vector3(-side * 1.5, 16.5, -end * 1.5)
			light.rotation_degrees = Vector3(-65, side * -25, 0)
			light.light_color = Color(0.82, 0.89, 1.0)
			light.light_energy = 2.0
			light.spot_range = 95.0
			light.spot_angle = 48.0
			add_child(light)
	var ad_colors := [Color(0.02, 0.32, 0.42), Color(0.82, 0.16, 0.06), Color(0.88, 0.72, 0.12)]
	for i in range(24):
		var x := -FIELD_X * 0.5 + i * FIELD_X / 23.0
		_box(self, Vector3(2.8, 0.85, 0.18), Vector3(x, 0.5, -FIELD_Z * 0.5 - 4.8), ad_colors[i % ad_colors.size()])
		_box(self, Vector3(2.8, 0.85, 0.18), Vector3(x, 0.5, FIELD_Z * 0.5 + 4.8), ad_colors[(i + 1) % ad_colors.size()])
	# Bright continuous LED ribbons and structural ribs give the bowl depth.
	for side in [-1.0, 1.0]:
		for tier in range(4):
			var fascia_x: float = side * (FIELD_X * 0.5 + 3.2 + float(tier) * 4.4)
			_box(self, Vector3(0.22, 0.24, FIELD_Z + 18.0 + float(tier) * 5.0), Vector3(fascia_x, 1.72 + float(tier) * 1.45, 0), Color(0.025, 0.38, 0.52))
			for rib in range(9):
				var rib_z := -FIELD_Z * 0.5 + float(rib) * FIELD_Z / 8.0
				_box(self, Vector3(0.28, 0.5, 0.42), Vector3(fascia_x, 2.15 + float(tier) * 1.45, rib_z), Color(0.42, 0.48, 0.55))
	for end in [-1.0, 1.0]:
		for tier in range(4):
			var fascia_z: float = end * (FIELD_Z * 0.5 + 3.2 + float(tier) * 4.4)
			_box(self, Vector3(FIELD_X + 18.0 + float(tier) * 5.0, 0.24, 0.22), Vector3(0, 1.72 + float(tier) * 1.45, fascia_z), Color(0.025, 0.38, 0.52))
	# Roof beams and corner pylons make the upper structure read as one venue.
	for side in [-1.0, 1.0]:
		for end in [-1.0, 1.0]:
			_box(self, Vector3(1.0, 18.0, 1.0), Vector3(side * 61.0, 8.0, end * 83.0), Color(0.13, 0.17, 0.22))
			_box(self, Vector3(18.0, 0.55, 1.0), Vector3(side * 51.0, 15.0, end * 82.0), Color(0.23, 0.28, 0.34))
	_build_crowd()

func _build_goals() -> void:
	for z_side: float in [-1.0, 1.0]:
		var z := z_side * (FIELD_Z / 2.0 + 1.0)
		var goal_color := Color(0.97, 0.97, 0.93)
		_box(self, Vector3(0.12, 2.44, 0.12), Vector3(-3.66, 1.22, z), goal_color)
		_box(self, Vector3(0.12, 2.44, 0.12), Vector3(3.66, 1.22, z), goal_color)
		_box(self, Vector3(7.32, 0.12, 0.12), Vector3(0, 2.44, z), goal_color)
		_box(self, Vector3(7.32, 2.44, 0.06), Vector3(0, 1.22, z + z_side * 1.0), Color(0.7, 0.82, 0.85, 0.22))
		for net_x in range(1, 15):
			_box(self, Vector3(0.025, 2.4, 0.025), Vector3(-3.6 + net_x * 0.48, 1.22, z + z_side * 0.98), Color(0.78, 0.86, 0.88, 0.55))
		for net_y in range(1, 6):
			_box(self, Vector3(7.2, 0.025, 0.025), Vector3(0, net_y * 0.4, z + z_side * 0.98), Color(0.78, 0.86, 0.88, 0.55))
		var goal_area := Area3D.new()
		goal_area.position = Vector3(0, 1.1, z_side * (FIELD_Z / 2.0 + 0.75))
		var goal_shape := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(7.5, 2.3, 1.5)
		goal_shape.shape = shape
		goal_area.add_child(goal_shape)
		goal_area.body_entered.connect(_on_goal_entered.bind(z_side))
		add_child(goal_area)

func _make_human(parent: Node3D, shirt: Color, shorts: Color, skin: Color) -> void:
	# Keep the complete procedural model close to real footballer proportions.
	parent.scale = Vector3(0.82, 0.82, 0.82)
	# Layered footballer with kit details.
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
	if parent == player:
		player_torso = torso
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
		var arm_pivot := Node3D.new()
		arm_pivot.position = Vector3(side_sign * 0.43, 1.67, 0.0)
		parent.add_child(arm_pivot)
		var arm := MeshInstance3D.new()
		var arm_mesh := CapsuleMesh.new()
		arm_mesh.radius = 0.115
		arm_mesh.height = 0.72
		arm.mesh = arm_mesh
		arm.position = Vector3(side_sign * 0.16, -0.48, 0.01)
		arm.rotation.z = side_sign * -0.12
		arm.material_override = skin_mat
		arm_pivot.add_child(arm)
		if parent == player:
			if side_sign < 0.0:
				player_left_arm = arm_pivot
			else:
				player_right_arm = arm_pivot
		var hand := MeshInstance3D.new()
		var hand_mesh := SphereMesh.new()
		hand_mesh.radius = 0.13
		hand.mesh = hand_mesh
		hand.position = Vector3(side_sign * 0.16, -0.86, 0.02)
		hand.material_override = skin_mat
		arm_pivot.add_child(hand)
			var leg_pivot := Node3D.new()
		leg_pivot.position = Vector3(side_sign * 0.2, 0.88, 0.0)
		parent.add_child(leg_pivot)
		var leg := MeshInstance3D.new()
		var leg_mesh := CapsuleMesh.new()
		leg_mesh.radius = 0.19
		leg_mesh.height = 0.62
		leg.mesh = leg_mesh
		leg.position = Vector3(0.0, -0.20, 0.0)
		leg.material_override = shorts_mat
		leg_pivot.add_child(leg)
		var shin_pivot := Node3D.new()
		shin_pivot.position = Vector3(0.0, -0.46, 0.0)
		leg_pivot.add_child(shin_pivot)
		var sock := MeshInstance3D.new()
		var sock_mesh := CapsuleMesh.new()
		sock_mesh.radius = 0.135
		sock_mesh.height = 0.48
		sock.mesh = sock_mesh
		sock.position = Vector3(0.0, -0.19, 0.0)
		sock.material_override = white_mat
		shin_pivot.add_child(sock)
		var boot := MeshInstance3D.new()
		var boot_mesh := BoxMesh.new()
		boot_mesh.size = Vector3(0.29, 0.16, 0.48)
		boot.mesh = boot_mesh
		boot.position = Vector3(0.0, -0.42, 0.13)
		boot.material_override = dark_mat
		shin_pivot.add_child(boot)
		if parent == player:
			if side_sign < 0.0:
				player_left_leg = leg_pivot
				player_left_shin = shin_pivot
			else:
				player_right_leg = leg_pivot
				player_right_shin = shin_pivot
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
	if parent == player:
		player_head = head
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
	number.text = "9"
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
		for tier in range(3):
			for seat in range(52):
				var z: float = -FIELD_Z * 0.5 - 5.0 + float(seat) * (FIELD_Z + 10.0) / 51.0
				positions.append(Vector3(side * (FIELD_X * 0.5 + 2.6 + tier * 4.4), 1.25 + tier * 1.45, z))
				colors.append(palette[randi() % palette.size()])
	for end in [-1.0, 1.0]:
		for tier in range(2):
			for seat in range(38):
				var x: float = -FIELD_X * 0.5 - 5.0 + float(seat) * (FIELD_X + 10.0) / 37.0
				positions.append(Vector3(x, 1.25 + tier * 1.45, end * (FIELD_Z * 0.5 + 2.6 + tier * 4.4)))
				colors.append(palette[randi() % palette.size()])
	var crowd := MultiMesh.new()
	crowd.transform_format = MultiMesh.TRANSFORM_3D
	crowd.use_colors = true
	crowd.mesh = crowd_mesh
	crowd.instance_count = positions.size()
	for i in range(positions.size()):
		var crowd_scale := Vector3(randf_range(0.82, 1.18), randf_range(0.86, 1.16), randf_range(0.82, 1.18))
		var crowd_rotation := Basis(Vector3.UP, randf_range(-0.16, 0.16)).scaled(crowd_scale)
		crowd.set_instance_transform(i, Transform3D(crowd_rotation, positions[i]))
		crowd.set_instance_color(i, colors[i])
	var crowd_instance := MultiMeshInstance3D.new()
	crowd_instance.multimesh = crowd
	add_child(crowd_instance)
func _build_player() -> void:
	player = CharacterBody3D.new()
	player.position = Vector3(0, 0.15, 28)
	add_child(player)
	_make_human(player, Color(0.94, 0.95, 0.92), Color(0.035, 0.045, 0.065), Color(0.75, 0.52, 0.36))
	var collision := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.42
	shape.height = 2.5
	collision.shape = shape
	collision.position.y = 1.0
	player.add_child(collision)

func _build_ball() -> void:
	ball = RigidBody3D.new()
	ball.position = Vector3(0, BALL_RADIUS + 0.03, 27.2)
	ball.mass = 0.43
	ball.linear_damp = 0.12
	ball.angular_damp = 0.18
	ball.gravity_scale = 1.0
	ball.physics_material_override = PhysicsMaterial.new()
	ball.physics_material_override.bounce = 0.48
	ball.physics_material_override.friction = 0.72
	ball.continuous_cd = true
	add_child(ball)
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = BALL_RADIUS
	sphere.height = BALL_RADIUS * 2.0
	mesh.mesh = sphere
	mesh.material_override = _mat(Color(0.97, 0.97, 0.91), 0.32)
	ball.add_child(mesh)
	# Dark curved seam rings make the ball read more clearly as a football.
	for angle in [0.0, PI / 2.0]:
		var seam := MeshInstance3D.new()
		var seam_mesh := TorusMesh.new()
		seam_mesh.inner_radius = 0.104
		seam_mesh.outer_radius = 0.109
		seam.mesh = seam_mesh
		seam.rotation = Vector3(PI / 2.0, angle, 0)
		seam.material_override = _mat(Color(0.055, 0.065, 0.075), 0.5)
		ball.add_child(seam)
	var collision := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = BALL_RADIUS
	collision.shape = shape
	ball.add_child(collision)
func _build_camera() -> void:
	camera = Camera3D.new()
	camera.position = Vector3(58.0, 29.0, 0.0)
	camera.fov = 44.0
	camera.current = true
	add_child(camera)
	camera.look_at(Vector3.ZERO, Vector3.UP)

func _make_round_button(text_value: String, diameter: float, font_size: int) -> Button:
	var b := Button.new()
	b.text = text_value
	b.custom_minimum_size = Vector2(diameter, diameter)
	b.size = Vector2(diameter, diameter)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.035, 0.055, 0.085, 0.88)
	normal.border_color = Color(0.88, 0.91, 0.96, 0.9)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(int(diameter * 0.5))
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.13, 0.35, 0.56, 0.96)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", normal)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", Color.WHITE)
	return b

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "CanvasLayer"
	add_child(layer)
	var panel := PanelContainer.new()
	panel.position = Vector2(18, 18)
	panel.custom_minimum_size = Vector2(300, 58)
	layer.add_child(panel)
	hud_label = Label.new()
	hud_label.text = "AZUL 0  x  0 VERMELHO"
	hud_label.add_theme_font_size_override("font_size", 22)
	panel.add_child(hud_label)
	var hint := Label.new()
	hint.text = "ANALÓGICO • PASSE • CHUTE • CORRER"
	hint.position = Vector2(20, 82)
	hint.add_theme_font_size_override("font_size", 15)
	layer.add_child(hint)
	var joystick := VirtualJoystick.new()
	joystick.anchor_left = 0.0
	joystick.anchor_right = 0.0
	joystick.anchor_top = 1.0
	joystick.anchor_bottom = 1.0
	joystick.position = Vector2(24, -210)
	joystick.size = Vector2(190, 190)
	joystick.radius = 72.0
	joystick.vector_changed.connect(func(value: Vector2): joystick_input = value)
	layer.add_child(joystick)
	var pass_button := _make_round_button("PASSE", 92.0, 17)
	pass_button.position = Vector2(-270, -122)
	pass_button.anchor_left = 1.0
	pass_button.anchor_right = 1.0
	pass_button.anchor_top = 1.0
	pass_button.anchor_bottom = 1.0
	pass_button.pressed.connect(func(): pass_requested = true)
	layer.add_child(pass_button)
	var shoot := _make_round_button("CHUTE", 112.0, 19)
	shoot.position = Vector2(-142, -132)
	shoot.anchor_left = 1.0
	shoot.anchor_right = 1.0
	shoot.anchor_top = 1.0
	shoot.anchor_bottom = 1.0
	shoot.button_up.connect(func(): shoot_requested = true)
	layer.add_child(shoot)
	var sprint := _make_round_button("CORRER", 86.0, 15)
	sprint.position = Vector2(-370, -112)
	sprint.anchor_left = 1.0
	sprint.anchor_right = 1.0
	sprint.anchor_top = 1.0
	sprint.anchor_bottom = 1.0
	sprint.button_down.connect(func(): sprint_pressed = true)
	sprint.button_up.connect(func(): sprint_pressed = false)
	layer.add_child(sprint)
	var speed_level_button := Button.new()
	speed_level_button.text = "VELOCIDADE 1"
	speed_level_button.position = Vector2(-390, -62)
	speed_level_button.size = Vector2(130, 38)
	speed_level_button.anchor_left = 1.0
	speed_level_button.anchor_right = 1.0
	speed_level_button.anchor_top = 1.0
	speed_level_button.anchor_bottom = 1.0
	speed_level_button.pressed.connect(func():
		sprint_level = 2 if sprint_level == 1 else 1
		speed_level_button.text = "VELOCIDADE " + str(sprint_level)
	)
	layer.add_child(speed_level_button)
	var cam_label := Label.new()
	cam_label.text = "CÂMERA"
	cam_label.position = Vector2(18, 118)
	cam_label.add_theme_font_size_override("font_size", 14)
	layer.add_child(cam_label)
	for i in range(3):
		var cam_button := Button.new()
		cam_button.text = ["PERTO", "MÉDIO", "LONGE"][i]
		cam_button.position = Vector2(18 + i * 92, 145)
		cam_button.size = Vector2(84, 42)
		cam_button.pressed.connect(_set_camera_mode.bind(i))
		layer.add_child(cam_button)
		camera_buttons.append(cam_button)
	_set_camera_mode(1)
	var team_label := Label.new()
	team_label.text = "JOGADORES EXTRAS: 0"
	team_label.position = Vector2(18, 198)
	team_label.name = "TeamCountLabel"
	layer.add_child(team_label)
	var add_team := Button.new()
	add_team.text = "+ JOGADORES"
	add_team.position = Vector2(18, 225)
	add_team.size = Vector2(145, 42)
	add_team.pressed.connect(_add_extra_players)
	layer.add_child(add_team)
	var remove_team := Button.new()
	remove_team.text = "- JOGADORES"
	remove_team.position = Vector2(170, 225)
	remove_team.size = Vector2(145, 42)
	remove_team.pressed.connect(_remove_extra_players)
	layer.add_child(remove_team)

func _set_camera_mode(mode: int) -> void:
	camera_mode = clampi(mode, 0, 2)
	for i in range(camera_buttons.size()):
		camera_buttons[i].modulate = Color(0.45, 0.82, 1.0) if i == camera_mode else Color.WHITE

func _add_extra_players() -> void:
	if extra_player_count >= 10:
		return
	extra_player_count += 1
	var p := Node3D.new()
	var is_blue := extra_player_count % 2 == 1
	p.position = Vector3(-12.0 if is_blue else 12.0, 0.15, 15.0 - extra_player_count * 2.5)
	add_child(p)
	_make_human(p, Color(0.15, 0.35, 0.92) if is_blue else Color(0.82, 0.12, 0.10), Color(0.045, 0.055, 0.075), Color(0.68, 0.46, 0.32))
	extra_players.append(p)
	_update_team_count()

func _remove_extra_players() -> void:
	if extra_players.is_empty():
		return
	var p: Node3D = extra_players.pop_back()
	p.queue_free()
	extra_player_count = extra_players.size()
	_update_team_count()

func _update_team_count() -> void:
	var label := get_node_or_null("CanvasLayer/TeamCountLabel")
	if label is Label:
		label.text = "JOGADORES EXTRAS: " + str(extra_player_count)

func _move_player(delta: float) -> void:
	var input_direction := joystick_input
	if input_direction.length() < 0.1:
		input_direction = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	input_direction = input_direction.limit_length(1.0)
	# Camera-relative input: screen-right follows negative Z and screen-up follows negative X.
	var direction := Vector3(input_direction.y, 0.0, -input_direction.x).limit_length(1.0)
	var input_strength := input_direction.length()
	var active_speed := WALK_SPEED
	if input_strength > 0.12:
		active_speed = lerpf(2.0, RUN_SPEED, smoothstep(0.12, 0.88, input_strength))
		if sprint_pressed:
			active_speed = RUN_SPEED if sprint_level == 1 else SPRINT_SPEED
	var target_velocity := direction * active_speed
	var old_velocity := Vector3(player.velocity.x, 0.0, player.velocity.z)
	var acceleration_rate := 30.0 if direction.length() > 0.05 else 21.0
	var new_x := move_toward(player.velocity.x, target_velocity.x, acceleration_rate * delta)
	var new_z := move_toward(player.velocity.z, target_velocity.z, acceleration_rate * delta)
	player.velocity.x = new_x
	player.velocity.z = new_z
	var horizontal_velocity := Vector3(new_x, 0.0, new_z)
	var horizontal_speed := horizontal_velocity.length()
	var acceleration := (horizontal_velocity - previous_horizontal_velocity) / maxf(delta, 0.0001)
	previous_horizontal_velocity = horizontal_velocity
	player.velocity.y -= 24.0 * delta
	player.move_and_slide()
	player.position.x = clampf(player.position.x, -FIELD_X * 0.5 + 0.8, FIELD_X * 0.5 - 0.8)
	player.position.z = clampf(player.position.z, -FIELD_Z * 0.5 + 0.8, FIELD_Z * 0.5 - 0.8)
	if horizontal_speed > 0.22:
		var travel_direction := horizontal_velocity.normalized()
		smoothed_move_direction = smoothed_move_direction.slerp(travel_direction, minf(delta * 10.0, 1.0)).normalized()
		player_direction = smoothed_move_direction
		var target_rotation := atan2(smoothed_move_direction.x, smoothed_move_direction.z)
		player.rotation.y = lerp_angle(player.rotation.y, target_rotation, minf(delta * (8.0 + horizontal_speed * 0.35), 1.0))
		# Gait frequency follows actual ground speed, not merely the input state.
		var stride_frequency := lerpf(1.7, 3.25, clampf(horizontal_speed / SPRINT_SPEED, 0.0, 1.0))
		gait_phase = fposmod(gait_phase + delta * stride_frequency * TAU, TAU)
		animation_clock = gait_phase
	else:
		horizontal_speed = 0.0
		gait_phase = lerpf(gait_phase, 0.0, minf(delta * 3.0, 1.0))
		animation_clock = gait_phase
	# Lean responds to acceleration and lateral movement, then settles smoothly.
	var local_accel := player.global_basis.inverse() * acceleration
	var target_forward_lean := clampf(-local_accel.z * 0.012, -0.16, 0.24)
	var target_side_lean := clampf(local_accel.x * 0.009, -0.13, 0.13)
	body_lean = lerpf(body_lean, target_forward_lean, minf(delta * 5.5, 1.0))
	lateral_lean = lerpf(lateral_lean, target_side_lean, minf(delta * 6.0, 1.0))
	var gait_amount := clampf(horizontal_speed / SPRINT_SPEED, 0.0, 1.0)
	var stride_amplitude := lerpf(0.16, 0.66, gait_amount)
	var left_cycle := sin(gait_phase)
	var right_cycle := sin(gait_phase + PI)
	var left_lift := maxf(0.0, sin(gait_phase + 0.55))
	var right_lift := maxf(0.0, sin(gait_phase + PI + 0.55))
	if is_instance_valid(player_left_leg):
		player_left_leg.rotation.x = left_cycle * stride_amplitude
	if is_instance_valid(player_right_leg):
		player_right_leg.rotation.x = right_cycle * stride_amplitude
	# Knee flexion is strongest during swing and relaxes during foot plant.
	if is_instance_valid(player_left_shin):
		player_left_shin.rotation.x = -left_lift * lerpf(0.12, 0.72, gait_amount)
	if is_instance_valid(player_right_shin):
		player_right_shin.rotation.x = -right_lift * lerpf(0.12, 0.72, gait_amount)
	if is_instance_valid(player_left_arm):
		player_left_arm.rotation.x = -left_cycle * lerpf(0.12, 0.42, gait_amount) - body_lean * 0.35
		player_left_arm.rotation.z = lerpf(0.08, 0.0, gait_amount) + lateral_lean * 0.5
	if is_instance_valid(player_right_arm):
		player_right_arm.rotation.x = -right_cycle * lerpf(0.12, 0.42, gait_amount) - body_lean * 0.35
		player_right_arm.rotation.z = lerpf(-0.08, 0.0, gait_amount) + lateral_lean * 0.5
	if is_instance_valid(player_torso):
		player_torso.rotation.x = body_lean + sin(gait_phase * 2.0) * 0.018 * gait_amount
		player_torso.rotation.z = lateral_lean + sin(gait_phase) * 0.018 * gait_amount
	if is_instance_valid(player_head):
		player_head.rotation.x = -body_lean * 0.35
		player_head.rotation.z = -lateral_lean * 0.45
	# Small vertical movement follows the gait, but vanishes at rest.
	var body_bob := absf(sin(gait_phase * 2.0)) * 0.035 * gait_amount
	player.position.y = lerpf(player.position.y, 0.15 + body_bob, minf(delta * 12.0, 1.0))
	_update_ball_dribble(delta)

func _move_extra_players(delta: float) -> void:
	for i in range(extra_players.size()):
		var p := extra_players[i]
		if not is_instance_valid(p):
			continue
		var side := -1.0 if i % 2 == 0 else 1.0
		var target := ball.global_position + Vector3(side * 5.0, 0.0, 5.0 if i % 3 == 0 else -5.0)
		target.x = clampf(target.x, -FIELD_X * 0.5 + 2.0, FIELD_X * 0.5 - 2.0)
		target.z = clampf(target.z, -FIELD_Z * 0.5 + 2.0, FIELD_Z * 0.5 - 2.0)
		var movement := target - p.global_position
		movement.y = 0.0
		if movement.length() > 0.6:
			p.global_position += movement.normalized() * minf(4.2 * delta, movement.length())
			p.rotation.y = lerp_angle(p.rotation.y, atan2(movement.x, movement.z), delta * 5.0)

func _update_ball_dribble(delta: float) -> void:
	if not is_instance_valid(ball) or ball.freeze:
		return
	var to_ball := ball.global_position - player.global_position
	var horizontal := Vector3(to_ball.x, 0.0, to_ball.z)
	if horizontal.length() < 1.75 and horizontal.length() > 0.35 and dribble_cooldown <= 0.0 and joystick_input.length() > 0.15:
		var desired := player.global_position + player_direction * 1.05
		desired.y = BALL_RADIUS + 0.03
		var correction := Vector3(desired.x - ball.global_position.x, 0.0, desired.z - ball.global_position.z)
		ball.apply_central_force(correction * 15.0 - ball.linear_velocity * 1.7)
		if correction.length() > 0.75:
			ball.apply_central_impulse(player_direction * 0.22)
		ball.angular_velocity = Vector3(player_direction.z, 0.0, -player_direction.x) * ball.linear_velocity.length() * 1.8

func _shoot_ball() -> void:
	var distance := player.global_position.distance_to(ball.global_position)
	if distance > 3.2:
		_set_message("Chegue mais perto da bola!")
		return
	var forward := Vector3(sin(player.rotation.y), 0.0, cos(player.rotation.y))
	var drag := kick_drag_vector
	var curve := 0.0
	var power := shot_power
	if drag.length() > 20.0:
		if drag.y > 18.0:
			curve = -0.8
		elif drag.y < -18.0:
			power = 1.55
	var impulse := forward.normalized() * BALL_PUSH * power + Vector3.UP * BALL_LIFT * (0.8 + power * 0.35)
	ball.apply_central_impulse(impulse)
	if absf(curve) > 0.01:
		ball.apply_central_impulse(Vector3(-forward.z, 0.0, forward.x) * curve * 2.8)
	dribble_cooldown = 0.45
	kick_drag_vector = Vector2.ZERO
	_set_message("CHUTE!")

func _pass_ball() -> void:
	if player.global_position.distance_to(ball.global_position) > 3.2:
		_set_message("Chegue mais perto da bola!")
		return
	var forward := Vector3(sin(player.rotation.y), 0.035, cos(player.rotation.y))
	ball.apply_central_impulse(forward.normalized() * BALL_PASS_PUSH)
	dribble_cooldown = 0.35
	_set_message("PASSE!")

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
	ball.global_position = Vector3(0, BALL_RADIUS + 0.03, 27.2)
	ball.freeze = false

func _set_message(value: String) -> void:
	hud_label.text = value
	message_time = 1.8

func _update_hud() -> void:
	hud_label.text = "AZUL " + str(score[0]) + "  x  " + str(score[1]) + " VERMELHO"
