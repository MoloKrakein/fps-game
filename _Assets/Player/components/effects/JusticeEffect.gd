class_name JusticeEffect extends PerkEffect

const MARK_META: StringName = &"justice_mark"
const ARMOR_MODIFIER_SOURCE: StringName = &"justice_temporary_armor"
const MARK_DURATION_MSEC: int = 8000
const TEMP_ARMOR_AMOUNT: float = 8.0
const TEMP_ARMOR_DURATION: float = 8.0
const BURST_DAMAGE_CAP: float = 200.0
const BURST_RADIUS: float = 6.0

var _recording_time_left: float = 0.0
var _stored_damage: float = 0.0
var _marked_enemies: Array[BaseEnemy] = []


func activate(context: PerkContext) -> void:
	super.activate(context)
	if slot_index == 0:
		if not EventBus.on_gadget_activated.is_connected(_on_gadget_activated):
			EventBus.on_gadget_activated.connect(_on_gadget_activated)
		if ctx.player.health_component != null:
			if not ctx.player.health_component.damage_received.is_connected(_on_player_damage_received):
				ctx.player.health_component.damage_received.connect(_on_player_damage_received)
	elif slot_index == 1:
		if not EventBus.on_armor_broken.is_connected(_on_armor_broken):
			EventBus.on_armor_broken.connect(_on_armor_broken)
	elif slot_index == 2:
		if ctx.player.health_component != null:
			if not ctx.player.health_component.damage_received.is_connected(_on_player_damage_received):
				ctx.player.health_component.damage_received.connect(_on_player_damage_received)
		if not EventBus.on_before_damage.is_connected(_on_before_damage):
			EventBus.on_before_damage.connect(_on_before_damage)


func deactivate() -> void:
	if EventBus.on_gadget_activated.is_connected(_on_gadget_activated):
		EventBus.on_gadget_activated.disconnect(_on_gadget_activated)
	if EventBus.on_armor_broken.is_connected(_on_armor_broken):
		EventBus.on_armor_broken.disconnect(_on_armor_broken)
	if EventBus.on_before_damage.is_connected(_on_before_damage):
		EventBus.on_before_damage.disconnect(_on_before_damage)
	if ctx != null and ctx.player.health_component != null:
		if ctx.player.health_component.damage_received.is_connected(_on_player_damage_received):
			ctx.player.health_component.damage_received.disconnect(_on_player_damage_received)
	if slot_index == 0 and _stored_damage > 0.0:
		_release_stored_damage()
	_clear_marks()
	_recording_time_left = 0.0
	super.deactivate()


func tick(delta: float) -> void:
	super.tick(delta)
	if slot_index == 0 and _recording_time_left > 0.0:
		_recording_time_left = maxf(_recording_time_left - delta, 0.0)
		if _recording_time_left == 0.0:
			_release_stored_damage()
	if slot_index == 2:
		_expire_marks()


func _on_gadget_activated(user: Node, card_id: StringName, gadget_id: StringName) -> void:
	if (
		slot_index != 0
		or user != ctx.player
		or card_id != &"DECK_11"
		or gadget_id != &"armor_sunder"
	):
		return
	mark_fired()
	_recording_time_left = 6.0
	_stored_damage = 0.0


func _on_player_damage_received(info: DamageInfo, applied_damage: float) -> void:
	if slot_index == 0:
		if (
			_recording_time_left > 0.0
			and applied_damage > 0.0
			and info.attacker != ctx.player
		):
			_stored_damage = minf(_stored_damage + applied_damage, BURST_DAMAGE_CAP)
	elif slot_index == 2:
		var enemy: BaseEnemy = info.attacker as BaseEnemy
		if enemy == null or enemy.is_dead:
			return
		var marker: Dictionary = {
			"player_id": ctx.player.get_instance_id(),
			"expires_at": Time.get_ticks_msec() + MARK_DURATION_MSEC,
		}
		enemy.set_meta(MARK_META, marker)
		if not _marked_enemies.has(enemy):
			_marked_enemies.append(enemy)


func _on_armor_broken(target: Node, attacker: Node) -> void:
	if slot_index != 1 or attacker != ctx.player or not can_fire():
		return
	mark_fired()
	var modifier := StatModifier.new()
	modifier.flat_modifiers = {&"max_armor": TEMP_ARMOR_AMOUNT}
	ctx.apply_temp_modifier(ARMOR_MODIFIER_SOURCE, modifier, TEMP_ARMOR_DURATION, 1)
	call_deferred("_grant_temporary_armor")


func _grant_temporary_armor() -> void:
	if ctx != null:
		ctx.restore_armor(TEMP_ARMOR_AMOUNT)


func _on_before_damage(target: Node, info: DamageInfo) -> void:
	if slot_index != 2 or info.attacker != ctx.player or not target is BaseEnemy:
		return
	var enemy: BaseEnemy = target as BaseEnemy
	if not enemy.has_meta(MARK_META):
		return
	var marker: Dictionary = enemy.get_meta(MARK_META)
	if (
		int(marker.get("player_id", -1)) != ctx.player.get_instance_id()
		or int(marker.get("expires_at", 0)) < Time.get_ticks_msec()
	):
		enemy.remove_meta(MARK_META)
		return
	var fit: float = WeaponTraits.fit(effect_traits, ctx.get_active_weapon())
	if not info.is_critical:
		var critical_multiplier: float = ctx.player_stats.get_stat("crit_multiplier", 2.0)
		info.raw_damage *= maxf(critical_multiplier * fit, 1.0)
	info.is_critical = true
	info.armor_penetration = 1.0
	enemy.remove_meta(MARK_META)
	_marked_enemies.erase(enemy)


func _release_stored_damage() -> void:
	if _stored_damage <= 0.0 or ctx == null:
		_stored_damage = 0.0
		return
	var fit: float = WeaponTraits.fit(effect_traits, ctx.get_active_weapon())
	for enemy: BaseEnemy in ctx.enemies_in_radius(BURST_RADIUS):
		ctx.damage_enemy(enemy, _stored_damage * fit, 1.0, 0.5)
	_stored_damage = 0.0


func _expire_marks() -> void:
	var now: int = Time.get_ticks_msec()
	for index: int in range(_marked_enemies.size() - 1, -1, -1):
		var enemy: BaseEnemy = _marked_enemies[index]
		if not is_instance_valid(enemy):
			_marked_enemies.remove_at(index)
			continue
		if not enemy.has_meta(MARK_META):
			_marked_enemies.remove_at(index)
			continue
		var marker: Dictionary = enemy.get_meta(MARK_META)
		if int(marker.get("expires_at", 0)) < now:
			enemy.remove_meta(MARK_META)
			_marked_enemies.remove_at(index)


func _clear_marks() -> void:
	for enemy: BaseEnemy in _marked_enemies:
		if is_instance_valid(enemy) and enemy.has_meta(MARK_META):
			var marker: Dictionary = enemy.get_meta(MARK_META)
			if int(marker.get("player_id", -1)) == ctx.player.get_instance_id():
				enemy.remove_meta(MARK_META)
	_marked_enemies.clear()
