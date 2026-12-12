extends Control

const HEART_FULL   = preload("res://assets/ui/heart_full.png")
const HEART_EMPTY  = preload("res://assets/ui/heart_empty.png")
const ENERGY_FULL  = preload("res://assets/ui/energy_full.png")
const ENERGY_EMPTY = preload("res://assets/ui/energy_empty.png")
const EXP_FULL     = preload("res://assets/ui/exp_full.png")
const EXP_EMPTY    = preload("res://assets/ui/exp_empty.png")
const PAUSE_ICON   = preload("res://assets/ui/pause.png")
const POISON_ICON        = preload("res://assets/ui/poison.png")
const FROZEN_ICON        = preload("res://assets/ui/frozen.png")
const ELECTRIFIED_ICON   = preload("res://assets/ui/energy_full.png")
const HEART_FULL_POISON  = preload("res://assets/ui/heart_full_poison.png")
const HEART_EMPTY_POISON = preload("res://assets/ui/heart_empty_poison.png")
const COIN_ICON          = preload("res://assets/ui/coin.png")

const ICON_SIZE = Vector2(20, 20)
const HIT_DELAY = 0.15   # pause between hits of a multi-hit attack

## Fixed height of the attack bar so a long "Equipped" line (or the Shield
## button) can never change the height of the layout below it.
## 44 px is two lines of the attack-bar font (ATTACK_BAR_FONT_SIZE) plus slack;
## the bar is pinned to it in _ready() and on every rebuilt row.
const ATTACK_BAR_HEIGHT := 44.0
## The attack bar is the densest text in the panel; one step below the default
## 16 px keeps "Equipped: Stone Sword (Heavy)" on a single line beside the
## Shield button at the panel's 320 px width.
const ATTACK_BAR_FONT_SIZE := 14
const SHIELD_BUTTON_MIN_WIDTH := 80.0
const SHIELD_ICON_MAX_WIDTH := 16

const MobViewScene = preload("res://scenes/mob_view.tscn")
const BagUIScene   = preload("res://scenes/bag_ui.tscn")
const PauseMenu = preload("res://scenes/pause_menu.gd")

const MOB_ATTACK_EFFECTS: Dictionary = {
	"Explode": preload("res://scenes/effects/explosion_effect.tscn"),
}

const SWORD_SOUND: AudioStream = preload("res://assets/sounds/items/sword.mp3")
const EXPLOSION_SOUND: AudioStream = preload("res://assets/sounds/explosion/explosion.wav")
const FIRE_SPELL_SOUND: AudioStream = preload("res://assets/sounds/spells/fire.wav")
const HURT_SOUNDS = [
	preload("res://assets/sounds/hurt/hurt_1.ogg"),
	preload("res://assets/sounds/hurt/hurt_2.ogg"),
	preload("res://assets/sounds/hurt/hurt_3.ogg"),
]

const SELF_DESTRUCT_ATTACKS: Dictionary = {
	"Explode": true,
}

## Two-phase boss armor (Raptor Skeleton). Attack categories come from the
## range classification of each attack type (ItemRegistry ATTACK_TYPES):
##   "ranged" — ranged attacks (bombs, bows/arrows, …)
##   "melee"  — close-combat attacks (swords, …)
##   "other"  — everything else (spells, shields); never breaks armor.
const BOW_SOUND_PATH := "res://assets/sounds/items/bow.mp3"

## Seconds from the start of the bow sound until the string is released
## (end of the "charge" part). TUNE THIS BY EAR so the arrow leaves the bow
## exactly when you hear it fire.
const BOW_RELEASE_DELAY := 1.25

## Cistronia "Unlife" finish — clicking a clinging mob kills it outright.
## Costs 2 energy; when energy is short the heavy finish costs 3 HP instead
## and is never blocked (it may even kill you).
const UNLIFE_FINISH_ENERGY_COST := 2
const UNLIFE_FINISH_HP_COST := 3
const UNLIFE_FINISH_TOOLTIP := "Unlife costs 2 energy (or eat a lemon)."

@onready var level_label:      Label           = $MarginContainer/ContentArea/VBox/StatsSection/LevelRow/LevelLabel
@onready var hearts_grid:      GridContainer   = $MarginContainer/ContentArea/VBox/StatsSection/HeartsGrid
@onready var energy_grid:      GridContainer   = $MarginContainer/ContentArea/VBox/StatsSection/EnergyGrid
@onready var exp_row:          HBoxContainer   = $MarginContainer/ContentArea/VBox/StatsSection/ExpRow
@onready var mob_scroll:       ScrollContainer = $MarginContainer/ContentArea/VBox/CombatSection/MobCarousel/MobScroll
@onready var mob_row:          HBoxContainer   = $MarginContainer/ContentArea/VBox/CombatSection/MobCarousel/MobScroll/MobRow
@onready var attack_bar:       HFlowContainer  = $MarginContainer/ContentArea/VBox/AttackBar
@onready var combat_section:   Control         = $MarginContainer/ContentArea/VBox/CombatSection
@onready var inv_ui:           Control         = $MarginContainer/ContentArea/InventoryUI
@onready var effect_badge:     Control         = $MarginContainer/ContentArea/VBox/StatsSection/LevelRow/EffectBadge
@onready var effect_icon:      TextureRect     = $MarginContainer/ContentArea/VBox/StatsSection/LevelRow/EffectBadge/Icon
@onready var effect_label:     Label           = $MarginContainer/ContentArea/VBox/StatsSection/LevelRow/EffectBadge/Label
@onready var pass_turn_button: Button          = $MarginContainer/ContentArea/VBox/CombatSection/PassTurnButton
@onready var turn_label:       Label           = $MarginContainer/ContentArea/VBox/TurnLabel
@onready var combat_label: Label = $MarginContainer/ContentArea/VBox/CombatSection/CombatLabel

var _active_mob_ids: Array = []
var _player_stunned: bool  = false
var _attack_in_progress: bool = false

var _scroll_index: int = 0
const CARD_WIDTH = 130

var _bag_ui: Control = null
var _pause_menu: Node = null
var _chat: Node = null
var _fx_layer: Node2D = null
var _gold_label: Label = null

## One floating "Finish -2 / -3" hint over a hovering clinging mob, reused.
var _finish_hint: Control = null
var _finish_hint_icon: TextureRect = null
var _finish_hint_label: Label = null
var _finish_hint_mob_id: int = -1   # mob the hint shows for (-1 = hidden)
var _hovered_mob_id: int = -1       # mob whose sprite the cursor rests on

## The Shield button lives inside the attack bar's row (not directly under
## AttackBar), so it is kept in a member for enabling/disabling.
var _shield_button: Button = null

## Columns of the heart/energy icon grids. The stats section's height budget
## assumes at most this many icons per row: a larger max_hp / max_energy would
## add a whole row (~20 px) and push the sections below it down.
const ICONS_PER_ROW = 12

const DEATH_VFX_DURATION = 1.5
const MOVE_TURN_DELAY = 0.35   # pause between each mob's turn in a move-triggered sequence
const LUNGE_OUT_DIST  = 18.0

## XP needed to reach the next level, indexed by current player level - 1.
## The last value repeats for all higher levels.
const XP_TO_NEXT_BY_LEVEL: Array[int] = [4, 6, 8, 10]

var _mob_turns_running: bool = false
var _turn_phase: String = "player"
var _skip_next_turn: Dictionary = {}
var _telegraphed: Dictionary = {}  # mob_id -> attack selected for its next turn
var _shielded_this_turn: bool = false

func _ready() -> void:
	add_to_group("combat_ui")
	attack_bar.custom_minimum_size.y = ATTACK_BAR_HEIGHT
	_setup_floor_label()
	refresh_stats()
	pass_turn_button.disabled = true
	turn_label.mouse_filter = Control.MOUSE_FILTER_STOP
	turn_label.tooltip_text = "In combat, attacking, using items and passing all end your turn. Out of combat, items are free."
	_update_turn_label()
	if inv_ui:
		inv_ui.slot_clicked.connect(_on_inventory_slot_clicked)
		inv_ui.bag_opened.connect(_on_bag_opened)
	InventoryState.inventory_changed.connect(_rebuild_attack_bar)
	GameState.gold_changed.connect(func(_amt): refresh_stats())
	_rebuild_attack_bar()


## Public gate for the map: reveals, door clicks and other world actions are
## only accepted between enemy turns, so a queued enemy sequence can't be
## skipped by clicking faster than it resolves.
func can_player_act() -> bool:
	if int(GameState.player.get("hp", 0)) <= 0:
		return false   # nothing to click while the death screen is up
	return _turn_phase == "player" and not _attack_in_progress and not _mob_turns_running


func is_in_combat() -> bool:
	return not _active_mob_ids.is_empty()


## Pays the cost to break a rock: 1 energy, or 1 HP when out of energy.
## Returns true if the rock breaks (including when Talisman of Last Resort
## saves the player from a lethal 1 HP cost), or false if blocked/fatal.
func spend_rock_break_cost() -> bool:
	if not can_player_act():
		return false

	var p: Dictionary = GameState.player
	if int(p.get("energy", 0)) >= 1:
		p["energy"] = int(p.get("energy", 0)) - 1
		GameState.player = p
		GameState.mark_dirty()
		SaveManager.save()
		refresh_stats()
		_log("You break the rock (-1 energy).")
		return true

	p["hp"] = max(0, int(p.get("hp", 0)) - 1)
	GameState.player = p
	GameState.mark_dirty()
	SaveManager.save()
	refresh_stats()
	_play_hurt_sound()
	_log("No energy left — you smash the rock by hand (-1 HP)!")

	if int(p.get("hp", 0)) <= 0:
		_on_player_died()
		if int(GameState.player.get("hp", 0)) <= 0:
			return false

	return true


## The ONLY place that writes turn_label.text (and its combat-state hint).
func _update_turn_label() -> void:
	var in_combat := not _active_mob_ids.is_empty()
	if not in_combat:
		turn_label.text = "Exploring"
		turn_label.add_theme_color_override("font_color", Color(0.75, 0.92, 0.75))
		combat_label.text = "— No enemies —"
	elif _turn_phase == "enemy":
		turn_label.text = "Enemy Turn"
		turn_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.55))
		combat_label.text = "— Enemies —"
	else:
		turn_label.text = "Your Turn — In Combat"
		turn_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
		combat_label.text = "— Enemies —"


func _open_pause_menu() -> void:
	if is_instance_valid(_pause_menu):
		return
	# Only pause between turns, so no enemy-turn timers/tweens get frozen mid-sequence.
	if not can_player_act():
		_log("Wait for your turn to finish.")
		return
	ItemSlot.cancel_drag()   # drop any in-flight inventory drag
	_pause_menu = PauseMenu.new()
	get_tree().current_scene.add_child(_pause_menu)
	get_tree().paused = true


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_open_pause_menu()


