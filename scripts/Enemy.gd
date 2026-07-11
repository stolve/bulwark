class_name Enemy
extends CharacterBody3D
# Attacker AI. The server simulates movement/combat; clients receive a state
# stream (position, yaw, attack flag, hp ratio) and interpolate visuals.

const GRAVITY := 14.0

var eid := 0
var type_idx := 0
var game: Node3D = null
var hp_mult := 1.0
var max_hp := 30.0
var hp := 30.0
var speed := 3.5
var damage := 8.0
var reward := 5
var dying := false
var anim_flag := 0

var attack_cd := 0.0
var attack_target: Node3D = null
var goal_offset := Vector2.RIGHT

var net_pos := Vector3.ZERO
var net_yaw := 0.0
var body: Node3D
var anim: AnimationPlayer = null
var attack_anim := ""
var move_anim := "Walk"
var flying := false
var ranged := false
var cast_range := 22.0
var hover_h := 2.8
var bar: MeshInstance3D
var bob_t := 0.0
var stuck_timer := 0.0
var stuck_pos := Vector3.ZERO


func setup(id: int, t: int, g: Node3D, hpm: float) -> void:
	eid = id
	type_idx = t
	game = g
	hp_mult = hpm
	name = "E%d" % id


func _ready() -> void:
	var def: Dictionary = Global.ENEMY_TYPES[type_idx]
	speed = def.speed * randf_range(0.9, 1.1)
	damage = def.damage
	reward = def.reward
	max_hp = def.hp * hp_mult
	hp = max_hp
	var s: float = def.scale

	flying = def.get("flying", false)
	ranged = def.get("ranged", false)
	cast_range = def.get("cast_range", 22.0)
	hover_h = 2.4 + randf() * 1.2
	collision_layer = Global.L_ENEMY
	if flying:
		collision_mask = Global.L_WORLD  # soars over structures and the horde
	else:
		collision_mask = Global.L_WORLD | Global.L_STRUCT | Global.L_TOWER | Global.L_ENEMY
	Util.add_collider_capsule(self, 0.38 * s, 1.5 * s, Vector3(0, 0.78 * s, 0))

	body = Node3D.new()
	add_child(body)
	attack_anim = def.get("attack_anim", "")
	move_anim = def.get("move_anim", "Walk")
	var model_scene: PackedScene = null
	if def.has("model") and ResourceLoader.exists(def.model):
		model_scene = load(def.model)
	if model_scene:
		var model: Node3D = model_scene.instantiate()
		model.rotation.y = PI  # glTF fronts face +Z; Godot forward is -Z
		model.scale = Vector3.ONE * def.mscale
		body.add_child(model)
		anim = model.find_child("AnimationPlayer", true, false)
		if anim:
			for an in [move_anim, "Idle", attack_anim]:
				if anim.has_animation(an):
					anim.get_animation(an).loop_mode = Animation.LOOP_LINEAR
			anim.speed_scale = maxf(0.8, speed / 3.0)
			if anim.has_animation(move_anim):
				anim.play(move_anim)
	else:
		# fallback: procedural capsule creature
		var col: Color = def.color
		var bmat := Util.mat(col, col * 0.35, 1.2, 0.7)
		body.add_child(Util.capsule_mesh(0.38 * s, 1.4 * s, bmat, Vector3(0, 0.78 * s, 0)))
		var eye_mat := Util.mat(Color(1, 1, 0.7), Color(1.0, 0.9, 0.3), 3.0)
		body.add_child(Util.box_mesh(Vector3(0.09, 0.06, 0.06) * s, eye_mat, Vector3(-0.13 * s, 1.15 * s, -0.3 * s)))
		body.add_child(Util.box_mesh(Vector3(0.09, 0.06, 0.06) * s, eye_mat, Vector3(0.13 * s, 1.15 * s, -0.3 * s)))

	bar = Util.make_bar(1.85 * s, clampf(0.7 + max_hp / 250.0, 0.7, 3.2))
	add_child(bar)

	var ang := randf() * TAU
	goal_offset = Vector2(cos(ang), sin(ang))
	net_pos = position
	stuck_pos = position


func set_net(pos: Vector3, yaw: float, flag: int, ratio: float) -> void:
	net_pos = pos
	net_yaw = yaw
	anim_flag = flag
	Util.set_bar(bar, ratio)


func _process(delta: float) -> void:
	if dying:
		return
	if not multiplayer.is_server():
		position = position.lerp(net_pos, minf(1.0, delta * 12.0))
		rotation.y = lerp_angle(rotation.y, net_yaw, minf(1.0, delta * 10.0))
	if anim:
		var want := move_anim
		if anim_flag == 1 and anim.has_animation(attack_anim):
			want = attack_anim
		if anim.current_animation != want:
			anim.play(want, 0.15)
		return
	# fallback capsule: walk bob / attack lunge
	if anim_flag == 1:
		body.rotation.x = lerpf(body.rotation.x, -0.45, minf(1.0, delta * 8.0))
	else:
		body.rotation.x = lerpf(body.rotation.x, 0.0, minf(1.0, delta * 6.0))
		bob_t += delta * speed * 2.0
		body.position.y = absf(sin(bob_t)) * 0.07


