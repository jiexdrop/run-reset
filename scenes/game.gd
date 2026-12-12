extends Node2D

const TILE = preload("uid://ceosbosrytods")
const BUSH = preload("res://scenes/bush.tscn")
const GROUND_ITEM = preload("res://scenes/ground_item.tscn")
const ROCK = preload("res://scenes/rock.tscn")
const MOB_HINT_TEX = preload("res://assets/ui/mob_indicator.png")
const MERCHANT_TEX = preload("res://assets/characters/merchant.png")
const ShopUIClass = preload("res://scenes/shop_ui.gd")
const DEFAULT_GROUND_ITEM_KEYS: Array[String] = ["bomb", "wood_shield", "health_potion", "energy_potion", "arrow", "arrow", "bow", "spell_find_mobs", "shuriken"]
const GROUND_ITEM_SPAWN_CHANCE = 0.25
const MAX_GROUND_ITEMS_PER_FLOOR = 4
# Cistronia's ground items lean on potions and arrows — lemons are one entry
# among many (Electrified is a shortcut for finishing foes, not a requirement),
# so its spread is richer than other zones but no longer lemon-dominated.
const CISTRONIA_GROUND_ITEM_SPAWN_CHANCE = 0.4
const CISTRONIA_MAX_GROUND_ITEMS_PER_FLOOR = 7

@onready var camera_2d: Camera2D = $Camera2D

const TILE_SIZE = 70
const NUM_ROOMS = 9
const MIN_ROOMS = 7
const MIN_ROCKS_PER_FLOOR = 2
const MAX_ROCKS_PER_FLOOR = 4
const MAX_GEN_ATTEMPTS = 4
# Mob density ramps up with the floor number (GameState.level):
# floor 1 = 0.35, floor 2 = 0.45, floor 3 = 0.55, floor 4+ = 0.6 (old value).
const MOB_SPAWN_CHANCE_START = 0.35
const MOB_SPAWN_CHANCE_STEP  = 0.1
const MOB_SPAWN_CHANCE_MAX   = 0.6
const BUSH_SPAWN_CHANCE = 0.3
const ZONE_CYCLE_LENGTH = 3

const CAMERA_PADDING  = 1.5
const CAMERA_SPEED    = 4.0
const ZOOM_SPEED      = 3.0

# ── Dungeon generation tuning ───────────────────────────────────────────────
const DIRS: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const MAX_LEG          = 2   # longest single straight run (either a whole
							  # straight corridor, or one leg of a bend)
const MAX_CORRIDOR_LEN = 3   # hard cap on total corridor length (both legs)
const CANDIDATE_POOL   = 6   # randomly choose among this many best-scoring
							  # placements, for variety without losing compactness

var _target_position: Vector2 = Vector2.ZERO
var _target_zoom:     Vector2 = Vector2.ONE
var _spawned_tiles: Array = []
var _door_node: Node2D = null
var _player_marker: Node2D = null
var _merchant_node: Node2D = null
var _debug_portal_destination: Dictionary = {}

# Scratch dungeon-generation state (only valid while generate_tiles() runs).
var _gen_floor: Dictionary = {}
var _edge_dots: Dictionary = {} 
var _mob_hints: Dictionary = {}   # tile key -> Sprite2D

func _ready() -> void:
	add_to_group("game")
	_apply_theme()

	if GameState.tiles.is_empty():
		generate_tiles()
	else:
		restore_tiles()
		_check_restore_door()

	call_deferred("_snap_camera_initial")
	call_deferred("_ensure_exit_available")


func _snap_camera_initial() -> void:
	_update_camera_target()
	camera_2d.position = _target_position
	camera_2d.zoom     = _target_zoom


## The exit is normally spawned when the last living mob dies. A floor that
## generated without any mob (or one restored already cleared) would never
## reach that path, leaving the run with no way forward — so check once at
## floor start too. spawn_exit_door() no-ops while any mob is still alive.
func _ensure_exit_available() -> void:
	spawn_exit_door()


## Whether the map may accept a player action right now. Clicks that arrive
## while enemy turns are still resolving are dropped, so the player can't
## chain-reveal tiles and skip the attacks they triggered.
func _can_player_act() -> bool:
	var combat_ui = get_tree().get_first_node_in_group("combat_ui")
	if combat_ui == null:
		return true
	if combat_ui.has_method("can_player_act"):
		return combat_ui.can_player_act()
	return true


func _deny_action() -> void:
	var combat_ui = get_tree().get_first_node_in_group("combat_ui")
	if combat_ui and combat_ui.has_method("log_message"):
		combat_ui.log_message("Wait for your turn to finish.")

func _apply_theme() -> void:
	RenderingServer.set_default_clear_color(ZoneRegistry.get_bg_color(GameState.zone))


func _key(p: Vector2i) -> String:
	return "%d,%d" % [p.x, p.y]


func _is_orth_neighbor(a: Vector2i, b: Vector2i) -> bool:
	var d = a - b
	return (abs(d.x) + abs(d.y)) == 1


func _perp_dirs(d: Vector2i) -> Array:
	if d.x != 0:  # horizontal travel → perpendicular is vertical
		return [Vector2i(0, 1), Vector2i(0, -1)]
	else:          # vertical travel → perpendicular is horizontal
		return [Vector2i(1, 0), Vector2i(-1, 0)]


func _diag_clear(pos: Vector2i, anchor: Vector2i) -> bool:
	for dx in [-1, 1]:
		for dy in [-1, 1]:
			var npos = pos + Vector2i(dx, dy)
			if _gen_floor.has(_key(npos)):
				# Expected diagonal "kiss" at a branch point or bend — allowed.
				if _is_orth_neighbor(npos, anchor):
					continue
				return false
	return true


# Validate a candidate corridor cell given current travel direction `dir`,
# extending from `anchor` (the previous cell on this path).
func _corridor_cell_ok(pos: Vector2i, dir: Vector2i, anchor: Vector2i) -> bool:
	if _gen_floor.has(_key(pos)):
		return false
	if not _diag_clear(pos, anchor):
		return false
	# Perpendicular neighbours must be empty (keeps the corridor single-file).
	for pd in _perp_dirs(dir):
		if _gen_floor.has(_key(pos + pd)):
			return false
	return true


# Validate a candidate room cell. Its only allowed orthogonal neighbour is
# the single incoming corridor tile `entry_key`.
func _room_cell_ok(pos: Vector2i, entry_key: String, anchor: Vector2i) -> bool:
	var key = _key(pos)
	if _gen_floor.has(key):
		return false
	if not _diag_clear(pos, anchor):
		return false
	for d in DIRS:
		var nk = _key(pos + d)
		if _gen_floor.has(nk) and nk != entry_key:
			return false
	return true