## Public write access to the combat log for world nodes (bushes, pickups…)
## that have no direct handle on this UI.
func log_message(msg: String) -> void:
	_log(msg)


## "Floor 3 · Ribera" — or just the floor in the starting zone.
func _floor_display() -> String:
	if String(GameState.zone) == ZoneRegistry.DEFAULT_ZONE:
		return "Floor %d" % GameState.level
	return "Floor %d · %s" % [GameState.level, String(GameState.zone).capitalize()]


func _setup_floor_label() -> void:
	if level_label == null:
		return
	var row := level_label.get_parent()
	if row == null:
		return
	# Second line under the level row: effect badge + floor/zone label, so
	# the row can't overflow and clip the pause button.
	var stats: Node = row.get_parent()
	if stats == null:
		return
	var floor_row := HBoxContainer.new()
	floor_row.name = "FloorRow"
	floor_row.add_theme_constant_override("separation", 8)
	stats.add_child(floor_row)
	stats.move_child(floor_row, row.get_index() + 1)

	# Line 1: LevelLabel (expands to fill) ... PauseButton (pinned right)
	level_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var pause_btn := Button.new()
	pause_btn.name = "PauseButton"
	pause_btn.icon = PAUSE_ICON
	pause_btn.tooltip_text = "Pause"
	pause_btn.focus_mode = Control.FOCUS_NONE
	pause_btn.custom_minimum_size = Vector2(30, 24)
	pause_btn.add_theme_stylebox_override("normal", _make_pause_btn_style(Color(0.13, 0.13, 0.15, 0.95)))
	pause_btn.add_theme_stylebox_override("hover", _make_pause_btn_style(Color(0.24, 0.24, 0.28, 0.98)))
	pause_btn.add_theme_stylebox_override("pressed", _make_pause_btn_style(Color(0.07, 0.07, 0.09, 0.98)))
	pause_btn.pressed.connect(_open_pause_menu)
	row.add_child(pause_btn)

	# Line 2: EffectBadge (moved out of the level row) ... FloorLabel
	if effect_badge != null and is_instance_valid(effect_badge):
		var badge_parent := effect_badge.get_parent()
		if badge_parent != null:
			badge_parent.remove_child(effect_badge)
		floor_row.add_child(effect_badge)

	var coin_icon := TextureRect.new()
	coin_icon.name = "CoinIcon"
	coin_icon.texture = COIN_ICON
	coin_icon.custom_minimum_size = Vector2(16, 16)
	coin_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	coin_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	coin_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	floor_row.add_child(coin_icon)

	_gold_label = Label.new()
	_gold_label.name = "GoldLabel"
	_gold_label.text = "0 Gold"
	_gold_label.add_theme_font_size_override("font_size", 13)
	_gold_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	floor_row.add_child(_gold_label)

	var lbl := Label.new()
	lbl.name = "FloorLabel"
	lbl.text = _floor_display()
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))
	floor_row.add_child(lbl)


## Dark rounded backing for the pause icon button (the bars themselves are
## light, so they read against it).
func _make_pause_btn_style(bg: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(0.35, 0.35, 0.42, 1.0)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	return sb


func refresh_stats() -> void:
	var p = GameState.player
	var poisoned = p.get("poison_turns", 0) > 0

	level_label.text = "Level  %d" % p.get("level", 1)

	var heart_full  = HEART_FULL_POISON  if poisoned else HEART_FULL
	var heart_empty = HEART_EMPTY_POISON if poisoned else HEART_EMPTY
	_build_icon_grid(hearts_grid, p.get("hp", 0),      p.get("max_hp", 10),     heart_full,  heart_empty)
	_build_icon_grid(energy_grid, p.get("energy", 10),  p.get("max_energy", 10), ENERGY_FULL, ENERGY_EMPTY)
	_build_icon_row(exp_row,    p.get("xp", 0),       p.get("xp_to_next", 10), EXP_FULL,    EXP_EMPTY)

	if is_instance_valid(_gold_label):
		_gold_label.text = "%d Gold" % GameState.get_gold()

	_update_effect_badge(p)
	_refresh_mob_tooltips()


func _update_effect_badge(p: Dictionary) -> void:
	var frozen_turns = p.get("frozen_turns", 0)
	var poison_turns = p.get("poison_turns", 0)
	var electrified_turns = p.get("electrified_turns", 0)
	effect_badge.visible = frozen_turns > 0 or poison_turns > 0 or electrified_turns > 0
	if frozen_turns > 0:
		effect_icon.texture = FROZEN_ICON
		effect_label.text = "FRZ x%d" % frozen_turns
	elif poison_turns > 0:
		effect_icon.texture = POISON_ICON
		effect_label.text = "PSN x%d" % poison_turns
	elif electrified_turns > 0:
		effect_icon.texture = ELECTRIFIED_ICON
		effect_label.text = "ELC x%d" % electrified_turns
		

func add_mob_to_combat(mob_idx: int) -> void:
	if _active_mob_ids.has(mob_idx):
		return
	# _skip_next_turn isn't saved. A mob restored while burrowed would stay
	# underground (unclickable) forever, so re-arm its resurface here.
	if mob_idx >= 0 and mob_idx < GameState.monsters.size() \
			and GameState.monsters[mob_idx].get("burrowed", false):
		_skip_next_turn[mob_idx] = true
	var first_mob := _active_mob_ids.is_empty()
	if first_mob:
		_active_mob_ids  = [mob_idx]
		_player_stunned  = false
		_log("")
	else:
		_active_mob_ids.append(mob_idx)
		_log("A new enemy joins the fight!")
	pass_turn_button.disabled = false
	_update_turn_label()
	if first_mob:
		_rebuild_mob_cards()
	else:
		_add_mob_card(mob_idx)


func end_combat() -> void:
	pass_turn_button.disabled = true
	_active_mob_ids = []
	_skip_next_turn.clear()
	_telegraphed.clear()
	_shielded_this_turn = false
	_turn_phase = "player"
	set_combat_input_enabled(true)
	_update_turn_label()
	_hide_finish_hint()
	_hovered_mob_id = -1
	_clear_children(mob_row)
	# The log is left untouched: the level-up / loot line from the killing
	# blow is worth keeping on screen instead of being wiped here.


func _build_icon_grid(grid: GridContainer, current: int, maximum: int,
					   full_tex: Texture2D, empty_tex: Texture2D) -> void:
	_clear_children(grid)
	grid.columns = ICONS_PER_ROW
	for i in range(maximum):
		var icon = TextureRect.new()
		icon.texture             = full_tex if i < current else empty_tex
		icon.custom_minimum_size = ICON_SIZE
		icon.stretch_mode        = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		grid.add_child(icon)

func _build_icon_row(row: HBoxContainer, current: int, maximum: int,
					  full_tex: Texture2D, empty_tex: Texture2D) -> void:
	_clear_children(row)
	for i in range(maximum):
		var icon = TextureRect.new()
		icon.texture             = full_tex if i < current else empty_tex
		icon.custom_minimum_size = ICON_SIZE
		icon.stretch_mode        = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(icon)


func _rebuild_mob_cards() -> void:
	_scroll_index = 0
	if mob_row == null:
		return
	_clear_children(mob_row)
	for mob_id in _active_mob_ids:
		_add_mob_card(mob_id)


func _add_mob_card(mob_id: int) -> void:
	if mob_row == null:
		return
	if mob_id >= GameState.monsters.size():
		return
	var mob_view = MobViewScene.instantiate()
	mob_row.add_child(mob_view)
	mob_view.setup(mob_id, GameState.monsters[mob_id])
	mob_view.set_telegraphed(_telegraphed.has(mob_id), _telegraphed.get(mob_id, {}))
	mob_view.attack_requested.connect(_on_attack_requested)
	mob_view.mob_died.connect(_on_mob_died)
	mob_view.hover_changed.connect(_on_mob_hover_changed)


func _remove_mob_card(mob_id: int) -> void:
	var card := _get_card_for_mob(mob_id)
	if card:
		mob_row.remove_child(card)
		card.queue_free()


## Reads the currently equipped hotbar item and returns a normalized attack
## dict. Falls back to bare-handed "Fists" if nothing valid is equipped.
## Only weapons can be equipped — spells are cast directly from the hotbar.
func _get_equipped_attack() -> Dictionary:
	var idx = InventoryState.equipped_index
	if idx >= 0 and idx < InventoryState.hotbar.size():
		var slot = InventoryState.hotbar[idx]
		var key  = slot.get("item_key", "")
		var item_type = ItemRegistry.get_type(key)
		if key != "" and item_type == "weapon":
			return {
				"item_key":     key,
				"name":         ItemRegistry.get_item_name(key),
				"damage":       ItemRegistry.get_damage(key),
				"energy_cost":  ItemRegistry.get_energy_cost(key),
				"attack_type":  ItemRegistry.get_attack_type(key),
				"is_spell":     false,
				"hotbar_index": idx,
			}
	return {
		"item_key": "", "name": "Fists", "damage": max(1, GameState.player.get("attack", 1)),
		"energy_cost": 0, "attack_type": "single_swing", "is_spell": false, "hotbar_index": -1,
	}


## Builds the attack bar as one fixed-height row: a two-line text column plus
## the optional Shield button. Nothing in here may change the row height — the
## bar sits above the inventory, and any growth there pushes the inventory off
## the 320 px panel. That is why the labels never wrap and never get trimmed:
## the full text is always drawn, so the row's height is known in advance
## (ATTACK_BAR_HEIGHT) whatever weapon is equipped.
func _rebuild_attack_bar() -> void:
	if attack_bar == null:
		return
	_clear_children(attack_bar)
	_shield_button = null
	var atk = _get_equipped_attack()
	var type_data = ItemRegistry.get_attack_type_data(atk.attack_type)

	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, ATTACK_BAR_HEIGHT)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 4)
	attack_bar.add_child(row)

	var text_col := VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.add_theme_constant_override("separation", 0)
	row.add_child(text_col)

	var equipped_line := _make_attack_bar_label()
	equipped_line.text = "Equipped: %s%s" % [atk.name, type_data.get("label", "")]
	text_col.add_child(equipped_line)

	# The DMG line always exists, even without an energy cost, so the text
	# column is always exactly two lines tall.
	var stats_line := _make_attack_bar_label()
	var energy_cost := int(ceil(atk.energy_cost * type_data.get("energy_mult", 1.0)))
	if energy_cost > 0:
		stats_line.text = "DMG %d | %d energy" % [atk.damage, energy_cost]
	else:
		stats_line.text = "DMG %d" % atk.damage
	if atk.get("item_key", "") == "bow":
		stats_line.text += " | Arrows %d" % InventoryState.count_item("arrow")
	text_col.add_child(stats_line)

	var shield_idx := InventoryState.equipped_shield_index
	if shield_idx >= 0 and shield_idx < InventoryState.hotbar.size():
		var shield_key: String = InventoryState.hotbar[shield_idx].get("item_key", "")
		if ItemRegistry.get_type(shield_key) == "shield":
			var shield_button := Button.new()
			shield_button.text = "Shield"
			shield_button.icon = ItemRegistry.get_icon(shield_key)
			shield_button.custom_minimum_size = Vector2(SHIELD_BUTTON_MIN_WIDTH, ATTACK_BAR_HEIGHT)
			shield_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			shield_button.autowrap_mode = TextServer.AUTOWRAP_OFF
			shield_button.expand_icon = true
			# Cap the icon so the button stays close to SHIELD_BUTTON_MIN_WIDTH
			# and leaves the text column enough room for its longest line.
			shield_button.add_theme_constant_override("icon_max_width", SHIELD_ICON_MAX_WIDTH)
			shield_button.tooltip_text = "Blocks the next enemy attack that resolves this turn. Uses your whole turn."
			shield_button.pressed.connect(_on_shield_pressed)
			shield_button.disabled = _turn_phase != "player"
			row.add_child(shield_button)
			_shield_button = shield_button


