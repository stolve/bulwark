extends Node
# Entry point: main menu, network setup (solo / host / join), and the headless
# autotest used for automated smoke-testing (run with: -- --autotest).

const GOLD := Color(0.95, 0.75, 0.35)
const CREAM := Color(0.93, 0.88, 0.78)

var game: GameWorld = null
var menu: CanvasLayer
var status_label: Label
var name_edit: LineEdit
var ip_edit: LineEdit
var menu_bg: Node3D = null
var menu_cam: Camera3D = null
var main_buttons: VBoxContainer
var coop_panel: PanelContainer
var help_panel: PanelContainer


func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_connected_ok)
	multiplayer.connection_failed.connect(_on_connected_fail)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	_build_menu()
	Global.play_music("music_menu")

	var args := OS.get_cmdline_user_args()
	if "--autotest" in args:
		_run_autotest()
	elif "--host-test" in args:
		_run_host_test()
	elif "--join-test" in args:
		_run_join_test()
	elif "--host" in args:
		_start_host()
	elif "--join" in args:
		_start_join("127.0.0.1")


# ---------------- title screen ----------------

func _label(text: String, fsize: int, color: Color = CREAM) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", fsize)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.01, 0.9))
	l.add_theme_constant_override("outline_size", 6)
	return l


func _menu_stylebox(bg: Color, border_alpha: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(6)
	sb.border_color = Color(GOLD.r, GOLD.g, GOLD.b, border_alpha)
	sb.set_border_width_all(2)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb


func _button(text: String, cb: Callable, wide: bool = true) -> Button:
	var b := Button.new()
	b.text = text
	if wide:
		b.custom_minimum_size = Vector2(320, 52)
	b.add_theme_font_size_override("font_size", 20)
	b.add_theme_color_override("font_color", CREAM)
	b.add_theme_color_override("font_hover_color", Color(1.0, 0.95, 0.8))
	b.add_theme_stylebox_override("normal", _menu_stylebox(Color(0.13, 0.09, 0.05, 0.85), 0.45))
	b.add_theme_stylebox_override("hover", _menu_stylebox(Color(0.22, 0.15, 0.08, 0.9), 0.9))
	b.add_theme_stylebox_override("pressed", _menu_stylebox(Color(0.09, 0.06, 0.03, 0.95), 1.0))
	b.pressed.connect(func() -> void:
		Global.sfx("click", -4.0)
		cb.call())
	return b


func _panelbox() -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _menu_stylebox(Color(0.10, 0.07, 0.04, 0.93), 0.6))
	return p


func _build_menu_bg() -> void:
	# Live 3D backdrop: the arena itself with a slowly orbiting camera.
	if DisplayServer.get_name() == "headless" or menu_bg != null:
		return
	menu_bg = Node3D.new()
	add_child(menu_bg)
	MapBuilder.build(menu_bg)
	menu_cam = Camera3D.new()
	menu_cam.fov = 60
	menu_bg.add_child(menu_cam)
	menu_cam.current = true


func _process(_delta: float) -> void:
	if menu_bg != null and menu.visible:
		var t := Time.get_ticks_msec() / 1000.0 * 0.07
		menu_cam.global_position = Vector3(cos(t) * 46.0, 17.0, sin(t) * 46.0)
		menu_cam.look_at(Vector3(0, 5, 0))


