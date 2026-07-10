class_name GameWorld
extends Node3D
# Match manager. The server (peer 1 — also solo via OfflineMultiplayerPeer) is
# authoritative for phases, waves, enemies, credits, HP. Clients mirror state
# through RPCs. Client -> server requests go through the request_* helpers.

const BUILD_TIME := 40.0
const FIRST_BUILD_TIME := 15.0  # nothing to build with 0 starting credits
const TOWER_RADIUS := 7.0
const MAX_ALIVE := 60

var main: Node = null
var phase: int = Global.Phase.LOBBY
var wave := 0
var phase_time_left := 0.0
var credits: int = Global.START_CREDITS
var tower_hp := 1000.0
var tower_max_hp := 1000.0
var upgrades := {}

var players := {}        # peer -> PlayerAvatar
var player_names := {}   # peer -> String
var player_hp := {}      # peer -> float (server-authoritative, mirrored)
var last_damage := {}    # peer -> msec
var ready_peers := {}
var enemies := {}        # eid -> Enemy
var structures := {}     # bid -> Structure
var next_eid := 1
var next_bid := 1
var kills := 0

var wave_spawn_queue: Array = []
var wave_hp_mult := 1.0
var spawn_interval := 1.2
var spawn_timer := 0.0

var spawn_gates: Array = []
var tower: Node3D = null
var local_player: PlayerAvatar = null
var hud: HUD = null
var players_root: Node3D
var enemies_root: Node3D
var structures_root: Node3D

var _net_accum := 0.0
var _regen_accum := 0.0


func _ready() -> void:
	var info := MapBuilder.build(self)
	spawn_gates = info.gates
	tower = info.tower

	players_root = Node3D.new()
	players_root.name = "Players"
	add_child(players_root)
	enemies_root = Node3D.new()
	enemies_root.name = "Enemies"
	add_child(enemies_root)
	structures_root = Node3D.new()
	structures_root.name = "Structures"
	add_child(structures_root)

	hud = HUD.new()
	hud.game = self
	add_child(hud)

	if multiplayer.is_server():
		multiplayer.peer_connected.connect(_on_peer_connected)
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
		_register_player(1, Global.player_name)
		_start_build_phase(1)
	else:
		rpc_hello.rpc_id(1, Global.player_name)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func ui_blocking() -> bool:
	return hud != null and (hud.shop_open or hud.paused or phase == Global.Phase.GAME_OVER)


# ---------------- upgrade multipliers ----------------

func weapon_damage_mult() -> float:
	return 1.0 + 0.2 * upgrades.get("weapon_dmg", 0)


func fire_rate_mult() -> float:
	return 1.0 + 0.15 * upgrades.get("fire_rate", 0)


func turret_damage_mult() -> float:
	return 1.0 + 0.25 * upgrades.get("turret_dmg", 0)


func move_speed_mult() -> float:
	return 1.0 + 0.1 * upgrades.get("speed", 0)


func upgrade_cost(idx: int) -> int:
	var u: Dictionary = Global.UPGRADES[idx]
	if u.id == "repair" or u.get("once", false):
		return u.cost
	return int(u.cost * pow(1.35, upgrades.get(u.id, 0)))


func is_unlocked(t: int) -> bool:
	var def: Dictionary = Global.BUILDABLES[t]
	if int(def.get("unlock", 0)) == 0:
		return true
	return upgrades.get("unlock_" + String(def.id), 0) > 0


# ---------------- main loop (server) ----------------

func _physics_process(delta: float) -> void:
	if phase == Global.Phase.BUILD:
		phase_time_left = maxf(0.0, phase_time_left - delta)
	if not multiplayer.is_server():
		return
	if phase == Global.Phase.BUILD:
		if phase_time_left <= 0.0:
			_start_combat()
	elif phase == Global.Phase.COMBAT:
		_spawn_tick(delta)
		if wave_spawn_queue.is_empty() and enemies.is_empty():
			_wave_cleared()
		_net_accum += delta
		if _net_accum >= 0.1:
			_net_accum = 0.0
			_broadcast_enemy_state()
	_regen_tick(delta)


