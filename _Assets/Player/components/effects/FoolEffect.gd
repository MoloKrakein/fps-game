class_name FoolEffect extends PerkEffect

const CARD_ID: StringName = &"DECK_00"
const GADGET_ID: StringName = &"momentum_dash"
const CHAIN_MODIFIER_SOURCE: StringName = &"fool_movement_chain"
const MAX_CHAIN_STACKS: int = 3
const CHAIN_WINDOW: float = 2.0
const DODGE_PER_STACK: float = 0.04
const CRIT_PER_STACK: float = 0.03

var _chain_stacks: int = 0
var _chain_time_left: float = 0.0
var _landing_crit_pending: bool = false
var _is_connected_to_player: bool = false


func activate(context: PerkContext) -> void:
	super.activate(context)
	match slot_index:
		0:
			if not EventBus.on_gadget_activated.is_connected(_on_gadget_activated):
				EventBus.on_gadget_activated.connect(_on_gadget_activated)
		1:
			if not EventBus.on_before_damage.is_connected(_on_before_damage):
				EventBus.on_before_damage.connect(_on_before_damage)
			var dive: ProneDiveComponent = ctx.player.prone_dive
			if dive != null and not dive.dive_landed.is_connected(_on_dive_landed):
				dive.dive_landed.connect(_on_dive_landed)
				_is_connected_to_player = true
		2:
			if not EventBus.on_dive_or_slide.is_connected(_on_movement_action):
				EventBus.on_dive_or_slide.connect(_on_movement_action)
			if not EventBus.on_vault.is_connected(_on_vault):
				EventBus.on_vault.connect(_on_vault)
			if ctx.player.health_component != null:
				ctx.player.health_component.damage_received.connect(_on_player_damaged)


func deactivate() -> void:
	for event_signal: Signal in [
		EventBus.on_gadget_activated,
		EventBus.on_before_damage,
		EventBus.on_dive_or_slide,
		EventBus.on_vault,
	]:
		for connection: Dictionary in event_signal.get_connections():
			var callback: Callable = connection["callable"]
			if callback.get_object() == self:
				event_signal.disconnect(callback)
	if (
		_is_connected_to_player
		and ctx != null
		and is_instance_valid(ctx.player.prone_dive)
	):
		var landed_callback: Callable = Callable(self, "_on_dive_landed")
		if ctx.player.prone_dive.dive_landed.is_connected(landed_callback):
			ctx.player.prone_dive.dive_landed.disconnect(landed_callback)
		_is_connected_to_player = false
	if ctx != null:
		if ctx.player.health_component != null:
			var damage_callback: Callable = Callable(self, "_on_player_damaged")
			if ctx.player.health_component.damage_received.is_connected(damage_callback):
				ctx.player.health_component.damage_received.disconnect(damage_callback)
		if slot_index == 2:
			_clear_chain()
	_landing_crit_pending = false
	super.deactivate()


func tick(delta: float) -> void:
	super.tick(delta)
	if slot_index != 2 or _chain_stacks <= 0:
		return
	_chain_time_left = maxf(_chain_time_left - delta, 0.0)
	if _chain_time_left == 0.0:
		_clear_chain()


func _on_gadget_activated(user: Node, card_id: StringName, gadget_id: StringName) -> void:
	if (
		slot_index != 0
		or user != ctx.player
		or card_id != CARD_ID
		or gadget_id != GADGET_ID
	):
		return
	mark_fired()


func _on_dive_landed() -> void:
	if slot_index == 1:
		_landing_crit_pending = true


func _on_before_damage(target: Node, info: DamageInfo) -> void:
	if (
		slot_index == 1
		and _landing_crit_pending
		and info.attacker == ctx.player
		and target is BaseEnemy
	):
		var fit: float = _get_weapon_fit()
		if not info.is_critical:
			info.raw_damage *= maxf(ctx.player_stats.get_stat("crit_multiplier", 2.0), 1.0)
		info.is_critical = true
		info.raw_damage *= 1.0 + 0.1 * fit
		_landing_crit_pending = false


func _on_movement_action(user: Node) -> void:
	if user == ctx.player:
		_add_chain_stack()


func _on_vault(user: Node) -> void:
	if user == ctx.player:
		_add_chain_stack()


func _on_player_damaged(_info: DamageInfo, applied_damage: float) -> void:
	if slot_index == 2 and applied_damage > 0.0:
		_clear_chain()


func _add_chain_stack() -> void:
	if slot_index != 2 or not can_fire():
		return
	var fit: float = _get_weapon_fit()
	mark_fired()
	_chain_stacks = mini(_chain_stacks + 1, MAX_CHAIN_STACKS)
	_chain_time_left = CHAIN_WINDOW
	var modifier := StatModifier.new()
	modifier.flat_modifiers = {
		&"dodge_chance": DODGE_PER_STACK * fit,
		&"crit_chance": CRIT_PER_STACK * fit,
	}
	ctx.apply_temp_modifier(
		CHAIN_MODIFIER_SOURCE, modifier, CHAIN_WINDOW, MAX_CHAIN_STACKS
	)


func _clear_chain() -> void:
	_chain_stacks = 0
	_chain_time_left = 0.0
	if ctx != null:
		ctx.resolver.remove_temp_modifier(CHAIN_MODIFIER_SOURCE)


func _get_weapon_fit() -> float:
	var weapon: Weapon = ctx.get_active_weapon()
	var trait_fit: float = WeaponTraits.fit(effect_traits, weapon)
	var category_fit: float = WeaponTraits.category_fit(fit_by_category, weapon)
	return clampf((trait_fit + category_fit) * 0.5, 0.5, 1.5)
