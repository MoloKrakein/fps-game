class_name LoversEffect extends PerkEffect

const CARD_ID: StringName = &"DECK_06"
const GADGET_ID: StringName = &"sympathetic_link"
const LINK_META: StringName = &"lovers_link"
const LINK_DURATION_MSEC: int = 12000
const LINK_PING_DAMAGE: float = 3.0
const MAX_OVERKILL_DAMAGE: float = 100.0

var _linked_enemies: Array[BaseEnemy] = []
var _overkill_by_enemy: Dictionary[BaseEnemy, float] = {}
var _link_expiry_check_left: float = 0.0
var _is_pinging: bool = false


func activate(context: PerkContext) -> void:
	super.activate(context)
	match slot_index:
		0:
			if not EventBus.on_gadget_activated.is_connected(_on_gadget_activated):
				EventBus.on_gadget_activated.connect(_on_gadget_activated)
			if not EventBus.on_hit_dealt.is_connected(_on_identity_hit):
				EventBus.on_hit_dealt.connect(_on_identity_hit)
		1:
			if not EventBus.on_hit_dealt.is_connected(_on_support_hit):
				EventBus.on_hit_dealt.connect(_on_support_hit)
		2:
			if not EventBus.on_hit_dealt.is_connected(_on_payoff_hit):
				EventBus.on_hit_dealt.connect(_on_payoff_hit)
			if not EventBus.on_enemy_killed.is_connected(_on_enemy_killed):
				EventBus.on_enemy_killed.connect(_on_enemy_killed)


func deactivate() -> void:
	for event_signal: Signal in [
		EventBus.on_gadget_activated,
		EventBus.on_hit_dealt,
		EventBus.on_enemy_killed,
	]:
		for connection: Dictionary in event_signal.get_connections():
			var callback: Callable = connection["callable"]
			if callback.get_object() == self:
				event_signal.disconnect(callback)
	_clear_links()
	_overkill_by_enemy.clear()
	super.deactivate()


func tick(delta: float) -> void:
	super.tick(delta)
	if slot_index != 0:
		return
	_link_expiry_check_left -= delta
	if _link_expiry_check_left > 0.0:
		return
	_link_expiry_check_left = 0.25
	if not _link_is_valid():
		_clear_links()


func _on_gadget_activated(user: Node, card_id: StringName, gadget_id: StringName) -> void:
	if (
		slot_index != 0
		or user != ctx.player
		or card_id != CARD_ID
		or gadget_id != GADGET_ID
		or not can_fire()
	):
		return
	var gadget: GadgetDef = ctx.resolver.get_active_gadget()
	var radius: float = gadget.radius if gadget != null else 8.0
	var candidates: Array[BaseEnemy] = ctx.enemies_in_radius(radius)
	var first: BaseEnemy
	var second: BaseEnemy
	var first_distance: float = INF
	var second_distance: float = INF
	for enemy: BaseEnemy in candidates:
		var distance: float = ctx.player.global_position.distance_squared_to(enemy.global_position)
		if distance < first_distance:
			second = first
			second_distance = first_distance
			first = enemy
			first_distance = distance
		elif distance < second_distance:
			second = enemy
			second_distance = distance
	if first == null or second == null:
		return
	mark_fired()
	_clear_links()
	_linked_enemies = [first, second]
	var expiry: int = Time.get_ticks_msec() + LINK_DURATION_MSEC
	var first_link: Dictionary = {
		"player_id": ctx.player.get_instance_id(),
		"expires_at": expiry,
		"partner": second,
	}
	var second_link: Dictionary = {
		"player_id": ctx.player.get_instance_id(),
		"expires_at": expiry,
		"partner": first,
	}
	first.set_meta(LINK_META, first_link)
	second.set_meta(LINK_META, second_link)


func _on_identity_hit(attacker: Node, target: Node, _damage: float) -> void:
	if (
		slot_index != 0
		or _is_pinging
		or attacker != ctx.player
		or not target is BaseEnemy
		or not can_fire()
	):
		return
	var partner: BaseEnemy = _get_linked_partner(target as BaseEnemy)
	if partner == null:
		return
	mark_fired()
	_is_pinging = true
	ctx.damage_enemy(partner, LINK_PING_DAMAGE * _get_weapon_fit(), 0.25)
	_is_pinging = false


