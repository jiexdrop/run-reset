extends Area2D
class_name Rock

## Rock — a breakable obstacle spawned on corridor tiles.
## Blocks further tile discovery past it until broken.
## Breaking costs 1 energy, or 1 HP if the player has no energy left.

const TEX_ROCK: Texture2D = preload("res://assets/tiles/rock.png")
const DESTROY_SOUND: AudioStream = preload("res://assets/sounds/actions/rock-destroy.ogg")
const ICON_SIZE := 54.0

var _tile_key: String = ""
var _broken: bool = false

@onready var _sprite: Sprite2D = $Sprite2D


func setup(tile_key: String, already_broken: bool) -> void:
	_tile_key = tile_key
	_broken = already_broken
	if _broken:
		queue_free()
		return
	_sprite.texture = TEX_ROCK
	_scale_sprite()


func _scale_sprite() -> void:
	if _sprite.texture == null:
		return
	var sz := _sprite.texture.get_size()
	if sz.x <= 0.0 or sz.y <= 0.0:
		return
	var factor: float = ICON_SIZE / max(sz.x, sz.y)
	_sprite.scale = Vector2.ONE * factor


func _on_input_event(_viewport: Node, event: InputEvent, _shape_idx: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_try_break()


func _try_break() -> void:
	if _broken or not visible:
		return

	var game = get_tree().get_first_node_in_group("game")
	if game and game.has_method("_can_player_act") and not game._can_player_act():
		if game.has_method("_deny_action"):
			game._deny_action()
		return

	var combat_ui = get_tree().get_first_node_in_group("combat_ui")
	if combat_ui and combat_ui.has_method("spend_rock_break_cost"):
		if not combat_ui.spend_rock_break_cost():
			return

	_broken = true
	if GameState.tiles.has(_tile_key):
		GameState.tiles[_tile_key]["rock_broken"] = true
	GameState.mark_dirty()
	SaveManager.save()

	_play_destroy_sound()

	if game:
		if game.has_method("set_player_tile"):
			game.set_player_tile(_tile_key)
		if game.has_method("center_camera_on_revealed"):
			game.center_camera_on_revealed()

	if combat_ui and combat_ui.has_method("is_in_combat") and combat_ui.is_in_combat():
		if combat_ui.has_method("on_player_moved"):
			combat_ui.on_player_moved()

	queue_free()


func _play_destroy_sound() -> void:
	var host := get_parent()
	if host == null:
		return
	var player := AudioStreamPlayer.new()
	player.stream = DESTROY_SOUND
	host.add_child(player)
	player.finished.connect(player.queue_free)
	player.play()