func _get_mob_spawn_chance() -> float:
	return minf(MOB_SPAWN_CHANCE_MAX,
		MOB_SPAWN_CHANCE_START + MOB_SPAWN_CHANCE_STEP * (GameState.level - 1))


func is_merchant_floor() -> bool:
	return GameState.level > 0 and (GameState.level % 3 == 0)


func _generate_merchant_floor() -> void:
	_gen_floor = {}
	GameState.tiles.clear()
	GameState.monsters.clear()

	var tile_coords: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)]
	var default_stock: Array = _generate_merchant_stock()

	for pos in tile_coords:
		var key := _key(pos)
		_gen_floor[key] = "room"
		GameState.tiles[key] = {
			"visible": true,
			"type": "room",
			"has_merchant": (pos == Vector2i(1, 0)),
			"is_exit": (pos == Vector2i(2, 0)),
			"mob": "",
			"mob_dead": false,
			"has_bush": false,
			"bush_harvested": false,
			"has_rock": false,
			"rock_broken": false,
			"has_ground_item": false,
			"item_key": "",
			"item_count": 0,
			"item_collected": false,
		}
		if pos == Vector2i(1, 0):
			GameState.tiles[key]["merchant_stock"] = default_stock
			GameState.tiles[key]["gift_claimed"] = false

	GameState.player_tile = "0,0"
	_spawn_tiles()


func _generate_merchant_stock() -> Array:
	var stock: Array = []
	# 1. Consumable (Health or Energy)
	if randf() < 0.5:
		var key := "health_potion"
		stock.append({"item_key": key, "count": 1, "cost": ItemRegistry.get_buy_price(key), "sold": false})
	else:
		var key := "energy_potion"
		stock.append({"item_key": key, "count": 1, "cost": ItemRegistry.get_buy_price(key), "sold": false})

	# 2. Key item or protective talisman
	if not InventoryState.has_item("gomelin_ring"):
		var key := "gomelin_ring"
		stock.append({"item_key": key, "count": 1, "cost": ItemRegistry.get_buy_price(key), "sold": false})
	elif not InventoryState.has_item("wood_shield"):
		var key := "wood_shield"
		stock.append({"item_key": key, "count": 1, "cost": ItemRegistry.get_buy_price(key), "sold": false})
	else:
		var key := "talisman_auto_heal"
		stock.append({"item_key": key, "count": 1, "cost": ItemRegistry.get_buy_price(key), "sold": false})

	# 3. Combat gear or spell
	var pool := ["bomb", "steel_sword", "shuriken", "spell_ice", "spell_fire"]
	var chosen: String = pool[randi() % pool.size()]
	var count := 1
	match chosen:
		"bomb":
			count = 2
		"shuriken":
			count = 6
		_:
			count = 1
	var cost := ItemRegistry.get_buy_price(chosen) * (1 if chosen in ["shuriken", "bomb"] else count)
	if chosen == "bomb":
		cost = 8
	elif chosen == "shuriken":
		cost = 6
	stock.append({"item_key": chosen, "count": count, "cost": cost, "sold": false})
	return stock


## Score a candidate room placement. Lower scores are preferred.
## Uses the active zone's generation profile to balance compactness,
## straight vs. winding paths, branching, and path continuation.
func _score_layout_candidate(
	room_pos: Vector2i,
	corridor_len: int,
	is_bend: bool,
	base: Vector2i,
	last_room: Vector2i,
	branch_counts: Dictionary,
	centroid: Vector2,
	profile: Dictionary,
	rng: RandomNumberGenerator
) -> float:
	var dist := Vector2(room_pos).distance_to(centroid)
	var base_degree: int = branch_counts.get(_key(base), 0)
	var hub_weight: float = float(profile.get("hub_penalty", 3.2))
	var length_weight: float = float(profile.get("length_weight", 1.6))
	var recency_weight: float = float(profile.get("recency_bonus", -1.4))
	var bend_weight: float = float(profile.get("bend_bonus", -0.6))

	var hub_penalty := maxf(0.0, float(base_degree - 1)) * hub_weight
	var recency_bonus := recency_weight if base == last_room else 0.0
	var bend_bonus := bend_weight if is_bend else 0.0
	var jitter := rng.randf_range(0.0, 2.2)
	return corridor_len * length_weight + dist * 0.85 + hub_penalty + recency_bonus + bend_bonus + jitter


## Add one short (1-corridor + 1-room) perpendicular side path off an existing
## room, keeping 1-tile spacing. Returns true if a spur was placed.
func _try_add_perpendicular_spur(
	rooms: Array,
	branch_counts: Dictionary,
	corridor_segments: Array,
	rng: RandomNumberGenerator
) -> bool:
	var candidates: Array = []
	for base in rooms:
		var base_key := _key(base)
		var degree: int = branch_counts.get(base_key, 0)
		if degree >= 3:
			continue

		# Find orthogonal directions along which `base` already connects.
		var conn_dirs: Array = []
		for d in DIRS:
			if _gen_floor.has(_key(base + d)):
				conn_dirs.append(d)
		if conn_dirs.is_empty():
			continue

		# Collect directions perpendicular to existing connections.
		var perp_set: Dictionary = {}
		for cd in conn_dirs:
			for pd in _perp_dirs(cd):
				perp_set[pd] = true

		for pdir in perp_set.keys():
			var c: Vector2i = base + pdir
			if not _corridor_cell_ok(c, pdir, base):
				continue
			var rp: Vector2i = c + pdir
			if not _room_cell_ok(rp, _key(c), c):
				continue
			var score: float = float(degree) * 3.0 + (2.0 if base_key == "0,0" else 0.0) + rng.randf_range(0.0, 2.0)
			candidates.append({
				"base": base,
				"room_pos": rp,
				"cells": [c],
				"score": score,
			})

	if candidates.is_empty():
		return false

	candidates.sort_custom(func(a, b): return a["score"] < b["score"])
	var pick = candidates[rng.randi_range(0, mini(3, candidates.size() - 1))]
	for c in pick["cells"]:
		_gen_floor[_key(c)] = "corridor"
	var rp: Vector2i = pick["room_pos"]
	var rp_key := _key(rp)
	var bkey := _key(pick["base"])
	_gen_floor[rp_key] = "room"
	branch_counts[bkey] = branch_counts.get(bkey, 0) + 1
	branch_counts[rp_key] = 1
	rooms.append(rp)
	corridor_segments.append(pick["cells"])
	return true


