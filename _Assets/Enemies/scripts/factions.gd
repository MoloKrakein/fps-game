class_name Factions
extends RefCounted
## Who fights whom. Same faction = allied; different factions are hostile unless changed.

enum Id { PLAYER, ENEMY_A, ENEMY_B }
enum Relation { ALLIED, HOSTILE }

## Damage multiplier when one AI shoots another, so fights do not end before you arrive.
const AI_VS_AI_DAMAGE: float = 0.5

static var _overrides: Dictionary = {}


static func set_relation(a: int, b: int, relation: Relation) -> void:
	_overrides[Vector2i(mini(a, b), maxi(a, b))] = relation


static func reset() -> void:
	_overrides.clear()


static func are_hostile(a: int, b: int) -> bool:
	if a == b:
		return false
	return _overrides.get(Vector2i(mini(a, b), maxi(a, b)), Relation.HOSTILE) == Relation.HOSTILE


## Faction of a body or a shooting component. -1 for anything else (props, traps).
static func of(node: Node) -> int:
	if node == null:
		return -1
	if node.is_in_group(&"player"):
		return Id.PLAYER
	if node is BaseEnemy:
		return (node as BaseEnemy).faction
	var shooter: Variant = node.get(&"shooter_body")
	return of(shooter as Node) if shooter is Node else -1


## True when this damage should be ignored. The player can still hurt themselves.
static func is_friendly(attacker: Node, victim: Node) -> bool:
	var a: int = of(attacker)
	var v: int = of(victim)
	if a < 0 or v < 0 or (a == Id.PLAYER and v == Id.PLAYER):
		return false
	return not are_hostile(a, v)


static func damage_scale(attacker: Node) -> float:
	var a: int = of(attacker)
	return 1.0 if a < 0 or a == Id.PLAYER else AI_VS_AI_DAMAGE