func _start_build_phase(next_wave: int) -> void:
	wave = next_wave
	ready_peers.clear()
	rpc_ready_state.rpc(0, players.size())
	var t := FIRST_BUILD_TIME if next_wave == 1 else BUILD_TIME
	rpc_set_phase.rpc(Global.Phase.BUILD, next_wave, t, 0)


func _start_combat() -> void:
	_queue_wave(wave)
	rpc_set_phase.rpc(Global.Phase.COMBAT, wave, 0.0, wave_spawn_queue.size())


func _queue_wave(w: int) -> void:
	var nplayers := maxi(1, players.size())
	var mult := 1.0 + 0.5 * (nplayers - 1)
	wave_hp_mult = 1.0 + 0.12 * (w - 1)
	spawn_interval = clampf(1.2 - w * 0.05, 0.4, 1.2)
	wave_spawn_queue.clear()
	# type index -> count; each type joins from a later wave
	var counts := {
		0: 4 + w * 2,                                        # grunts
		1: maxi(0, (w - 1) * 2),                             # runners, wave 2+
		2: 0 if w < 3 else 1 + int(float(w - 3) / 2.0),      # brutes, wave 3+
		3: 0 if w < 4 else 1 + int(float(w - 4) / 3.0),      # dragons, wave 4+
		4: 0 if w < 6 else 1 + int(float(w - 6) / 3.0),      # wizards, wave 6+
	}
	for t in counts:
		for i in int(counts[t] * mult):
			wave_spawn_queue.append(t)
	wave_spawn_queue.shuffle()
	if w % 5 == 0:  # boss waves — bosses spawn last (front of queue, popped last)
		for i in mini(3, int(w / 5.0)):
			wave_spawn_queue.push_front(5)
	spawn_timer = 1.5


func _spawn_tick(delta: float) -> void:
	if wave_spawn_queue.is_empty() or enemies.size() >= MAX_ALIVE:
		return
	spawn_timer -= delta
	if spawn_timer <= 0.0:
		spawn_timer = spawn_interval * randf_range(0.7, 1.3)
		var t: int = wave_spawn_queue.pop_back()
		var gate: Vector3 = spawn_gates[randi() % spawn_gates.size()]
		var pos: Vector3 = gate + Vector3(randf_range(-1.5, 1.5), 0.1, randf_range(-1.5, 1.5))
		var eid := next_eid
		next_eid += 1
		var hpm := wave_hp_mult
		if Global.ENEMY_TYPES[t].get("boss", false):
			hpm *= 1.0 + 0.5 * (maxi(1, players.size()) - 1)  # bosses scale with party size
		rpc_spawn_enemy.rpc(eid, t, pos, hpm, enemies.size() + wave_spawn_queue.size() + 1)


func _wave_cleared() -> void:
	var bonus := 60 + wave * 15
	_add_credits(bonus)
	for peer in player_hp.keys():
		player_hp[peer] = 100.0
		rpc_player_hp.rpc(peer, 100.0)
	_start_build_phase(wave + 1)


func _broadcast_enemy_state() -> void:
	if multiplayer.get_peers().is_empty() or enemies.is_empty():
		return
	var arr := PackedFloat32Array()
	for eid in enemies:
		var e: Enemy = enemies[eid]
		if is_instance_valid(e):
			arr.append(float(eid))
			arr.append(e.global_position.x)
			arr.append(e.global_position.y)
			arr.append(e.global_position.z)
			arr.append(e.rotation.y)
			arr.append(float(e.anim_flag))
			arr.append(maxf(e.hp, 0.0) / e.max_hp)
	rpc_enemy_state.rpc(arr)


func _regen_tick(delta: float) -> void:
	_regen_accum += delta
	if _regen_accum < 0.5:
		return
	_regen_accum = 0.0
	var now := Time.get_ticks_msec()
	for peer in player_hp:
		var hp: float = player_hp[peer]
		if hp > 0.0 and hp < 100.0 and now - last_damage.get(peer, 0) > 6000:
			player_hp[peer] = minf(100.0, hp + 4.0)
			rpc_player_hp.rpc(peer, player_hp[peer])


# ---------------- players / connection ----------------

