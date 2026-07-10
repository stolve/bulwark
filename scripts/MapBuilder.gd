class_name MapBuilder
extends Object
# Builds the whole arena procedurally. Uses a fixed RNG seed so every
# peer constructs an identical map locally (nothing map-related is networked).

const ARENA_HALF := 75.0
const PLATFORM_R := 7.0

static func build(game: Node3D) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7

	_environment(game)
	_terrain(game)
	_ground(game)
	_boundary(game)
	var gates := _gates(game)
	var tower := _tower(game)
	_scatter(game, rng)
	_lamps(game)
	return {"gates": gates, "tower": tower}


static func _environment(game: Node3D) -> void:
	var env := Environment.new()
	var sky := Sky.new()
	const SKY_TEX := "res://assets/textures/sky_2k.hdr"
	if ResourceLoader.exists(SKY_TEX):
		var pano := PanoramaSkyMaterial.new()
		pano.panorama = load(SKY_TEX)
		sky.sky_material = pano
	else:
		var skymat := ProceduralSkyMaterial.new()
		skymat.sky_top_color = Color(0.25, 0.45, 0.75)
		skymat.sky_horizon_color = Color(0.70, 0.78, 0.88)
		skymat.ground_bottom_color = Color(0.25, 0.30, 0.20)
		skymat.ground_horizon_color = Color(0.60, 0.65, 0.60)
		sky.sky_material = skymat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.fog_enabled = true
	env.fog_light_color = Color(0.75, 0.81, 0.90)
	env.fog_density = 0.0012
	env.fog_sky_affect = 0.15
	var we := WorldEnvironment.new()
	we.environment = env
	game.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 38, 0)
	sun.light_energy = 1.25
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = true
	game.add_child(sun)


# Meadow terrain: flat grass across the arena, mountain ring outside the
# walls. Visual only — an invisible collision box is the real floor, so
# gameplay and headless runs are identical with or without the extension.
static func _terrain(game: Node3D) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if not ClassDB.class_exists("Terrain3D"):
		return
	var terrain: Node3D = ClassDB.instantiate("Terrain3D")
	terrain.name = "Terrain"
	terrain.region_size = 256
	terrain.vertex_spacing = 1.0
	terrain.collision_mode = ClassDB.class_get_integer_constant("Terrain3DCollision", "DISABLED")
	game.add_child(terrain)
	var mat: Resource = ClassDB.instantiate("Terrain3DMaterial")
	terrain.material = mat
	var assets: Resource = ClassDB.instantiate("Terrain3DAssets")
	terrain.assets = assets
	if ClassDB.class_exists("Terrain3DTextureAsset") \
			and ResourceLoader.exists("res://assets/textures/grass_diff.jpg"):
		var grass: Resource = ClassDB.instantiate("Terrain3DTextureAsset")
		grass.name = "grass"
		grass.id = 0
		grass.albedo_texture = load("res://assets/textures/grass_diff.jpg")
		grass.normal_texture = load("res://assets/textures/grass_nor.jpg")
		grass.albedo_color = Color(0.60, 0.85, 0.50)  # push the leafy litter toward meadow green
		grass.uv_scale = 0.1
		assets.set_texture(0, grass)
		if ResourceLoader.exists("res://assets/textures/rock_diff.jpg"):
			var rock: Resource = ClassDB.instantiate("Terrain3DTextureAsset")
			rock.name = "rock"
			rock.id = 1
			rock.albedo_texture = load("res://assets/textures/rock_diff.jpg")
			rock.normal_texture = load("res://assets/textures/rock_nor.jpg")
			rock.uv_scale = 0.05
			assets.set_texture(1, rock)
			mat.auto_shader = false  # control maps: base texture (grass) everywhere
		assets.update_texture_list()

	# Heightmap at 1 vertex per meter, imported at the exact world corner —
	# flat meadow (y=0) inside the walls, ridged mountains rising outside.
	# Fixed seed = identical on every peer.
	var noise := FastNoiseLite.new()
	noise.seed = 11
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	var heights := PackedFloat32Array()
	heights.resize(512 * 512)
	var img := Image.create(512, 512, false, Image.FORMAT_RF)
	for py in 512:
		for px in 512:
			var wx := -256.0 + px
			var wz := -256.0 + py
			var d := maxf(absf(wx), absf(wz))
			var h := 0.0
			if d > ARENA_HALF + 8.0:
				var ramp := clampf((d - ARENA_HALF - 8.0) / 105.0, 0.0, 1.0)
				var n := absf(noise.get_noise_2d(wx, wz))
				h = pow(ramp, 1.6) * (5.0 + 55.0 * n)
			heights[py * 512 + px] = h
			img.set_pixel(px, py, Color(h, 0, 0))

	# Control map: blend the rock texture onto steep slopes, grass on flats.
	var has_rock: bool = assets.get_texture_count() > 1
	var ctrl := Image.create(512, 512, false, Image.FORMAT_RF)
	for py in 512:
		for px in 512:
			var blend := 0
			if has_rock:
				var xm := heights[py * 512 + maxi(px - 1, 0)]
				var xp := heights[py * 512 + mini(px + 1, 511)]
				var zm := heights[maxi(py - 1, 0) * 512 + px]
				var zp := heights[mini(py + 1, 511) * 512 + px]
				var grade := Vector2((xp - xm) * 0.5, (zp - zm) * 0.5).length()
				blend = int(clampf((grade - 0.35) / 0.55, 0.0, 1.0) * 255.0)
			var c: int = Terrain3DUtil.enc_base(0) | Terrain3DUtil.enc_overlay(1) | Terrain3DUtil.enc_blend(blend)
			ctrl.set_pixel(px, py, Color(Terrain3DUtil.as_float(c), 0, 0))
	terrain.get_data().import_images([img, ctrl, null], Vector3(-256, 0, -256), 0.0, 1.0)


