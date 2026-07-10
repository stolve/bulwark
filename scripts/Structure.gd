class_name Structure
extends StaticBody3D
# A player-built defense. type_idx indexes Global.BUILDABLES:
# 0 barricade, 1 spike trap, 2 gun turret, 3 tesla coil.
# Combat logic runs on the server only; every peer builds identical visuals.

const STATS := [
	{"hp": 250.0, "radius": 1.3, "bar_h": 1.7},
	{"hp": 120.0, "radius": 1.2, "bar_h": 0.9},
	{"hp": 180.0, "radius": 0.9, "bar_h": 1.7},
	{"hp": 150.0, "radius": 0.9, "bar_h": 2.2},
]

var bid := 0
var type_idx := 0
var game: Node3D = null
var hp := 100.0
var max_hp := 100.0
var radius := 1.0
var override_hp := -1.0
var head: Node3D = null
var bar: MeshInstance3D
var cd := 0.0


func setup(b: int, t: int, g: Node3D) -> void:
	bid = b
	type_idx = t
	game = g
	name = "S%d" % b


func _ready() -> void:
	var st: Dictionary = STATS[type_idx]
	max_hp = st.hp
	hp = override_hp if override_hp > 0.0 else max_hp
	radius = st.radius
	collision_mask = 0
	collision_layer = Global.L_STRUCT
	var visual := make_visual(type_idx)
	add_child(visual)
	head = visual.get_node_or_null("Head")
	match type_idx:
		0:
			Util.add_collider_box(self, Vector3(2.2, 1.5, 0.4), Vector3(0, 0.75, 0))
		1:
			collision_layer = 0  # walkable trap — enemies stroll over it
		2:
			Util.add_collider_cyl(self, 0.45, 1.3, Vector3(0, 0.65, 0))
		3:
			Util.add_collider_cyl(self, 0.4, 1.8, Vector3(0, 0.9, 0))
	bar = Util.make_bar(st.bar_h)
	add_child(bar)
	Util.set_bar(bar, hp / max_hp)


static func make_visual(t: int) -> Node3D:
	var root := Node3D.new()
	var wood := Util.mat(Color(0.45, 0.30, 0.15), Color.BLACK, 1.0, 0.85)
	var wood_dark := Util.mat(Color(0.29, 0.19, 0.10), Color.BLACK, 1.0, 0.9)
	var iron := Util.mat(Color(0.42, 0.44, 0.48), Color.BLACK, 1.0, 0.45, 0.7)
	var rune := Util.mat(Color(0.2, 0.5, 0.6), Color(0.3, 0.85, 1.0), 2.2)
	match t:
		0:  # Palisade — row of sharpened logs with cross rails
			for i in 5:
				var x := -0.88 + i * 0.44
				root.add_child(Util.cyl_mesh(0.20, 0.22, 1.5, wood, Vector3(x, 0.75, 0)))
				root.add_child(Util.cyl_mesh(0.0, 0.20, 0.3, wood_dark, Vector3(x, 1.65, 0)))
			root.add_child(Util.box_mesh(Vector3(2.25, 0.14, 0.1), wood_dark, Vector3(0, 0.55, 0.24)))
			root.add_child(Util.box_mesh(Vector3(2.25, 0.14, 0.1), wood_dark, Vector3(0, 1.15, 0.24)))
		1:  # Spike trap — wooden bed of iron spikes
			root.add_child(Util.box_mesh(Vector3(1.86, 0.05, 1.86), wood, Vector3(0, 0.025, 0)))
			root.add_child(Util.box_mesh(Vector3(1.8, 0.12, 1.8), wood_dark, Vector3(0, 0.08, 0)))
			for ix in 3:
				for iz in 3:
					var p := Vector3(-0.55 + ix * 0.55, 0.34, -0.55 + iz * 0.55)
					root.add_child(Util.cyl_mesh(0.0, 0.07, 0.42, iron, p))
		2:  # Ballista — wooden tripod with a bolt-thrower head
			root.add_child(Util.cyl_mesh(0.42, 0.5, 0.18, wood_dark, Vector3(0, 0.09, 0)))
			for i in 3:
				var ang := TAU / 3.0 * i
				var leg := Util.box_mesh(Vector3(0.1, 0.85, 0.14), wood, Vector3(cos(ang) * 0.3, 0.5, sin(ang) * 0.3))
				leg.rotation.z = cos(ang) * 0.35
				leg.rotation.x = -sin(ang) * 0.35
				root.add_child(leg)
			var h := Node3D.new()
			h.name = "Head"
			h.position = Vector3(0, 0.95, 0)
			h.add_child(Util.box_mesh(Vector3(0.13, 0.12, 0.9), wood, Vector3(0, 0, -0.05)))
			for k in [-1.0, 1.0]:
				var arm := Util.box_mesh(Vector3(0.5, 0.06, 0.06), wood_dark, Vector3(k * 0.26, 0.02, -0.42))
				arm.rotation.y = -k * 0.5
				h.add_child(arm)
				var st := Util.box_mesh(Vector3(0.45, 0.015, 0.015), iron, Vector3(k * 0.22, 0.02, -0.26))
				st.rotation.y = k * 0.35
				h.add_child(st)
			var bolt := Arrow.make_visual()
			bolt.position = Vector3(0, 0.10, -0.1)
			h.add_child(bolt)
			root.add_child(h)
		3:  # Storm Totem — carved pole crowned with a storm orb
			root.add_child(Util.cyl_mesh(0.4, 0.46, 0.2, wood_dark, Vector3(0, 0.1, 0)))
			for i in 3:
				var w := 0.42 - i * 0.04
				var seg := Util.box_mesh(Vector3(w, 0.42, w), wood if i % 2 == 0 else wood_dark, Vector3(0, 0.42 + i * 0.42, 0))
				seg.rotation.y = i * PI / 4.0
				root.add_child(seg)
				var mark := Util.box_mesh(Vector3(0.12, 0.12, 0.03), rune, Vector3(0, 0.42 + i * 0.42, -(w * 0.5 + 0.01)))
				mark.rotation.y = i * PI / 4.0
				root.add_child(mark)
			var orb := Util.sphere_mesh(0.26, rune, Vector3(0, 1.7, 0))
			orb.name = "Head"
			root.add_child(orb)
	return root