## One line of the attack bar: single-line, full text, no ellipsis, no clip.
## The font is one step below the default so the longest line
## ("Equipped: Stone Sword (Heavy)") still fits next to the Shield button.
func _make_attack_bar_label() -> Label:
	var lbl := Label.new()
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	lbl.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", ATTACK_BAR_FONT_SIZE)
	return lbl


func _on_attack_requested(mob_id: int) -> void:
	if _attack_in_progress or _turn_phase != "player":
		return
	if _is_mob_finishable(mob_id):
		_finish_clinging_mob(mob_id)
		return
	_do_player_attack(mob_id)


## A mob is finishable in Cistronia while the player is not Electrified and
## it clings to unlife at exactly 1 HP — on the player's turn only, with no
## attack or mob-turn sequence in progress. Armor-category gating is ignored
## on purpose: a finish is a finish.
func _is_mob_finishable(mob_id: int) -> bool:
	if GameState.zone != "cistronia":
		return false
	if _is_electrified():
		return false
	if _attack_in_progress or _mob_turns_running or _turn_phase != "player":
		return false
	if mob_id < 0 or mob_id >= GameState.monsters.size():
		return false
	var mob: Dictionary = GameState.monsters[mob_id]
	if int(mob.get("hp", 0)) != 1:
		return false
	if mob.get("burrowed", false):
		return false
	return true


## Click-to-finish for a clinging mob: pays the unlife cost (2 energy, or
## 3 HP when energy runs short — never blocked) and kills the mob outright,
## then resolves the death flow and passes the turn like any other attack.
func _finish_clinging_mob(mob_id: int) -> void:
	if _attack_in_progress or _turn_phase != "player":
		return
	if not _is_mob_finishable(mob_id):
		return
	_attack_in_progress = true
	_hide_finish_hint()

	var p = GameState.player
	var spent_energy := int(p.get("energy", 0)) >= UNLIFE_FINISH_ENERGY_COST
	var mob_name: String = GameState.monsters[mob_id].get("name", "Mob")
	var msg: String
	if spent_energy:
		p["energy"] = int(p.get("energy", 0)) - UNLIFE_FINISH_ENERGY_COST
		msg = "You spend %d energy to finish %s." % [UNLIFE_FINISH_ENERGY_COST, mob_name]
	else:
		p["hp"] = max(0, int(p.get("hp", 0)) - UNLIFE_FINISH_HP_COST)
		msg = "You force the finish on %s and lose %d HP." % [mob_name, UNLIFE_FINISH_HP_COST]
	GameState.player = p
	refresh_stats()
	if not spent_energy:
		_play_hurt_sound()

	if int(p.get("hp", 0)) <= 0:
		_log(msg)
		_on_player_died()
		if int(GameState.player.get("hp", 0)) <= 0:
			return   # _attack_in_progress stays true — nothing acts while dying
		# Talisman saved the player — the HP cost was paid, so the finish still lands.

	var mob: Dictionary = GameState.monsters[mob_id]
	mob["hp"] = 0
	GameState.monsters[mob_id] = mob
	var card = _get_card_for_mob(mob_id)
	if card:
		card.refresh_from_state()
	_spawn_attack_effect(mob_id, ItemRegistry.get_attack_type_data("single_swing"))
	GameState.mark_dirty()
	SaveManager.save()
	_attack_in_progress = false
	_log(msg)

	await _on_mob_died(mob_id)
	if not is_inside_tree():
		return
	if _active_mob_ids.is_empty():
		return   # the death flow already closed the fight
	on_player_moved()


## Floating finish hint follows the mouse over a clinging mob's sprite.
func _on_mob_hover_changed(mob_id: int, hovering: bool) -> void:
	if hovering:
		_hovered_mob_id = mob_id
		_update_mob_tooltip(mob_id)
		if _is_mob_finishable(mob_id):
			_show_finish_hint(mob_id)
	else:
		if _hovered_mob_id == mob_id:
			_hovered_mob_id = -1
		if _finish_hint_mob_id == mob_id:
			_hide_finish_hint()


func _show_finish_hint(mob_id: int) -> void:
	var card = _get_card_for_mob(mob_id)
	if card == null or not is_instance_valid(card):
		return
	var card_ctrl := card as Control
	if card_ctrl == null:
		return
	if _finish_hint == null or not is_instance_valid(_finish_hint):
		_finish_hint = _build_finish_hint()
	var heavy := int(GameState.player.get("energy", 0)) < UNLIFE_FINISH_ENERGY_COST
	_finish_hint_label.text = "Finish -3" if heavy else "Finish -2"
	_finish_hint_icon.texture = HEART_FULL if heavy else ENERGY_FULL
	_finish_hint_label.add_theme_color_override("font_color",
		Color(1.0, 0.45, 0.45) if heavy else Color(0.9, 0.9, 0.9))
	_finish_hint_mob_id = mob_id
	_finish_hint.visible = true
	_finish_hint.size = _finish_hint.get_combined_minimum_size()
	# Floats above the card, centered — same free-floating child-of-combat_ui
	# approach as _show_block_feedback: no container, no layout shift.
	var card_rect := card_ctrl.get_global_rect()
	_finish_hint.position = Vector2(
		card_rect.get_center().x - global_position.x - _finish_hint.size.x / 2.0,
		card_rect.position.y - global_position.y - _finish_hint.size.y - 4.0)


## Small Panel + icon + label, built once and reused for every hover.
func _build_finish_hint() -> Control:
	var panel := PanelContainer.new()
	panel.name = "FinishHint"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.z_index = 20
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.18, 0.33, 0.94)
	style.border_color = Color(0.42, 0.79, 1.0, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.content_margin_left = 6
	style.content_margin_right = 6
	style.content_margin_top = 3
	style.content_margin_bottom = 3
	panel.add_theme_stylebox_override("panel", style)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)

	var icon := TextureRect.new()
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.custom_minimum_size = Vector2(16, 16)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(icon)

	var lbl := Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", 13)
	row.add_child(lbl)

	add_child(panel)
	panel.visible = false
	_finish_hint_icon  = icon
	_finish_hint_label = lbl
	return panel


func _hide_finish_hint() -> void:
	_finish_hint_mob_id = -1
	if _finish_hint != null and is_instance_valid(_finish_hint):
		_finish_hint.visible = false


## Sprite tooltip: set only while the mob can be finished, cleared otherwise
## so the lemon stays the nudged option.
func _update_mob_tooltip(mob_id: int) -> void:
	var card = _get_card_for_mob(mob_id)
	if card == null:
		return
	var card_ctrl := card as Control
	if card_ctrl == null:
		return
	var spr := card_ctrl.get_node_or_null("SpriteRow/Sprite") as TextureRect
	if spr == null:
		return
	spr.tooltip_text = UNLIFE_FINISH_TOOLTIP if _is_mob_finishable(mob_id) else ""


func _refresh_mob_tooltips() -> void:
	for mob_id in _active_mob_ids:
		_update_mob_tooltip(mob_id)
	if _hovered_mob_id >= 0 and not _active_mob_ids.has(_hovered_mob_id):
		_hovered_mob_id = -1
	if _finish_hint_mob_id >= 0 and not _is_mob_finishable(_finish_hint_mob_id):
		_hide_finish_hint()
	# The cursor may already rest on the card when the mob becomes finishable
	# (no new mouse_entered fires) — show or refresh the hint right there.
	if _hovered_mob_id >= 0 and _is_mob_finishable(_hovered_mob_id):
		_show_finish_hint(_hovered_mob_id)


## Spells are never equipped — clicking one casts it immediately at the
## first available enemy. Does not consume the spell when there is no
## valid target or the cast cannot start.
func _cast_spell_from_hotbar(slot_idx: int) -> void:
	if _attack_in_progress or _turn_phase != "player":
		return
	if slot_idx < 0 or slot_idx >= InventoryState.hotbar.size():
		return
	var slot = InventoryState.hotbar[slot_idx]
	var item_key = slot.get("item_key", "")
	if slot.get("frozen", false) or item_key == "":
		return
	if ItemRegistry.get_type(item_key) != "spell":
		return

	if item_key == "spell_find_mobs":
		var cost: int = ItemRegistry.get_energy_cost(item_key)
		var p = GameState.player
		if int(p.get("energy", 0)) < cost:
			_log("Not enough energy!")
			return
		var game = get_tree().get_first_node_in_group("game")
		if game == null or not game.has_method("show_mob_hints"):
			return
		var count: int = game.show_mob_hints()
		if count == 0:
			_log("The glimpse shows no hidden enemies.")
			return
		p["energy"] = max(0, int(p.get("energy", 0)) - cost)
		GameState.player = p
		refresh_stats()
		InventoryState.consume_hotbar_item(slot_idx)
		GameState.mark_dirty()
		SaveManager.save()
		if count == 1:
			_log("Seer's Glimpse reveals 1 hidden enemy!")
		else:
			_log("Seer's Glimpse reveals %d hidden enemies!" % count)
		if not _active_mob_ids.is_empty():
			on_player_moved()
		return

	var target_id := _get_first_spell_target()
	if target_id < 0:
		_log("No enemy to cast on.")
		return

	var atk := {
		"item_key":     item_key,
		"name":         ItemRegistry.get_item_name(item_key),
		"damage":       ItemRegistry.get_damage(item_key),
		"energy_cost":  ItemRegistry.get_energy_cost(item_key),
		"attack_type":  ItemRegistry.get_attack_type(item_key),
		"is_spell":     true,
		"hotbar_index": slot_idx,
	}
	_do_player_attack(target_id, atk)