# Triplanar rock material shared by caves, boulders and walls.
static func _rock_material(texture_scale: float = 0.15) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.roughness = 1.0
	if ResourceLoader.exists("res://assets/textures/rock_diff.jpg"):
		m.albedo_texture = load("res://assets/textures/rock_diff.jpg")
		m.normal_enabled = true
		m.normal_texture = load("res://assets/textures/rock_nor.jpg")
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * texture_scale
	else:
		m.albedo_color = Color(0.45, 0.44, 0.42)
	return m


static func _ground(game: Node3D) -> void:
	# Invisible floor collider — the Terrain3D meadow is the visible ground,
	# but physics always stands on this box (works headless too).
	var body := StaticBody3D.new()
	body.collision_layer = Global.L_WORLD
	body.collision_mask = 0
	Util.add_collider_box(body, Vector3(ARENA_HALF * 2 + 40, 1, ARENA_HALF * 2 + 40), Vector3(0, -0.5, 0))
	game.add_child(body)
	if DisplayServer.get_name() == "headless" or not ClassDB.class_exists("Terrain3D"):
		# no terrain visuals available: show a plain grass-colored plane
		var mi := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(ARENA_HALF * 2, ARENA_HALF * 2)
		mi.mesh = pm
		mi.material_override = Util.mat(Color(0.25, 0.38, 0.18), Color.BLACK, 1.0, 1.0)
		body.add_child(mi)


static func _boundary(game: Node3D) -> void:
	var wall_mat := _rock_material(0.07)
	var strip_mat := Util.mat(Color(0.5, 0.45, 0.38), Color(1.0, 0.75, 0.35), 0.5)
	var sides := [
		[Vector3(0, 3, -ARENA_HALF), Vector3(ARENA_HALF * 2, 6, 1)],
		[Vector3(0, 3, ARENA_HALF), Vector3(ARENA_HALF * 2, 6, 1)],
		[Vector3(-ARENA_HALF, 3, 0), Vector3(1, 6, ARENA_HALF * 2)],
		[Vector3(ARENA_HALF, 3, 0), Vector3(1, 6, ARENA_HALF * 2)],
	]
	for s in sides:
		var body := StaticBody3D.new()
		body.collision_layer = Global.L_WORLD
		body.collision_mask = 0
		body.position = s[0]
		Util.add_collider_box(body, s[1])
		body.add_child(Util.box_mesh(s[1], wall_mat))
		var strip_size: Vector3 = s[1]
		strip_size.y = 0.15
		body.add_child(Util.box_mesh(strip_size, strip_mat, Vector3(0, s[1].y * 0.5, 0)))
		game.add_child(body)


