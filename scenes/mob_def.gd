## MobDef — blueprint for one mob type.
## Instantiate in MobRegistry.gd (or any script) to define a new enemy.
##
## Example:
##   var spider      = MobDef.new()
##   spider.mob_name = "Cave Spider"
##   spider.sprite   = "spider"
##   spider.max_hp   = 3
##   spider.xp_reward = 2
##   spider.attacks  = [bite_attack]   # Array[MobAttackData]

extends Resource
class_name MobDef

@export var mob_name:   String               = "Enemy"
@export var sprite:     String               = ""      # key into mob_card.gd MOB_SPRITES
@export var max_hp:     int                  = 3
@export var xp_reward:  int                  = 1
@export var attacks:    Array[MobAttackData] = []
@export var loot_table: Array[Dictionary]    = []
@export var resistances: Dictionary          = {} 
@export var burrows:    bool                 = false
## Damage reflected back to the attacker when struck by a melee attack.
## Ranged attacks and spells do not trigger thorns.
@export var thorns_damage: int               = 0

## Optional two-phase armor (used by the Raptor Skeleton boss).
## When phase_split_hp >= 0, the fight is split by current HP:
##   Phase 1 (hp > phase_split_hp): only `phase1_allowed` categories land.
##   Phase 2 (hp <= phase_split_hp): only `phase2_allowed` categories land.
## Categories are the attack range classifications "ranged" and "melee"
## (ItemRegistry ATTACK_TYPES `range`), or "other" for unclassified attacks.
@export var phase_split_hp:       int          = -1
@export var phase1_allowed:       Array[String] = ["ranged"]
@export var phase2_allowed:       Array[String] = ["melee"]
@export var phase1_deny_message:  String        = ""
@export var phase2_deny_message:  String        = ""