## First alive, unburrowed mob in combat — the implicit target for
## click-to-cast spells (mirrors MobView's click guards).
func _get_first_spell_target() -> int:
	for mob_id in _active_mob_ids:
		if mob_id < 0 or mob_id >= GameState.monsters.size():
			continue
		var mob = GameState.monsters[mob_id]
		if mob.get("hp", 0) <= 0:
			continue
		if mob.get("burrowed", false):
			continue
		return mob_id
	return -1


## Cistronia rule: skeletons can only be finished while the player is
## Electrified (granted by eating a lemon). Without it, lethal damage stops
## at 1 HP — the enemy clings to unlife.
func _is_electrified() -> bool:
	return int(GameState.player.get("electrified_turns", 0)) > 0


func _guard_cistronia_lethal(mob: Dictionary, hp_after_hit: int, was_cracked: bool) -> int:
	if hp_after_hit > 0 or GameState.zone != "cistronia" or _is_electrified():
		return hp_after_hit
	if was_cracked:
		return hp_after_hit   # second finishing blow lands
	mob["unlife_cracked"] = true
	return 1


## ── Two-phase armor ─────────────────────────────────────────────────────────
## Category of a player attack for phase gating: the range classification of
## its attack type ("ranged" / "melee" / "other"). Bare Fists use
## single_swing, so they classify as melee like any close-combat attack.
func _get_attack_category(atk: Dictionary) -> String:
	return ItemRegistry.get_attack_range(String(atk.get("attack_type", "single_swing")))


## Current armor phase of a runtime mob dict: 0 = no phases, else 1 or 2.
## Phase 1 lasts while hp is above the split; phase 2 at/below it.
func _get_mob_phase(mob: Dictionary) -> int:
	var split := int(mob.get("phase_split_hp", -1))
	if split < 0:
		return 0
	return 1 if int(mob.get("hp", 1)) > split else 2


## Whether `atk` can damage `mob` right now. Returns
## {"allowed": bool, "deny_message": String, "phase": int}.
func _get_phase_allowance(mob: Dictionary, atk: Dictionary) -> Dictionary:
	var split := int(mob.get("phase_split_hp", -1))
	if split < 0:
		return {"allowed": true, "deny_message": "", "phase": 0}
	var phase := _get_mob_phase(mob)
	var category := _get_attack_category(atk)
	if phase == 1:
		var allowed1: Array = mob.get("phase1_allowed", ["ranged"])
		if category in allowed1:
			return {"allowed": true, "deny_message": "", "phase": 1}
		return {"allowed": false,
			"deny_message": String(mob.get("phase1_deny_message",
				"Thick armor deflects the blow — use bombs, bows and arrows!")),
			"phase": 1}
	var allowed2: Array = mob.get("phase2_allowed", ["melee"])
	if category in allowed2:
		return {"allowed": true, "deny_message": "", "phase": 2}
	return {"allowed": false,
		"deny_message": String(mob.get("phase2_deny_message",
			"Loose fragments scatter harmlessly — finish it with a sword!")),
		"phase": 2}


func _tick_electrified(p: Dictionary) -> String:
	if int(p.get("electrified_turns", 0)) <= 0:
		return ""
	p["electrified_turns"] = max(0, int(p.get("electrified_turns", 0)) - 1)
	if int(p.get("electrified_turns", 0)) == 0:
		return " The current leaves your body."
	return ""


func _do_player_attack(mob_id: int, atk_override: Dictionary = {}) -> void:
	var atk = atk_override if not atk_override.is_empty() else _get_equipped_attack()
	var type_data = ItemRegistry.get_attack_type_data(atk.attack_type)
	var p         = GameState.player

	# Phase gating first: a deflected attack costs nothing (no energy, no
	# consumable, no turn) so the player can freely switch weapons.
	var target_mob    = GameState.monsters[mob_id]
	var phase_before  = _get_mob_phase(target_mob)
	var phase_check   = _get_phase_allowance(target_mob, atk)
	if not phase_check["allowed"]:
		_log(String(phase_check["deny_message"]))
		return

	# A bow only fires while it still has arrows. Checked before any cost is
	# paid, so an empty quiver never eats energy or the turn.
	var is_bow_attack: bool = atk.attack_type == "bow_shot" and not bool(atk.get("is_spell", false))
	if is_bow_attack and InventoryState.count_item("arrow") <= 0:
		_log("You're out of arrows — the Hunting Bow needs ammunition.")
		return

	var energy_needed = int(ceil(atk.energy_cost * type_data.get("energy_mult", 1.0)))
	# No unlife surcharge: a lethal hit never finishes the mob anyway — the
	# Cistronia guard stops it at 1 HP — so demanding extra energy only
	# blocked the crack. The finish itself is the click-to-finish flow
	# (2 energy, or 3 HP via the hover hint) or an Electrified strike.
	if energy_needed > 0 and p.get("energy", 0) < energy_needed:
		_log("Not enough energy!")
		return

	p["energy"] = max(0, p.get("energy", 0) - energy_needed)
	GameState.player = p
	refresh_stats()

	# The shot is committed: loose one arrow from the pack.
	if is_bow_attack:
		InventoryState.consume_item("arrow")

	if atk.attack_type == "bomb_throw":
		_throw_bomb(mob_id, atk)
		return

	if atk.attack_type == "fire_spell" or atk.attack_type == "ice_spell":
		_cast_aoe_spell(atk, type_data)
		return

	var hits        = max(1, type_data.get("hits", 1))
	var dmg_per_hit = max(1, int(round(atk.damage * type_data.get("damage_mult", 1.0) / hits)))

	var resistances    = target_mob.get("resistances", {})
	var atk_element     = ItemRegistry.get_element(atk.item_key) if atk.item_key != "" else "physical"
	var resist_mult     = resistances.get(atk_element, 1.0)
	dmg_per_hit = max(1, int(round(dmg_per_hit * resist_mult)))

	var was_cracked: bool = bool(target_mob.get("unlife_cracked", false))
	_attack_in_progress = true
	var is_sword := String(atk.get("item_key", "")).ends_with("sword")
	var is_bow_shot := String(atk.get("attack_type", "")) == "bow_shot"
	var is_shuriken := String(atk.get("attack_type", "")) == "shuriken_throw"
	var cistronia_guard_hit := false
	for i in range(hits):
		var mob = GameState.monsters[mob_id]
		if mob.get("hp", 0) <= 0:
			break

		# Bow: sound starts now, the arrow is released when the string snaps,
		# and damage lands only when the arrow arrives.
		if is_bow_shot:
			_fxdbg("bow:start", mob_id)
			_play_bow_sound()
			await get_tree().create_timer(BOW_RELEASE_DELAY).timeout
			if not is_inside_tree():
				return
			_fxdbg("bow:released", mob_id)
			_spawn_attack_effect(mob_id, type_data)
			_fxdbg("fx:spawned", mob_id)
			await get_tree().create_timer(ArrowEffect.FLIGHT_TIME).timeout
			if not is_inside_tree():
				return
			_fxdbg("bow:landed", mob_id)
			mob = GameState.monsters[mob_id]

		if is_shuriken:
			_play_sound(SWORD_SOUND)   # reuse swoosh; no new sound asset
			_spawn_attack_effect(mob_id, type_data)
			await get_tree().create_timer(ShurikenEffect.FLIGHT_TIME).timeout
			if not is_inside_tree():
				return
			mob = GameState.monsters[mob_id]

		var hp_after = max(0, mob.get("hp", 0) - dmg_per_hit)
		var guarded = _guard_cistronia_lethal(mob, hp_after, was_cracked)
		if guarded != hp_after:
			cistronia_guard_hit = true
		mob["hp"] = guarded
		GameState.monsters[mob_id] = mob


		if not is_bow_shot and not is_shuriken:
			if is_sword:
				_play_sword_sound()
			_spawn_attack_effect(mob_id, type_data)
			_fxdbg("sword:fx:spawned", mob_id)
		var card = _get_card_for_mob(mob_id)
		if card:
			card.refresh_from_state()
			_fxdbg("refreshed" if is_bow_shot else "sword:refreshed", mob_id)


		if hits > 1 and i < hits - 1:
			await get_tree().create_timer(HIT_DELAY).timeout
	if is_shuriken:
		await _shuriken_ricochet(mob_id, atk, type_data)
		if not is_inside_tree():
			return
	_attack_in_progress = false

	# Burrow check — if the mob just hit can burrow, send it underground and
	# make it skip its next turn opportunity.
	var mob = GameState.monsters[mob_id]
	if mob.get("hp", 0) > 0:
		var def = MobRegistry.get_def(mob.get("mob_key", ""))
		# burrow_locked: a mob can't re-burrow until it has resolved an attack,
		# otherwise it can be hit-burrow-hit-burrow forever and never act.
		if def and def.burrows and not mob.get("burrow_locked", false):
			mob["burrowed"] = true
			mob["burrow_locked"] = true
			_skip_next_turn[mob_id] = true
			_telegraphed.erase(mob_id)   # hiding mobs don't hold a readied attack
			GameState.monsters[mob_id] = mob
			var burrow_card = _get_card_for_mob(mob_id)
			if burrow_card:
				burrow_card.set_telegraphed(false)
				burrow_card.refresh_from_state()

	if atk.is_spell and atk.hotbar_index >= 0:
		InventoryState.consume_hotbar_item(atk.hotbar_index)

	GameState.mark_dirty()
	SaveManager.save()

	# Striking a thorny mob (e.g. Cactus) or a self-destruct mob (e.g. Kaze
	# Shroom) with a melee attack triggers its retaliation. Ranged attacks
	# (bows, shurikens, bombs) and spells do not trigger melee retaliation.
	mob = GameState.monsters[mob_id]
	if _get_attack_category(atk) == "melee":
		var thorn_def = MobRegistry.get_def(mob.get("mob_key", ""))
		if thorn_def and thorn_def.thorns_damage > 0:
			_apply_thorns_damage(mob_id, thorn_def.thorns_damage)
			if int(GameState.player.get("hp", 0)) <= 0:
				return
		var retaliation := _get_retaliatory_attack(mob)
		if not retaliation.is_empty():
			_apply_retaliatory_explosion(mob_id, retaliation)
			return

	mob = GameState.monsters[mob_id]
	if mob.get("hp", 0) <= 0:
		_on_mob_died(mob_id)
		return
	# Armor cracked mid-swing: phase 1 -> phase 2. Refresh once more so the
	# exposed sprite shows immediately, then tell the player to switch weapons.
	var phase_after = _get_mob_phase(mob)
	var phase_transitioned := phase_before == 1 and phase_after == 2
	if phase_transitioned:
		var trans_card = _get_card_for_mob(mob_id)
		if trans_card:
			trans_card.refresh_from_state()
		if cistronia_guard_hit:
			_log("The fossil armor cracks apart! %s clings to unlife at 1 HP — click it to finish (Unlife costs 2 energy), or eat a lemon to become Electrified for a clean kill!" % mob.get("name", "Mob"))
		else:
			_log("The fossil armor cracks apart! Its bones lie exposed — finish it with a sword!")
		on_player_moved()
	elif cistronia_guard_hit:
		_log("%s clings to unlife at 1 HP — click it to finish (Unlife costs 2 energy), or eat a lemon to become Electrified!" % mob.get("name", "Mob"))
		on_player_moved()
	elif mob.get("burrowed", false):
		pass   # underground — sits out this attack; _run_mob_turn_sequence
			   # (triggered by the player's next move) will consume _skip_next_turn
			   # and resurface it there, exactly once
	else:
		on_player_moved()


