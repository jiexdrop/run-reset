extends Node

## ZoneRegistry — single place to register every zone.
##
## TO ADD A NEW ZONE
## ──────────────────
## 1. Add its tile textures under res://assets/tiles/<zone>/
## 2. Register its mobs in MobRegistry.gd first (regular pool + optional boss)
## 3. Add an entry below in _build_registry()
##
## The registry is a plain Dictionary: String → Dictionary
##   { tiles: Array[Texture2D], mob_pool: Array[String], boss: String, bg_color: Color }
##
## Access it anywhere via   ZoneRegistry.get_tiles("ribera")  etc.

const DEFAULT_ZONE = "default"

var _registry: Dictionary = {}


func _ready() -> void:
	_build_registry()


func get_tiles(zone: String) -> Array:
	return _registry.get(zone, _registry[DEFAULT_ZONE]).get("tiles", [])


func get_boss_tile(zone: String) -> Texture2D:
	var path: String = _registry.get(zone, _registry[DEFAULT_ZONE]).get("boss_tile", "")
	if path != "" and ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func get_gen_profile(zone: String) -> Dictionary:
	return _registry.get(zone, _registry[DEFAULT_ZONE]).get("gen_profile", {})


func get_pool(zone: String) -> Array:
	return _registry.get(zone, _registry[DEFAULT_ZONE]).get("mob_pool", [])


func get_boss(zone: String) -> String:
	return _registry.get(zone, _registry[DEFAULT_ZONE]).get("boss", "")


func get_bg_color(zone: String) -> Color:
	return _registry.get(zone, _registry[DEFAULT_ZONE]).get("bg_color", Color(0.796, 0.781, 0.718))


## Ground-item pool per zone. Regular zones drop the standard survival kit;
## Cistronia drops only lemons (berry bushes still spawn there separately).
func get_ground_items(zone: String) -> Array:
	return _registry.get(zone, _registry[DEFAULT_ZONE]).get("ground_items", [])


## Returns zone ids eligible for random selection when starting a new cycle.
## exclude_default = true skips "default" (used for floor 4+ picks).
func get_zone_ids(exclude_default: bool = false) -> Array:
	var ids: Array = []
	for id in _registry.keys():
		if exclude_default and id == DEFAULT_ZONE:
			continue
		ids.append(id)
	return ids


# ── Internal ──────────────────────────────────────────────────────────────────

