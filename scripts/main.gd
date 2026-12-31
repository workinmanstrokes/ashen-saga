extends Node2D
## Main game controller for Ashen Saga: Sunstone Hunt.
## Connects Player, ActDirector, Boons, RunLog, SoundManager, Arena spawning/combat,
## and the HUD overlays (menu, boon picker, pause, mute, act clear, game over).

const ARENA_SIZE := Vector2(1280.0, 720.0)
const BASE_PICKUP_RADIUS := 64.0
const CONTACT_DAMAGE_COOLDOWN := 0.55

const ENEMY_STATS := {
	"draugr_shambler": {"hp": 22.0, "speed": 70.0, "damage": 8.0, "xp": 2, "radius": 14.0, "color": Color(0.45, 0.58, 0.45)},
	"wolf": {"hp": 16.0, "speed": 125.0, "damage": 6.0, "xp": 2, "radius": 11.0, "color": Color(0.62, 0.62, 0.68)},
	"draugr_hunter": {"hp": 30.0, "speed": 95.0, "damage": 11.0, "xp": 3, "radius": 13.0, "color": Color(0.35, 0.52, 0.68)},
	"wisp": {"hp": 18.0, "speed": 110.0, "damage": 9.0, "xp": 3, "radius": 10.0, "color": Color(0.45, 0.85, 0.95)},
	"draugr_brute": {"hp": 58.0, "speed": 60.0, "damage": 16.0, "xp": 5, "radius": 20.0, "color": Color(0.55, 0.3, 0.28)},
}

const ACT_BG_COLORS := {
	1: Color(0.11, 0.11, 0.13),
	2: Color(0.06, 0.1, 0.08),
	3: Color(0.14, 0.11, 0.07),
}

@onready var sound_manager: Node = $SoundManager
@onready var run_log: Node = $RunLog
@onready var boons: Node = $Boons
@onready var act_director: Node2D = $ActDirector
@onready var player: CharacterBody2D = $Player
@onready var arena: Node2D = $Arena
@onready var hud: CanvasLayer = $HUD
@onready var health_bar: ProgressBar = $HUD/HealthBar
@onready var xp_bar: ProgressBar = $HUD/XPBar
@onready var timer_label: Label = $HUD/TimerLabel
@onready var boss_bar: ProgressBar = $HUD/BossBar

var spawn_timer: float = 0.8
var contact_cooldown: float = 0.0
var boss_elapsed: float = 0.0
var boss_node: Node2D = null
var boss_hp: float = 0.0
var boss_max_hp: float = 0.0
var boss_damage: float = 0.0
var banner_timer: float = 0.0
var in_menu: bool = true

var enemies: Array[Dictionary] = []
var projectiles: Array[Dictionary] = []
var shards: Array[Dictionary] = []
var effects: Array[Dictionary] = []

var arena_bg: ColorRect
var level_label: Label
var act_label: Label
var banner_label: Label
var pause_button: Button
var _pause_menu_open := false
var mute_button: Button
var overlay_panel: PanelContainer
var overlay_title: Label
var overlay_body: Label
var overlay_buttons: VBoxContainer

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	arena.process_mode = Node.PROCESS_MODE_PAUSABLE
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	act_director.process_mode = Node.PROCESS_MODE_PAUSABLE

	_build_arena_bg()
	_build_hud_overlays()
	_connect_signals()
	_update_mute_button()
	_show_title_menu()

func _build_arena_bg() -> void:
	arena_bg = ColorRect.new()
	arena_bg.name = "ArenaBg"
	arena_bg.size = ARENA_SIZE
	arena_bg.color = ACT_BG_COLORS[1]
	arena_bg.z_index = -10
	arena.add_child(arena_bg)