func _on_peer_connected(_peer: int) -> void:
	pass  # wait for rpc_hello so we have a name


func _on_peer_disconnected(peer: int) -> void:
	if players.has(peer):
		rpc_remove_player.rpc(peer)
	ready_peers.erase(peer)
	player_hp.erase(peer)
	rpc_ready_state.rpc(ready_peers.size(), players.size())


@rpc("any_peer", "call_remote", "reliable")
func rpc_hello(pname: String) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	_send_snapshot(peer)
	_register_player(peer, pname)


func _register_player(peer: int, pname: String) -> void:
	player_hp[peer] = 100.0
	rpc_add_player.rpc(peer, pname, _spawn_pos(players.size()))
	rpc_ready_state.rpc(ready_peers.size(), players.size())


func _spawn_pos(idx: int) -> Vector3:
	var ang := PI / 2.0 * idx + PI / 4.0
	return Vector3(cos(ang) * 4.5, 1.6, sin(ang) * 4.5)


func _send_snapshot(peer: int) -> void:
	var pl := []
	for pid in players:
		if is_instance_valid(players[pid]):
			pl.append([pid, player_names.get(pid, "?"), players[pid].position])
	var st := []
	for bid in structures:
		var s: Structure = structures[bid]
		if is_instance_valid(s):
			st.append([bid, s.type_idx, s.position, s.rotation.y, s.hp])
	var en := []
	for eid in enemies:
		var e: Enemy = enemies[eid]
		if is_instance_valid(e):
			en.append([eid, e.type_idx, e.global_position, e.hp_mult])
	rpc_snapshot.rpc_id(peer, {
		"phase": phase, "wave": wave, "time_left": phase_time_left,
		"credits": credits, "tower_hp": tower_hp, "tower_max": tower_max_hp,
		"upgrades": upgrades, "players": pl, "structures": st, "enemies": en,
		"remaining": enemies.size() + wave_spawn_queue.size(),
	})


@rpc("authority", "call_remote", "reliable")
func rpc_snapshot(d: Dictionary) -> void:
	phase = d.phase
	wave = d.wave
	phase_time_left = d.time_left
	credits = d.credits
	tower_hp = d.tower_hp
	tower_max_hp = d.tower_max
	upgrades = d.upgrades
	for p in d.players:
		_create_player(p[0], p[1], p[2])
	for s in d.structures:
		_create_structure(s[0], s[1], s[2], s[3], s[4])
	for e in d.enemies:
		_create_enemy(e[0], e[1], e[2], e[3])
	tower.set_ratio(tower_hp / tower_max_hp)
	if phase == Global.Phase.COMBAT:
		Global.play_music("music_combat")
	else:
		Global.play_music("music_build")
	hud.set_remaining(d.remaining)
	hud.refresh_all()


@rpc("authority", "call_local", "reliable")
func rpc_add_player(peer: int, pname: String, pos: Vector3) -> void:
	if players.has(peer):
		return
	_create_player(peer, pname, pos)
	if hud and peer != multiplayer.get_unique_id():
		hud.msg("%s joined the defense" % pname)


func _create_player(peer: int, pname: String, pos: Vector3) -> void:
	if players.has(peer):
		return
	player_names[peer] = pname
	if not player_hp.has(peer):
		player_hp[peer] = 100.0
	var p := PlayerAvatar.new()
	p.setup(peer, peer == multiplayer.get_unique_id(), self, pname)
	p.position = pos
	players[peer] = p
	players_root.add_child(p)


@rpc("authority", "call_local", "reliable")
func rpc_remove_player(peer: int) -> void:
	if players.has(peer):
		if hud:
			hud.msg("%s left" % player_names.get(peer, "Player"))
		if is_instance_valid(players[peer]):
			players[peer].queue_free()
		players.erase(peer)
	player_names.erase(peer)
	player_hp.erase(peer)


# ---------------- phase sync ----------------

