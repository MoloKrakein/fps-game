class_name LoversIdentityEffect extends PerkEffect
## The Lovers, slot I (Identity): union.
##  - Gadget "sympathetic_link": binds the two nearest enemies for a while.
##  - A hit on a linked enemy also pings its partner.

const CARD_ID: StringName = &"DECK_06"
const GADGET_ID: StringName = &"sympathetic_link"

@export var link_seconds: float = 12.0
@export var ping_damage: float = 3.0
@export var ping_impact: float = 0.25
@export var default_radius: float = 8.0

var _is_pinging: bool = false


func _init() -> void:
	effect_id = &"lovers_identity"


func _on_activate() -> void:
	listen(EventBus.on_gadget_activated, _on_gadget_activated)
	listen(EventBus.on_hit_dealt, _on_hit_dealt)


func _on_deactivate() -> void:
	ctx.card_state(CARD_ID).erase(LoversLink.STATE_KEY)


func _on_gadget_activated(user: Node, card_id: StringName, gadget_id: StringName) -> void:
	if not ctx.is_player(user) or card_id != CARD_ID or gadget_id != GADGET_ID:
		return
	var gadget: GadgetDef = ctx.resolver.get_active_gadget()
	var radius: float = gadget.radius if gadget != null else default_radius
	var nearest: Array[BaseEnemy] = _two_nearest(ctx.enemies_in_radius(radius))
	if nearest.size() < 2:
		return
	ctx.card_state(CARD_ID)[LoversLink.STATE_KEY] = LoversLink.create(
		nearest[0], nearest[1], link_seconds
	)


func _on_hit_dealt(attacker: Node, target: Node, _damage: float) -> void:
	if _is_pinging or not ctx.is_player(attacker) or not target is BaseEnemy or not can_fire():
		return
	var link: LoversLink = LoversLink.current(ctx, CARD_ID)
	var partner: BaseEnemy = link.partner_of(target as BaseEnemy) if link != null else null
	if partner == null:
		return
	mark_fired()
	_is_pinging = true # the ping is a hit too; do not let it ping back
	ctx.damage_enemy(partner, ping_damage * get_fit(), ping_impact)
	_is_pinging = false


func _two_nearest(enemies: Array[BaseEnemy]) -> Array[BaseEnemy]:
	var sorted: Array[BaseEnemy] = []
	sorted.append_array(enemies)
	var origin: Vector3 = ctx.player.global_position
	sorted.sort_custom(
		func(a: BaseEnemy, b: BaseEnemy) -> bool:
			return origin.distance_squared_to(a.global_position) < origin.distance_squared_to(b.global_position)
	)
	var result: Array[BaseEnemy] = []
	for index: int in range(mini(2, sorted.size())):
		result.append(sorted[index])
	return result
