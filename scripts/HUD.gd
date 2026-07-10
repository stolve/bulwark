class_name HUD
extends CanvasLayer
# All in-game UI, built in code: tower/player bars, wave banner, credits,
# build bar, upgrade shop, pause menu, death + game-over overlays.

const ACCENT := Color(0.95, 0.75, 0.35)
const ORANGE := Color(1.0, 0.6, 0.15)

var game: Node3D = null
var shop_open := false
var paused := false

var root: Control
var wave_label: Label
var timer_label: Label
var remaining_label: Label
var ready_label: Label
var tower_bar: ProgressBar
var tower_text: Label
var hp_bar: ProgressBar
var hp_text: Label
var credits_label: Label
var msg_box: VBoxContainer
var build_items: Array = []
var shop_panel: PanelContainer
var shop_rows: Array = []
var pause_panel: PanelContainer
var death_overlay: Control
var death_label: Label
var death_time := 0.0
var gameover_overlay: Control
var gameover_stats: Label
var flash_rect: ColorRect
var crosshair: Crosshair
var my_hp := 100.0
var _alarm_cd := 0.0
var _tower_snd_cd := 0.0


class Crosshair extends Control:
	var hit_t := 0.0
	var draw_frac := 0.0

	func set_draw_frac(f: float) -> void:
		if not is_equal_approx(draw_frac, f):
			draw_frac = f
			queue_redraw()

	func _process(delta: float) -> void:
		if hit_t > 0.0:
			hit_t -= delta
			queue_redraw()

	func _draw() -> void:
		var c := Color(0.95, 0.88, 0.65, 0.9)
		var ext := 11.0
		if hit_t > 0.0:
			c = Color(1.0, 0.35, 0.2, 1.0)
			ext = 14.0
		var mid := size * 0.5
		draw_circle(mid, 1.6, c)
		for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			draw_line(mid + d * 5.0, mid + d * ext, c, 1.6)
		if draw_frac > 0.0:
			# bow draw ring: tightens as the draw completes, glows gold when full
			var rc := Color(1.0, 0.85, 0.4, 0.9) if draw_frac >= 0.999 else Color(0.95, 0.88, 0.65, 0.45)
			draw_arc(mid, 17.0 - 9.0 * draw_frac, 0, TAU, 32, rc, 2.0)


func _ready() -> void:
	layer = 10
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	flash_rect = ColorRect.new()
	flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash_rect.color = Color(0.9, 0.05, 0.05, 0.0)
	flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(flash_rect)

	crosshair = Crosshair.new()
	crosshair.custom_minimum_size = Vector2(40, 40)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(crosshair)
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)

	_build_top_left()
	_build_top_center()
	_build_bottom()
	_build_shop()
	_build_pause()
	_build_death()
	_build_gameover()
	refresh_all()


func _panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.11, 0.075, 0.045, 0.88)
	sb.set_corner_radius_all(6)
	sb.border_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.5)
	sb.set_border_width_all(1)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	p.add_theme_stylebox_override("panel", sb)
	return p


func _label(text: String, fsize: int, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", fsize)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 4)
	return l


func _bar(fg: Color, w: float, h: float) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(w, h)
	b.show_percentage = false
	b.max_value = 100
	b.value = 100
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.55)
	bg.set_corner_radius_all(4)
	var fill := StyleBoxFlat.new()
	fill.bg_color = fg
	fill.set_corner_radius_all(4)
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fill)
	return b


func _build_top_left() -> void:
	var p := _panel()
	var v := VBoxContainer.new()
	v.add_child(_label("TOWER CORE", 14, ORANGE))
	tower_bar = _bar(ORANGE, 260, 16)
	v.add_child(tower_bar)
	tower_text = _label("1000 / 1000", 13)
	v.add_child(tower_text)
	p.add_child(v)
	root.add_child(p)
	p.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT, Control.PRESET_MODE_MINSIZE, 14)