func _build_registry() -> void:
	_registry[DEFAULT_ZONE] = {
		"tiles": [
			preload("res://assets/tiles/tile_main.png"),
		],
		"boss_tile": "res://assets/tiles/tile_boss.png",
		"mob_pool": ["spider", "rat"],
		"boss": "",
		"bg_color": Color(0.796, 0.781, 0.718, 1.0),
		"ground_items": ["bomb", "wood_shield", "health_potion", "energy_potion", "arrow", "arrow", "bow", "spell_find_mobs", "shuriken"],
		"gen_profile": {
			"num_rooms": 9, "min_rooms": 7, "max_leg": 2, "max_corridor_len": 3,
			"bend_bonus": -0.6, "recency_bonus": -1.4, "hub_penalty": 3.2,
			"length_weight": 1.6, "perp_spurs": 2, "candidate_pool": 5,
		},
	}

	_registry["desert"] = {
		"tiles": [
			preload("res://assets/tiles/desert/tile_0.png"),
		],
		"boss_tile": "res://assets/tiles/desert/tile_boss.png",
		"mob_pool": ["cactus", "sandipper"],
		"boss": "",
		"bg_color": Color(0.93, 0.80, 0.55, 1.0),
		"ground_items": ["bomb", "wood_shield", "health_potion", "energy_potion", "arrow", "arrow", "bow", "spell_find_mobs", "shuriken"],
		"gen_profile": {
			"num_rooms": 9, "min_rooms": 7, "max_leg": 3, "max_corridor_len": 4,
			"bend_bonus": 0.9, "recency_bonus": -1.8, "hub_penalty": 3.5,
			"length_weight": 1.2, "perp_spurs": 1, "candidate_pool": 5,
		},
	}

	_registry["ribera"] = {
		"tiles": [
			preload("res://assets/tiles/ribera/tile_0.png"),
			preload("res://assets/tiles/ribera/tile_1.png"),
		],
		"boss_tile": "res://assets/tiles/ribera/tile_boss.png",
		"mob_pool": ["frozelin"],
		"boss": "glaciarch",
		"bg_color": Color(0.75, 0.88, 0.95, 1.0),
		"ground_items": ["bomb", "wood_shield", "health_potion", "energy_potion", "arrow", "arrow", "bow", "spell_find_mobs", "shuriken"],
		"gen_profile": {
			"num_rooms": 9, "min_rooms": 7, "max_leg": 2, "max_corridor_len": 3,
			"bend_bonus": -1.4, "recency_bonus": -1.6, "hub_penalty": 3.4,
			"length_weight": 1.5, "perp_spurs": 2, "candidate_pool": 6,
		},
	}

	_registry["pikoterra"] = {
		"tiles": [
			preload("res://assets/tiles/pikoterra/tile_0.png"),
		],
		"boss_tile": "res://assets/tiles/pikoterra/tile_boss.png",
		"mob_pool": ["pikonaut"],
		"boss": "gomelin",
		"bg_color": Color(0.922, 0.719, 0.578, 1.0),
		"ground_items": ["bomb", "wood_shield", "health_potion", "energy_potion", "arrow", "arrow", "bow", "spell_find_mobs", "shuriken"],
		"gen_profile": {
			"num_rooms": 10, "min_rooms": 8, "max_leg": 2, "max_corridor_len": 2,
			"bend_bonus": -0.5, "recency_bonus": -0.8, "hub_penalty": 2.0,
			"length_weight": 2.0, "perp_spurs": 3, "candidate_pool": 6,
		},
	}
	
	_registry["evergreen"] = {
		"tiles": [
			preload("res://assets/tiles/evergreen/tile_0.png"),
		],
		"boss_tile": "res://assets/tiles/evergreen/tile_boss.png",
		"mob_pool": ["kaze_shroom"],
		"boss": "sapguard",
		"bg_color": Color(0.72, 0.80, 0.55, 1.0),
		"ground_items": ["bomb", "wood_shield", "health_potion", "energy_potion", "arrow", "arrow", "bow", "spell_find_mobs", "shuriken"],
		"gen_profile": {
			"num_rooms": 9, "min_rooms": 7, "max_leg": 2, "max_corridor_len": 3,
			"bend_bonus": -1.0, "recency_bonus": -1.2, "hub_penalty": 2.6,
			"length_weight": 1.5, "perp_spurs": 3, "candidate_pool": 6,
		},
	}

	_registry["cistronia"] = {
		"tiles": [
			preload("res://assets/tiles/cistronia/tile_0.png"),
		],
		"boss_tile": "res://assets/tiles/cistronia/tile_boss.png",
		"mob_pool": ["skeleton"],
		"boss": "raptor_skeleton",
		"bg_color": Color("7a8794ff"),
		# Lemons are one entry among many here; Electrified is a shortcut for
		# finishing foes, not a requirement. Bombs/arrows/bows keep the
		# Raptor's armored phase beatable on-site.
		"ground_items": ["lemon", "health_potion", "health_potion", "energy_potion", "bomb", "arrow", "arrow", "bow", "spell_find_mobs", "shuriken"],
		"gen_profile": {
			"num_rooms": 9, "min_rooms": 7, "max_leg": 2, "max_corridor_len": 3,
			"bend_bonus": 0.4, "recency_bonus": -1.5, "hub_penalty": 3.0,
			"length_weight": 1.4, "perp_spurs": 3, "candidate_pool": 4,
		},
	}