static func _gates(game: Node3D) -> Array:
	# Rocky cave mouths the attackers crawl out of. Local -Z faces the tower.
	var gates: Array = []
	var rock_mat := _rock_material(0.18)
	var dark_mat := StandardMaterial3D.new()
	dark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dark_mat.albedo_color = Color(0.02, 0.015, 0.02)
	var dirs := [Vector3(0, 0, -1), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(1, 0, 0)]
	for d in dirs:
		var cave := Node3D.new()
		game.add_child(cave)
		cave.look_at_from_position(d * (ARENA_HALF - 4.0), Vector3.ZERO, Vector3.UP)

		var shell := StaticBody3D.new()
		shell.collision_layer = Global.L_WORLD
		shell.collision_mask = 0
		cave.add_child(shell)
		# leaning jamb rocks, lintel and back cap (solid)
		var solids := [
			[Vector3(-4.0, 2.5, 0), Vector3(3.4, 5.0, 6.0), 0.28],
			[Vector3(4.0, 2.5, 0), Vector3(3.4, 5.0, 6.0), -0.28],
			[Vector3(0, 5.5, 0.2), Vector3(11.0, 2.6, 6.0), 0.0],
			[Vector3(0, 3.0, 3.6), Vector3(9.0, 7.0, 2.0), 0.0],
		]
		for s in solids:
			var mesh := Util.box_mesh(s[1], rock_mat, s[0])
			mesh.rotation.y = s[2]
			shell.add_child(mesh)
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = s[1]
			cs.shape = bs
			cs.position = s[0]
			cs.rotation.y = s[2]
			shell.add_child(cs)
		# decorative boulders piled on the shell
		var boulders := [
			[Vector3(-3.6, 5.6, 1.4), 2.3], [Vector3(3.5, 5.9, 0.9), 2.1],
			[Vector3(0.2, 6.9, 2.2), 2.7], [Vector3(-5.6, 1.0, -1.4), 1.7],
			[Vector3(5.4, 0.8, -1.0), 1.5],
		]
		for b in boulders:
			cave.add_child(Util.sphere_mesh(b[1], rock_mat, b[0], Vector3(1.0, 0.72, 1.0)))
		# pitch-black interior the enemies emerge from
		cave.add_child(Util.box_mesh(Vector3(5.2, 4.4, 3.2), dark_mat, Vector3(0, 2.1, 1.2)))
		# ember glow flanking the mouth
		for k in [-1, 1]:
			cave.add_child(Util.sphere_mesh(0.15,
				Util.mat(Color(1.0, 0.5, 0.15), Color(1.0, 0.45, 0.1), 3.0),
				Vector3(2.8 * k, 3.4, -2.4)))
			var li := OmniLight3D.new()
			li.position = Vector3(2.8 * k, 3.2, -2.0)
			li.omni_range = 8.0
			li.light_energy = 1.3
			li.light_color = Color(1.0, 0.55, 0.25)
			cave.add_child(li)
		gates.append(d * (ARENA_HALF - 5.0) + Vector3(0, 0.2, 0))
	return gates


static func _tower(game: Node3D) -> Node3D:
	# Raised platform
	var plat := StaticBody3D.new()
	plat.collision_layer = Global.L_WORLD
	plat.collision_mask = 0
	Util.add_collider_cyl(plat, PLATFORM_R, 0.6, Vector3(0, 0.3, 0))
	var plat_mat := _rock_material(0.12)
	plat.add_child(Util.cyl_mesh(PLATFORM_R, PLATFORM_R, 0.6, plat_mat, Vector3(0, 0.3, 0)))
	var ring_mat := Util.mat(Color(0.5, 0.40, 0.28), Color(1.0, 0.7, 0.3), 0.7)
	plat.add_child(Util.torus_mesh(PLATFORM_R - 0.25, PLATFORM_R, ring_mat, Vector3(0, 0.62, 0)))
	game.add_child(plat)

	# Access ramps at the four diagonals
	var ramp_mat := _rock_material(0.1)
	for i in 4:
		var ang := PI / 4.0 + i * PI / 2.0
		var dir := Vector3(cos(ang), 0, sin(ang))
		var ramp := StaticBody3D.new()
		ramp.collision_layer = Global.L_WORLD
		ramp.collision_mask = 0
		ramp.position = dir * (PLATFORM_R + 1.6) + Vector3(0, 0.1, 0)
		ramp.look_at_from_position(ramp.position, Vector3(0, 0.1, 0), Vector3.UP)
		ramp.rotation.x = -0.16
		Util.add_collider_box(ramp, Vector3(3.0, 0.25, 4.6))
		ramp.add_child(Util.box_mesh(Vector3(3.0, 0.25, 4.6), ramp_mat))
		game.add_child(ramp)

	# The tower itself
	var tower := StaticBody3D.new()
	tower.set_script(load("res://scripts/Tower.gd"))
	tower.position = Vector3(0, 0.6, 0)
	game.add_child(tower)
	return tower


