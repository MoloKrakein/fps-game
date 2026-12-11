class_name LoversSupportEffect extends PerkEffect
## The Lovers, slot II (Support): shared feelings. Hitting a linked enemy shakes both of them.

const CARD_ID: StringName = &"DECK_06"

@export var shock_per_hit: float = 0.05
@export var fear_per_hit: float = 0.03


func _init() -> void:
	effect_id = &"lovers_support"


func _on_activate() -> void:
	listen(EventBus.on_hit_dealt, _on_hit_dealt)


func _on_hit_dealt(attacker: Node, target: Node, _damage: float) -> void:
	if not ctx.is_player(attacker) or not target is BaseEnemy or not can_fire():
		return
	var enemy: BaseEnemy = target as BaseEnemy
	var link: LoversLink = LoversLink.current(ctx, CARD_ID)
	var partner: BaseEnemy = link.partner_of(enemy) if link != null else null
	if partner == null:
		return
	mark_fired()
	for member: BaseEnemy in [enemy, partner]:
		if member.morale != null:
			member.morale.shock = clampf(member.morale.shock + shock_per_hit, 0.0, 1.0)
			member.morale.fear = clampf(member.morale.fear + fear_per_hit, 0.0, 1.0)
