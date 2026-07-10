class_name PlayerAvatar
extends CharacterBody3D
# One node per player on every peer. The local player reads input and owns the
# camera; remote copies (puppets) interpolate toward networked state.

const BASE_SPEED := 6.0
const JUMP := 5.0
const GRAVITY := 14.0
const PALETTE := [Color(0.1, 0.8, 0.9), Color(1.0, 0.6, 0.1), Color(0.3, 0.9, 0.4), Color(0.9, 0.3, 0.7)]
const PLAYER_MODEL := "res://assets/monsters/big/Ninja.gltf"

var peer_id := 1
var is_local := false
var game: Node3D = null
var display_name := "Guardian"
var dead := false

var cam: Camera3D
var bow: Node3D
var bow_arrow: Node3D
var bow_string: MeshInstance3D
var bow_string_drawn: Array = []
var build: BuildController = null

const DRAW_TIME := 0.85
const BOW_REST := Vector3(0.32, -0.30, -0.52)
const BOW_AIM := Vector3(0.17, -0.24, -0.46)
const BOW_ADS := Vector3(0.09, -0.21, -0.44)
const FOV_NORMAL := 80.0
const FOV_ADS := 56.0
const HIP_SPREAD := 0.022  # radians of random arrow scatter when not aiming
var draw := 0.0
var drawing := false
var aim_amt := 0.0
var fire_cd := 0.0
var send_accum := 0.0
var net_pos := Vector3.ZERO
var net_yaw := 0.0
var net_pitch := 0.0
var puppet_anim: AnimationPlayer = null


func setup(peer: int, local: bool, g: Node3D, pname: String) -> void:
	peer_id = peer
	is_local = local
	game = g
	display_name = pname
	name = "P%d" % peer


func _ready() -> void:
	collision_layer = Global.L_PLAYER
	collision_mask = Global.L_WORLD | Global.L_ENEMY | Global.L_STRUCT | Global.L_TOWER
	Util.add_collider_capsule(self, 0.4, 1.7, Vector3(0, 0.85, 0))
	net_pos = position
	if is_local:
		cam = Camera3D.new()
		cam.position = Vector3(0, 1.55, 0)
		cam.fov = 80
		add_child(cam)
		cam.current = true
		_build_bow()
		build = BuildController.new()
		build.setup(self, game)
		add_child(build)
		game.local_player = self
	else:
		_build_body()


func _build_bow() -> void:
	# Strung-bow geometry: the grip apex bows forward (-Z, toward the target),
	# the limb tips sweep back to z=0 where the string spans them.
	bow = Node3D.new()
	bow.position = BOW_REST
	bow.rotation_degrees = Vector3(0, -8, -7)
	bow.scale = Vector3(0.8, 0.8, 0.8)
	cam.add_child(bow)
	var wood := Util.mat(Color(0.30, 0.19, 0.10), Color.BLACK, 1.0, 0.75)
	var grip_mat := Util.mat(Color(0.16, 0.10, 0.06), Color.BLACK, 1.0, 0.9)
	var string_mat := Util.mat(Color(0.82, 0.79, 0.72), Color.BLACK, 1.0, 0.8)
	bow.add_child(Util.box_mesh(Vector3(0.030, 0.15, 0.046), grip_mat, Vector3(0, 0, -0.147)))
	const LIMB_SEGS := 7
	for k in [-1.0, 1.0]:
		var prev := Vector3(0, k * 0.075, -0.150)
		for i in range(1, LIMB_SEGS + 1):
			var t := float(i) / float(LIMB_SEGS)
			var p := Vector3(0, k * (0.075 + 0.425 * t), -0.150 * (1.0 - t * t))
			var delta := p - prev
			var r := lerpf(0.0135, 0.007, t)
			var seg := Util.cyl_mesh(r, r, delta.length() * 1.35, wood, (prev + p) * 0.5)
			seg.rotation.x = atan2(delta.z, delta.y)
			bow.add_child(seg)
			prev = p
		bow.add_child(Util.sphere_mesh(0.011, wood, Vector3(0, k * 0.5, 0)))
	bow_string = Util.box_mesh(Vector3(0.005, 1.0, 0.005), string_mat, Vector3.ZERO)
	bow.add_child(bow_string)
	for i in 2:
		var seg := Util.box_mesh(Vector3(0.005, 0.005, 1.0), string_mat)
		seg.visible = false
		bow.add_child(seg)
		bow_string_drawn.append(seg)
	bow_arrow = Arrow.make_visual()
	bow_arrow.position = Vector3(0, 0, -0.31)
	bow.add_child(bow_arrow)