static func _scatter(game: Node3D, rng: RandomNumberGenerator) -> void:
	var rock_mat := _rock_material(0.25)
	var placed: Array = []
	var tries := 0
	var reach := ARENA_HALF - 9.0
	while placed.size() < 28 and tries < 500:
		tries += 1
		var p := Vector3(rng.randf_range(-reach, reach), 0, rng.randf_range(-reach, reach))
		var flat := Vector2(p.x, p.z)
		if flat.length() < 13.0:
			continue
		if absf(p.x) < 6.0 or absf(p.z) < 6.0:
			continue  # keep gate lanes clear
		var ok := true
		for q in placed:
			if flat.distance_to(q) < 7.5:
				ok = false
				break
		if not ok:
			continue
		placed.append(flat)
		_rock_formation(game, rng, p, rock_mat)


# A climbable cluster of boulders: big formations get progressively smaller
# step rocks beside them so players can hop to the top.
static func _rock_formation(game: Node3D, rng: RandomNumberGenerator, pos: Vector3, mat: Material) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = Global.L_WORLD
	body.collision_mask = 0
	body.position = pos
	body.rotation.y = rng.randf_range(0.0, TAU)
	var count := 1 + (rng.randi() % 3)
	var r: float
	match count:
		1:
			r = rng.randf_range(0.55, 0.85)
		2:
			r = rng.randf_range(0.9, 1.3)
		_:
			r = rng.randf_range(1.3, 1.9)
	var offset := Vector3.ZERO
	for i in count:
		var ys := rng.randf_range(0.55, 0.68)
		var top := r * ys * 1.5
		body.add_child(Util.sphere_mesh(r, mat, offset + Vector3(0, r * ys * 0.5, 0),
			Vector3(rng.randf_range(0.9, 1.15), ys, rng.randf_range(0.9, 1.15))))
		var cs := CollisionShape3D.new()
		var sh := SphereShape3D.new()
		sh.radius = r * 0.72
		cs.shape = sh
		cs.position = offset + Vector3(0, top - r * 0.72, 0)
		body.add_child(cs)
		offset += Vector3(r * 1.05, 0, rng.randf_range(-0.5, 0.5))
		r *= 0.62
	game.add_child(body)


static func _lamps(game: Node3D) -> void:
	# Torch posts around the tower
	var pole_mat := Util.mat(Color(0.30, 0.19, 0.10), Color.BLACK, 1.0, 0.9)
	var flame_mat := Util.mat(Color(1.0, 0.6, 0.2), Color(1.0, 0.55, 0.15), 2.8)
	for i in 4:
		var ang := PI / 4.0 + i * PI / 2.0
		var pos := Vector3(cos(ang), 0, sin(ang)) * 14.0
		var lamp := Node3D.new()
		lamp.position = pos
		lamp.add_child(Util.cyl_mesh(0.07, 0.11, 3.2, pole_mat, Vector3(0, 1.6, 0)))
		lamp.add_child(Util.cyl_mesh(0.13, 0.10, 0.22, pole_mat, Vector3(0, 3.28, 0)))
		lamp.add_child(Util.sphere_mesh(0.18, flame_mat, Vector3(0, 3.5, 0), Vector3(0.8, 1.25, 0.8)))
		var li := OmniLight3D.new()
		li.position = Vector3(0, 3.5, 0)
		li.omni_range = 14.0
		li.light_energy = 1.6
		li.light_color = Color(1.0, 0.7, 0.4)
		lamp.add_child(li)
		game.add_child(lamp)