@rpc("authority", "call_local", "reliable")
func rpc_set_phase(p: int, w: int, duration: float, remaining: int) -> void:
	var prev := phase
	phase = p
	wave = w
	phase_time_left = duration
	if hud == null:
		return
	if p == Global.Phase.BUILD:
		Global.play_music("music_build")
		if prev == Global.Phase.COMBAT:
			Global.sfx("wave_clear", -4.0)
			hud.msg("WAVE %d CLEARED — bonus paid" % (w - 1), true)
		hud.msg("Build phase: place defenses, buy upgrades (TAB)")
	elif p == Global.Phase.COMBAT:
		Global.play_music("music_combat")
		Global.sfx("wave_start", -4.0)
		hud.msg("WAVE %d INCOMING" % w, true)
		hud.set_remaining(remaining)
	hud.refresh_phase()


@rpc("authority", "call_local", "reliable")
func rpc_ready_state(n: int, total: int) -> void:
	if hud:
		hud.set_ready(n, total)


func request_wave_ready() -> void:
	if multiplayer.is_server():
		_srv_ready(1)
	else:
		rpc_toggle_ready.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func rpc_toggle_ready() -> void:
	if multiplayer.is_server():
		_srv_ready(multiplayer.get_remote_sender_id())


func _srv_ready(sender: int) -> void:
	if phase != Global.Phase.BUILD:
		return
	if ready_peers.has(sender):
		ready_peers.erase(sender)
	else:
		ready_peers[sender] = true
	rpc_ready_state.rpc(ready_peers.size(), players.size())
	if ready_peers.size() >= players.size():
		phase_time_left = 0.0


# ---------------- enemies ----------------

@rpc("authority", "call_local", "reliable")
func rpc_spawn_enemy(eid: int, t: int, pos: Vector3, hpm: float, remaining: int) -> void:
	_create_enemy(eid, t, pos, hpm)
	if Global.ENEMY_TYPES[t].get("boss", false):
		if hud:
			hud.msg("A %s HAS EMERGED!" % String(Global.ENEMY_TYPES[t].name).to_upper(), true)
		Global.sfx3("roar", pos, 2.0, 0.08)
	if hud:
		hud.set_remaining(remaining)


func _create_enemy(eid: int, t: int, pos: Vector3, hpm: float) -> void:
	if enemies.has(eid):
		return
	var e := Enemy.new()
	e.setup(eid, t, self, hpm)
	e.position = pos
	enemies[eid] = e
	enemies_root.add_child(e)


@rpc("authority", "call_remote", "unreliable_ordered")
func rpc_enemy_state(arr: PackedFloat32Array) -> void:
	var n := arr.size() / 7
	for i in n:
		var o := i * 7
		var eid := int(arr[o])
		if enemies.has(eid):
			var e: Enemy = enemies[eid]
			if is_instance_valid(e):
				e.set_net(Vector3(arr[o + 1], arr[o + 2], arr[o + 3]), arr[o + 4], int(arr[o + 5]), arr[o + 6])


func on_enemy_killed(eid: int, reward: int) -> void:
	kills += 1
	_add_credits(reward)
	var rem := enemies.size() - 1 + wave_spawn_queue.size()
	rpc_enemy_died.rpc(eid, rem)


@rpc("authority", "call_local", "reliable")
func rpc_enemy_died(eid: int, remaining: int) -> void:
	if enemies.has(eid):
		var e: Enemy = enemies[eid]
		enemies.erase(eid)
		if is_instance_valid(e):
			Util.flash(self, e.global_position + Vector3(0, 0.8, 0), Color(1.0, 0.4, 0.1), 0.8, 0.25)
			Global.sfx3("die", e.global_position, -6.0, 0.12)
			e.start_death()
	if hud:
		hud.set_remaining(remaining)


func report_hit(eid: int, dmg: float) -> void:
	if multiplayer.is_server():
		_srv_hit(eid, dmg)
	else:
		rpc_hit_enemy.rpc_id(1, eid, dmg)


@rpc("any_peer", "call_remote", "reliable")
func rpc_hit_enemy(eid: int, dmg: float) -> void:
	if multiplayer.is_server():
		_srv_hit(eid, clampf(dmg, 0.0, 100.0))


func _srv_hit(eid: int, dmg: float) -> void:
	if enemies.has(eid):
		var e: Enemy = enemies[eid]
		if is_instance_valid(e):
			e.take_damage(dmg)