func _build_floor_layout(rng: RandomNumberGenerator, profile: Dictionary = {}) -> Dictionary:
	var num_rooms: int = int(profile.get("num_rooms", NUM_ROOMS))
	var min_rooms: int = int(profile.get("min_rooms", MIN_ROOMS))
	var max_leg: int = int(profile.get("max_leg", MAX_LEG))
	var max_corridor_len: int = int(profile.get("max_corridor_len", MAX_CORRIDOR_LEN))
	var candidate_pool: int = int(profile.get("candidate_pool", CANDIDATE_POOL))
	var perp_spurs: int = int(profile.get("perp_spurs", 2))
	var main_target: int = maxi(2, num_rooms - perp_spurs)

	var best_floor: Dictionary = {}
	var best_segments: Array = []
	var best_room_count: int = 0

	for _attempt in range(MAX_GEN_ATTEMPTS):
		_gen_floor = {}
		_gen_floor["0,0"] = "room"
		var rooms: Array = [Vector2i(0, 0)]
		var branch_counts: Dictionary = {"0,0": 0}
		var corridor_segments: Array = []

		for _i in range(main_target - 1):
			# Centroid of the current dungeon — candidates closer to it score
			# better, which keeps growth clustered instead of sprawling.
			var centroid := Vector2.ZERO
			for r in rooms:
				centroid += Vector2(r)
			centroid /= rooms.size()

			var last_room: Vector2i = rooms[rooms.size() - 1]
			var candidates: Array = []  # { base, room_pos, cells, score }

			for base in rooms:
				# ── Straight shots in each of the 4 directions ──
				for dir in DIRS:
					var anchor = base
					var cells: Array = []
					for step in range(1, max_corridor_len + 1):
						var c = base + dir * step
						if not _corridor_cell_ok(c, dir, anchor):
							break
						cells.append(c)
						anchor = c

						var room_pos  = c + dir
						var entry_key = _key(c)
						if _room_cell_ok(room_pos, entry_key, c):
							candidates.append({
								"base":     base,
								"room_pos": room_pos,
								"cells":    cells.duplicate(),
								"score":    _score_layout_candidate(room_pos, cells.size(), false, base, last_room, branch_counts, centroid, profile, rng),
							})

				# ── L-shaped paths: leg in dir1, 90° turn, leg in dir2 ──
				for dir1 in DIRS:
					var anchor1 = base
					var cells1: Array = []
					for len1 in range(1, max_leg + 1):
						var c1 = base + dir1 * len1
						if not _corridor_cell_ok(c1, dir1, anchor1):
							break
						cells1.append(c1)
						anchor1 = c1

						for dir2 in _perp_dirs(dir1):
							var anchor2 = c1
							var cells2: Array = []
							for len2 in range(1, max_leg + 1):
								if cells1.size() + len2 > max_corridor_len:
									break
								var c2 = c1 + dir2 * len2
								if not _corridor_cell_ok(c2, dir2, anchor2):
									break
								cells2.append(c2)
								anchor2 = c2

								var room_pos  = c2 + dir2
								var entry_key = _key(c2)
								if _room_cell_ok(room_pos, entry_key, c2):
									var all_cells = cells1 + cells2
									candidates.append({
										"base":     base,
										"room_pos": room_pos,
										"cells":    all_cells,
										"score":    _score_layout_candidate(room_pos, all_cells.size(), true, base, last_room, branch_counts, centroid, profile, rng),
									})

			if candidates.is_empty():
				break

			candidates.sort_custom(func(a, b): return a["score"] < b["score"])
			var pool_size = min(candidate_pool, candidates.size())
			var pick = candidates[rng.randi_range(0, pool_size - 1)]

			for c in pick["cells"]:
				_gen_floor[_key(c)] = "corridor"
			var rp: Vector2i = pick["room_pos"]
			var rp_key := _key(rp)
			var base_key := _key(pick["base"])
			_gen_floor[rp_key] = "room"
			branch_counts[base_key] = branch_counts.get(base_key, 0) + 1
			branch_counts[rp_key] = 1
			rooms.append(rp)
			corridor_segments.append(pick["cells"])

		# Add short perpendicular side paths in some places along the main path.
		for _s in range(perp_spurs):
			if rooms.size() >= num_rooms:
				break
			if not _try_add_perpendicular_spur(rooms, branch_counts, corridor_segments, rng):
				break

		if rooms.size() > best_room_count:
			best_room_count = rooms.size()
			best_floor = _gen_floor.duplicate()
			best_segments = corridor_segments.duplicate()
		if rooms.size() >= min_rooms:
			break

	_gen_floor = best_floor
	return {"corridor_segments": best_segments}


func _compute_bfs_distances(start_key: String) -> Dictionary:
	var dists: Dictionary = {}
	if not _gen_floor.has(start_key):
		return dists
	var queue: Array = [start_key]
	dists[start_key] = 0
	var head := 0
	while head < queue.size():
		var cur: String = queue[head]
		head += 1
		var parts = cur.split(",")
		var pos := Vector2i(parts[0].to_int(), parts[1].to_int())
		var next_d: int = dists[cur] + 1
		for d in DIRS:
			var nk := _key(pos + d)
			if _gen_floor.has(nk) and not dists.has(nk):
				dists[nk] = next_d
				queue.append(nk)
	return dists