func _physics_process(delta: float) -> void:
	if game == null or not multiplayer.is_server():
		return
	if game.phase != Global.Phase.COMBAT:
		return
	cd -= delta
	if cd > 0.0:
		return
	match type_idx:
		1:
			_tick_spikes()
		2:
			_tick_turret()
		3:
			_tick_tesla()


func _tick_turret() -> void:
	var best: Node3D = null
	var bd := 18.0 * 18.0
	for eid in game.enemies:
		var e: Node3D = game.enemies[eid]
		if is_instance_valid(e) and not e.dying:
			var d: float = global_position.distance_squared_to(e.global_position)
			if d < bd:
				bd = d
				best = e
	if best:
		cd = 0.5
		var tpos: Vector3 = best.global_position + Vector3(0, 0.9, 0)
		best.take_damage(11.0 * game.turret_damage_mult())
		game.rpc_turret_fire.rpc(bid, tpos)


func _tick_tesla() -> void:
	var pts := PackedVector3Array()
	for eid in game.enemies:
		var e: Node3D = game.enemies[eid]
		if is_instance_valid(e) and not e.dying:
			if global_position.distance_to(e.global_position) < 7.5:
				pts.append(e.global_position + Vector3(0, 0.8, 0))
				e.take_damage(15.0 * game.turret_damage_mult())
				if pts.size() >= 3:
					break
	if pts.size() > 0:
		cd = 1.8
		game.rpc_tesla_zap.rpc(bid, pts)


func _tick_spikes() -> void:
	var any := false
	for eid in game.enemies:
		var e: Node3D = game.enemies[eid]
		if is_instance_valid(e) and not e.dying:
			var dv: Vector3 = e.global_position - global_position
			if Vector2(dv.x, dv.z).length() < 1.5 and absf(dv.y) < 1.5:
				e.take_damage(7.0)
				any = true
	if any:
		cd = 0.6
		game.rpc_spikes_fx.rpc(bid)


# --- FX (run on every peer) ---

func fire_fx(target: Vector3) -> void:
	var from := global_position + Vector3(0, 1.0, 0)
	if head:
		head.look_at(target, Vector3.UP)
		from = head.global_position - head.global_transform.basis.z * 0.55
	game.spawn_arrow(from, target - from, 55.0, false, 0.0, null)
	Util.flash(game, target, Color(1.0, 0.7, 0.3), 0.16, 0.12)
	Global.sfx3("bow_release", global_position, -6.0, 0.12)


func zap_fx(pts: PackedVector3Array) -> void:
	var from := global_position + Vector3(0, 1.7, 0)
	for p in pts:
		Util.tracer(game, from, p, Color(0.4, 0.9, 1.0), 0.04, 0.12)
		Util.flash(game, p, Color(0.4, 0.9, 1.0), 0.3, 0.15)
	Global.sfx3("tesla", global_position, -4.0)


func spikes_fx() -> void:
	Global.sfx3("hit", global_position, -8.0)


# --- damage (server) ---

func take_damage(d: float) -> void:
	if not multiplayer.is_server():
		return
	hp -= d
	if hp <= 0.0:
		game.on_structure_destroyed(bid)
	else:
		game.on_structure_damaged(bid, hp)


func set_display_hp(h: float) -> void:
	hp = h
	Util.set_bar(bar, hp / max_hp)