# ---------------- tower & player damage (server) ----------------

func damage_tower(d: float) -> void:
	if phase == Global.Phase.GAME_OVER:
		return
	tower_hp = maxf(0.0, tower_hp - d)
	rpc_tower_hp.rpc(tower_hp, tower_max_hp, true)
	if tower_hp <= 0.0:
		rpc_game_over.rpc(wave)


@rpc("authority", "call_local", "reliable")
func rpc_tower_hp(hp: float, maxhp: float, was_hit: bool) -> void:
	tower_hp = hp
	tower_max_hp = maxhp
	if tower:
		tower.set_ratio(hp / maxhp)
	if hud:
		hud.refresh_tower()
		if was_hit:
			hud.tower_hit_feedback()


func damage_player(peer: int, d: float) -> void:
	if player_hp.get(peer, 0.0) <= 0.0:
		return
	player_hp[peer] = maxf(0.0, player_hp[peer] - d)
	last_damage[peer] = Time.get_ticks_msec()
	rpc_player_hp.rpc(peer, player_hp[peer])
	if player_hp[peer] <= 0.0:
		rpc_player_died.rpc(peer)
		get_tree().create_timer(6.0).timeout.connect(_do_respawn.bind(peer))


func _do_respawn(peer: int) -> void:
	if phase == Global.Phase.GAME_OVER or not players.has(peer):
		return
	player_hp[peer] = 100.0
	rpc_player_hp.rpc(peer, 100.0)
	rpc_player_respawn.rpc(peer, _spawn_pos(players.keys().find(peer)))


@rpc("authority", "call_local", "reliable")
func rpc_player_hp(peer: int, hp: float) -> void:
	player_hp[peer] = hp
	if peer == multiplayer.get_unique_id() and hud:
		hud.set_player_hp(hp)


@rpc("authority", "call_local", "reliable")
func rpc_player_died(peer: int) -> void:
	if players.has(peer) and is_instance_valid(players[peer]):
		players[peer].set_dead(true)
	if hud:
		if peer == multiplayer.get_unique_id():
			hud.show_death(6.0)
			Global.sfx("gameover", -14.0, 0.0)
		else:
			hud.msg("%s is down!" % player_names.get(peer, "Player"))


@rpc("authority", "call_local", "reliable")
func rpc_player_respawn(peer: int, pos: Vector3) -> void:
	if players.has(peer) and is_instance_valid(players[peer]):
		var p: PlayerAvatar = players[peer]
		p.set_dead(false)
		p.position = pos
		p.net_pos = pos
		p.velocity = Vector3.ZERO
	if peer == multiplayer.get_unique_id() and hud:
		hud.hide_death()
		hud.set_player_hp(100.0)
		Global.sfx("respawn", -6.0)


# ---------------- credits, building, upgrades ----------------

func _add_credits(n: int) -> void:
	credits += n
	rpc_set_credits.rpc(credits)


@rpc("authority", "call_local", "reliable")
func rpc_set_credits(c: int) -> void:
	credits = c
	if hud:
		hud.refresh_credits()
		hud.refresh_shop()


func placement_valid(t: int, pos: Vector3) -> bool:
	if pos.y < -0.5 or pos.y > 2.5:
		return false
	var bound := MapBuilder.ARENA_HALF - 4.0
	if absf(pos.x) > bound or absf(pos.z) > bound:
		return false
	var flat := Vector2(pos.x, pos.z)
	if flat.length() < 4.5:
		return false
	for g in spawn_gates:
		if flat.distance_to(Vector2(g.x, g.z)) < 6.5:
			return false
	var r: float = Structure.STATS[t].radius
	for bid in structures:
		var s: Structure = structures[bid]
		if is_instance_valid(s):
			if flat.distance_to(Vector2(s.global_position.x, s.global_position.z)) < r + s.radius + 0.2:
				return false
	return true


func request_place(t: int, pos: Vector3, yrot: float) -> void:
	if multiplayer.is_server():
		_srv_place(t, pos, yrot, 1)
	else:
		rpc_request_place.rpc_id(1, t, pos, yrot)