func _pick_rock_keys(corridor_segments: Array, rng: RandomNumberGenerator) -> Dictionary:
	var rock_keys: Dictionary = {}
	if corridor_segments.is_empty():
		return rock_keys

	var eligible_segments: Array = []
	for seg in corridor_segments:
		if seg is Array and not seg.is_empty():
			eligible_segments.append(seg)
	if eligible_segments.is_empty():
		return rock_keys

	# Shuffle segments so rocks are distributed across different branches.
	for i in range(eligible_segments.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = eligible_segments[i]
		eligible_segments[i] = eligible_segments[j]
		eligible_segments[j] = tmp

	var target_rocks := mini(eligible_segments.size(), rng.randi_range(MIN_ROCKS_PER_FLOOR, MAX_ROCKS_PER_FLOOR))
	for i in range(target_rocks):
		var seg: Array = eligible_segments[i]
		var mid_idx: int = seg.size() / 2
		var rk := _key(seg[mid_idx])
		if rk != "0,0":
			rock_keys[rk] = true

	return rock_keys


func generate_tiles() -> void:
	if is_merchant_floor():
		_generate_merchant_floor()
		return

	var rng = RandomNumberGenerator.new()
	rng.randomize()

	var gen_profile: Dictionary = ZoneRegistry.get_gen_profile(GameState.zone)
	var layout := _build_floor_layout(rng, gen_profile)
	var corridor_segments: Array = layout.get("corridor_segments", [])
	var rock_keys := _pick_rock_keys(corridor_segments, rng)

	# Populate GameState.
	var pool = MobRegistry.get_pool(GameState.zone)
	var mob_spawn_chance: float = _get_mob_spawn_chance()
	var boss_key: String = ZoneRegistry.get_boss(GameState.zone)
	var place_boss: bool = (GameState.zone_stage == ZONE_CYCLE_LENGTH) and boss_key != ""

	# Exit tile: the deepest room by BFS step distance from "0,0"
	# (breaking ties by Euclidean distance), never "0,0".
	var bfs_dists := _compute_bfs_distances("0,0")
	var exit_key: String = ""
	var best_exit_steps := -1
	var best_exit_dist := -1.0
	for key in _gen_floor:
		if key == "0,0" or _gen_floor[key] != "room":
			continue
		var steps: int = bfs_dists.get(key, 0)
		var p = key.split(",")
		var d := Vector2(p[0].to_int(), p[1].to_int()).length()
		if steps > best_exit_steps or (steps == best_exit_steps and d > best_exit_dist):
			best_exit_steps = steps
			best_exit_dist = d
			exit_key = key

	# Candidate rooms for the boss: any room tile except the entry room "0,0".
	var boss_candidates: Array = []
	for key in _gen_floor:
		if key != "0,0" and key != exit_key and _gen_floor[key] == "room":
			boss_candidates.append(key)

	var boss_room_key: String = ""
	if place_boss and not boss_candidates.is_empty():
		boss_room_key = boss_candidates[rng.randi_range(0, boss_candidates.size() - 1)]

	var boss_area_dists: Dictionary = {}
	if boss_room_key != "":
		boss_area_dists = _compute_bfs_distances(boss_room_key)

	# Ground items are zone-specific (see ZoneRegistry.get_ground_items):
	# regular zones drop the standard survival kit, Cistronia drops only
	# lemons. Berry bushes spawn in every zone, including Cistronia.
	# Items remain uncommon and are capped so a floor never gets cluttered,
	# except in Cistronia where lemons are plentiful (they fuel Electrified).
	var ground_item_pool: Array = ZoneRegistry.get_ground_items(GameState.zone)
	if ground_item_pool.is_empty():
		ground_item_pool = DEFAULT_GROUND_ITEM_KEYS
	var is_cistronia: bool = GameState.zone == "cistronia"
	var ground_item_chance: float = CISTRONIA_GROUND_ITEM_SPAWN_CHANCE if is_cistronia else GROUND_ITEM_SPAWN_CHANCE
	var max_ground_items: int = CISTRONIA_MAX_GROUND_ITEMS_PER_FLOOR if is_cistronia else MAX_GROUND_ITEMS_PER_FLOOR
	var ground_items_placed := 0
	var bushes_placed := 0
	var bush_fallback_keys: Array = []
	var item_fallback_keys: Array = []

	for key in _gen_floor:
		var tile_type = _gen_floor[key]
		var has_rock: bool = rock_keys.has(key) and key != "0,0" and key != exit_key
		var mob_key: String = ""

		if key == boss_room_key:
			mob_key = boss_key
		elif tile_type == "room" and key != "0,0" and key != exit_key and not has_rock and not pool.is_empty():
			if rng.randf() < mob_spawn_chance:
				mob_key = pool[rng.randi() % pool.size()]

		var has_bush: bool = false
		var has_ground_item: bool = false
		if tile_type == "room" and key != "0,0" and key != exit_key and mob_key == "" and not has_rock:
			has_bush = rng.randf() < BUSH_SPAWN_CHANCE
			if has_bush:
				bushes_placed += 1
			else:
				bush_fallback_keys.append(key)

		# In Cistronia, lemons also sprout along corridors so the floor is
		# never starved of them (corridors never hold mobs or bushes).
		var ground_item_eligible: bool = key != "0,0" and key != exit_key and mob_key == "" and not has_bush and not has_rock \
				and (tile_type == "room" or (is_cistronia and tile_type == "corridor"))
		if ground_item_eligible and ground_items_placed < max_ground_items:
			has_ground_item = rng.randf() < ground_item_chance
			if has_ground_item:
				ground_items_placed += 1
			else:
				item_fallback_keys.append(key)

		var picked_item_key := ""
		var picked_item_count := 1
		if has_ground_item:
			picked_item_key = str(ground_item_pool[rng.randi_range(0, ground_item_pool.size() - 1)])
			if picked_item_key == "bow" and InventoryState.has_item("bow"):
				# The player already owns a bow: spawn arrows instead.
				picked_item_key = "arrow"
			# Ground quantity comes from the item's registry range (1 unless
			# the item declares a bundle range, e.g. arrows). Rolled once here
			# so tile dict, badge and pickup all share the same number.
			picked_item_count = ItemRegistry.get_ground_amount(picked_item_key)

		var is_boss_area: bool = boss_room_key != "" and key != "0,0" and boss_area_dists.get(key, 99) <= 2

		GameState.tiles[key] = {
			"visible":           key == "0,0",
			"type":              tile_type,
			"mob":               mob_key,
			"mob_dead":          false,
			"has_bush":          has_bush,
			"bush_harvested":    false,
			"has_rock":          has_rock,
			"rock_broken":       false,
			"has_ground_item":   has_ground_item,
			"item_key":          picked_item_key,
			"item_count":        picked_item_count,
			"item_collected":    false,
			"is_exit":           key == exit_key,
			"is_boss_area":      is_boss_area,
		}

	# Guarantee at least one bush and one ground item when eligible tiles exist.
	if bushes_placed == 0 and not bush_fallback_keys.is_empty():
		var bkey: String = bush_fallback_keys[rng.randi_range(0, bush_fallback_keys.size() - 1)]
		if not GameState.tiles[bkey].get("has_ground_item", false):
			GameState.tiles[bkey]["has_bush"] = true

	if ground_items_placed == 0 and not ground_item_pool.is_empty() and not item_fallback_keys.is_empty():
		var candidates_for_item: Array = []
		for ikey in item_fallback_keys:
			if not GameState.tiles[ikey].get("has_bush", false):
				candidates_for_item.append(ikey)
		if not candidates_for_item.is_empty():
			var ikey: String = candidates_for_item[rng.randi_range(0, candidates_for_item.size() - 1)]
			var picked_key := str(ground_item_pool[rng.randi_range(0, ground_item_pool.size() - 1)])
			if picked_key == "bow" and InventoryState.has_item("bow"):
				picked_key = "arrow"
			GameState.tiles[ikey]["has_ground_item"] = true
			GameState.tiles[ikey]["item_key"] = picked_key
			GameState.tiles[ikey]["item_count"] = ItemRegistry.get_ground_amount(picked_key)

	_spawn_tiles()


# ── Restore from save ─────────────────────────────────────────────────────────

func restore_tiles() -> void:
	_spawn_tiles()


func restore_combat(combat_ui: Control) -> void:
	var key_to_idx: Dictionary = {}
	for i in range(GameState.monsters.size()):
		var tile_key = GameState.monsters[i].get("tile_key", "")
		if tile_key != "":
			key_to_idx[tile_key] = i

	if key_to_idx.is_empty():
		return

	for tile in _spawned_tiles:
		var tile_key   = "%d,%d" % [tile.grid_x, tile.grid_y]
		var tile_state = GameState.tiles.get(tile_key, {})
		if not tile_state.get("visible", false):
			continue
		if not key_to_idx.has(tile_key):
			continue
		var mob_idx = key_to_idx[tile_key]
		var monster = GameState.monsters[mob_idx]
		if monster.get("hp", 0) <= 0:
			continue

		combat_ui.add_mob_to_combat(mob_idx)


# ── Door ──────────────────────────────────────────────────────────────────────

## New-style floors mark one fixed exit tile at generation. Legacy saves have
## no such tile and keep using the "all mobs dead" door instead.
func _has_exit_tile() -> bool:
	for key in GameState.tiles:
		if key != "door_spawned" and GameState.tiles[key].get("is_exit", false):
			return true
	return false


## Called by tile.reveal(): the exit door appears the moment its tile is
## revealed, whether or not any mob still lives on the floor.
func on_tile_revealed(key: String) -> void:
	if GameState.tiles.get(key, {}).get("is_exit", false):
		_spawn_exit_at(key)


func _spawn_exit_at(key: String) -> void:
	if is_instance_valid(_door_node):
		return
	var parts = key.split(",")
	var pos = Vector2(parts[0].to_int(), parts[1].to_int()) * TILE_SIZE
	_door_node = _build_door_node(pos)
	add_child(_door_node)


## True when the zone boss is generated, on its spawn floor, and still alive.
func _boss_alive() -> bool:
	var boss_key: String = ZoneRegistry.get_boss(GameState.zone)
	if boss_key == "" or GameState.zone_stage != ZONE_CYCLE_LENGTH:
		return false
	for key in GameState.tiles:
		if key == "door_spawned":
			continue
		var t = GameState.tiles[key]
		if t.get("mob", "") == boss_key and not t.get("mob_dead", false):
			return true
	return false


func spawn_exit_door(force: bool = false) -> void:
	if not force and _has_exit_tile():
		return    # new-style floors spawn their door via the exit tile instead
	if _door_node != null:
		return

	for key in GameState.tiles:
		if key == "door_spawned":
			continue
		var tdata = GameState.tiles[key]
		var mob_key: String = tdata.get("mob", "")
		if not force and mob_key != "" and not tdata.get("mob_dead", false):
			return

	var revealed: Array = []
	for key in GameState.tiles:
		if key == "door_spawned":
			continue
		if GameState.tiles[key].get("visible", false):
			var parts = key.split(",")
			revealed.append(Vector2(parts[0].to_int(), parts[1].to_int()))

	var center := Vector2.ZERO
	if not revealed.is_empty():
		for v in revealed:
			center += v
		center /= revealed.size()

	var _is_safe_tile = func(k: String) -> bool:
		if k == "0,0":
			return false
		var td = GameState.tiles[k]
		if not td.get("visible", false):
			return false
		var mk: String = td.get("mob", "")
		if mk != "" and not td.get("mob_dead", false):
			return false
		if td.get("has_bush", false) and not td.get("bush_harvested", false):
			return false
		return true

	var best_key := ""
	var best_dist := INF
	for key in GameState.tiles:
		if key == "door_spawned":
			continue
		if not _is_safe_tile.call(key):
			continue
		var parts = key.split(",")
		var v = Vector2(parts[0].to_int(), parts[1].to_int())
		var d = v.distance_to(center)
		if d < best_dist:
			best_dist = d
			best_key = key

	if best_key == "":
		for key in GameState.tiles:
			if key == "door_spawned":
				continue
			var tdata = GameState.tiles[key]
			if tdata.get("visible", false) and tdata.get("type", "") == "room":
				best_key = key
				break

	if best_key == "":
		best_key = "0,0"

	var bparts = best_key.split(",")
	var door_world_pos = Vector2(bparts[0].to_int(), bparts[1].to_int()) * TILE_SIZE

	_door_node = _build_door_node(door_world_pos)
	add_child(_door_node)

	GameState.tiles["door_spawned"] = {"door": true}
	GameState.mark_dirty()
	SaveManager.save()


## Debug-only callers use this to make the standard exit door lead to an exact
## zone/floor, without clearing the current dungeon first.
func open_debug_portal(zone: String, zone_stage: int) -> void:
	if zone not in ZoneRegistry.get_zone_ids() or zone_stage < 1 or zone_stage > ZONE_CYCLE_LENGTH:
		return
	_debug_portal_destination = {"zone": zone, "zone_stage": zone_stage}
	if is_instance_valid(_door_node):
		_door_node.queue_free()
		_door_node = null
	spawn_exit_door(true)


func open_debug_merchant_portal() -> void:
	_debug_portal_destination = {"merchant": true}
	if is_instance_valid(_door_node):
		_door_node.queue_free()
		_door_node = null
	spawn_exit_door(true)


func _check_restore_door() -> void:
	if not GameState.tiles.has("door_spawned"):
		return
	GameState.tiles.erase("door_spawned")
	spawn_exit_door()


func _build_door_node(world_pos: Vector2) -> Node2D:
	var door       := Node2D.new()
	door.name      = "ExitDoor"
	door.position  = world_pos
	door.z_index   = 10

	var tex_rect           := Sprite2D.new()
	tex_rect.texture       = load("res://assets/door/door.png")
	tex_rect.centered      = true
	var door_display_size  := 50.0
	if tex_rect.texture:
		var sz = tex_rect.texture.get_size()
		tex_rect.scale = Vector2(door_display_size / sz.x, door_display_size / sz.y)
	door.add_child(tex_rect)

	var lbl               := Label.new()
	lbl.text              = _get_door_label()
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.position         = Vector2(-40, -45)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	door.add_child(lbl)

	var area     := Area2D.new()
	var shape    := CollisionShape2D.new()
	var rect_shp := RectangleShape2D.new()
	rect_shp.size = Vector2(60, 60)
	shape.shape   = rect_shp
	area.add_child(shape)
	door.add_child(area)
	area.input_pickable = true
	area.input_event.connect(_on_door_clicked)

	return door


func _on_door_clicked(_viewport: Node, event: InputEvent, _shape_idx: int) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			if not _can_player_act():
				_deny_action()
				return
			var cui = get_tree().get_first_node_in_group("combat_ui")
			if cui and cui.has_method("is_in_combat") and cui.is_in_combat():
				cui.log_message("You can't leave while enemies are engaged.")
				return
			if _boss_alive():
				if cui:
					cui.log_message("The boss still guards the way down.")
				return
			call_deferred("_enter_next_level")


func _get_door_label() -> String:
	if _debug_portal_destination.is_empty():
		return "Next Floor"
	if _debug_portal_destination.get("merchant", false):
		return "Portal: Merchant"
	return "Portal: %s %d" % [
		_debug_portal_destination["zone"].capitalize(),
		_debug_portal_destination["zone_stage"],
	]


func _enter_next_level() -> void:
	GameState.tiles = {}
	GameState.monsters = []
	GameState.player_tile = "0,0"
	GameState.level += 1
	if not _debug_portal_destination.is_empty():
		if _debug_portal_destination.get("merchant", false):
			GameState.level = 3
		else:
			GameState.zone = _debug_portal_destination["zone"]
			GameState.zone_stage = _debug_portal_destination["zone_stage"]
		_debug_portal_destination = {}
	else:

		# ── Zone cycling ──────────────────────────────────────────────────────
		# Floors run in fixed-length cycles per zone. Floor 1 is always "default"
		# (set by GameState's initial values / reset()) — this only advances the
		# cycle on floors after that.
		# Only advance zone_stage on non-merchant floors so the merchant floor
		# (appearing every 3 floors) does not skip the zone boss.
		if not is_merchant_floor():
			GameState.zone_stage += 1
			if GameState.zone_stage > ZONE_CYCLE_LENGTH:
				GameState.zone_stage = 1
				var choices: Array = ZoneRegistry.get_zone_ids(true)  # exclude "default"
				# Avoid picking the same zone twice in a row when more than one exists.
				if choices.size() > 1:
					choices.erase(GameState.zone)
				GameState.zone = choices[randi() % choices.size()]

	GameState.mark_dirty()
	SaveManager.save()
	get_tree().change_scene_to_file("res://scenes/main.tscn")


# ── Shared tile spawning ──────────────────────────────────────────────────────

func _spawn_tiles() -> void:
	_spawned_tiles.clear()
	var zone_tiles: Array = ZoneRegistry.get_tiles(GameState.zone)
	var boss_tile_tex: Texture2D = ZoneRegistry.get_boss_tile(GameState.zone)

	for key in GameState.tiles:
		if key == "door_spawned":
			continue
		var parts = key.split(",")
		if parts.size() < 2:
			continue
		var gx       = parts[0].to_int()
		var gy       = parts[1].to_int()
		var instance = TILE.instantiate()
		instance.position.x = gx * TILE_SIZE
		instance.position.y = gy * TILE_SIZE
		instance.grid_x     = gx
		instance.grid_y     = gy
		instance.visible    = GameState.tiles[key].get("visible", false)
		if GameState.tiles[key].get("is_boss_area", false) and boss_tile_tex != null:
			instance.set_tile_texture(boss_tile_tex)
		elif not zone_tiles.is_empty():
			instance.set_tile_texture(zone_tiles[randi() % zone_tiles.size()])
		var mob_key  = GameState.tiles[key].get("mob", "")
		var mob_dead = GameState.tiles[key].get("mob_dead", false)
		instance.set_mob(mob_key, mob_dead)
		add_child(instance)
		_spawned_tiles.append(instance)

		if GameState.tiles[key].get("has_bush", false):
			_spawn_bush(key, gx, gy,
				GameState.tiles[key].get("visible", false),
				GameState.tiles[key].get("bush_harvested", false))

		if GameState.tiles[key].get("has_rock", false) and not GameState.tiles[key].get("rock_broken", false):
			_spawn_rock(key, gx, gy,
				GameState.tiles[key].get("visible", false),
				GameState.tiles[key].get("rock_broken", false))
				
		if GameState.tiles[key].get("has_ground_item", false):
			_spawn_ground_item(key, gx, gy,
				GameState.tiles[key].get("visible", false),
				GameState.tiles[key].get("item_key", ""),
				GameState.tiles[key].get("item_collected", false),
				int(GameState.tiles[key].get("item_count", 1)))

		if GameState.tiles[key].get("has_merchant", false):
			_spawn_merchant(key, gx, gy, GameState.tiles[key].get("visible", false))

	# Restore the exit door on load: a new-style floor whose exit tile is
	# already visible gets its door back immediately.
	for key in GameState.tiles:
		if key != "door_spawned" and GameState.tiles[key].get("is_exit", false) \
				and GameState.tiles[key].get("visible", false):
			_spawn_exit_at(key)

	update_edge_dots()
	_ensure_player_marker()
	_update_player_marker()

func _spawn_bush(tile_key: String, gx: int, gy: int, tile_visible: bool, harvested: bool) -> void:
	var tile_node: Node2D = null
	for t in _spawned_tiles:
		if t.grid_x == gx and t.grid_y == gy:
			tile_node = t
			break
	if tile_node == null:
		return

	var bush: Bush = BUSH.instantiate()
	bush.z_index   = 5
	bush.position  = Vector2(0, 0)
	bush.visible   = tile_visible
	tile_node.add_child(bush)
	bush.setup(tile_key, harvested)

	tile_node.visibility_changed.connect(func():
		bush.visible = tile_node.visible
	)


func _spawn_rock(tile_key: String, gx: int, gy: int, tile_visible: bool, broken: bool) -> void:
	if broken:
		return
	var tile_node: Node2D = null
	for t in _spawned_tiles:
		if t.grid_x == gx and t.grid_y == gy:
			tile_node = t
			break
	if tile_node == null:
		return

	var rock: Rock = ROCK.instantiate()
	rock.z_index  = 5
	rock.position = Vector2(0, 0)
	rock.visible  = tile_visible
	tile_node.add_child(rock)
	rock.setup(tile_key, broken)

	tile_node.visibility_changed.connect(func():
		if is_instance_valid(rock):
			rock.visible = tile_node.visible
	)


func _spawn_ground_item(tile_key: String, gx: int, gy: int, tile_visible: bool,
					 item_key: String, collected: bool, count: int = 1) -> void:
	if collected or item_key == "":
		return
	var tile_node: Node2D = null
	for t in _spawned_tiles:
		if t.grid_x == gx and t.grid_y == gy:
			tile_node = t
			break
	if tile_node == null:
		return

	var item: GroundItem = GROUND_ITEM.instantiate()
	item.z_index  = 5
	item.position = Vector2(0, 0)
	item.visible  = tile_visible
	tile_node.add_child(item)
	item.setup(tile_key, item_key, count)

	tile_node.visibility_changed.connect(func():
		item.visible = tile_node.visible
	)


func _spawn_merchant(tile_key: String, gx: int, gy: int, tile_visible: bool) -> void:
	if is_instance_valid(_merchant_node):
		_merchant_node.queue_free()
	var pos := Vector2(gx, gy) * TILE_SIZE
	_merchant_node = _build_merchant_node(pos)
	_merchant_node.visible = tile_visible
	add_child(_merchant_node)


func _build_merchant_node(world_pos: Vector2) -> Node2D:
	var merchant := Node2D.new()
	merchant.name = "Merchant"
	merchant.position = world_pos
	merchant.z_index = 5

	var sprite := Sprite2D.new()
	sprite.texture = MERCHANT_TEX
	sprite.centered = true
	var display_size := 50.0
	if sprite.texture:
		var sz = sprite.texture.get_size()
		sprite.scale = Vector2(display_size / sz.x, display_size / sz.y)
	merchant.add_child(sprite)

	var lbl := Label.new()
	lbl.text = "Merchant"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.position = Vector2(-40, -45)
	lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.42))
	lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	merchant.add_child(lbl)

	var area := Area2D.new()
	var shape := CollisionShape2D.new()
	var rect_shp := RectangleShape2D.new()
	rect_shp.size = Vector2(60, 60)
	shape.shape = rect_shp
	area.add_child(shape)
	merchant.add_child(area)
	area.input_pickable = true
	area.input_event.connect(_on_merchant_clicked)

	return merchant


