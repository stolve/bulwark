extends Node
# Autoload singleton: game constants, input map registration, audio playback.

const PORT := 7777

# Physics layers (bitmasks)
const L_WORLD := 1
const L_PLAYER := 2
const L_ENEMY := 4
const L_STRUCT := 8
const L_TOWER := 16

enum Phase { LOBBY, BUILD, COMBAT, GAME_OVER }

const START_CREDITS := 0

const BUILDABLES := [
	{"id": "barricade", "name": "Palisade", "cost": 25, "unlock": 0, "desc": "Wooden wall that blocks and soaks damage"},
	{"id": "spikes", "name": "Spike Trap", "cost": 40, "unlock": 0, "desc": "Hurts enemies that walk over it"},
	{"id": "turret", "name": "Ballista", "cost": 75, "unlock": 150, "desc": "Auto-fires bolts at the nearest enemy"},
	{"id": "tesla", "name": "Storm Totem", "cost": 110, "unlock": 200, "desc": "Chain lightning zaps up to 3 enemies"},
]

const ENEMY_TYPES := [
	{"name": "Grunt", "hp": 25.0, "speed": 4.2, "damage": 8.0, "reward": 5, "color": Color(0.85, 0.22, 0.18), "scale": 1.0,
		"model": "res://assets/monsters/big/Orc.gltf", "attack_anim": "Punch", "mscale": 0.55},
	{"name": "Runner", "hp": 14.0, "speed": 6.8, "damage": 5.0, "reward": 6, "color": Color(0.95, 0.62, 0.12), "scale": 0.75,
		"model": "res://assets/monsters/blob/GreenSpikyBlob.gltf", "attack_anim": "Bite_Front", "mscale": 0.30},
	{"name": "Brute", "hp": 220.0, "speed": 2.6, "damage": 26.0, "reward": 22, "color": Color(0.55, 0.2, 0.65), "scale": 1.55,
		"model": "res://assets/monsters/big/Demon.gltf", "attack_anim": "Punch", "mscale": 0.75},
	{"name": "Dragon", "hp": 70.0, "speed": 4.8, "damage": 15.0, "reward": 18, "color": Color(0.9, 0.3, 0.2), "scale": 1.0,
		"model": "res://assets/monsters/flying/Dragon.gltf", "attack_anim": "Headbutt", "move_anim": "Fast_Flying",
		"mscale": 0.55, "flying": true},
	{"name": "Wizard", "hp": 50.0, "speed": 3.4, "damage": 12.0, "reward": 16, "color": Color(0.55, 0.3, 0.9), "scale": 0.9,
		"model": "res://assets/monsters/blob/Wizard.gltf", "attack_anim": "Bite_Front",
		"mscale": 0.50, "ranged": true, "cast_range": 22.0},
	{"name": "Yeti Boss", "hp": 1000.0, "speed": 1.9, "damage": 60.0, "reward": 180, "color": Color(0.8, 0.9, 1.0), "scale": 2.6,
		"model": "res://assets/monsters/big/Yeti.gltf", "attack_anim": "Punch", "mscale": 1.5, "boss": true},
]

const UPGRADES := [
	{"id": "unlock_turret", "name": "Unlock: Ballista", "cost": 150, "once": true, "desc": "Lets the team build ballistae"},
	{"id": "unlock_tesla", "name": "Unlock: Storm Totem", "cost": 200, "once": true, "desc": "Lets the team build storm totems"},
	{"id": "repair", "name": "Repair Tower", "cost": 70, "desc": "Restore 30% tower HP"},
	{"id": "tower_hp", "name": "Stone Reinforcements", "cost": 110, "desc": "+250 max tower HP"},
	{"id": "turret_dmg", "name": "Siege Engineering", "cost": 120, "desc": "+25% ballista & totem damage"},
	{"id": "weapon_dmg", "name": "Sharper Arrowheads", "cost": 100, "desc": "+20% arrow damage (whole team)"},
	{"id": "fire_rate", "name": "Quickdraw", "cost": 100, "desc": "+15% bow draw speed (whole team)"},
	{"id": "speed", "name": "Swift Boots", "cost": 80, "desc": "+10% move speed (whole team)"},
]

signal mute_changed

const SETTINGS_PATH := "user://settings.cfg"

var player_name := "Guardian"
var mouse_sensitivity := 0.0023
var muted := false

var _streams := {}
var _music: AudioStreamPlayer
var _music_name := ""


func _ready() -> void:
	_setup_input()
	_music = AudioStreamPlayer.new()
	_music.volume_db = -8.0
	add_child(_music)
	_music.finished.connect(_loop_music)
	_load_settings()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("mute"):
		toggle_mute()


func toggle_mute() -> void:
	set_muted(not muted)


func set_muted(m: bool) -> void:
	muted = m
	AudioServer.set_bus_mute(0, m)
	var cf := ConfigFile.new()
	cf.load(SETTINGS_PATH)
	cf.set_value("audio", "muted", m)
	cf.save(SETTINGS_PATH)
	mute_changed.emit()


func _load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_PATH) == OK:
		set_muted(cf.get_value("audio", "muted", false))


func _loop_music() -> void:
	if _music.stream != null:
		_music.play()


func play_music(track: String) -> void:
	if _music_name == track:
		return
	var s := _get_stream(track)
	if s == null:
		return
	_music_name = track
	_music.stream = s
	_music.play()


func stop_music() -> void:
	_music_name = ""
	_music.stop()


func _get_stream(sname: String) -> AudioStream:
	if _streams.has(sname):
		return _streams[sname]
	var path := "res://audio/%s.wav" % sname
	if not ResourceLoader.exists(path):
		return null
	var s: AudioStream = load(path)
	_streams[sname] = s
	return s


func sfx(sname: String, vol_db: float = 0.0, pitch_var: float = 0.0) -> void:
	var s := _get_stream(sname)
	if s == null or get_child_count() > 40:
		return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = vol_db
	p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


func sfx3(sname: String, pos: Vector3, vol_db: float = 0.0, pitch_var: float = 0.05) -> void:
	var s := _get_stream(sname)
	if s == null or get_child_count() > 40:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.volume_db = vol_db
	p.max_db = 3.0
	p.unit_size = 12.0
	p.max_distance = 70.0
	p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()


func _setup_input() -> void:
	_key_action("move_forward", [KEY_W, KEY_UP])
	_key_action("move_back", [KEY_S, KEY_DOWN])
	_key_action("move_left", [KEY_A, KEY_LEFT])
	_key_action("move_right", [KEY_D, KEY_RIGHT])
	_key_action("jump", [KEY_SPACE])
	_key_action("sprint", [KEY_SHIFT])
	_key_action("slot_1", [KEY_1])
	_key_action("slot_2", [KEY_2])
	_key_action("slot_3", [KEY_3])
	_key_action("slot_4", [KEY_4])
	_key_action("rotate_ghost", [KEY_R])
	_key_action("cancel_build", [KEY_Q])
	_key_action("ready_up", [KEY_E])
	_key_action("shop", [KEY_TAB])
	_key_action("pause", [KEY_ESCAPE])
	_key_action("mute", [KEY_M])
	_mouse_action("shoot", MOUSE_BUTTON_LEFT)
	_mouse_action("aim", MOUSE_BUTTON_RIGHT)


func _key_action(action: String, keys: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


func _mouse_action(action: String, button: int) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)
