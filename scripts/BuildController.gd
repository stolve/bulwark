class_name BuildController
extends Node
# Placement mode for the local player: pick a structure with 1-4, aim at the
# ground to preview a ghost, click to request placement from the server.

var player: PlayerAvatar
var game: Node3D
var selected := -1
var yrot := 0.0
var ghost: Node3D = null
var ghost_disc_mat: StandardMaterial3D = null
var ghost_valid := false
var ghost_pos := Vector3.ZERO
var place_cd := 0.0


func setup(p: PlayerAvatar, g: Node3D) -> void:
	player = p
	game = g


func _exit_tree() -> void:
	if ghost and is_instance_valid(ghost):
		ghost.queue_free()


func _process(delta: float) -> void:
	place_cd -= delta
	if game.ui_blocking() or player.dead:
		if ghost:
			ghost.visible = false
		return

	for i in 4:
		if Input.is_action_just_pressed("slot_%d" % (i + 1)):
			_select(-1 if selected == i else i)

	if selected < 0:
		return
	if Input.is_action_just_pressed("cancel_build"):
		_select(-1)
		return
	if Input.is_action_just_pressed("rotate_ghost"):
		yrot = fmod(yrot + PI / 4.0, TAU)

	_update_ghost()

	if Input.is_action_just_pressed("shoot") and place_cd <= 0.0:
		if ghost_valid:
			place_cd = 0.25
			game.request_place(selected, ghost_pos, yrot)
		else:
			Global.sfx("deny", -6.0)


func _select(i: int) -> void:
	if i >= 0 and not game.is_unlocked(i):
		Global.sfx("deny", -6.0)
		game.hud.msg("Unlock the %s in the shop (TAB) first" % Global.BUILDABLES[i].name)
		return
	selected = i
	if ghost and is_instance_valid(ghost):
		ghost.queue_free()
	ghost = null
	ghost_disc_mat = null
	if i >= 0:
		ghost = Structure.make_visual(i)
		_ghostify(ghost)
		var st: Dictionary = Structure.STATS[i]
		ghost_disc_mat = StandardMaterial3D.new()
		ghost_disc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ghost_disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ghost_disc_mat.albedo_color = Color(0.2, 1.0, 0.4, 0.35)
		var disc := Util.cyl_mesh(st.radius, st.radius, 0.04, ghost_disc_mat, Vector3(0, 0.02, 0))
		ghost.add_child(disc)
		ghost.visible = false
		game.add_child(ghost)
		Global.sfx("click", -6.0)
	game.hud.update_build_bar()


func _ghostify(n: Node) -> void:
	if n is MeshInstance3D:
		n.transparency = 0.55
	for c in n.get_children():
		_ghostify(c)


func _update_ghost() -> void:
	if ghost == null:
		return
	var cam: Camera3D = player.cam
	var origin: Vector3 = cam.global_position
	var dir: Vector3 = -cam.global_transform.basis.z
	var space := player.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * 16.0, Global.L_WORLD)
	var hit := space.intersect_ray(q)
	if hit.is_empty() or hit.normal.y < 0.7:
		ghost.visible = false
		ghost_valid = false
		return
	var pos: Vector3 = hit.position
	pos.x = roundf(pos.x)
	pos.z = roundf(pos.z)
	ghost.visible = true
	ghost.position = pos
	ghost.rotation.y = yrot
	ghost_pos = pos
	var affordable: bool = game.credits >= Global.BUILDABLES[selected].cost
	ghost_valid = affordable and game.placement_valid(selected, pos)
	if ghost_disc_mat:
		if ghost_valid:
			ghost_disc_mat.albedo_color = Color(0.2, 1.0, 0.4, 0.35)
		else:
			ghost_disc_mat.albedo_color = Color(1.0, 0.15, 0.1, 0.4)