func _on_merchant_clicked(_viewport: Node, event: InputEvent, _shape_idx: int) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if not _can_player_act():
			_deny_action()
			return
		open_shop()


func open_shop() -> void:
	var existing = get_tree().get_first_node_in_group("shop_ui")
	if is_instance_valid(existing):
		return
	var stock: Array = []
	var gift_claimed: bool = false
	if GameState.tiles.has("1,0"):
		stock = GameState.tiles["1,0"].get("merchant_stock", [])
		gift_claimed = GameState.tiles["1,0"].get("gift_claimed", false)
	if stock.is_empty():
		stock = _generate_merchant_stock()
		if GameState.tiles.has("1,0"):
			GameState.tiles["1,0"]["merchant_stock"] = stock

	var shop_ui = ShopUIClass.new()
	get_tree().current_scene.add_child(shop_ui)
	shop_ui.setup(stock, gift_claimed)


# ── Player marker ─────────────────────────────────────────────────────────────
# A static "you are here" ring on the tile the player last stepped onto.
# Drawn from primitives so no extra art is needed. Z-order on a tile:
# tile art 0 < player marker 1 < mob indicator 2 < bushes/items 5, so loot
# and monsters always stay readable above it.


## Clicking an already-revealed tile steps the player onto it — unless a live
## mob holds that tile, in which case the marker stays where it is.
func on_tile_clicked(key: String) -> void:
	if not _can_player_act():
		_deny_action()
		return
	var tdata: Dictionary = GameState.tiles.get(key, {})
	if not tdata.get("visible", false):
		return
	var mob_key: String = tdata.get("mob", "")
	if mob_key != "" and not tdata.get("mob_dead", false):
		return   # occupied — you never stand on a live mob
	if tdata.get("has_rock", false) and not tdata.get("rock_broken", false):
		return   # blocked — break the rock first
	if tdata.get("has_merchant", false):
		open_shop()
		return
	set_player_tile(key)