func _build_top_center() -> void:
	# Fixed full-width banner strip along the top: always centered, never
	# displaced by the message feed (which lives in its own strip below).
	var strip := VBoxContainer.new()
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wave_label = _label("", 28, ACCENT)
	wave_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	strip.add_child(wave_label)
	timer_label = _label("", 22)
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	strip.add_child(timer_label)
	remaining_label = _label("", 17, Color(1.0, 0.5, 0.4))
	remaining_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	strip.add_child(remaining_label)
	ready_label = _label("", 16, Color(0.7, 1.0, 0.7))
	ready_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	strip.add_child(ready_label)
	root.add_child(strip)
	strip.anchor_left = 0.0
	strip.anchor_right = 1.0
	strip.anchor_top = 0.0
	strip.anchor_bottom = 0.0
	strip.offset_left = 0.0
	strip.offset_right = 0.0
	strip.offset_top = 10.0
	strip.offset_bottom = 10.0

	msg_box = VBoxContainer.new()
	msg_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(msg_box)
	msg_box.anchor_left = 0.0
	msg_box.anchor_right = 1.0
	msg_box.anchor_top = 0.19
	msg_box.anchor_bottom = 0.19
	msg_box.offset_left = 0.0
	msg_box.offset_right = 0.0
	msg_box.offset_top = 0.0
	msg_box.offset_bottom = 0.0


func _build_bottom() -> void:
	# player hp, bottom left
	var p := _panel()
	var v := VBoxContainer.new()
	v.add_child(_label("VITALS", 13, Color(0.4, 1.0, 0.5)))
	hp_bar = _bar(Color(0.3, 0.9, 0.4), 220, 14)
	v.add_child(hp_bar)
	hp_text = _label("100", 13)
	v.add_child(hp_text)
	p.add_child(v)
	root.add_child(p)
	p.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 14)

	# credits, bottom right
	var cp := _panel()
	var cv := VBoxContainer.new()
	credits_label = _label("$ 0", 26, Color(1.0, 0.9, 0.4))
	cv.add_child(credits_label)
	var hint := _label("TAB upgrades", 12, Color(0.7, 0.7, 0.8))
	cv.add_child(hint)
	cp.add_child(cv)
	root.add_child(cp)
	cp.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 14)

	# build bar, bottom center
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	for i in Global.BUILDABLES.size():
		var def: Dictionary = Global.BUILDABLES[i]
		var item := _panel()
		var iv := VBoxContainer.new()
		var title := _label("[%d] %s" % [i + 1, def.name], 14)
		iv.add_child(title)
		var cost := _label("$%d" % def.cost, 13, Color(1.0, 0.9, 0.4))
		iv.add_child(cost)
		item.add_child(iv)
		h.add_child(item)
		build_items.append({"panel": item, "cost": cost})
	root.add_child(h)
	h.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 12)

	var controls := _label("Hold LMB draw, release to loose · RMB aim · 1-4 build · R rotate · Q cancel · E ready · TAB shop · M mute · ESC menu", 12, Color(0.65, 0.7, 0.8))
	root.add_child(controls)
	controls.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 88)


func _build_shop() -> void:
	shop_panel = _panel()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.add_child(_label("TOWER SYSTEMS — team upgrades", 18, ACCENT))
	for i in Global.UPGRADES.size():
		var def: Dictionary = Global.UPGRADES[i]
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 10)
		var nm := _label(def.name, 15)
		nm.custom_minimum_size = Vector2(170, 0)
		h.add_child(nm)
		var ds := _label(def.desc, 12, Color(0.7, 0.75, 0.85))
		ds.custom_minimum_size = Vector2(230, 0)
		h.add_child(ds)
		var cnt := _label("", 13, Color(0.5, 1.0, 0.6))
		cnt.custom_minimum_size = Vector2(34, 0)
		h.add_child(cnt)
		var btn := Button.new()
		btn.text = "$%d" % def.cost
		btn.custom_minimum_size = Vector2(80, 0)
		btn.pressed.connect(_on_buy.bind(i))
		h.add_child(btn)
		v.add_child(h)
		shop_rows.append({"count": cnt, "btn": btn})
	v.add_child(_label("Prices rise 35% per purchase (except repairs)", 11, Color(0.6, 0.6, 0.7)))
	shop_panel.add_child(v)
	shop_panel.visible = false
	root.add_child(shop_panel)
	shop_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)