func _build_menu() -> void:
	menu = CanvasLayer.new()
	menu.layer = 5
	add_child(menu)
	_build_menu_bg()

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu.add_child(root)

	# soft dark shade so the UI reads over the moving 3D backdrop
	var shade := ColorRect.new()
	shade.color = Color(0.03, 0.02, 0.01, 0.38) if menu_bg != null else Color(0.06, 0.045, 0.025, 1.0)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(shade)

	var title_box := VBoxContainer.new()
	var title := _label("B U L W A R K", 92, GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_constant_override("outline_size", 14)
	title_box.add_child(title)
	var sub := _label("Defend the tower · first-person · 1-4 player co-op", 20)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_box.add_child(sub)
	root.add_child(title_box)
	title_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 64)

	main_buttons = VBoxContainer.new()
	main_buttons.add_theme_constant_override("separation", 12)
	main_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	main_buttons.add_child(_button("PLAY", _start_solo))
	main_buttons.add_child(_button("CO-OP", _show_coop))
	main_buttons.add_child(_button("HOW TO PLAY", _show_help))
	var mute_btn := _button(_mute_text(), Global.toggle_mute)
	Global.mute_changed.connect(func() -> void: mute_btn.text = _mute_text())
	main_buttons.add_child(mute_btn)
	main_buttons.add_child(_button("QUIT", func() -> void: get_tree().quit()))
	root.add_child(main_buttons)
	main_buttons.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)

	status_label = _label("", 16, Color(1.0, 0.6, 0.3))
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(status_label)
	status_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 64)

	var nh := HBoxContainer.new()
	nh.add_theme_constant_override("separation", 8)
	nh.add_child(_label("Call sign:", 15))
	name_edit = LineEdit.new()
	name_edit.text = "Guardian"
	name_edit.max_length = 14
	name_edit.custom_minimum_size = Vector2(170, 34)
	nh.add_child(name_edit)
	root.add_child(nh)
	nh.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 18)

	var ver := _label("v1.0 · CC0/MIT assets · made with Godot", 12, Color(0.75, 0.7, 0.6))
	root.add_child(ver)
	ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 18)

	# co-op sub-panel
	coop_panel = _panelbox()
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 10)
	cv.add_child(_label("CO-OP  ·  LAN or VPN, port %d" % Global.PORT, 22, GOLD))
	cv.add_child(_button("Host Game", _start_host))
	var jh := HBoxContainer.new()
	jh.add_theme_constant_override("separation", 8)
	jh.add_child(_button("Join at IP:", func() -> void: _start_join(ip_edit.text.strip_edges()), false))
	ip_edit = LineEdit.new()
	ip_edit.text = "127.0.0.1"
	ip_edit.custom_minimum_size = Vector2(190, 40)
	jh.add_child(ip_edit)
	cv.add_child(jh)
	cv.add_child(_label("The host allows the firewall prompt and shares their LAN IP.\nOver the internet, forward UDP %d or use Tailscale/ZeroTier." % Global.PORT, 13, Color(0.8, 0.78, 0.7)))
	cv.add_child(_button("Back", _show_main))
	coop_panel.add_child(cv)
	coop_panel.visible = false
	root.add_child(coop_panel)
	coop_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)

	# how-to-play sub-panel
	help_panel = _panelbox()
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 8)
	hv.add_child(_label("HOW TO PLAY", 22, GOLD))
	hv.add_child(_label(
		"Monsters pour out of the four caves and march on the tower. If it falls, the run ends.\n\n" +
		"BUILD PHASE — place defenses (keys 1-4) and buy team upgrades (TAB).\n" +
		"Palisades and spike traps are yours from the start; unlock ballistae and\n" +
		"storm totems in the shop. Press E when ready to start the wave early.\n\n" +
		"COMBAT — hold LMB to draw your bow, release to loose. Longer draw = deadlier arrow.\n" +
		"Hold RMB to aim: zoom, steady hands, perfectly straight shots.\n\n" +
		"Kills and cleared waves pay credits into the shared team pool. Waves scale forever —\n" +
		"see how long you can hold the bulwark.",
		15))
	hv.add_child(_button("Back", _show_main))
	help_panel.add_child(hv)
	help_panel.visible = false
	root.add_child(help_panel)
	help_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)


func _show_main() -> void:
	main_buttons.visible = true
	coop_panel.visible = false
	help_panel.visible = false


func _show_coop() -> void:
	main_buttons.visible = false
	coop_panel.visible = true
	help_panel.visible = false


func _show_help() -> void:
	main_buttons.visible = false
	coop_panel.visible = false
	help_panel.visible = true


func _set_status(t: String) -> void:
	status_label.text = t


func _mute_text() -> String:
	return "Sound: MUTED  [M]" if Global.muted else "Sound: ON  [M]"


# ---------------- game start / teardown ----------------

func _start_solo() -> void:
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_start_game()


func _start_host() -> void:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(Global.PORT, 3) != OK:
		_set_status("Could not open port %d (already in use?)" % Global.PORT)
		return
	multiplayer.multiplayer_peer = peer
	_start_game()
	_show_lan_hint()


func _show_lan_hint() -> void:
	var ips: Array = []
	for a in IP.get_local_addresses():
		if a.count(".") == 3 and not a.begins_with("127."):
			ips.append(a)
	if game and game.hud and ips.size() > 0:
		game.hud.msg("Hosting — friends join at: %s" % ", ".join(ips))


func _start_join(ip: String) -> void:
	if ip.is_empty():
		_set_status("Enter the host's IP address first.")
		return
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(ip, Global.PORT) != OK:
		_set_status("Invalid address.")
		return
	multiplayer.multiplayer_peer = peer
	_set_status("Connecting to %s ..." % ip)


func _on_connected_ok() -> void:
	_start_game()


func _on_connected_fail() -> void:
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_set_status("Could not connect. Check the IP and that the host is in-game.")


func _on_server_disconnected() -> void:
	return_to_menu("Host disconnected.")


func _start_game() -> void:
	if game != null:
		return
	if menu_bg != null:
		menu_bg.queue_free()
		menu_bg = null
		menu_cam = null
	var n := name_edit.text.strip_edges()
	Global.player_name = n if not n.is_empty() else "Guardian"
	game = GameWorld.new()
	game.name = "Game"
	game.main = self
	add_child(game)
	menu.visible = false
	_set_status("")


func return_to_menu(message: String) -> void:
	if game != null:
		game.queue_free()
		game = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_build_menu_bg()
	_show_main()
	menu.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_set_status(message)
	Global.play_music("music_menu")