## Ricochet: after the primary hit, the shuriken bounces to one random OTHER
## enemy in combat for 1 damage (resistances apply, min 1). Skips dead and
## burrowed mobs and any mob whose armor phase rejects this attack. Respects
## the Cistronia lethal guard. A ricochet kill goes through the normal death flow.
func _shuriken_ricochet(origin_id: int, atk: Dictionary, type_data: Dictionary) -> void:
	var candidates: Array = []
	for other_id in _active_mob_ids:
		if other_id == origin_id:
			continue
		if other_id < 0 or other_id >= GameState.monsters.size():
			continue
		var other: Dictionary = GameState.monsters[other_id]
		if int(other.get("hp", 0)) <= 0 or other.get("burrowed", false):
			continue
		if not _get_phase_allowance(other, atk)["allowed"]:
			continue
		candidates.append(other_id)
	if candidates.is_empty():
		return

	var target_id: int = candidates[randi() % candidates.size()]
	_spawn_attack_effect(target_id, type_data)
	await get_tree().create_timer(ShurikenEffect.FLIGHT_TIME).timeout
	if not is_inside_tree():
		return

	var target: Dictionary = GameState.monsters[target_id]
	if int(target.get("hp", 0)) <= 0:
		return
	var mult: float = target.get("resistances", {}).get("physical", 1.0)
	var dmg: int = max(1, int(round(1.0 * mult)))
	var hp_after: int = max(0, int(target.get("hp", 0)) - dmg)
	target["hp"] = _guard_cistronia_lethal(target, hp_after, bool(target.get("unlife_cracked", false)))
	GameState.monsters[target_id] = target
	var card = _get_card_for_mob(target_id)
	if card:
		card.refresh_from_state()
	_log("The shuriken ricochets into %s for %d!" % [target.get("name", "Mob"), dmg])
	if int(target["hp"]) <= 0:
		_on_mob_died(target_id)   # not awaited, same as other kill paths


## ── Area spells ──────────────────────────────────────────────────────────────
## Fire and Ice resolve against every enemy in the fight instead of a single
## target. Ice additionally freezes the mobs it hits: a frozen mob skips its
## next attack and drops any attack it had already telegraphed.

func _collect_aoe_targets(atk: Dictionary) -> Array:
	var targets: Array = []
	for mob_id in _active_mob_ids:
		if mob_id < 0 or mob_id >= GameState.monsters.size():
			continue
		var mob: Dictionary = GameState.monsters[mob_id]
		if int(mob.get("hp", 0)) <= 0 or mob.get("burrowed", false):
			continue
		# Phased armor still shrugs off spells it doesn't allow.
		if not _get_phase_allowance(mob, atk)["allowed"]:
			continue
		targets.append(mob_id)
	return targets


func _cast_aoe_spell(atk: Dictionary, type_data: Dictionary) -> void:
	var targets: Array = _collect_aoe_targets(atk)
	if targets.is_empty():
		_log("The spell fizzles — there is nothing to hit.")
		return

	var freezes    := String(atk.get("attack_type", "")) == "ice_spell"
	var spell_name := String(atk.get("name", "Spell"))
	var element    := ItemRegistry.get_element(String(atk.get("item_key", "")))
	var base_dmg: int = max(1, int(round(float(atk.get("damage", 1)) * float(type_data.get("damage_mult", 1.0)))))

	_attack_in_progress = true
	if not freezes:
		_play_sound(FIRE_SPELL_SOUND)
	var killed: Array = []
	for mob_id in targets:
		var mob: Dictionary = GameState.monsters[mob_id]
		var mult: float = mob.get("resistances", {}).get(element, 1.0)
		var dmg: int = max(1, int(round(base_dmg * mult)))
		var hp_after: int = max(0, int(mob.get("hp", 0)) - dmg)
		var was_cracked: bool = bool(mob.get("unlife_cracked", false))
		mob["hp"] = _guard_cistronia_lethal(mob, hp_after, was_cracked)
		GameState.monsters[mob_id] = mob

		_spawn_attack_effect(mob_id, type_data)
		var card = _get_card_for_mob(mob_id)
		if card:
			card.refresh_from_state()

		if freezes and int(GameState.monsters[mob_id].get("hp", 0)) > 0:
			_skip_next_turn[mob_id] = true
			_telegraphed.erase(mob_id)
			if card:
				card.set_telegraphed(false)

		if int(GameState.monsters[mob_id].get("hp", 0)) <= 0:
			killed.append(mob_id)

		if targets.size() > 1:
			await get_tree().create_timer(HIT_DELAY).timeout
			if not is_inside_tree():
				return
	_attack_in_progress = false

	if atk.get("is_spell", false) and int(atk.get("hotbar_index", -1)) >= 0:
		InventoryState.consume_hotbar_item(int(atk.get("hotbar_index", -1)))

	GameState.mark_dirty()
	SaveManager.save()

	if killed.size() < targets.size():
		if freezes:
			_log("%s freezes every enemy in place — they skip their next attack!" % spell_name)
		else:
			_log("%s engulfs every enemy in flames!" % spell_name)

	for mob_id in killed:
		await _on_mob_died(mob_id)
		if not is_inside_tree():
			return

	if _active_mob_ids.is_empty():
		return   # the death flow already closed the fight
	on_player_moved()

## Bombs resolve immediately on throw. The armor-phase check already happened
## in _do_player_attack before we got here, so a deflected bomb is never consumed.
func _throw_bomb(mob_id: int, atk: Dictionary) -> void:
	var target_mob = GameState.monsters[mob_id]
	var resistances = target_mob.get("resistances", {})
	var atk_element = ItemRegistry.get_element(atk.item_key)
	var resist_mult = resistances.get(atk_element, 1.0)
	var dmg = max(1, int(round(atk.damage * resist_mult)))


	if atk.hotbar_index >= 0:
		InventoryState.consume_hotbar_item(atk.hotbar_index)


	_detonate_bomb(mob_id, dmg)




func _detonate_bomb(mob_id: int, dmg: int) -> void:
	if mob_id >= GameState.monsters.size():
		return
	_play_explosion_sound()
	var mob = GameState.monsters[mob_id]
	var mob_name: String = mob.get("name", "Mob")
	var phase_before := _get_mob_phase(mob)


	# Bombs are ranged: a self-destruct mob (Kaze Shroom) still goes off when
	# hit, but at a distance, so the player takes no damage and no turn passes.
	var retaliation := _get_retaliatory_attack(mob)
	if not retaliation.is_empty():
		_spawn_mob_attack_effect(mob_id, retaliation.get("attack_name", "Explode"))
		_telegraphed.erase(mob_id)
		var shroom_card = _get_card_for_mob(mob_id)
		if shroom_card:
			shroom_card.set_telegraphed(false)
		mob["hp"] = 0
		GameState.monsters[mob_id] = mob
		if shroom_card:
			shroom_card.refresh_from_state()
		GameState.mark_dirty()
		SaveManager.save()
		_log("The bomb sets off %s — it explodes harmlessly at a distance!" % mob_name)
		_on_mob_died(mob_id)
		return


	var was_cracked: bool = bool(mob.get("unlife_cracked", false))
	var raw_hp: int = max(0, mob.get("hp", 0) - dmg)
	var new_hp: int = _guard_cistronia_lethal(mob, raw_hp, was_cracked)
	var cistronia_guarded: bool = new_hp != raw_hp
	mob["hp"] = new_hp
	GameState.monsters[mob_id] = mob


	_spawn_attack_effect(mob_id, ItemRegistry.get_attack_type_data("bomb_throw"))
	var card = _get_card_for_mob(mob_id)
	if card:
		card.refresh_from_state()
	GameState.mark_dirty()
	SaveManager.save()


	if cistronia_guarded:
		_log("The bomb goes off — %s clings to unlife at 1 HP! Click it to finish (Unlife costs 2 energy), or eat a lemon to become Electrified." % mob_name)
	elif phase_before == 1 and _get_mob_phase(mob) == 2:
		_log("The bomb goes off — %s takes %d damage! The fossil armor cracks apart — finish its exposed bones with a sword!" % [mob_name, dmg])
	else:
		_log("The bomb goes off — %s takes %d damage!" % [mob_name, dmg])


	if new_hp <= 0:
		_on_mob_died(mob_id)
		return


	# Surviving target: the throw uses the turn, like any other attack.
	on_player_moved()

func _spawn_attack_effect(mob_id: int, type_data: Dictionary) -> Node2D:
	var scene: PackedScene = type_data.get("effect_scene", null)
	if scene == null:
		return null
	var card = _get_card_for_mob(mob_id)
	if card == null:
		return null
	var layer := _ensure_fx_layer()
	var fx: Node2D = scene.instantiate()
	fx.position = _effect_anchor_global(card) - layer.global_position   # BEFORE add_child (ArrowEffect tweens from its spawn position in _ready)
	layer.add_child(fx)
	return fx


## VFX live outside every container-managed card so a spawned effect can
## never disturb (or be disturbed by) the mob row's layout.
func _ensure_fx_layer() -> Node2D:
	if is_instance_valid(_fx_layer):
		return _fx_layer
	_fx_layer = Node2D.new()
	_fx_layer.name = "FxLayer"
	_fx_layer.z_index = 50
	add_child(_fx_layer)
	return _fx_layer


## Global (canvas) center of the mob's sprite, so effects land on the enemy
## art instead of a hard-coded guess. Replicates TextureRect's
## STRETCH_KEEP_ASPECT placement (fit + top-left anchored) because the
## sprite's rect carries a 40px gutter the art doesn't fill.
func _effect_anchor_global(card: Node) -> Vector2:
	var card_ctrl := card as Control
	if card_ctrl == null:
		return Vector2.ZERO
	var fallback := card_ctrl.global_position + Vector2(60, 40)
	var sprite := card_ctrl.get_node_or_null("SpriteRow/Sprite") as TextureRect
	if sprite == null or sprite.texture == null:
		return fallback
	var rect := sprite.get_global_rect()
	var tex_size := sprite.texture.get_size()
	if tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return fallback
	var drawn := Vector2(tex_size.x * rect.size.y / tex_size.y, rect.size.y)
	if drawn.x > rect.size.x:
		drawn = Vector2(rect.size.x, tex_size.y * rect.size.x / tex_size.x)
	return rect.position + drawn / 2.0