## Moves the marker onto a tile the player is allowed to stand on and
## persists the position.
func set_player_tile(key: String) -> void:
	if key == "door_spawned" or not GameState.tiles.has(key):
		return
	GameState.player_tile = key
	GameState.mark_dirty()
	SaveManager.save()
	_update_player_marker()


func _ensure_player_marker() -> void:
	if is_instance_valid(_player_marker):
		return

	_player_marker = Node2D.new()
	_player_marker.name   = "PlayerMarker"
	# Above the tile art (0) but below the mob indicator on a tile (2), so a
	# monster standing on your tile still reads clearly.
	_player_marker.z_index = 1

	var halo := Polygon2D.new()
	halo.polygon = _circle_polygon(27.0, 36)
	halo.color   = Color(1.0, 1.0, 1.0, 0.28)
	_player_marker.add_child(halo)

	var ring := Polygon2D.new()
	ring.polygon = _circle_polygon(19.0, 32)
	ring.color   = Color(0.1, 0.1, 0.1, 0.35)
	_player_marker.add_child(ring)

	var core := Polygon2D.new()
	core.polygon = _circle_polygon(7.0, 20)
	core.color   = Color(1.0, 1.0, 1.0, 0.95)
	_player_marker.add_child(core)

	add_child(_player_marker)


