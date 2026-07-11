class_name Util
extends Object
# Static helpers for building meshes, materials, colliders and quick VFX in code.


static func mat(albedo: Color, emission: Color = Color.BLACK, emission_energy: float = 1.0, rough: float = 0.8, metallic: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = rough
	m.metallic = metallic
	if emission.r + emission.g + emission.b > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = emission_energy
	return m


static func unshaded_mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	if color.r + color.g + color.b > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = 2.0
	return m


static func box_mesh(size: Vector3, material: Material, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = material
	mi.position = pos
	return mi


static func cyl_mesh(radius_top: float, radius_bottom: float, height: float, material: Material, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius_top
	cm.bottom_radius = radius_bottom
	cm.height = height
	mi.mesh = cm
	mi.material_override = material
	mi.position = pos
	return mi


static func sphere_mesh(radius: float, material: Material, pos: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	mi.mesh = sm
	mi.material_override = material
	mi.position = pos
	mi.scale = scl
	return mi


static func capsule_mesh(radius: float, height: float, material: Material, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = radius
	cm.height = height
	mi.mesh = cm
	mi.material_override = material
	mi.position = pos
	return mi


static func torus_mesh(inner: float, outer: float, material: Material, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = inner
	tm.outer_radius = outer
	mi.mesh = tm
	mi.material_override = material
	mi.position = pos
	return mi


static func add_collider_box(body: CollisionObject3D, size: Vector3, pos: Vector3 = Vector3.ZERO) -> void:
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	cs.position = pos
	body.add_child(cs)


static func add_collider_cyl(body: CollisionObject3D, radius: float, height: float, pos: Vector3 = Vector3.ZERO) -> void:
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = radius
	sh.height = height
	cs.shape = sh
	cs.position = pos
	body.add_child(cs)


static func add_collider_capsule(body: CollisionObject3D, radius: float, height: float, pos: Vector3 = Vector3.ZERO) -> void:
	var cs := CollisionShape3D.new()
	var sh := CapsuleShape3D.new()
	sh.radius = radius
	sh.height = height
	cs.shape = sh
	cs.position = pos
	body.add_child(cs)


# Small floating billboard HP bar (a quad that scales on X).
# Width conveys toughness: a boss bar dwarfs a goblin bar.
static func make_bar(height_offset: float, width: float = 1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(width, 0.09 + width * 0.035)
	mi.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.albedo_color = Color(0.2, 1.0, 0.3)
	mi.material_override = m
	mi.position = Vector3(0, height_offset, 0)
	mi.visible = false
	return mi


static func set_bar(mi: MeshInstance3D, ratio: float) -> void:
	if mi == null or not is_instance_valid(mi):
		return
	ratio = clampf(ratio, 0.0, 1.0)
	mi.scale = Vector3(maxf(ratio, 0.02), 1.0, 1.0)
	var m := mi.material_override as StandardMaterial3D
	if m:
		m.albedo_color = Color(0.9, 0.15, 0.1).lerp(Color(0.2, 1.0, 0.3), ratio)
	mi.visible = ratio < 0.999


# Quick glowing line from A to B that self-destructs.
static func tracer(parent: Node, from: Vector3, to: Vector3, color: Color, thickness: float = 0.03, life: float = 0.06) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var dir := to - from
	var length := dir.length()
	if length < 0.05:
		return
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(thickness, thickness, length)
	mi.mesh = bm
	mi.material_override = unshaded_mat(color)
	parent.add_child(mi)
	mi.global_position = from + dir * 0.5
	var d := dir.normalized()
	var up := Vector3.UP
	if absf(d.dot(Vector3.UP)) > 0.98:
		up = Vector3.RIGHT
	mi.look_at(to, up)
	parent.get_tree().create_timer(life).timeout.connect(mi.queue_free)


# Quick expanding-then-gone glow sphere.
static func flash(parent: Node, pos: Vector3, color: Color, size: float = 0.25, life: float = 0.15) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var mi := sphere_mesh(size, unshaded_mat(color))
	parent.add_child(mi)
	mi.global_position = pos
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3(0.05, 0.05, 0.05), life)
	tw.tween_callback(mi.queue_free)