func _build_pause() -> void:
	pause_panel = _panel()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.add_child(_label("PAUSED (game keeps running)", 20, ACCENT))
	var resume := Button.new()
	resume.text = "Resume"
	resume.pressed.connect(func() -> void: _set_paused(false))
	v.add_child(resume)
	var mute_btn := Button.new()
	mute_btn.text = "Sound: MUTED  [M]" if Global.muted else "Sound: ON  [M]"
	mute_btn.pressed.connect(Global.toggle_mute)
	Global.mute_changed.connect(func() -> void:
		mute_btn.text = "Sound: MUTED  [M]" if Global.muted else "Sound: ON  [M]")
	v.add_child(mute_btn)
	var leave := Button.new()
	leave.text = "Leave to Menu"
	leave.pressed.connect(func() -> void: game.main.return_to_menu(""))
	v.add_child(leave)
	pause_panel.add_child(v)
	pause_panel.visible = false
	root.add_child(pause_panel)
	pause_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)


func _build_death() -> void:
	death_overlay = ColorRect.new()
	(death_overlay as ColorRect).color = Color(0.3, 0.0, 0.0, 0.35)
	death_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	death_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	death_label = _label("YOU ARE DOWN", 34, Color(1.0, 0.3, 0.2))
	death_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	death_overlay.add_child(death_label)
	death_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	death_overlay.visible = false
	root.add_child(death_overlay)
	death_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)


func _build_gameover() -> void:
	gameover_overlay = ColorRect.new()
	(gameover_overlay as ColorRect).color = Color(0.02, 0.0, 0.02, 0.75)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	var t := _label("THE TOWER HAS FALLEN", 44, Color(1.0, 0.25, 0.15))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	gameover_stats = _label("", 22)
	gameover_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(gameover_stats)
	var btn := Button.new()
	btn.text = "Return to Menu"
	btn.custom_minimum_size = Vector2(220, 44)
	btn.pressed.connect(func() -> void: game.main.return_to_menu(""))
	var c := CenterContainer.new()
	c.add_child(btn)
	v.add_child(c)
	gameover_overlay.add_child(v)
	v.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	gameover_overlay.visible = false
	root.add_child(gameover_overlay)
	gameover_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)


func _unhandled_input(event: InputEvent) -> void:
	if game.phase == Global.Phase.GAME_OVER:
		return
	if event.is_action_pressed("shop"):
		shop_open = not shop_open
		if shop_open:
			paused = false
			refresh_shop()
		_apply_ui_state()
	elif event.is_action_pressed("pause"):
		if shop_open:
			shop_open = false
		else:
			paused = not paused
		_apply_ui_state()


func _set_paused(p: bool) -> void:
	paused = p
	_apply_ui_state()


func _apply_ui_state() -> void:
	shop_panel.visible = shop_open
	pause_panel.visible = paused
	if shop_open or paused or game.phase == Global.Phase.GAME_OVER:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	_tower_snd_cd -= delta
	# phase timer
	if game.phase == Global.Phase.BUILD:
		timer_label.text = "%d" % ceili(game.phase_time_left)
	else:
		timer_label.text = ""
	# death countdown
	if death_overlay.visible:
		death_time -= delta
		death_label.text = "YOU ARE DOWN — respawn in %d" % maxi(1, ceili(death_time))
	# damage flash decay
	if flash_rect.color.a > 0.0:
		flash_rect.color.a = maxf(0.0, flash_rect.color.a - delta * 1.8)
	# low tower alarm
	if game.tower_max_hp > 0 and game.tower_hp / game.tower_max_hp < 0.25 \
			and game.phase != Global.Phase.GAME_OVER:
		_alarm_cd -= delta
		if _alarm_cd <= 0.0:
			_alarm_cd = 3.0
			Global.sfx("alarm", -8.0)
	# build bar affordability / lock state
	for i in build_items.size():
		var it: Dictionary = build_items[i]
		var unlocked: bool = game.is_unlocked(i)
		var afford: bool = game.credits >= Global.BUILDABLES[i].cost
		var sel: bool = game.local_player != null and game.local_player.build != null \
			and game.local_player.build.selected == i
		it.cost.text = ("$%d" % Global.BUILDABLES[i].cost) if unlocked else "Locked (TAB)"
		var c := Color(1, 1, 1, 1.0 if afford else 0.45)
		if not unlocked:
			c = Color(0.65, 0.65, 0.7, 0.4)
		if sel:
			c = Color(1.5, 1.3, 0.8, 1.0)
		it.panel.modulate = c