@rpc("any_peer", "call_remote", "reliable")
func rpc_request_place(t: int, pos: Vector3, yrot: float) -> void:
	if multiplayer.is_server():
		_srv_place(t, pos, yrot, multiplayer.get_remote_sender_id())


func _srv_place(t: int, pos: Vector3, yrot: float, sender: int) -> void:
	if phase == Global.Phase.GAME_OVER or t < 0 or t >= Global.BUILDABLES.size():
		return
	if not is_unlocked(t):
		_deny(sender, "%s is locked — unlock it in the shop (TAB)" % Global.BUILDABLES[t].name)
		return
	var cost: int = Global.BUILDABLES[t].cost
	if credits < cost:
		_deny(sender, "Not enough credits")
		return
	if not placement_valid(t, pos):
		_deny(sender, "Can't build there")
		return
	credits -= cost
	rpc_set_credits.rpc(credits)
	var bid := next_bid
	next_bid += 1
	rpc_do_place.rpc(bid, t, pos, yrot)


@rpc("authority", "call_local", "reliable")
func rpc_do_place(bid: int, t: int, pos: Vector3, yrot: float) -> void:
	_create_structure(bid, t, pos, yrot, -1.0)
	Global.sfx3("place", pos, -2.0)


func _create_structure(bid: int, t: int, pos: Vector3, yrot: float, hp: float) -> void:
	if structures.has(bid):
		return
	var s := Structure.new()
	s.setup(bid, t, self)
	s.override_hp = hp
	s.position = pos
	s.rotation.y = yrot
	structures[bid] = s
	structures_root.add_child(s)


func on_structure_damaged(bid: int, hp: float) -> void:
	rpc_structure_hp.rpc(bid, hp)


@rpc("authority", "call_local", "reliable")
func rpc_structure_hp(bid: int, hp: float) -> void:
	if structures.has(bid) and is_instance_valid(structures[bid]):
		structures[bid].set_display_hp(hp)


func on_structure_destroyed(bid: int) -> void:
	rpc_structure_destroyed.rpc(bid)


@rpc("authority", "call_local", "reliable")
func rpc_structure_destroyed(bid: int) -> void:
	if structures.has(bid):
		var s: Structure = structures[bid]
		structures.erase(bid)
		if is_instance_valid(s):
			Util.flash(self, s.global_position + Vector3(0, 0.7, 0), Color(0.9, 0.5, 0.2), 1.0, 0.3)
			Global.sfx3("die", s.global_position, -8.0, 0.2)
			s.queue_free()


func _deny(peer: int, reason: String) -> void:
	if peer == 1:
		rpc_deny(reason)
	else:
		rpc_deny.rpc_id(peer, reason)


@rpc("authority", "call_remote", "reliable")
func rpc_deny(reason: String) -> void:
	Global.sfx("deny", -6.0)
	if hud:
		hud.msg(reason)


func request_buy(idx: int) -> void:
	if multiplayer.is_server():
		_srv_buy(idx, 1)
	else:
		rpc_request_buy.rpc_id(1, idx)


@rpc("any_peer", "call_remote", "reliable")
func rpc_request_buy(idx: int) -> void:
	if multiplayer.is_server():
		_srv_buy(idx, multiplayer.get_remote_sender_id())


func _srv_buy(idx: int, sender: int) -> void:
	if phase == Global.Phase.GAME_OVER or idx < 0 or idx >= Global.UPGRADES.size():
		return
	var id: String = Global.UPGRADES[idx].id
	if Global.UPGRADES[idx].get("once", false) and upgrades.get(id, 0) > 0:
		_deny(sender, "Already unlocked")
		return
	var cost := upgrade_cost(idx)
	if credits < cost:
		_deny(sender, "Not enough credits")
		return
	if id == "repair" and tower_hp >= tower_max_hp:
		_deny(sender, "Tower already at full HP")
		return
	credits -= cost
	rpc_set_credits.rpc(credits)
	if id == "repair":
		tower_hp = minf(tower_max_hp, tower_hp + tower_max_hp * 0.3)
		rpc_tower_hp.rpc(tower_hp, tower_max_hp, false)
	elif id == "tower_hp":
		tower_max_hp += 250.0
		tower_hp += 250.0
		rpc_tower_hp.rpc(tower_hp, tower_max_hp, false)
	if id != "repair":
		upgrades[id] = upgrades.get(id, 0) + 1
	rpc_upgrades.rpc(upgrades)


