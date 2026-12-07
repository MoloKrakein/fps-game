class_name HangedManEffect extends PerkEffect

const SUPPORT_MODIFIER_SOURCE: StringName = &"hanged_man_bullet_time_support"

var _pinned_damage: Dictionary = {}


func activate(context: PerkContext) -> void:
	super.activate(context)
	if slot_index == 1:
		if not EventBus.on_bullet_time_toggled.is_connected(_on_bullet_time_toggled):
			EventBus.on_bullet_time_toggled.connect(_on_bullet_time_toggled)
	elif slot_index == 2:
		if not EventBus.on_bullet_time_toggled.is_connected(_on_bullet_time_toggled):
			EventBus.on_bullet_time_toggled.connect(_on_bullet_time_toggled)
		if not EventBus.on_hit_dealt.is_connected(_on_hit_dealt):
			EventBus.on_hit_dealt.connect(_on_hit_dealt)


func deactivate() -> void:
	if EventBus.on_bullet_time_toggled.is_connected(_on_bullet_time_toggled):
		EventBus.on_bullet_time_toggled.disconnect(_on_bullet_time_toggled)
	if EventBus.on_hit_dealt.is_connected(_on_hit_dealt):
		EventBus.on_hit_dealt.disconnect(_on_hit_dealt)
	if slot_index == 1 and ctx != null:
		ctx.resolver.remove_temp_modifier(SUPPORT_MODIFIER_SOURCE)
	if slot_index == 2 and ctx != null:
		_release_pinned_enemies(true)
	super.deactivate()


func _on_bullet_time_toggled(user: Node, active: bool) -> void:
	if ctx == null or user != ctx.player:
		return
	if slot_index == 1:
		if active:
			var modifier: StatModifier = StatModifier.new()
			modifier.flat_modifiers = {
				&"dodge_chance": 0.08,
				&"armor_regeneration_rate": 2.0,
			}
			ctx.apply_temp_modifier(SUPPORT_MODIFIER_SOURCE, modifier, 30.0, 1)
		else:
			ctx.resolver.remove_temp_modifier(SUPPORT_MODIFIER_SOURCE)
	elif slot_index == 2 and not active:
		_release_pinned_enemies(true)


func _on_hit_dealt(attacker: Node, target: Node, damage: float) -> void:
	if (
		ctx == null
		or attacker != ctx.player
		or damage <= 0.0
		or not ctx.resolver.has_gadget(&"bullet_time")
	):
		return
	var bullet_time: BulletTime = ctx.resolver.get_bullet_time()
	if bullet_time == null or not bullet_time.is_active():
		return
	var enemy: BaseEnemy = _find_enemy(target)
	if enemy == null or enemy.is_dead:
		return
	if not _pinned_damage.has(enemy):
		enemy.pin_for_bullet_time()
		_pinned_damage[enemy] = 0.0
	_pinned_damage[enemy] = float(_pinned_damage[enemy]) + damage


func _release_pinned_enemies(reapply_damage: bool) -> void:
	for enemy_variant: Variant in _pinned_damage:
		var enemy: BaseEnemy = enemy_variant as BaseEnemy
		if not is_instance_valid(enemy):
			continue
		enemy.release_from_bullet_time()
		var stored_damage: float = float(_pinned_damage[enemy_variant])
		if (
			reapply_damage
			and stored_damage > 0.0
			and not enemy.is_dead
			and enemy.health_component != null
		):
			var info := DamageInfo.new(stored_damage, ctx.player, "hanged_man_echo")
			info.bypass_evasion = true
			enemy.health_component.take_damage_with_info(info)
	_pinned_damage.clear()


func _find_enemy(target: Node) -> BaseEnemy:
	var current: Node = target
	while current != null:
		if current is BaseEnemy:
			return current as BaseEnemy
		current = current.get_parent()
	return null