func _play_sound(stream: AudioStream) -> void:
	if stream == null:
		return
	var player := AudioStreamPlayer.new()
	player.stream = stream
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()


func _play_sword_sound() -> void:
	_play_sound(SWORD_SOUND)


func _play_explosion_sound() -> void:
	_play_sound(EXPLOSION_SOUND)


## Bow twang — falls back to the sword swoosh until
## res://assets/sounds/items/bow.mp3 has been added.
func _play_bow_sound() -> void:
	if ResourceLoader.exists(BOW_SOUND_PATH):
		_play_sound(load(BOW_SOUND_PATH) as AudioStream)
	else:
		_play_sound(SWORD_SOUND)


func _play_hurt_sound() -> void:
	if HURT_SOUNDS.is_empty():
		return
	_play_sound(HURT_SOUNDS[randi() % HURT_SOUNDS.size()])


func _xp_needed_for_level(level: int) -> int:
	return XP_TO_NEXT_BY_LEVEL[clampi(level - 1, 0, XP_TO_NEXT_BY_LEVEL.size() - 1)]


func _on_mob_died(mob_id: int) -> void:
	if _finish_hint_mob_id == mob_id:
		_hide_finish_hint()
	var xp_gain = GameState.monsters[mob_id].get("xp_reward", 1)
	var p       = GameState.player
	p["xp"]     = p.get("xp", 0) + xp_gain
	var level_msg := ""
	while p["xp"] >= p.get("xp_to_next", 4):
		p["xp"]         -= p["xp_to_next"]
		p["level"]       = p.get("level", 1) + 1
		p["xp_to_next"]  = _xp_needed_for_level(p["level"])
		level_msg = "Level up! Now level %d." % p["level"]
	GameState.player = p
	refresh_stats()

	var drop_msg = _roll_loot(mob_id)

	_notify_tile_mob_dead(mob_id)

	GameState.monsters[mob_id]["hp"] = 0
	GameState.mark_dirty()
	SaveManager.save()

	var final_msgs: Array = []
	if level_msg   != "": final_msgs.append(level_msg)
	if drop_msg    != "": final_msgs.append(drop_msg)
	if not final_msgs.is_empty():
		_log(" ".join(final_msgs))

	await get_tree().create_timer(DEATH_VFX_DURATION).timeout

	if not is_inside_tree():
		return   # scene changed / node freed while we were waiting

	_active_mob_ids.erase(mob_id)
	_skip_next_turn.erase(mob_id)
	_telegraphed.erase(mob_id)
	_remove_mob_card(mob_id)

	if _active_mob_ids.is_empty():
		end_combat()
		_check_all_mobs_cleared()
	# Otherwise the level-up / loot line stays up while the fight continues.

func _check_all_mobs_cleared() -> void:
	for monster in GameState.monsters:
		if monster.get("hp", 0) > 0:
			return
	if not is_inside_tree():
		return
	var game = get_tree().get_first_node_in_group("game")
	if game and game.has_method("spawn_exit_door"):
		game.spawn_exit_door()


func _do_mob_turn(mob_id: int) -> void:
	if _player_stunned:
		_player_stunned = false
		_log("You were stunned — mob skips!")
		return

	var card = _get_card_for_mob(mob_id)
	if card == null:
		return

	if not _telegraphed.has(mob_id):
		var selected_atk: Dictionary = card.do_mob_turn()
		if selected_atk.is_empty():
			return
		_telegraphed[mob_id] = selected_atk
		card.set_telegraphed(true, selected_atk)
		_log("%s readies %s!" % [GameState.monsters[mob_id].get("name", "Mob"), selected_atk.get("attack_name", "an attack")])
		return

	var atk: Dictionary = _telegraphed[mob_id]
	_telegraphed.erase(mob_id)
	card.set_telegraphed(false)
	GameState.monsters[mob_id]["burrow_locked"] = false   # it acted; may burrow again
	if _shielded_this_turn:
		_shielded_this_turn = false  # v1: blocks only the first resolving mob
		await _play_attack_lunge(card, mob_id)
		if not is_inside_tree():
			return
		_spawn_mob_attack_effect(mob_id, atk.get("attack_name", ""))
		_show_block_feedback(mob_id, atk.get("attack_name", ""), card)

		var blocked_name: String = GameState.monsters[mob_id].get("name", "Mob")
		var blocked_attack: String = atk.get("attack_name", "attack")
		var shield_idx := InventoryState.equipped_shield_index
		var shield_key: String = ""
		if shield_idx >= 0 and shield_idx < InventoryState.hotbar.size():
			shield_key = InventoryState.hotbar[shield_idx].get("item_key", "")
		var block_amount = ItemRegistry.get_block_amount(shield_key)
		var damage = max(0, atk.get("damage", 1) - block_amount)
		var p = GameState.player
		var effect = atk.get("effect", 0)
		var hp_before: int = p.get("hp", 0)

		p["hp"] = max(0, p.get("hp", 0) - damage)
		var msg: String
		if SELF_DESTRUCT_ATTACKS.get(blocked_attack, false) and damage == 0:
			msg = "%s explodes harmlessly against your shield!" % blocked_name
		elif SELF_DESTRUCT_ATTACKS.get(blocked_attack, false):
			msg = "%s's %s was partially blocked — %d damage gets through before it self-destructs!" % [blocked_name, blocked_attack, damage]
		elif damage == 0:
			msg = "Blocked %s's %s!" % [blocked_name, blocked_attack]
		else:
			msg = "%s's %s was partially blocked — %d damage gets through!" % [blocked_name, blocked_attack, damage]

		match int(effect):
			MobAttackData.Effect.POISON:
				msg += _apply_poison_status(p)
			MobAttackData.Effect.STUN:
				_player_stunned = true
				msg += " You are stunned!"
			MobAttackData.Effect.STEAL:
				if InventoryState.has_item("gomelin_ring"):
					msg += " The Gomelin Ring wards off the pilfer!"
				else:
					var stolen = _steal_random_item()
					if stolen != "":
						msg += " Gomelin steals your %s!" % ItemRegistry.get_item_name(stolen)
			MobAttackData.Effect.FREEZE:
				msg += _apply_freeze_status(p)

		# Poison ticks down once per mob turn — but not on the turn it was just
		# applied/refreshed, so a fresh poison always lasts its full 3-5 turns.
		if effect != MobAttackData.Effect.POISON and p.get("poison_turns", 0) > 0:
			p["poison_turns"] = max(0, p["poison_turns"] - 1)
			if p["poison_turns"] == 0:
				msg += " Poison wears off."
		if effect != MobAttackData.Effect.FREEZE and p.get("frozen_turns", 0) > 0:
			p["frozen_turns"] = max(0, p["frozen_turns"] - 1)
			if p["frozen_turns"] == 0:
				InventoryState.thaw_all_slots()
				msg += " Your inventory thaws."
		msg += _tick_electrified(p)

		GameState.player = p
		GameState.mark_dirty()
		SaveManager.save()
		refresh_stats()
		if p.get("hp", 0) < hp_before:
			_play_hurt_sound()
		_log(msg)

		if p["hp"] <= 0:
			_on_player_died()
			return

		if SELF_DESTRUCT_ATTACKS.get(blocked_attack, false):
			await _self_destruct_mob(mob_id)
		return

	await _play_attack_lunge(card, mob_id)
	if not is_inside_tree():
		return

	_spawn_mob_attack_effect(mob_id, atk.get("attack_name", ""))

	var p      = GameState.player
	var damage = atk.get("damage", 1)
	var effect = atk.get("effect", 0)
	#print("DEBUG atk=", atk, " effect=", effect, " typeof=", typeof(effect))
	var hp_before: int = p.get("hp", 0)

	p["hp"] = max(0, p.get("hp", 0) - damage)
	var msg = "%s hits you for %d!" % [GameState.monsters[mob_id].get("name", "Mob"), damage]

	var atk_name: String = atk.get("attack_name", "")
	var is_self_destruct: bool = SELF_DESTRUCT_ATTACKS.get(atk_name, false)

	match int(effect):
		MobAttackData.Effect.POISON:
			msg += _apply_poison_status(p)
		MobAttackData.Effect.STUN:
			_player_stunned = true
			msg += " You are stunned!"
		MobAttackData.Effect.STEAL:
			if InventoryState.has_item("gomelin_ring"):
				msg += " The Gomelin Ring wards off the pilfer!"
			else:
				var stolen = _steal_random_item()
				if stolen != "":
					msg += " Gomelin steals your %s!" % ItemRegistry.get_item_name(stolen)
		MobAttackData.Effect.FREEZE:
			msg += _apply_freeze_status(p)

	# Poison ticks down once per mob turn — but not on the turn it was just
	# applied/refreshed, so a fresh poison always lasts its full 3-5 turns.
	if effect != MobAttackData.Effect.POISON and p.get("poison_turns", 0) > 0:
		p["poison_turns"] = max(0, p["poison_turns"] - 1)
		if p["poison_turns"] == 0:
			msg += " Poison wears off."
	if effect != MobAttackData.Effect.FREEZE and p.get("frozen_turns", 0) > 0:
		p["frozen_turns"] = max(0, p["frozen_turns"] - 1)
		if p["frozen_turns"] == 0:
			InventoryState.thaw_all_slots()
			msg += " Your inventory thaws."
	msg += _tick_electrified(p)

	GameState.player = p
	GameState.mark_dirty()
	SaveManager.save()
	refresh_stats()
	if p.get("hp", 0) < hp_before:
		_play_hurt_sound()
	_log(msg)

	if p["hp"] <= 0:
		_on_player_died()
		return

	# Self-destruct attacks (e.g. Kaze Shroom's Explode) kill the mob after
	# resolving through the normal telegraph-and-shield attack flow.
	if is_self_destruct:
		await _self_destruct_mob(mob_id)

## Reflects melee damage from a thorny mob (e.g. Cactus) back onto the player.
func _apply_thorns_damage(mob_id: int, thorns_damage: int) -> void:
	if mob_id >= GameState.monsters.size() or thorns_damage <= 0:
		return
	var mob_name: String = GameState.monsters[mob_id].get("name", "Mob")
	var p: Dictionary = GameState.player
	var hp_before: int = int(p.get("hp", 0))
	p["hp"] = max(0, hp_before - thorns_damage)
	GameState.player = p
	GameState.mark_dirty()
	SaveManager.save()
	refresh_stats()
	if int(p.get("hp", 0)) < hp_before:
		_play_hurt_sound()
	_log("%s's thorns damage you for %d!" % [mob_name, thorns_damage])
	if int(p.get("hp", 0)) <= 0:
		_on_player_died()