func _save_shot(fname: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://" + fname)
	print("[AUTOTEST] saved %s/%s" % [OS.get_user_data_dir(), fname])


# ---------------- headless multiplayer smoke test ----------------

func _run_host_test() -> void:
	print("[MPTEST-HOST] hosting")
	_start_host()
	await get_tree().create_timer(6.0).timeout
	if game:
		print("[MPTEST-HOST] players=%d, forcing combat" % game.players.size())
		game.phase_time_left = 1.0
	await get_tree().create_timer(20.0).timeout
	if game:
		print("[MPTEST-HOST] phase=%d wave=%d kills=%d players=%d enemies=%d" % [
			game.phase, game.wave, game.kills, game.players.size(), game.enemies.size()])
	print("[MPTEST-HOST] done")
	get_tree().quit(0)


func _run_join_test() -> void:
	print("[MPTEST-JOIN] joining 127.0.0.1")
	await get_tree().create_timer(2.0).timeout
	_start_join("127.0.0.1")
	await get_tree().create_timer(22.0).timeout
	if game:
		print("[MPTEST-JOIN] phase=%d wave=%d players=%d enemies=%d credits=%d" % [
			game.phase, game.wave, game.players.size(), game.enemies.size(), game.credits])
		if game.players.size() >= 2:
			print("[MPTEST-JOIN] OK")
		else:
			printerr("[MPTEST-JOIN] FAIL: expected 2 players")
	else:
		printerr("[MPTEST-JOIN] FAIL: never entered game")
	get_tree().quit(0)


# ---------------- headless smoke test ----------------

func _run_autotest() -> void:
	if DisplayServer.get_name() != "headless":
		await get_tree().create_timer(1.2).timeout
		await _save_shot("shot_menu.png")
	print("[AUTOTEST] starting solo game")
	Global.set_muted(true)
	print("[AUTOTEST] mute on -> bus muted=%s" % AudioServer.is_bus_mute(0))
	Global.set_muted(false)
	print("[AUTOTEST] mute off -> bus muted=%s" % AudioServer.is_bus_mute(0))
	_start_solo()
	await get_tree().create_timer(1.0).timeout
	if game == null or game.phase != Global.Phase.BUILD:
		printerr("[AUTOTEST] FAIL: game not in build phase")
		get_tree().quit(1)
		return
	print("[AUTOTEST] build phase OK, credits=%d (expect 0)" % game.credits)
	if game.local_player and game.local_player.cam:
		game.local_player.cam.rotation.x = 0.18
		game.local_player.rotation.y = PI / 4.0  # face the tower for the shot
	game._add_credits(100)
	game._srv_place(0, Vector3(10, 0, 4), 0.0, 1)     # palisade
	game._srv_place(1, Vector3(12, 0, 0), 0.0, 1)     # spikes
	game._srv_place(2, Vector3(8, 0, 8), 0.0, 1)      # ballista — DENIED (locked)
	print("[AUTOTEST] locked ballista denied: structures=%d (expect 2)" % game.structures.size())
	game._add_credits(400)
	game._srv_buy(0, 1)                               # Unlock: Ballista
	game._srv_place(2, Vector3(8, 0, 8), 0.0, 1)      # now builds
	await get_tree().create_timer(0.5).timeout
	print("[AUTOTEST] placed structures=%d credits=%d upgrades=%s" % [
		game.structures.size(), game.credits, str(game.upgrades)])
	await _save_shot("shot_build.png")
	game.phase_time_left = 0.5
	await get_tree().create_timer(8.0).timeout
	if game and game.local_player:
		game.local_player.draw = 1.0
		game.local_player._loose_arrow()
		print("[AUTOTEST] loosed test arrow")
	# force-spawn one of each new enemy type to exercise their AI paths
	game.rpc_spawn_enemy.rpc(9001, 3, Vector3(40, 0.1, 0), 1.0, 99)   # dragon
	game.rpc_spawn_enemy.rpc(9002, 4, Vector3(-25, 0.1, 0), 1.0, 99)  # wizard (in cast range)
	game.rpc_spawn_enemy.rpc(9003, 5, Vector3(0, 0.1, 40), 1.0, 99)   # boss
	print("[AUTOTEST] spawned dragon/wizard/boss")
	if game.local_player:
		game.local_player.rotation.y = PI  # face the boss for the screenshot
	await get_tree().create_timer(2.0).timeout
	await _save_shot("shot_combat.png")
	await get_tree().create_timer(6.0).timeout
	print("[AUTOTEST] combat: phase=%d wave=%d kills=%d alive=%d queued=%d credits=%d tower=%d" % [
		game.phase, game.wave, game.kills, game.enemies.size(),
		game.wave_spawn_queue.size(), game.credits, int(game.tower_hp)])
	game._srv_buy(2, 1)  # try repair (may deny at full hp — both paths fine)
	game._srv_buy(7, 1)  # Swift Boots
	game.damage_tower(50.0)
	await get_tree().create_timer(4.0).timeout
	if game == null:
		print("[AUTOTEST] aborted (game closed externally)")
		get_tree().quit(0)
		return
	print("[AUTOTEST] upgrades=%s tower=%d kills=%d" % [str(game.upgrades), int(game.tower_hp), game.kills])
	if game.kills == 0 and game.enemies.is_empty() and game.wave < 2:
		printerr("[AUTOTEST] FAIL: no combat happened")
		get_tree().quit(1)
		return
	print("[AUTOTEST] OK")
	get_tree().quit(0)