func refresh_all() -> void:
	refresh_phase()
	refresh_tower()
	refresh_credits()
	refresh_shop()
	set_player_hp(my_hp)
	update_build_bar()


func refresh_phase() -> void:
	if game.phase == Global.Phase.BUILD:
		wave_label.text = "BUILD PHASE — WAVE %d SOON" % game.wave
		remaining_label.text = ""
	elif game.phase == Global.Phase.COMBAT:
		wave_label.text = "WAVE %d" % game.wave
		ready_label.text = ""
	else:
		wave_label.text = ""
		ready_label.text = ""
		remaining_label.text = ""


func set_ready(n: int, total: int) -> void:
	if game.phase == Global.Phase.BUILD:
		ready_label.text = "Press E when ready — %d/%d" % [n, total]


func set_remaining(n: int) -> void:
	if game.phase == Global.Phase.COMBAT:
		remaining_label.text = "Hostiles remaining: %d" % n


func refresh_tower() -> void:
	tower_bar.max_value = game.tower_max_hp
	tower_bar.value = game.tower_hp
	tower_text.text = "%d / %d" % [int(game.tower_hp), int(game.tower_max_hp)]


func tower_hit_feedback() -> void:
	if _tower_snd_cd <= 0.0:
		_tower_snd_cd = 0.4
		Global.sfx3("tower_hit", Vector3(0, 3, 0), -4.0)


func refresh_credits() -> void:
	credits_label.text = "$ %d" % game.credits


func set_player_hp(hp: float) -> void:
	if hp < my_hp:
		flash_rect.color.a = 0.35
		Global.sfx("hurt", -6.0, 0.1)
	my_hp = hp
	hp_bar.value = hp
	hp_text.text = "%d" % int(hp)


func refresh_shop() -> void:
	for i in shop_rows.size():
		var def: Dictionary = Global.UPGRADES[i]
		var row: Dictionary = shop_rows[i]
		var count: int = game.upgrades.get(def.id, 0)
		var owned_once: bool = def.get("once", false) and count > 0
		row.count.text = "✓" if owned_once else (("x%d" % count) if count > 0 else "")
		row.btn.disabled = owned_once
		row.btn.text = "Owned" if owned_once else "$%d" % game.upgrade_cost(i)


func update_build_bar() -> void:
	pass  # selection highlight handled each frame in _process


func _on_buy(i: int) -> void:
	game.request_buy(i)


func hitmarker() -> void:
	crosshair.hit_t = 0.12


func set_draw(f: float) -> void:
	crosshair.set_draw_frac(f)


func msg(text: String, big: bool = false) -> void:
	var l := _label(text, 28 if big else 16, ORANGE if big else Color(0.9, 0.95, 1.0))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg_box.add_child(l)
	if msg_box.get_child_count() > 5:
		msg_box.get_child(0).queue_free()
	var tw := l.create_tween()
	tw.tween_interval(2.2)
	tw.tween_property(l, "modulate:a", 0.0, 0.8)
	tw.tween_callback(l.queue_free)


func show_death(t: float) -> void:
	death_time = t
	death_overlay.visible = true


func hide_death() -> void:
	death_overlay.visible = false


func show_game_over(w: int) -> void:
	shop_open = false
	paused = false
	shop_panel.visible = false
	pause_panel.visible = false
	death_overlay.visible = false
	gameover_stats.text = "The team survived %d wave%s" % [w - 1, "" if w == 2 else "s"]
	gameover_overlay.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