@rpc("authority", "call_local", "reliable")
func rpc_upgrades(u: Dictionary) -> void:
	upgrades = u
	Global.sfx("buy", -4.0)
	if hud:
		hud.refresh_shop()


# ---------------- game over ----------------

@rpc("authority", "call_local", "reliable")
func rpc_game_over(w: int) -> void:
	phase = Global.Phase.GAME_OVER
	Global.stop_music()
	Global.sfx("gameover", -2.0)
	if hud:
		hud.show_game_over(w)


# ---------------- shared state streams ----------------

@rpc("any_peer", "call_remote", "unreliable_ordered")
func rpc_player_state(pos: Vector3, yaw: float, pitch: float) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if players.has(sender):
		var p: PlayerAvatar = players[sender]
		if is_instance_valid(p) and not p.is_local:
			p.net_pos = pos
			p.net_yaw = yaw
			p.net_pitch = pitch


func spawn_arrow(from: Vector3, dir: Vector3, speed: float, damaging: bool, dmg: float, shooter: Node3D) -> void:
	var a := Arrow.new()
	a.game = self
	a.damaging = damaging
	a.dmg = dmg
	a.shooter = shooter
	add_child(a)
	a.global_position = from
	a.vel = dir.normalized() * speed
	a.orient()


@rpc("any_peer", "call_remote", "unreliable")
func rpc_arrow_fx(from: Vector3, dir: Vector3, speed: float) -> void:
	spawn_arrow(from, dir, speed, false, 0.0, null)
	Global.sfx3("bow_release", from, -12.0, 0.08)


# Wizard spellcasting: the bolt flies for 0.8s, then the tower takes the hit.
func mage_cast(from: Vector3, dmg: float) -> void:
	rpc_magic_bolt.rpc(from, Vector3(0, 4.8, 0))
	get_tree().create_timer(0.8).timeout.connect(_magic_impact.bind(dmg))


func _magic_impact(dmg: float) -> void:
	if phase != Global.Phase.GAME_OVER:
		damage_tower(dmg)


@rpc("authority", "call_local", "unreliable")
func rpc_magic_bolt(from: Vector3, to: Vector3) -> void:
	var orb := Util.sphere_mesh(0.24, Util.unshaded_mat(Color(0.75, 0.4, 1.0)))
	add_child(orb)
	orb.global_position = from
	var tw := orb.create_tween()
	tw.tween_property(orb, "global_position", to, 0.8)
	tw.tween_callback(func() -> void:
		Util.flash(self, to, Color(0.75, 0.4, 1.0), 0.5, 0.2)
		orb.queue_free())
	Global.sfx3("magic", from, -6.0, 0.12)


@rpc("authority", "call_local", "unreliable")
func rpc_turret_fire(bid: int, target: Vector3) -> void:
	if structures.has(bid) and is_instance_valid(structures[bid]):
		structures[bid].fire_fx(target)


@rpc("authority", "call_local", "unreliable")
func rpc_tesla_zap(bid: int, pts: PackedVector3Array) -> void:
	if structures.has(bid) and is_instance_valid(structures[bid]):
		structures[bid].zap_fx(pts)


@rpc("authority", "call_local", "unreliable")
func rpc_spikes_fx(bid: int) -> void:
	if structures.has(bid) and is_instance_valid(structures[bid]):
		structures[bid].spikes_fx()


# ---------------- helpers ----------------

func nearest_alive_player(pos: Vector3, max_d: float) -> Array:
	var best: Array = []
	var bd := max_d * max_d
	for peer in players:
		if player_hp.get(peer, 0.0) <= 0.0:
			continue
		var p: PlayerAvatar = players[peer]
		if not is_instance_valid(p):
			continue
		var d := pos.distance_squared_to(p.global_position)
		if d < bd:
			bd = d
			best = [peer, p]
	return best