func _on_support_hit(attacker: Node, target: Node, _damage: float) -> void:
	if slot_index != 1 or attacker != ctx.player or not target is BaseEnemy or not can_fire():
		return
	var enemy: BaseEnemy = target as BaseEnemy
	var partner: BaseEnemy = _get_linked_partner(enemy)
	if partner == null:
		return
	mark_fired()
	_spread_morale(enemy, partner)


func _on_payoff_hit(attacker: Node, target: Node, _damage: float) -> void:
	if slot_index != 2 or attacker != ctx.player or not target is BaseEnemy:
		return
	var enemy: BaseEnemy = target as BaseEnemy
	if _get_linked_partner(enemy) == null or enemy.health_component == null:
		return
	var overkill: float = maxf(-enemy.health_component.current_health, 0.0)
	if overkill > 0.0:
		_overkill_by_enemy[enemy] = minf(overkill, MAX_OVERKILL_DAMAGE)


func _on_enemy_killed(enemy_node: Node, attacker: Node) -> void:
	if (
		slot_index != 2
		or attacker != ctx.player
		or not enemy_node is BaseEnemy
		or not can_fire()
	):
		return
	var enemy: BaseEnemy = enemy_node as BaseEnemy
	var partner: BaseEnemy = _get_linked_partner(enemy)
	if partner == null:
		return
	mark_fired()
	var overkill: float = float(_overkill_by_enemy.get(enemy, 0.0))
	_overkill_by_enemy.erase(enemy)
	if overkill > 0.0:
		ctx.damage_enemy(partner, overkill * _get_weapon_fit(), 1.0)
	var direction: Vector3 = (partner.global_position - enemy.global_position).normalized()
	var impulse: Vector3 = direction * (4.0 + minf(overkill * 0.1, 8.0))
	partner.apply_explosion_knockback(impulse, enemy.global_position)


func _spread_morale(first: BaseEnemy, second: BaseEnemy) -> void:
	for enemy: BaseEnemy in [first, second]:
		if enemy.morale == null:
			continue
		enemy.morale.shock = clampf(enemy.morale.shock + 0.05, 0.0, 1.0)
		enemy.morale.fear = clampf(enemy.morale.fear + 0.03, 0.0, 1.0)


func _get_linked_partner(enemy: BaseEnemy) -> BaseEnemy:
	if not is_instance_valid(enemy) or not enemy.has_meta(LINK_META):
		return null
	var link_data: Dictionary = enemy.get_meta(LINK_META)
	if (
		ctx == null
		or int(link_data.get("player_id", -1)) != ctx.player.get_instance_id()
		or int(link_data.get("expires_at", 0)) < Time.get_ticks_msec()
	):
		return null
	var partner: BaseEnemy = link_data.get("partner") as BaseEnemy
	if not is_instance_valid(partner) or partner.is_dead or not partner.has_meta(LINK_META):
		return null
	return partner


func _link_is_valid() -> bool:
	if _linked_enemies.size() != 2:
		return false
	for enemy: BaseEnemy in _linked_enemies:
		if not is_instance_valid(enemy) or enemy.is_dead or not enemy.has_meta(LINK_META):
			return false
		var link_data: Dictionary = enemy.get_meta(LINK_META)
		if (
			int(link_data.get("player_id", -1)) != ctx.player.get_instance_id()
			or int(link_data.get("expires_at", 0)) < Time.get_ticks_msec()
			or not is_instance_valid(link_data.get("partner") as BaseEnemy)
		):
			return false
	return true


func _clear_links() -> void:
	for enemy: BaseEnemy in _linked_enemies:
		if is_instance_valid(enemy) and enemy.has_meta(LINK_META):
			var link_data: Dictionary = enemy.get_meta(LINK_META)
			if ctx != null and int(link_data.get("player_id", -1)) == ctx.player.get_instance_id():
				enemy.remove_meta(LINK_META)
	_linked_enemies.clear()
	_link_expiry_check_left = 0.0


func _get_weapon_fit() -> float:
	var weapon: Weapon = ctx.get_active_weapon()
	var trait_fit: float = WeaponTraits.fit(effect_traits, weapon)
	var category_fit: float = WeaponTraits.category_fit(fit_by_category, weapon)
	return clampf((trait_fit + category_fit) * 0.5, 0.5, 1.5)