func _build_hud_overlays() -> void:
	level_label = Label.new()
	level_label.position = Vector2(288.0, 12.0)
	level_label.text = "Lv. 1"
	hud.add_child(level_label)

	act_label = Label.new()
	act_label.position = Vector2(288.0, 40.0)
	act_label.text = ""
	hud.add_child(act_label)

	banner_label = Label.new()
	banner_label.position = Vector2(240.0, 76.0)
	banner_label.size = Vector2(800.0, 56.0)
	banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	banner_label.visible = false
	hud.add_child(banner_label)

	pause_button = Button.new()
	pause_button.text = "Pause"
	pause_button.position = Vector2(1072.0, 12.0)
	pause_button.size = Vector2(92.0, 48.0)
	pause_button.pressed.connect(_on_pause_pressed)
	hud.add_child(pause_button)

	mute_button = Button.new()
	mute_button.text = "Sound"
	mute_button.position = Vector2(1172.0, 12.0)
	mute_button.size = Vector2(92.0, 48.0)
	mute_button.pressed.connect(_on_mute_pressed)
	hud.add_child(mute_button)

	overlay_panel = PanelContainer.new()
	overlay_panel.position = Vector2(360.0, 170.0)
	overlay_panel.custom_minimum_size = Vector2(560.0, 320.0)
	overlay_panel.visible = false
	hud.add_child(overlay_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	overlay_panel.add_child(vbox)

	overlay_title = Label.new()
	overlay_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(overlay_title)

	overlay_body = Label.new()
	overlay_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(overlay_body)

	overlay_buttons = VBoxContainer.new()
	overlay_buttons.add_theme_constant_override("separation", 8)
	vbox.add_child(overlay_buttons)

func _connect_signals() -> void:
	player.hp_changed.connect(_on_player_hp_changed)
	player.xp_changed.connect(_on_player_xp_changed)
	player.leveled_up.connect(_on_player_leveled_up)
	player.died.connect(_on_player_died)
	player.weapon_fired.connect(_on_weapon_fired)

	act_director.act_started.connect(_on_act_started)
	act_director.timer_changed.connect(_on_timer_changed)
	act_director.boss_spawned.connect(_on_boss_spawned)
	act_director.boss_intro_shown.connect(_show_banner)
	act_director.saga_beat_shown.connect(_show_banner)
	act_director.boss_defeated.connect(_on_boss_defeated)
	act_director.act_completed.connect(_on_act_completed)

	boons.boon_chosen.connect(_on_boon_chosen)

func _show_overlay(title: String, body: String, actions: Array) -> void:
	_pause_menu_open = false
	for child in overlay_buttons.get_children():
		child.queue_free()
	overlay_title.text = title
	overlay_body.text = body
	for action in actions:
		var btn := Button.new()
		btn.text = String(action["label"])
		btn.custom_minimum_size = Vector2(0.0, 48.0)
		btn.pressed.connect(action["callback"])
		overlay_buttons.add_child(btn)
	overlay_panel.visible = true

func _hide_overlay() -> void:
	_pause_menu_open = false
	overlay_panel.visible = false

func _show_title_menu() -> void:
	in_menu = true
	get_tree().paused = true
	var summary := String(run_log.meta_summary()) if run_log.has_method("meta_summary") else ""
	var actions: Array = [
		{"label": "Start Run (Act I)", "callback": _start_new_run},
	]
	if run_log.has_method("endless_unlocked") and run_log.endless_unlocked():
		actions.append({"label": "Endless Mode", "callback": _start_endless_run})
	_show_overlay("Ashen Saga: Sunstone Hunt", summary, actions)

func _start_new_run() -> void:
	in_menu = false
	_clear_arena()
	_reset_player()
	boons.reset_run()
	run_log.start_run()
	_hide_overlay()
	get_tree().paused = false
	act_director.start_act(1)

func _start_next_act(next_act: int) -> void:
	_clear_arena()
	player.global_position = ARENA_SIZE * 0.5
	_hide_overlay()
	get_tree().paused = false
	act_director.start_act(next_act)

func _start_endless_run() -> void:
	in_menu = false
	_clear_arena()
	_reset_player()
	boons.reset_run()
	run_log.start_run()
	_hide_overlay()
	get_tree().paused = false
	act_director.start_endless()

func _reset_player() -> void:
	player.global_position = ARENA_SIZE * 0.5
	player.max_hp = player.MAX_HP
	player.hp = player.MAX_HP
	player.level = 1
	player.xp = 0
	player.move_speed_mult = 1.0
	player.pickup_radius_mult = 1.0
	player.damage_mult = 1.0
	player.shard_xp_bonus = 0
	player.second_wind_ready = false
	player.dead = false
	player.weapons = {
		"hammer": {"level": 1, "damage": 12.0, "cooldown": 1.1, "timer": 0.0},
		"axes": {"level": 1, "damage": 8.0, "cooldown": 0.8, "timer": 0.0},
		"nova": {"level": 1, "damage": 10.0, "cooldown": 2.4, "timer": 0.0},
	}
	player.hp_changed.emit(player.hp, player.max_hp)
	player.xp_changed.emit(player.xp, player.xp_needed_for(player.level), player.level)

func _clear_arena() -> void:
	for e in enemies:
		if is_instance_valid(e["node"]):
			e["node"].queue_free()
	enemies.clear()
	for p in projectiles:
		if is_instance_valid(p["node"]):
			p["node"].queue_free()
	projectiles.clear()
	for s in shards:
		if is_instance_valid(s["node"]):
			s["node"].queue_free()
	shards.clear()
	for fx in effects:
		if is_instance_valid(fx["node"]):
			fx["node"].queue_free()
	effects.clear()
	if is_instance_valid(boss_node):
		boss_node.queue_free()
	boss_node = null
	boss_bar.visible = false
	spawn_timer = 0.8
	contact_cooldown = 0.0
	boss_elapsed = 0.0

func _process(delta: float) -> void:
	if banner_timer > 0.0:
		banner_timer -= delta
		if banner_timer <= 0.0:
			banner_label.visible = false

	if get_tree().paused or in_menu or not act_director.run_active:
		return

	# Clamp player within arena bounds.
	player.global_position.x = clampf(player.global_position.x, 20.0, ARENA_SIZE.x - 20.0)
	player.global_position.y = clampf(player.global_position.y, 20.0, ARENA_SIZE.y - 20.0)

	# Wave spawning.
	spawn_timer -= delta
	if spawn_timer <= 0.0:
		spawn_timer = maxf(0.3, act_director.spawn_interval_now())
		_spawn_enemy()

	if contact_cooldown > 0.0:
		contact_cooldown -= delta

	_update_enemies(delta)
	_update_boss(delta)
	_update_projectiles(delta)
	_update_shards(delta)
	_update_effects(delta)

func _make_circle_node(pos: Vector2, radius: float, color: Color) -> Node2D:
	var root := Area2D.new()
	root.position = pos
	var poly := Polygon2D.new()
	var pts := PackedVector2Array()
	for i in 12:
		var ang := TAU * float(i) / 12.0
		pts.append(Vector2(cos(ang), sin(ang)) * radius)
	poly.polygon = pts
	poly.color = color
	root.add_child(poly)
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = radius
	shape.shape = circle
	root.add_child(shape)
	arena.add_child(root)
	return root

func _spawn_enemy() -> void:
	var mix: Array = act_director.enemy_mix_for(act_director.current_act)
	if mix.is_empty():
		return
	var kind: String = String(mix[randi() % mix.size()])
	var stats: Dictionary = ENEMY_STATS.get(kind, ENEMY_STATS["draugr_shambler"])
	var edge := randi() % 4
	var pos := Vector2.ZERO
	match edge:
		0: pos = Vector2(randf_range(0.0, ARENA_SIZE.x), -20.0)
		1: pos = Vector2(randf_range(0.0, ARENA_SIZE.x), ARENA_SIZE.y + 20.0)
		2: pos = Vector2(-20.0, randf_range(0.0, ARENA_SIZE.y))
		_: pos = Vector2(ARENA_SIZE.x + 20.0, randf_range(0.0, ARENA_SIZE.y))
	var radius: float = float(stats["radius"])
	var node := _make_circle_node(pos, radius, stats["color"])
	var hp_mult: float = act_director.enemy_hp_multiplier_for(act_director.current_act)
	var dmg_mult: float = act_director.enemy_damage_multiplier_for(act_director.current_act)
	enemies.append({
		"node": node,
		"hp": float(stats["hp"]) * hp_mult,
		"speed": float(stats["speed"]),
		"damage": float(stats["damage"]) * dmg_mult,
		"xp": int(stats["xp"]),
		"radius": radius,
	})

func _spawn_shard(pos: Vector2, xp_value: int) -> void:
	var node := _make_circle_node(pos, 6.0, Color(0.98, 0.85, 0.35))
	shards.append({"node": node, "xp": xp_value})

func _spawn_fx_ring(pos: Vector2, radius: float, color: Color) -> void:
	var node := _make_circle_node(pos, radius, Color(color.r, color.g, color.b, 0.35))
	effects.append({"node": node, "life": 0.2})

func _update_enemies(delta: float) -> void:
	var i := enemies.size() - 1
	while i >= 0:
		var e: Dictionary = enemies[i]
		var node: Node2D = e["node"]
		if not is_instance_valid(node):
			enemies.remove_at(i)
			i -= 1
			continue
		var to_player := player.global_position - node.position
		var dist := to_player.length()
		if dist > 1.0:
			node.position += (to_player / dist) * float(e["speed"]) * delta
		if dist < float(e["radius"]) + 16.0 and contact_cooldown <= 0.0:
			contact_cooldown = CONTACT_DAMAGE_COOLDOWN
			player.take_damage(float(e["damage"]))
		i -= 1

func _update_boss(delta: float) -> void:
	if not is_instance_valid(boss_node):
		return
	boss_elapsed += delta
	var to_player := player.global_position - boss_node.position
	var dist := to_player.length()
	if dist > 1.0:
		boss_node.position += (to_player / dist) * 85.0 * delta
	if dist < 44.0 and contact_cooldown <= 0.0:
		contact_cooldown = CONTACT_DAMAGE_COOLDOWN
		player.take_damage(boss_damage)

func _update_projectiles(delta: float) -> void:
	var i := projectiles.size() - 1
	while i >= 0:
		var p: Dictionary = projectiles[i]
		var node: Node2D = p["node"]
		p["life"] = float(p["life"]) - delta
		if not is_instance_valid(node) or float(p["life"]) <= 0.0:
			if is_instance_valid(node):
				node.queue_free()
			projectiles.remove_at(i)
			i -= 1
			continue
		node.position += p["vel"] * delta
		var hit := _hit_first_target_near(node.position, 22.0, float(p["damage"]))
		if hit:
			node.queue_free()
			projectiles.remove_at(i)
		i -= 1

func _update_shards(delta: float) -> void:
	var pickup_radius: float = BASE_PICKUP_RADIUS * player.pickup_radius_mult
	var i := shards.size() - 1
	while i >= 0:
		var s: Dictionary = shards[i]
		var node: Node2D = s["node"]
		if not is_instance_valid(node):
			shards.remove_at(i)
			i -= 1
			continue
		var to_player := player.global_position - node.position
		var dist := to_player.length()
		if dist < pickup_radius and dist > 1.0:
			node.position += (to_player / dist) * 280.0 * delta
		if dist < 24.0:
			player.collect_shard(int(s["xp"]))
			node.queue_free()
			shards.remove_at(i)
		i -= 1

func _update_effects(delta: float) -> void:
	var i := effects.size() - 1
	while i >= 0:
		var fx: Dictionary = effects[i]
		fx["life"] = float(fx["life"]) - delta
		if float(fx["life"]) <= 0.0:
			if is_instance_valid(fx["node"]):
				fx["node"].queue_free()
			effects.remove_at(i)
		i -= 1

func _hit_first_target_near(pos: Vector2, radius: float, damage: float) -> bool:
	if is_instance_valid(boss_node) and boss_node.position.distance_to(pos) <= radius + 30.0:
		_damage_boss(damage)
		return true
	for i in range(enemies.size() - 1, -1, -1):
		var e: Dictionary = enemies[i]
		var node: Node2D = e["node"]
		if is_instance_valid(node) and node.position.distance_to(pos) <= radius + float(e["radius"]):
			_damage_enemy(i, damage)
			return true
	return false

func _damage_enemy(idx: int, damage: float) -> void:
	var e: Dictionary = enemies[idx]
	e["hp"] = float(e["hp"]) - damage
	if float(e["hp"]) <= 0.0:
		var node: Node2D = e["node"]
		if is_instance_valid(node):
			_spawn_shard(node.position, int(e["xp"]))
			node.queue_free()
		enemies.remove_at(idx)

func _damage_boss(damage: float) -> void:
	if not is_instance_valid(boss_node):
		return
	boss_hp = maxf(0.0, boss_hp - damage)
	boss_bar.value = boss_hp
	if boss_hp <= 0.0:
		boss_node.queue_free()
		boss_node = null
		boss_bar.visible = false
		act_director.report_boss_defeated(boss_elapsed)

func _find_nearest_target_pos() -> Variant:
	var best_pos: Variant = null
	var best_dist := INF
	if is_instance_valid(boss_node):
		best_dist = player.global_position.distance_to(boss_node.position)
		best_pos = boss_node.position
	for e in enemies:
		var node: Node2D = e["node"]
		if is_instance_valid(node):
			var d := player.global_position.distance_to(node.position)
			if d < best_dist:
				best_dist = d
				best_pos = node.position
	return best_pos

func _on_weapon_fired(weapon_name: String, damage: float, level: int) -> void:
	if not act_director.run_active or player.dead:
		return
	match weapon_name:
		"hammer":
			var reach := 110.0 + float(level) * 10.0
			_spawn_fx_ring(player.global_position, reach, Color(0.95, 0.72, 0.3))
			for i in range(enemies.size() - 1, -1, -1):
				var node: Node2D = enemies[i]["node"]
				if is_instance_valid(node) and node.position.distance_to(player.global_position) <= reach:
					_damage_enemy(i, damage)
			if is_instance_valid(boss_node) and boss_node.position.distance_to(player.global_position) <= reach + 30.0:
				_damage_boss(damage)
		"axes":
			var target: Variant = _find_nearest_target_pos()
			var dir := Vector2.RIGHT
			if target != null:
				var diff: Vector2 = target - player.global_position
				if diff.length() > 1.0:
					dir = diff.normalized()
			var proj_node := _make_circle_node(player.global_position, 8.0, Color(0.85, 0.9, 1.0))
			projectiles.append({"node": proj_node, "vel": dir * 420.0, "damage": damage, "life": 1.6})
		"nova":
			var radius := 150.0 + float(level) * 15.0
			_spawn_fx_ring(player.global_position, radius, Color(0.45, 0.78, 1.0))
			for i in range(enemies.size() - 1, -1, -1):
				var node: Node2D = enemies[i]["node"]
				if is_instance_valid(node) and node.position.distance_to(player.global_position) <= radius:
					_damage_enemy(i, damage)
			if is_instance_valid(boss_node) and boss_node.position.distance_to(player.global_position) <= radius + 30.0:
				_damage_boss(damage)

func _on_player_hp_changed(current: float, maximum: float) -> void:
	health_bar.max_value = maxf(1.0, maximum)
	health_bar.value = current

func _on_player_xp_changed(current: int, needed: int, current_level: int) -> void:
	xp_bar.max_value = maxf(1.0, float(needed))
	xp_bar.value = float(current)
	level_label.text = "Lv. %d" % current_level

func _on_player_leveled_up(_new_level: int) -> void:
	if in_menu or player.dead:
		return
	var choices: Array = boons.roll_choices(3)
	if choices.is_empty():
		return
	get_tree().paused = true
	var actions: Array = []
	for b in choices:
		var boon_id := String(b["id"])
		actions.append({
			"label": "%s — %s" % [String(b["name"]), String(b["desc"])],
			"callback": func(): boons.choose(boon_id, player),
		})
	_show_overlay("Level Up — Choose a Boon", "Select 1 of 3 upgrades:", actions)

func _on_boon_chosen(_boon_id: String) -> void:
	_hide_overlay()
	get_tree().paused = false

func _on_player_died() -> void:
	run_log.record_death(act_director.current_act)
	run_log.end_run(false)
	act_director.run_active = false
	get_tree().paused = true
	_show_overlay("Eirik Fell", "Act %d — Level %d" % [act_director.current_act, player.level], [
		{"label": "Retry Run", "callback": _start_new_run},
		{"label": "Title Menu", "callback": _show_title_menu},
	])

func _on_act_started(act: int, act_name: String) -> void:
	act_label.text = act_name
	arena_bg.color = ACT_BG_COLORS.get(act, ACT_BG_COLORS[1])

func _on_timer_changed(seconds_left: float) -> void:
	var total := int(ceil(seconds_left))
	var mins := total / 60
	var secs := total % 60
	timer_label.text = "%d:%02d" % [mins, secs]

func _on_boss_spawned(boss_name: String) -> void:
	boss_elapsed = 0.0
	boss_max_hp = act_director.boss_hp_for(act_director.current_act)
	boss_hp = boss_max_hp
	boss_damage = act_director.boss_damage_for(act_director.current_act)
	boss_node = _make_circle_node(Vector2(ARENA_SIZE.x * 0.5, 90.0), 30.0, Color(0.9, 0.25, 0.2))
	boss_bar.max_value = boss_max_hp
	boss_bar.value = boss_hp
	boss_bar.visible = true
	_show_banner(boss_name)

func _on_boss_defeated(_boss_name: String, _kill_seconds: float) -> void:
	run_log.record_act_level(act_director.current_act, player.level)

func _on_act_completed(act: int) -> void:
	get_tree().paused = true
	if act < 3:
		_show_overlay("Act %d Cleared" % act, "Level %d reached." % player.level, [
			{"label": "Continue to Act %d" % (act + 1), "callback": func(): _start_next_act(act + 1)},
		])
	else:
		run_log.end_run(true)
		var actions: Array = [
			{"label": "Play Again", "callback": _start_new_run},
		]
		if run_log.has_method("endless_unlocked") and run_log.endless_unlocked():
			actions.append({"label": "Enter Endless Mode", "callback": _start_endless_run})
		actions.append({"label": "Title Menu", "callback": _show_title_menu})
		_show_overlay("The Sunstone Is Claimed", "All 3 acts cleared! %s" % run_log.meta_summary(), actions)

func _show_banner(text: String) -> void:
	banner_label.text = text
	banner_label.visible = true
	banner_timer = 5.0

func _on_pause_pressed() -> void:
	if in_menu or player.dead:
		return
	# Pause must not dismiss another screen, such as the boon picker.
	if (get_tree().paused or overlay_panel.visible) and not _pause_menu_open:
		return
	if get_tree().paused:
		_hide_overlay()
		get_tree().paused = false
	else:
		get_tree().paused = true
		_show_overlay("Paused", act_label.text, [
			{"label": "Resume", "callback": func():
				_hide_overlay()
				get_tree().paused = false},
			{"label": "Restart Run", "callback": _start_new_run},
			{"label": "Title Menu", "callback": _show_title_menu},
		])
		_pause_menu_open = true

func _on_mute_pressed() -> void:
	sound_manager.set_muted(not bool(sound_manager.muted))
	_update_mute_button()

func _update_mute_button() -> void:
	mute_button.text = "Muted" if bool(sound_manager.muted) else "Sound"
