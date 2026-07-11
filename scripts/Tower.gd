extends StaticBody3D
# The tower everyone defends. Pure visuals + collision; HP logic lives in Game.gd.

var crystal: MeshInstance3D
var ring: MeshInstance3D
var crystal_mat: StandardMaterial3D
var _t := 0.0


const TOWER_MODEL := "res://assets/buildings/Bell_Tower.fbx"

var crystal_h := 5.2


func _ready() -> void:
	collision_layer = Global.L_TOWER | Global.L_WORLD
	collision_mask = 0

	if ResourceLoader.exists(TOWER_MODEL):
		# Quaternius Medieval Village bell tower — measure its real bounds and
		# auto-fit: stand it up if authored Z-up, scale to 9m tall, base at y=0.
		var model: Node3D = (load(TOWER_MODEL) as PackedScene).instantiate()
		var boxes: Array = []
		_collect_aabbs(model, Transform3D.IDENTITY, boxes)
		var aabb: AABB = boxes[0] if boxes.size() > 0 else AABB(Vector3.ZERO, Vector3.ONE)
		for i in range(1, boxes.size()):
			aabb = aabb.merge(boxes[i])
		var z_up := aabb.size.z > aabb.size.y * 1.4
		var height := aabb.size.z if z_up else aabb.size.y
		var k := 9.0 / maxf(height, 0.001)
		if z_up:
			model.rotation.x = -PI / 2
			model.position.y = -aabb.position.z * k
		else:
			model.position.y = -aabb.position.y * k
		model.scale = Vector3.ONE * k
		add_child(model)
		Util.add_collider_cyl(self, 2.2, 8.5, Vector3(0, 4.25, 0))
		crystal_h = 10.5  # hover above the spire
	else:
		# fallback: procedural stone tower
		Util.add_collider_cyl(self, 2.2, 3.0, Vector3(0, 1.5, 0))
		var base_mat := MapBuilder._rock_material(0.28)
		var trim_mat := Util.mat(Color(0.55, 0.42, 0.25), Color(1.0, 0.7, 0.3), 1.2)
		add_child(Util.cyl_mesh(1.8, 2.2, 3.0, base_mat, Vector3(0, 1.5, 0)))
		add_child(Util.cyl_mesh(1.95, 1.9, 0.25, trim_mat, Vector3(0, 3.1, 0)))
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
	crystal = Util.sphere_mesh(0.85, crystal_mat, Vector3(0, crystal_h, 0), Vector3(0.9, 1.6, 0.9))
	add_child(crystal)
	ring = Util.torus_mesh(1.25, 1.45, Util.mat(Color(0.2, 0.2, 0.25), Color(1.0, 0.55, 0.1), 1.6), Vector3(0, crystal_h, 0))
	add_child(ring)

	var li := OmniLight3D.new()
	li.position = Vector3(0, crystal_h + 0.2, 0)
	li.omni_range = 20.0
	li.light_energy = 2.5
	li.light_color = Color(1.0, 0.6, 0.2)
	add_child(li)


func _process(delta: float) -> void:
	_t += delta
	crystal.rotation.y += delta * 0.8
	crystal.position.y = crystal_h + sin(_t * 1.3) * 0.15
	ring.rotation.y -= delta * 0.5


static func _collect_aabbs(n: Node, xf: Transform3D, out: Array) -> void:
	if n is Node3D:
		xf = xf * (n as Node3D).transform
		if n is MeshInstance3D:
			out.append(xf * (n as MeshInstance3D).get_aabb())
	for c in n.get_children():
		_collect_aabbs(c, xf, out)


func set_ratio(r: float) -> void:
	r = clampf(r, 0.0, 1.0)
	if crystal_mat:
		crystal_mat.emission = Color(1.0, 0.5, 0.05).lerp(Color(1.0, 0.05, 0.02), 1.0 - r)
		crystal_mat.emission_energy_multiplier = 0.8 + 3.0 * r
