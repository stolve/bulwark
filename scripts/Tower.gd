extends StaticBody3D
# The tower everyone defends. Pure visuals + collision; HP logic lives in Game.gd.

var crystal: MeshInstance3D
var ring: MeshInstance3D
var crystal_mat: StandardMaterial3D
var _t := 0.0


func _ready() -> void:
	collision_layer = Global.L_TOWER | Global.L_WORLD
	collision_mask = 0
	Util.add_collider_cyl(self, 2.2, 3.0, Vector3(0, 1.5, 0))

	var base_mat := MapBuilder._rock_material(0.28)
	var trim_mat := Util.mat(Color(0.55, 0.42, 0.25), Color(1.0, 0.7, 0.3), 1.2)
	add_child(Util.cyl_mesh(1.8, 2.2, 3.0, base_mat, Vector3(0, 1.5, 0)))
	add_child(Util.cyl_mesh(1.95, 1.9, 0.25, trim_mat, Vector3(0, 3.1, 0)))
	# crenellated rim
	for i in 8:
		var cang := TAU / 8.0 * i
		add_child(Util.box_mesh(Vector3(0.42, 0.4, 0.42), base_mat,
			Vector3(cos(cang) * 1.72, 3.4, sin(cang) * 1.72)))

	for i in 4:
		var ang := PI / 4.0 + i * PI / 2.0
		var p := Vector3(cos(ang), 0, sin(ang)) * 3.2
		add_child(Util.box_mesh(Vector3(0.55, 4.6, 0.55), base_mat, p + Vector3(0, 2.3, 0)))
		add_child(Util.box_mesh(Vector3(0.6, 0.22, 0.6), trim_mat, p + Vector3(0, 4.5, 0)))

	crystal_mat = Util.mat(Color(1.0, 0.6, 0.15), Color(1.0, 0.5, 0.05), 3.5, 0.2)
	crystal = Util.sphere_mesh(0.85, crystal_mat, Vector3(0, 5.2, 0), Vector3(0.9, 1.6, 0.9))
	add_child(crystal)
	ring = Util.torus_mesh(1.25, 1.45, Util.mat(Color(0.2, 0.2, 0.25), Color(1.0, 0.55, 0.1), 1.6), Vector3(0, 5.2, 0))
	add_child(ring)

	var li := OmniLight3D.new()
	li.position = Vector3(0, 5.4, 0)
	li.omni_range = 18.0
	li.light_energy = 2.5
	li.light_color = Color(1.0, 0.6, 0.2)
	add_child(li)


func _process(delta: float) -> void:
	_t += delta
	crystal.rotation.y += delta * 0.8
	crystal.position.y = 5.2 + sin(_t * 1.3) * 0.15
	ring.rotation.y -= delta * 0.5


func set_ratio(r: float) -> void:
	r = clampf(r, 0.0, 1.0)
	if crystal_mat:
		crystal_mat.emission = Color(1.0, 0.5, 0.05).lerp(Color(1.0, 0.05, 0.02), 1.0 - r)
		crystal_mat.emission_energy_multiplier = 0.8 + 3.0 * r
