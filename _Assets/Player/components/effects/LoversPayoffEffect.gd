class_name LoversPayoffEffect extends PerkEffect
## The Lovers, slot III (Payoff): when one of a linked pair dies, the overkill of the killing hit
## hits the survivor, and the survivor is thrown away from the body.

const CARD_ID: StringName = &"DECK_06"

@export var max_overkill: float = 100.0
@export var impact: float = 1.0
@export var base_knockback: float = 4.0
@export var max_extra_knockback: float = 8.0


func _init() -> void:
	effect_id = &"lovers_payoff"


func _on_activate() -> void:
	listen(EventBus.on_hit_dealt, _on_hit_dealt)
	listen(EventBus.on_enemy_killed, _on_enemy_killed)


## Remembers how far below zero a hit pushed a linked enemy's health.
func _on_hit_dealt(attacker: Node, target: Node, _damage: float) -> void:
	if not ctx.is_player(attacker) or not target is BaseEnemy:
		return
	var enemy: BaseEnemy = target as BaseEnemy
	var link: LoversLink = LoversLink.current(ctx, CARD_ID)
	if link == null or link.partner_of(enemy) == null or enemy.health_component == null:
		return
	var overkill: float = maxf(-enemy.health_component.current_health, 0.0)
	if overkill > 0.0:
		link.overkill[enemy] = minf(overkill, max_overkill)


func _on_enemy_killed(enemy_node: Node, attacker: Node) -> void:
	if not ctx.is_player(attacker) or not enemy_node is BaseEnemy or not can_fire():
		return
	var enemy: BaseEnemy = enemy_node as BaseEnemy
	var link: LoversLink = LoversLink.current(ctx, CARD_ID)
	var partner: BaseEnemy = link.partner_of(enemy) if link != null else null
	if partner == null:
		return
	mark_fired()
	var overkill: float = float(link.overkill.get(enemy, 0.0))
	link.overkill.erase(enemy)
	if overkill > 0.0:
		ctx.damage_enemy(partner, overkill * get_fit(), impact)
	var direction: Vector3 = (partner.global_position - enemy.global_position).normalized()
	var strength: float = base_knockback + minf(overkill * 0.1, max_extra_knockback)
	partner.apply_explosion_knockback(direction * strength, enemy.global_position)