func _physics_process(delta: float) -> void:
	if game == null or game.phase == Global.Phase.GAME_OVER:
		return
	if not multiplayer.is_server():
		return
	_server_logic(delta)


func start_death() -> void:
	dying = true
	set_physics_process(false)
	collision_layer = 0
	if bar:
		bar.visible = false
	if anim and anim.has_animation("Death"):
		anim.speed_scale = 1.0
		anim.play("Death", 0.1)
	get_tree().create_timer(1.3).timeout.connect(queue_free)


func _server_logic(delta: float) -> void:
	if dying:
		return
	if flying:
		_fly_logic(delta)
		return
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	attack_cd -= delta
	anim_flag = 0
	var flat := Vector2(global_position.x, global_position.z)

	# Ranged casters stop outside the defenses and bombard the tower.
	if ranged and flat.length() <= cast_range and flat.length() > game.TOWER_RADIUS + 2.0:
		var np_close: Array = game.nearest_alive_player(global_position, 2.0)
		if np_close.is_empty():
			_face_point(Vector3.ZERO)
			velocity.x = 0
			velocity.z = 0
			anim_flag = 1
			if attack_cd <= 0.0:
				attack_cd = 2.5
				game.mage_cast(global_position + Vector3(0, 1.2, 0), damage)
			move_and_slide()
			return

	if flat.length() <= game.TOWER_RADIUS + 1.2:
		# At the tower: tear it down
		_face_point(Vector3.ZERO)
		velocity.x = 0
		velocity.z = 0
		anim_flag = 1
		if attack_cd <= 0.0:
			attack_cd = 1.1
			game.damage_tower(damage)
	else:
		var np: Array = game.nearest_alive_player(global_position, 2.0)
		if not np.is_empty():
			_face_point(np[1].global_position)
			velocity.x = 0
			velocity.z = 0
			anim_flag = 1
			if attack_cd <= 0.0:
				attack_cd = 1.1
				game.damage_player(np[0], damage)
		elif attack_target != null and is_instance_valid(attack_target) \
				and global_position.distance_to(attack_target.global_position) < 2.4:
			_face_point(attack_target.global_position)
			velocity.x = 0
			velocity.z = 0
			anim_flag = 1
			if attack_cd <= 0.0:
				attack_cd = 1.1
				attack_target.take_damage(damage)
		else:
			attack_target = null
			_walk(delta)
	move_and_slide()


func _fly_logic(delta: float) -> void:
	attack_cd -= delta
	anim_flag = 0
	var flat := Vector2(global_position.x, global_position.z)
	if flat.length() <= game.TOWER_RADIUS + 2.5:
		# circle in at crystal height and claw the tower
		_face_point(Vector3.ZERO)
		velocity.x = 0
		velocity.z = 0
		velocity.y = clampf((4.8 - global_position.y) * 2.0, -3.0, 3.0)
		anim_flag = 1
		if attack_cd <= 0.0:
			attack_cd = 1.2
			game.damage_tower(damage)
	else:
		var goal := Vector3(goal_offset.x, 0, goal_offset.y) * 4.0
		var dir := goal - global_position
		dir.y = 0.0
		if dir.length() > 0.1:
			dir = dir.normalized()
			velocity.x = dir.x * speed
			velocity.z = dir.z * speed
			_face_point(global_position + dir)
		velocity.y = clampf((hover_h - global_position.y) * 2.0, -3.0, 4.0)
	move_and_slide()


func _walk(delta: float) -> void:
	var goal := Vector3(goal_offset.x, 0, goal_offset.y) * 4.0
	var dir := goal - global_position
	dir.y = 0
	if dir.length() < 0.2:
		return
	dir = dir.normalized()
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	_face_point(global_position + dir)

	# Blocked by a player-built structure? Attack it.
	var space := get_world_3d().direct_space_state
	var from := global_position + Vector3(0, 0.6, 0)
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 1.5, Global.L_STRUCT)
	var hit := space.intersect_ray(q)
	if hit and hit.collider is Structure:
		attack_target = hit.collider

	# Stuck detection: pick a new approach angle if we haven't moved.
	stuck_timer += delta
	if stuck_timer >= 1.5:
		if global_position.distance_to(stuck_pos) < 0.5:
			var ang := randf() * TAU
			goal_offset = Vector2(cos(ang), sin(ang))
			if is_on_floor():
				velocity.y = 3.0
		stuck_timer = 0.0
		stuck_pos = global_position


func _face_point(p: Vector3) -> void:
	var d := p - global_position
	d.y = 0
	if d.length_squared() > 0.001:
		look_at(global_position + d, Vector3.UP)


func take_damage(d: float) -> void:
	if dying or not multiplayer.is_server():
		return
	hp -= d
	Util.set_bar(bar, maxf(hp, 0.0) / max_hp)
	if hp <= 0.0:
		dying = true
		game.on_enemy_killed(eid, reward)
