class_name Arrow
extends Node3D
# An arrow in flight. The shooter's arrow carries damage and reports hits to
# the server; other peers see a purely cosmetic copy flying the same path.
# Arrows drop slightly with distance and stick into whatever they hit.

const MASK := 1 | 4 | 8 | 16  # world | enemy | struct | tower

var vel := Vector3.ZERO
var game: Node3D = null
var damaging := false
var dmg := 10.0
var shooter: Node3D = null
var life := 4.0
var stuck := false


func _ready() -> void:
	add_child(make_visual())


static func make_visual() -> Node3D:
	var root := Node3D.new()
	var shaft_mat := Util.mat(Color(0.45, 0.30, 0.15), Color.BLACK, 1.0, 0.7)
	var tip_mat := Util.mat(Color(0.55, 0.57, 0.60), Color.BLACK, 1.0, 0.4, 0.8)
	var fletch_mat := Util.mat(Color(0.85, 0.25, 0.2), Color.BLACK, 1.0, 0.9)
	var shaft := Util.cyl_mesh(0.011, 0.011, 0.62, shaft_mat)
	shaft.rotation.x = -PI / 2
	root.add_child(shaft)
	var tip := Util.cyl_mesh(0.0, 0.028, 0.09, tip_mat, Vector3(0, 0, -0.34))
	tip.rotation.x = -PI / 2
	root.add_child(tip)
	for ang in [0.0, PI / 2]:
		var f := Util.box_mesh(Vector3(0.003, 0.05, 0.09), fletch_mat, Vector3(0, 0, 0.27))
		f.rotation.z = ang
		root.add_child(f)
	return root


func orient() -> void:
	if vel.length_squared() < 0.01:
		return
	var d := vel.normalized()
	var up := Vector3.UP
	if absf(d.dot(Vector3.UP)) > 0.98:
		up = Vector3.RIGHT
	look_at(global_position + d, up)


func _physics_process(delta: float) -> void:
	if stuck:
		return
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	vel.y -= 5.0 * delta  # gentle arc
	var step := vel * delta
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(global_position, global_position + step, MASK)
	if shooter != null and is_instance_valid(shooter):
		q.exclude = [shooter.get_rid()]
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		global_position += step
		orient()
		return
	global_position = hit.position
	stuck = true
	if hit.collider is Enemy:
		if damaging:
			game.report_hit(hit.collider.eid, dmg)
			if game.hud:
				game.hud.hitmarker()
			Global.sfx("hit", -10.0, 0.1)
			Util.flash(game, hit.position, Color(1.0, 0.3, 0.2), 0.14, 0.1)
		queue_free()
		return
	Global.sfx3("arrow_hit", global_position, -10.0, 0.1)
	get_tree().create_timer(3.0).timeout.connect(queue_free)