## Returns the self-destruct attack (e.g. Kaze Shroom's Explode) carried by
## a runtime mob dict, or {} if it has none. Used for retaliatory explosions
## when the mob is struck by a melee attack.
func _get_retaliatory_attack(mob: Dictionary) -> Dictionary:
	for atk in mob.get("attacks", []):
		if SELF_DESTRUCT_ATTACKS.get(atk.get("attack_name", ""), false):
			return atk
	return {}


## Striking a self-destruct mob with a melee attack (unshielded) makes it
## explode immediately: full Explode damage to the player, then the mob dies
## through the normal death flow (XP, loot, tile update). Shielded attacker
## damage is reduced by the equipped shield's block amount.
func _apply_retaliatory_explosion(mob_id: int, retaliation: Dictionary) -> void:
	if mob_id >= GameState.monsters.size():
		return
	var mob = GameState.monsters[mob_id]
	var mob_name: String = mob.get("name", "Mob")
	var atk_name: String = retaliation.get("attack_name", "Explode")
	var damage: int = int(retaliation.get("damage", 1))

	_spawn_mob_attack_effect(mob_id, atk_name)
	var card = _get_card_for_mob(mob_id)
	if card:
		card.set_telegraphed(false)
	_telegraphed.erase(mob_id)

	if _shielded_this_turn:
		var shield_idx := InventoryState.equipped_shield_index
		var shield_key: String = ""
		if shield_idx >= 0 and shield_idx < InventoryState.hotbar.size():
			shield_key = InventoryState.hotbar[shield_idx].get("item_key", "")
		damage = max(0, damage - ItemRegistry.get_block_amount(shield_key))
		_shielded_this_turn = false

	var p = GameState.player
	var hp_before: int = p.get("hp", 0)
	p["hp"] = max(0, p.get("hp", 0) - damage)
	GameState.player = p
	GameState.mark_dirty()
	SaveManager.save()
	refresh_stats()
	if p.get("hp", 0) < hp_before:
		_play_hurt_sound()
	if damage == 0:
		_log("%s explodes harmlessly against your shield!" % mob_name)
	else:
		_log("%s explodes! It hits you for %d!" % [mob_name, damage])

	if p.get("hp", 0) <= 0:
		_on_player_died()
		if int(GameState.player.get("hp", 0)) <= 0:
			return
		# Talisman saved the player — the explosion still kills the mob.

	mob = GameState.monsters[mob_id]
	if mob.get("hp", 0) > 0:
		mob["hp"] = 0
		GameState.monsters[mob_id] = mob
		if card:
			card.refresh_from_state()
		GameState.mark_dirty()
		SaveManager.save()
	_on_mob_died(mob_id)


## Kills a mob that self-destructed as part of its own turn (e.g. Kaze
## Shroom's Explode) and routes it through the normal death flow — grey
## fade, XP, loot, tile update.
func _self_destruct_mob(mob_id: int) -> void:
	if mob_id >= GameState.monsters.size():
		return
	var mob = GameState.monsters[mob_id]
	if mob.get("hp", 0) <= 0:
		return   # already dead — avoid double death handling

	mob["hp"] = 0
	GameState.monsters[mob_id] = mob

	var card = _get_card_for_mob(mob_id)
	if card:
		card.refresh_from_state()   # grey fade fires immediately, same as other mobs

	await _on_mob_died(mob_id)

## Applies the poison status. First application just starts the timer with
## no damage. Getting poisoned again while already poisoned costs a heart
## and refreshes the duration — an incentive to clear it or avoid repeat hits.
func _apply_poison_status(p: Dictionary) -> String:
	var already_poisoned = p.get("poison_turns", 0) > 0
	p["poison_turns"] = randi_range(3, 5)
	if already_poisoned:
		p["hp"] = max(0, p.get("hp", 0) - 1)
		return " Poison flares up! (-1 heart)"
	return " You are poisoned!"


## Freeze lasts exactly five subsequent mob turns. Repeated applications
## refresh the duration and lock one more inventory slot, up to three slots.
func _apply_freeze_status(p: Dictionary) -> String:
	var already_frozen = p.get("frozen_turns", 0) > 0
	p["frozen_turns"] = 5
	var froze_slot = InventoryState.freeze_random_slot(3)

	var msg := ""
	if froze_slot:
		msg = " Your inventory freezes!" if not already_frozen else " Another inventory slot freezes!"
	else:
		msg = " You are frozen!"

	if already_frozen:
		p["hp"] = max(0, p.get("hp", 0) - 1)
		msg += " (-1 heart)"

	return msg
	
## ── Auto-heal talisman ──────────────────────────────────────────────────────
## The "Talisman of Last Resort" is a passive item: while it sits anywhere in
## the player's inventory (hotbar or bag), a lethal hit automatically consumes
## the best available healing item to prevent death. Only healing consumables
## (items with heal_amount > 0) are eligible. The talisman itself is never
## consumed.
##
## Priority: the item with the HIGHEST heal_amount is used first so the player
## gets the most value out of a panic save.

## Healing item keys the talisman may auto-consume, ordered by descending
## heal_amount so the strongest potion is preferred. Extend this list when new
## healing consumables are added to ItemRegistry.
const _AUTO_HEAL_ITEMS: Array[String] = ["health_potion", "berries"]


## Attempts to prevent a fatal blow by auto-consuming a healing item. Returns
## true when the player was saved (HP is now > 0), false when no suitable item
## was available. Called right before _on_player_died() at every death site.
func _try_auto_heal() -> bool:
	if not InventoryState.has_item("talisman_auto_heal"):
		return false

	var p: Dictionary = GameState.player
	if int(p.get("hp", 0)) > 0:
		return false   # not actually lethal — nothing to do

	for item_key in _AUTO_HEAL_ITEMS:
		if not InventoryState.has_item(item_key):
			continue
		var heal: int = ItemRegistry.get_heal_amount(item_key)
		if heal <= 0:
			continue
		# Consume one unit from wherever it is stored (hotbar or bag).
		if not InventoryState.consume_item(item_key):
			continue
		# Restore HP (clamped to max_hp).
		p["hp"] = mini(int(p.get("hp", 0)) + heal, int(p.get("max_hp", 10)))
		GameState.player = p
		GameState.mark_dirty()
		SaveManager.save()
		refresh_stats()
		_log("Your Talisman of Last Resort glows! It consumes a %s — %d HP restored!" % [
			ItemRegistry.get_item_name(item_key), heal])
		return true

	return false


func _on_player_died() -> void:
	if _try_auto_heal():
		return
	set_combat_input_enabled(false)
	_log("You died on %s! Resetting..." % _floor_display())
	await get_tree().create_timer(1.5).timeout
	SaveManager.reset()
	get_tree().change_scene_to_file("res://scenes/init.tscn")


func _notify_tile_mob_dead(mob_id: int) -> void:
	var tile_key = GameState.monsters[mob_id].get("tile_key", "")
	if tile_key == "":
		return
	var parts = tile_key.split(",")
	if parts.size() < 2:
		return
	var gx = parts[0].to_int()
	var gy = parts[1].to_int()

	for tile in get_tree().get_nodes_in_group("tiles"):
		if tile.grid_x == gx and tile.grid_y == gy:
			tile.on_mob_defeated()
			return

	var game = get_tree().get_first_node_in_group("game")
	if game:
		for tile in game.get_children():
			if tile.get("grid_x") == gx and tile.get("grid_y") == gy:
				tile.on_mob_defeated()
				return

	if GameState.tiles.has(tile_key):
		GameState.tiles[tile_key]["mob_dead"] = true

func _get_card_for_mob(mob_id: int) -> Node:
	for card in mob_row.get_children():
		if card.mob_id == mob_id:
			return card
	return null


## TEMPORARY [FXDBG] layout probe — remove once the mob-position bug is pinned.
func _fxdbg(_tag: String, mob_id: int) -> void:
	var c := _get_card_for_mob(mob_id) as MobView
	if c == null:
		return
	var s := c.get_node_or_null("SpriteRow/Sprite") as TextureRect
	var _rect := s.get_global_rect() if s else Rect2()


func _log(msg: String, tooltip_msg: String = "") -> void:
	if msg == "":
		return
	# Looked up lazily: ChatLog lives in main.tscn, outside this scene.
	if _chat == null or not is_instance_valid(_chat):
		_chat = get_tree().get_first_node_in_group("chat_log")
	if _chat:
		_chat.add_message(msg)


func _clear_children(node: Node) -> void:
	if node == null:
		return
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()

func _scroll_mobs(direction: int) -> void:
	var card_count = mob_row.get_child_count()
	_scroll_index = clampi(_scroll_index + direction, 0, max(0, card_count - 1))
	mob_scroll.scroll_horizontal = _scroll_index * CARD_WIDTH

func _on_inventory_slot_clicked(index: int) -> void:
	if _attack_in_progress or _mob_turns_running:
		return
	if _turn_phase != "player":
		return
	var slot = InventoryState.hotbar[index]
	var item_key = slot.get("item_key", "")
	if slot.get("frozen", false) or item_key == "":
		return

	var item_type = ItemRegistry.get_type(item_key)

	if item_type == "weapon":
		InventoryState.equip_item(index)
		var equipped = InventoryState.equipped_index == index
		_log("%s %s." % [ItemRegistry.get_item_name(item_key), "equipped" if equipped else "unequipped"])
		return

	if item_type == "spell":
		_cast_spell_from_hotbar(index)
		return

	if item_type == "shield":
		InventoryState.equip_shield(index)
		var equipped_shield = InventoryState.equipped_shield_index == index
		_log("Shield %s." % ["equipped" if equipped_shield else "unequipped"])
		return

	if item_type == "ammo":
		_log("%s is ammunition — equip a Hunting Bow to use it." % ItemRegistry.get_item_name(item_key))
		return

	if item_type == "talisman":
		_log("%s is a passive talisman — keep it in your inventory." % ItemRegistry.get_item_name(item_key))
		return

	if item_key == "berries":
		_try_heal(index, 3, "You eat the berries and restore %d HP.")
		return

	if item_key == "health_potion":
		_try_heal(index, ItemRegistry.get_heal_amount(item_key),
			"You drink the Health Potion and restore %d HP.")
		return

	if item_key == "energy_potion":
		var p = GameState.player
		if int(p.get("energy", 0)) >= int(p.get("max_energy", 10)):
			_log("You're already brimming with energy.")
			return
		var energy_before: int = p.get("energy", 0)
		p["energy"] = mini(energy_before + ItemRegistry.get_energy_amount(item_key),
			int(p.get("max_energy", 10)))
		var energy_restored: int = int(p["energy"]) - energy_before
		GameState.player = p
		InventoryState.consume_hotbar_item(index)
		GameState.mark_dirty()
		SaveManager.save()
		refresh_stats()
		_log("You drink the Energy Potion and restore %d energy." % energy_restored)
		_spend_turn_if_in_combat()
		return

	if item_key == "lemon":
		var p = GameState.player
		var energy_gain := ItemRegistry.get_energy_amount(item_key)
		var zap_turns := ItemRegistry.get_electrified_turns(item_key)
		if int(p.get("energy", 0)) >= int(p.get("max_energy", 10)) \
				and int(p.get("electrified_turns", 0)) > 0:
			_log("You're full of energy and already Electrified.")
			return
		var energy_before: int = p.get("energy", 0)
		p["energy"] = mini(energy_before + energy_gain, int(p.get("max_energy", 10)))
		var energy_restored: int = int(p["energy"]) - energy_before
		p["electrified_turns"] = zap_turns
		GameState.player = p
		InventoryState.consume_hotbar_item(index)
		GameState.mark_dirty()
		SaveManager.save()
		refresh_stats()
		_log(
			"Lemon bite! Electrified %d turns\n(+%d energy)." % [zap_turns, energy_restored],
			"You bite a lemon — sour current courses through you! Restored %d energy, Electrified for %d turns. Electrified strikes finish foes in Cistronia outright — they never cling to unlife." % [energy_restored, zap_turns]
		)
		_spend_turn_if_in_combat()
		return