func _circle_polygon(radius: float, segments: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(segments):
		var angle := TAU * float(i) / float(segments)
		points.append(Vector2(cos(angle), sin(angle)) * radius)
	return points


func _update_player_marker() -> void:
	if not is_instance_valid(_player_marker):
		return

	var key: String = GameState.player_tile
	if key == "door_spawned" or not GameState.tiles.has(key):
		key = "0,0"
		GameState.player_tile = key

	var parts = key.split(",")
	if parts.size() < 2:
		_player_marker.visible = false
		return

	var tdata: Dictionary = GameState.tiles[key]
	_player_marker.position = Vector2(parts[0].to_int(), parts[1].to_int()) * TILE_SIZE

	# Never drawn on a tile a live mob or unbroken rock holds (also covers
	# older saves that still recorded the marker on an occupied tile).
	var mob_key: String = tdata.get("mob", "")
	var blocked_by_rock: bool = tdata.get("has_rock", false) and not tdata.get("rock_broken", false)
	var occupied: bool = (mob_key != "" and not tdata.get("mob_dead", false)) or blocked_by_rock
	_player_marker.visible = tdata.get("visible", false) and not occupied


# ── Camera ────────────────────────────────────────────────────────────────────

func center_camera_on_revealed() -> void:
	_update_camera_target()
	_update_player_marker()
	update_edge_dots()
	_prune_mob_hints()

func _update_camera_target() -> void:
	var revealed: Array = []
	for key in GameState.tiles:
		if key == "door_spawned":
			continue
		if GameState.tiles[key].get("visible", false):
			var parts = key.split(",")
			if parts.size() < 2:
				continue
			revealed.append(Vector2(parts[0].to_int(), parts[1].to_int()))

	if revealed.is_empty():
		_target_position = Vector2.ZERO
		_target_zoom     = Vector2.ONE
		return

	var min_x = revealed[0].x;  var max_x = revealed[0].x
	var min_y = revealed[0].y;  var max_y = revealed[0].y
	for v in revealed:
		min_x = min(min_x, v.x);  max_x = max(max_x, v.x)
		min_y = min(min_y, v.y);  max_y = max(max_y, v.y)

	var world_min = Vector2(min_x, min_y) * TILE_SIZE
	var world_max = Vector2(max_x, max_y) * TILE_SIZE
	_target_position = (world_min + world_max) / 2.0

	var viewport_size = get_viewport().get_visible_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		# Layout hasn't resolved yet (e.g. right after stretch=true is set on
		# SubViewportContainer). Retry next frame instead of dividing by zero.
		call_deferred("_update_camera_target")
		return

	var content_width  = (max_x - min_x + 1 + CAMERA_PADDING * 2) * TILE_SIZE
	var content_height = (max_y - min_y + 1 + CAMERA_PADDING * 2) * TILE_SIZE

	var zoom_x = viewport_size.x / content_width
	var zoom_y = viewport_size.y / content_height
	_target_zoom = Vector2(min(zoom_x, zoom_y), min(zoom_x, zoom_y))

func _process(delta: float) -> void:
	camera_2d.position = camera_2d.position.lerp(_target_position, CAMERA_SPEED * delta)
	camera_2d.zoom     = camera_2d.zoom.lerp(_target_zoom,         ZOOM_SPEED  * delta)

# ── Edge dots (unrevealed tiles adjacent to a revealed tile) ──────────────────

func update_edge_dots() -> void:
	for key in GameState.tiles.keys():
		if key == "door_spawned":
			continue

		var tdata = GameState.tiles[key]
		var revealed: bool = tdata.get("visible", false)
		var should_show := false

		if not revealed:
			var parts = key.split(",")
			if parts.size() == 2:
				var gx = parts[0].to_int()
				var gy = parts[1].to_int()
				for d in DIRS:
					var nk = _key(Vector2i(gx, gy) + d)
					if GameState.tiles.has(nk):
						var ntile: Dictionary = GameState.tiles[nk]
						var nrock: bool = ntile.get("has_rock", false) and not ntile.get("rock_broken", false)
						if ntile.get("visible", false) and not nrock:
							should_show = true
							break

		if should_show:
			if not _edge_dots.has(key):
				_spawn_edge_dot(key)
		else:
			if _edge_dots.has(key):
				_edge_dots[key].queue_free()
				_edge_dots.erase(key)


func _spawn_edge_dot(key: String) -> void:
	var parts = key.split(",")
	var gx = parts[0].to_int()
	var gy = parts[1].to_int()

	var dot := Area2D.new()
	dot.position = Vector2(gx, gy) * TILE_SIZE
	dot.z_index  = 6

	var sprite := Sprite2D.new()
	sprite.texture = preload("res://assets/tiles/dot.png")
	dot.add_child(sprite)

	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 30.0
	shape.shape = circle
	dot.add_child(shape)

	dot.input_pickable = true
	dot.input_event.connect(_on_edge_dot_clicked.bind(key))

	add_child(dot)
	_edge_dots[key] = dot


func _on_edge_dot_clicked(_viewport: Node, event: InputEvent, _shape_idx: int, key: String) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			if not _can_player_act():
				_deny_action()
				return
			for tile in _spawned_tiles:
				if "%d,%d" % [tile.grid_x, tile.grid_y] == key:
					tile.reveal()
					return


# ── Seer's Glimpse hints (unrevealed tiles holding a live mob) ────────────────
# Temporary markers, never saved: a floor change rebuilds the scene, and each
# tile reveal prunes the hint it just made obsolete.

## Marks every still-unrevealed tile that holds a live mob with a hint sprite.
## Returns how many hints were created (0 = nothing hidden).
func show_mob_hints() -> int:
	for key in _mob_hints:
		var old: Sprite2D = _mob_hints[key]
		if is_instance_valid(old):
			old.queue_free()
	_mob_hints.clear()

	var created := 0
	for key in GameState.tiles:
		if key == "door_spawned":
			continue
		var tdata: Dictionary = GameState.tiles[key]
		if tdata.get("visible", false):
			continue
		if String(tdata.get("mob", "")) == "":
			continue
		if tdata.get("mob_dead", false):
			continue

		var parts = key.split(",")
		if parts.size() < 2:
			continue
		var gx = parts[0].to_int()
		var gy = parts[1].to_int()

		var hint := Sprite2D.new()
		hint.texture = MOB_HINT_TEX
		hint.centered = true
		hint.position = Vector2(gx, gy) * TILE_SIZE
		hint.z_index = 7   # above edge dots (6)
		if hint.texture:
			var tex_size = hint.texture.get_size()
			if tex_size.x > 0.0 and tex_size.y > 0.0:
				hint.scale = Vector2.ONE * min(50.0 / tex_size.x, 50.0 / tex_size.y)
		add_child(hint)
		_mob_hints[key] = hint
		created += 1

	if created > 0:
		_focus_camera_on_mob_hints()

	return created


## Frames every mob hint the cast just created: centers on their bounding box
## and zooms out far enough to show it all. Only the camera targets are set —
## _process() lerps toward them, and the next tile reveal restores the usual
## framing of the revealed tiles. Never zooms in past the normal 1.0 zoom.
func _focus_camera_on_mob_hints() -> void:
	if _mob_hints.is_empty():
		return

	var keys: Array = _mob_hints.keys()
	var first_parts = String(keys[0]).split(",")
	if first_parts.size() < 2:
		return
	var min_x = first_parts[0].to_int()
	var max_x = min_x
	var min_y = first_parts[1].to_int()
	var max_y = min_y
	for key in keys:
		var parts = String(key).split(",")
		if parts.size() < 2:
			continue
		var gx = parts[0].to_int()
		var gy = parts[1].to_int()
		min_x = min(min_x, gx);  max_x = max(max_x, gx)
		min_y = min(min_y, gy);  max_y = max(max_y, gy)

	var world_min = Vector2(min_x, min_y) * TILE_SIZE
	var world_max = Vector2(max_x, max_y) * TILE_SIZE
	_target_position = (world_min + world_max) / 2.0

	var viewport_size = get_viewport().get_visible_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return

	var content_width  = (max_x - min_x + 1 + CAMERA_PADDING * 2) * TILE_SIZE
	var content_height = (max_y - min_y + 1 + CAMERA_PADDING * 2) * TILE_SIZE

	var z = min(viewport_size.x / content_width, viewport_size.y / content_height)
	z = min(z, 1.0)   # a single nearby hint must not zoom in absurdly
	_target_zoom = Vector2(z, z)


## Drops hints for tiles that are no longer hidden or no longer hold a live mob.
func _prune_mob_hints() -> void:
	for key in _mob_hints.keys().duplicate():
		var tdata: Dictionary = GameState.tiles.get(key, {})
		if tdata.is_empty() or tdata.get("visible", false) or tdata.get("mob_dead", false):
			var hint: Sprite2D = _mob_hints[key]
			if is_instance_valid(hint):
				hint.queue_free()
			_mob_hints.erase(key)