func _place_string_seg(mi: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	var l := d.length()
	if l < 0.001:
		return
	mi.transform = Transform3D(
		Basis.looking_at(d / l, Vector3(1, 0, 0)) * Basis.from_scale(Vector3(1, 1, l)),
		(a + b) * 0.5)


func _build_body() -> void:
	var col: Color = PALETTE[peer_id % PALETTE.size()]
	var body := Node3D.new()
	add_child(body)
	if ResourceLoader.exists(PLAYER_MODEL):
		var model: Node3D = (load(PLAYER_MODEL) as PackedScene).instantiate()
		model.rotation.y = PI  # glTF fronts face +Z; Godot forward is -Z
		model.scale = Vector3.ONE * 0.58
		body.add_child(model)
		puppet_anim = model.find_child("AnimationPlayer", true, false)
		if puppet_anim:
			for an in ["Idle", "Run"]:
				if puppet_anim.has_animation(an):
					puppet_anim.get_animation(an).loop_mode = Animation.LOOP_LINEAR
			puppet_anim.play("Idle")
	else:
		var bmat := Util.mat(col, col * 0.3, 1.2, 0.6)
		body.add_child(Util.capsule_mesh(0.38, 1.5, bmat, Vector3(0, 0.85, 0)))
		var visor := Util.mat(Color(0.05, 0.05, 0.08), Color(0.9, 0.95, 1.0), 2.0)
		body.add_child(Util.box_mesh(Vector3(0.3, 0.08, 0.1), visor, Vector3(0, 1.45, -0.3)))
		var gmat := Util.mat(Color(0.12, 0.13, 0.18), Color.BLACK, 1.0, 0.5, 0.6)
		body.add_child(Util.box_mesh(Vector3(0.08, 0.1, 0.55), gmat, Vector3(0.3, 1.1, -0.3)))
	var label := Label3D.new()
	label.text = display_name
	label.font_size = 40
	label.pixel_size = 0.005
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3(0, 2.05, 0)
	label.modulate = col.lightened(0.4)
	label.outline_size = 8
	add_child(label)


func _unhandled_input(event: InputEvent) -> void:
	if not is_local or dead:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens := Global.mouse_sensitivity * lerpf(1.0, 0.55, aim_amt)
		rotation.y -= event.relative.x * sens
		cam.rotation.x = clampf(cam.rotation.x - event.relative.y * sens, -1.45, 1.45)


func _physics_process(delta: float) -> void:
	if is_local:
		_local_tick(delta)
	else:
		position = position.lerp(net_pos, minf(1.0, delta * 14.0))
		rotation.y = lerp_angle(rotation.y, net_yaw, minf(1.0, delta * 14.0))
		if puppet_anim and not dead:
			var moving := Vector2(position.x - net_pos.x, position.z - net_pos.z).length() > 0.15
			var want := "Run" if moving else "Idle"
			if puppet_anim.current_animation != want:
				puppet_anim.play(want, 0.2)


func _local_tick(delta: float) -> void:
	fire_cd -= delta
	if not is_on_floor():
		velocity.y -= GRAVITY * delta

	var blocked: bool = dead or game.ui_blocking()
	var input := Vector2.ZERO
	if not blocked:
		input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		if Input.is_action_just_pressed("jump") and is_on_floor():
			velocity.y = JUMP
		if Input.is_action_just_pressed("ready_up") and game.phase == Global.Phase.BUILD:
			game.request_wave_ready()
	var speed: float = BASE_SPEED * game.move_speed_mult()
	if Input.is_action_pressed("sprint"):
		speed *= 1.45
	speed *= lerpf(1.0, 0.6, aim_amt)  # steady footing while aiming
	var wish := (transform.basis * Vector3(input.x, 0, input.y))
	wish.y = 0
	if wish.length_squared() > 0:
		wish = wish.normalized() * speed
	velocity.x = move_toward(velocity.x, wish.x, speed * 8.0 * delta)
	velocity.z = move_toward(velocity.z, wish.z, speed * 8.0 * delta)
	move_and_slide()

	if position.y < -20.0:
		position = Vector3(0, 2.0, 4.0)
		velocity = Vector3.ZERO

	var building: bool = build != null and build.selected >= 0
	# aim down sights (RMB): zoom, steadier mouse, no arrow spread
	var want_aim: bool = not blocked and not building and Input.is_action_pressed("aim")
	aim_amt = move_toward(aim_amt, 1.0 if want_aim else 0.0, delta * 6.0)
	cam.fov = lerpf(FOV_NORMAL, FOV_ADS, aim_amt)
	var want_draw: bool = not blocked and not building and Input.is_action_pressed("shoot")
	if want_draw and fire_cd <= 0.0:
		if not drawing:
			drawing = true
			draw = 0.0
			Global.sfx("bow_draw", -12.0, 0.05)
		draw = minf(1.0, draw + delta * game.fire_rate_mult() / DRAW_TIME)
	elif drawing:
		drawing = false
		if not blocked and draw > 0.12:
			_loose_arrow()
		draw = 0.0

	# bow pose follows the draw and the aim
	if bow:
		bow.position = BOW_REST.lerp(BOW_AIM, maxf(draw, aim_amt * 0.8)).lerp(BOW_ADS, aim_amt * draw)
		bow.rotation_degrees.y = lerpf(-8.0, -2.0, maxf(draw, aim_amt))
		var nock := Vector3(0, 0, 0.27 * draw)
		if bow_arrow:
			bow_arrow.position.z = nock.z - 0.31
			bow_arrow.visible = drawing or fire_cd <= 0.0
		var pulled: bool = draw > 0.02
		bow_string.visible = not pulled
		for seg in bow_string_drawn:
			seg.visible = pulled
		if pulled:
			_place_string_seg(bow_string_drawn[0], Vector3(0, 0.5, 0), nock)
			_place_string_seg(bow_string_drawn[1], Vector3(0, -0.5, 0), nock)
	if game.hud:
		game.hud.set_draw(draw if drawing else 0.0)

	send_accum += delta
	if send_accum >= 0.05:
		send_accum = 0.0
		if multiplayer.has_multiplayer_peer() and multiplayer.get_peers().size() > 0:
			game.rpc_player_state.rpc(position, rotation.y, cam.rotation.x)


func _loose_arrow() -> void:
	fire_cd = 0.3
	var dmg: float = (8.0 + 22.0 * draw) * game.weapon_damage_mult()
	var speed := 30.0 + 45.0 * draw
	var origin: Vector3 = cam.global_position
	var dir: Vector3 = -cam.global_transform.basis.z
	var spread := HIP_SPREAD * (1.0 - aim_amt)
	if spread > 0.001:
		var right: Vector3 = cam.global_transform.basis.x
		var up: Vector3 = cam.global_transform.basis.y
		dir = (dir + right * randf_range(-spread, spread) + up * randf_range(-spread, spread)).normalized()
	game.spawn_arrow(origin + dir * 0.4, dir, speed, true, dmg, self)
	game.rpc_arrow_fx.rpc(origin + dir * 0.4, dir, speed)
	Global.sfx("bow_release", -6.0, 0.06)


func set_dead(d: bool) -> void:
	dead = d
	if d:
		velocity = Vector3.ZERO
		collision_layer = 0
	else:
		collision_layer = Global.L_PLAYER
	if is_local:
		if bow:
			bow.visible = not d
	else:
		visible = not d