## Shared heal path for berries and potions: never consumed at full HP.
func _try_heal(slot_idx: int, base_amount: int, verb: String) -> void:
	var p = GameState.player
	if int(p.get("hp", 0)) >= int(p.get("max_hp", 10)):
		_log("You're already at full HP.")
		return

	var hp_before: int = p.get("hp", 0)
	p["hp"] = mini(hp_before + base_amount, int(p.get("max_hp", 10)))
	var restored: int = int(p["hp"]) - hp_before
	GameState.player = p
	InventoryState.consume_hotbar_item(slot_idx)
	GameState.mark_dirty()
	SaveManager.save()
	refresh_stats()

	_log(verb % restored)
	_spend_turn_if_in_combat()


## A successful consumable in combat ends the player's turn, exactly like
## Pass Turn. Out of combat it costs nothing. Rejected uses (full HP/energy)
## return before ever reaching this.
func _spend_turn_if_in_combat() -> void:
	if _active_mob_ids.is_empty():
		return
	on_player_moved()

func _on_bag_opened() -> void:
	if is_instance_valid(_bag_ui):
		var open_ui = _bag_ui
		_bag_ui = null
		inv_ui.set_drag_enabled(false)
		open_ui.queue_free()
		return
	_bag_ui = BagUIScene.instantiate()
	get_tree().current_scene.add_child(_bag_ui)
	_bag_ui.closed.connect(_on_bag_closed)
	inv_ui.set_drag_enabled(true)


func _on_bag_closed() -> void:
	_bag_ui = null
	inv_ui.set_drag_enabled(false)


## Closes the hotbar bag without toggling it open. Used when another modal
## (e.g. the shop) takes over the screen, so only one bag is ever visible.
func close_bag() -> void:
	if not is_instance_valid(_bag_ui):
		return
	_bag_ui.queue_free()
	_bag_ui = null
	if inv_ui:
		inv_ui.set_drag_enabled(false)

func _steal_random_item() -> String:
	if InventoryState.has_item("gomelin_ring"):
		return ""
	var candidates: Array = []
	for i in range(InventoryState.HOTBAR_SIZE):
		if i == InventoryState.equipped_index or i == InventoryState.equipped_shield_index:
			continue
		var slot = InventoryState.hotbar[i]
		if slot.get("item_key", "") != "" and not slot.get("frozen", false):
			candidates.append(i)
	if candidates.is_empty():
		return ""
	var idx = candidates[randi() % candidates.size()]
	var item_key = InventoryState.hotbar[idx]["item_key"]
	InventoryState.consume_hotbar_item(idx)
	return item_key
	
func _roll_loot(mob_id: int) -> String:
	var loot_table: Array = GameState.monsters[mob_id].get("loot_table", [])
	if loot_table.is_empty():
		return ""

	var drops: Array = []
	for entry in loot_table:
		if randf() < entry.get("chance", 0.0):
			var amount = randi_range(entry.get("min", 1), entry.get("max", 1))
			var item_key: String = entry.get("item_key", "")
			var leftover: int = InventoryState.add_item(item_key, amount)
			print("[LOOT] key=%s rolled=%d leftover=%d" % [item_key, amount, leftover])
			var added: int = amount - leftover
			if added > 0:
				drops.append("%s x%d" % [ItemRegistry.get_item_name(item_key), added])
			if leftover > 0:
				drops.append("%s x%d lost (pack full)" % [ItemRegistry.get_item_name(item_key), leftover])

	if drops.is_empty():
		return ""
	return "%s dropped: %s" % [GameState.monsters[mob_id].get("name", "Mob"), ", ".join(drops)]
	
	
func _spawn_mob_attack_effect(mob_id: int, attack_name: String) -> void:
	var scene: PackedScene = MOB_ATTACK_EFFECTS.get(attack_name, null)
	if scene == null:
		return
	var card = _get_card_for_mob(mob_id)
	if card == null:
		return
	var layer := _ensure_fx_layer()
	var fx: Node2D = scene.instantiate()
	fx.position = _effect_anchor_global(card) - layer.global_position   # BEFORE add_child
	layer.add_child(fx)


## Shows the outcome where the action happened, rather than leaving the
## player to infer a successful block from the combat log alone.
func _show_block_feedback(mob_id: int, attack_name: String, card: Control) -> void:
	if card == null or not is_instance_valid(card):
		return

	var mob_name: String = GameState.monsters[mob_id].get("name", "Mob")
	var feedback := Label.new()
	feedback.text = "SHIELD BLOCK!\n%s's %s" % [mob_name, attack_name]
	feedback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	feedback.add_theme_font_size_override("font_size", 15)
	feedback.add_theme_color_override("font_color", Color(0.82, 0.94, 1.0))
	feedback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feedback.z_index = 20

	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.06, 0.18, 0.33, 0.94)
	panel.border_color = Color(0.42, 0.79, 1.0, 1.0)
	panel.set_border_width_all(2)
	panel.set_corner_radius_all(6)
	panel.content_margin_left = 8
	panel.content_margin_right = 8
	panel.content_margin_top = 4
	panel.content_margin_bottom = 4
	feedback.add_theme_stylebox_override("normal", panel)

	add_child(feedback)
	feedback.size = feedback.get_combined_minimum_size()
	feedback.position = card.get_global_rect().get_center() - global_position - feedback.size / 2.0

	var start_position := feedback.position
	feedback.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(feedback, "modulate:a", 1.0, 0.12)
	tween.parallel().tween_property(feedback, "position:y", start_position.y - 16.0, 0.55)
	tween.tween_property(feedback, "modulate:a", 0.0, 0.25)
	tween.tween_callback(feedback.queue_free)

func on_player_moved(shielded: bool = false) -> void:
	if _mob_turns_running or _attack_in_progress:
		return
	if _active_mob_ids.is_empty():
		return
	_turn_phase = "enemy"
	_update_turn_label()
	_hide_finish_hint()
	_refresh_mob_tooltips()
	set_combat_input_enabled(false)
	_run_mob_turn_sequence(shielded)


func _run_mob_turn_sequence(shielded: bool = false) -> void:
	_shielded_this_turn = shielded
	_mob_turns_running = true
	for mob_id in _active_mob_ids.duplicate():
		if not _active_mob_ids.has(mob_id):
			continue
		if mob_id >= GameState.monsters.size():
			continue
		if GameState.monsters[mob_id].get("hp", 0) <= 0:
			continue

		if _skip_next_turn.get(mob_id, false):
			_skip_next_turn.erase(mob_id)
			if GameState.monsters[mob_id].get("burrowed", false):
				GameState.monsters[mob_id]["burrowed"] = false
				var seq_card = _get_card_for_mob(mob_id)
				if seq_card:
					seq_card.refresh_from_state()
			continue
			
		await _do_mob_turn(mob_id)
		

		if not is_inside_tree():
			_mob_turns_running = false
			return
		if GameState.player.get("hp", 0) <= 0:
			_mob_turns_running = false
			return

		await get_tree().create_timer(MOVE_TURN_DELAY).timeout
	_mob_turns_running = false
	_shielded_this_turn = false
	_turn_phase = "player"
	_update_turn_label()
	set_combat_input_enabled(true)
	_refresh_mob_tooltips()


func set_combat_input_enabled(enabled: bool) -> void:
	# The Shield button is inside the attack bar's row, hence the member ref.
	if is_instance_valid(_shield_button):
		_shield_button.disabled = not enabled
	pass_turn_button.disabled = not enabled or _active_mob_ids.is_empty()
	if inv_ui:
		inv_ui.mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE

## Quick back-and-forth "lunge" on the mob's card to sell an attack —
## moves toward the player, then springs back to its original spot.
func _play_attack_lunge(card: Control, mob_id: int = -1) -> void:
	if card == null or not is_instance_valid(card):
		return
	_fxdbg("lunge:start", mob_id)
	var start_y = card.position.y
	var tween = create_tween()
	tween.tween_property(card, "position:y", start_y - LUNGE_OUT_DIST, 0.12)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(card, "position:y", start_y, 0.18)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await tween.finished
	_fxdbg("lunge:end", mob_id)
	if is_instance_valid(mob_row):
		mob_row.queue_sort()
	if not is_instance_valid(card):
		return

func _on_pass_turn_pressed(shielded: bool = false) -> void:
	if _attack_in_progress or _turn_phase != "player" or _active_mob_ids.is_empty():
		return
	on_player_moved(shielded)


func _on_shield_pressed() -> void:
	if _attack_in_progress or _turn_phase != "player" or _active_mob_ids.is_empty() or _mob_turns_running:
		return

	var shield_idx := InventoryState.equipped_shield_index
	if shield_idx < 0 or shield_idx >= InventoryState.hotbar.size():
		return
	var shield_key: String = InventoryState.hotbar[shield_idx].get("item_key", "")
	if ItemRegistry.get_type(shield_key) != "shield":
		return

	var energy_needed = ItemRegistry.get_energy_cost(shield_key)
	var p = GameState.player
	if energy_needed > 0 and p.get("energy", 0) < energy_needed:
		_log("Not enough energy to raise your shield!")
		return

	p["energy"] = max(0, p.get("energy", 0) - energy_needed)
	GameState.player = p
	refresh_stats()

	_shielded_this_turn = true
	_log("Shield raised — the next telegraphed attack will be partially blocked.")
	_on_pass_turn_pressed(true)
