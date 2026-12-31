@tool
class_name PlayerBuildResolver extends Node

signal build_changed
signal signature_cooldown_changed(remaining: float, maximum: float)

const SKILLS_PER_TIER: int = 2
const LINK_META: StringName = &"perk_link_until"
const LEGACY_DECK_EFFECT_SCRIPT: Script = preload(
	"res://_Assets/Player/components/effects/LegacyDeckEffect.gd"
)

@export_range(0, 100) var starting_skill_points: int = 18
@export var player_stats: PlayerStats
@export var player: PlayerController
@export var perk_decks: Array[PerkDeckData] = []
@export var skill_nodes: Array[SkillNodeData] = []
@export var cards: Array[CardData] = []
@export var wildcards: Array[WildcardData] = []

var card_slots: Array[CardData] = [null, null, null]
var wildcard_slot: WildcardData
var _wildcard_random_bonus: StatModifier
var purchased_skill_ranks: Dictionary = {}
var signature_cooldown_left: float = 0.0
var _signature_cooldown_max: float = 0.0
var _temporary_modifiers: Dictionary = {}
var _temporary_modifier_sequence: int = 0
var _refresh_queued: bool = false
var _active_effects: Array[PerkEffect] = []
var _effects_by_key: Dictionary = {}
var _active_gadget_behavior: GadgetBehavior
var _active_gadget_signature: StringName
var _perk_context: PerkContext
var _legacy_stumble_focus_frame: int = -1
var _legacy_stumble_focus_enemy_ids: Dictionary = {}
var _signature_cooldown_displayed: int = -1
var _strength_resolve: float = 0.0
var wildcard_rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	add_to_group(&"player_build_resolver")
	if cards.is_empty():
		cards = _load_card_resources()
		if cards.is_empty():
			perk_decks = _make_deck_roster()
			cards = _cards_from_legacy_decks(perk_decks)
	if skill_nodes.is_empty():
		skill_nodes = _load_skill_resources()
		if skill_nodes.is_empty():
			skill_nodes = _make_demo_skills()
	if wildcards.is_empty():
		wildcards = _make_demo_wildcards()
	wildcard_rng.randomize()
	_bind_player()
	_refresh_player_stats()
	call_deferred("_bind_player_after_ready")


func _exit_tree() -> void:
	if _active_gadget_behavior != null:
		_active_gadget_behavior.deactivate()
		_active_gadget_behavior = null
	for effect: PerkEffect in _active_effects:
		effect.deactivate()
	_active_effects.clear()
	_effects_by_key.clear()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if get_tree().paused:
		return
	if Input.is_action_just_pressed(&"gadget"):
		activate_signature(player)
	if (
		Input.is_action_just_released(&"gadget")
		and get_active_gadget() != null
		and get_active_gadget().kind == GadgetDef.Kind.TOGGLE_RESOURCE
		and not bool(get_active_gadget().params.get(&"toggle_mode", true))
		and _active_gadget_behavior != null
	):
		_active_gadget_behavior.release()
	if _active_gadget_behavior != null:
		_active_gadget_behavior.tick(delta)
	for effect: PerkEffect in _active_effects:
		effect.tick(delta)
	if signature_cooldown_left > 0.0:
		signature_cooldown_left = maxf(signature_cooldown_left - delta, 0.0)
		var displayed_seconds: int = ceili(signature_cooldown_left)
		if displayed_seconds != _signature_cooldown_displayed:
			_signature_cooldown_displayed = displayed_seconds
			signature_cooldown_changed.emit(signature_cooldown_left, _signature_cooldown_max)
	var expired_sources: Array[StringName] = []
	for source_id: StringName in _temporary_modifiers:
		var temporary: Dictionary = _temporary_modifiers[source_id]
		temporary["remaining"] = maxf(float(temporary["remaining"]) - delta, 0.0)
		if float(temporary["remaining"]) == 0.0:
			expired_sources.append(source_id)
	if not expired_sources.is_empty():
		for source_id: StringName in expired_sources:
			_temporary_modifiers.erase(source_id)
		_request_refresh()


func bind_player_stats(stats: PlayerStats) -> void:
	player_stats = stats
	_refresh_player_stats()


func bind_player(new_player: PlayerController) -> void:
	player = new_player
	if is_instance_valid(player):
		player_stats = player.player_stats
	_refresh_player_stats()


func select_card(slot: int, card_id: StringName) -> bool:
	if slot < 0 or slot >= card_slots.size():
		return false
	var card: CardData = get_card(card_id)
	if card == null:
		return false
	card_slots[slot] = card
	_refresh_player_stats()
	return true


func clear_card_slot(slot: int) -> void:
	if slot < 0 or slot >= card_slots.size():
		return
	card_slots[slot] = null
	_refresh_player_stats()


func select_wildcard(wildcard_id: StringName) -> bool:
	for wildcard: WildcardData in wildcards:
		if wildcard != null and wildcard.wildcard_id == wildcard_id:
			if wildcard.penalty_modifiers.is_empty():
				push_warning("Wildcard %s has no penalty modifiers." % wildcard_id)
				return false
			wildcard_slot = wildcard
			_wildcard_random_bonus = _roll_wildcard_bonus(wildcard)
			_refresh_player_stats()
			return true
	return false


func clear_wildcard() -> void:
	wildcard_slot = null
	_wildcard_random_bonus = null
	_refresh_player_stats()


func get_deck(deck_id: StringName) -> PerkDeckData:
	for deck: PerkDeckData in perk_decks:
		if deck != null and deck.deck_id == deck_id:
			return deck
	return null


func get_card(card_id: StringName) -> CardData:
	for card: CardData in cards:
		if card != null and card.card_id == card_id:
			return card
	return null


func _load_card_resources() -> Array[CardData]:
	var loaded: Array[CardData] = []
	var directory := DirAccess.open("res://Resources/Cards")
	if directory == null:
		return loaded
	directory.list_dir_begin()
	var file_name: String = directory.get_next()
	while not file_name.is_empty():
		if not directory.current_is_dir() and file_name.ends_with(".tres"):
			var resource: Resource = load("res://Resources/Cards/%s" % file_name)
			var card: CardData = resource as CardData
			if card != null:
				loaded.append(card)
		file_name = directory.get_next()
	directory.list_dir_end()
	loaded.sort_custom(
		func(a: CardData, b: CardData) -> bool:
			return String(a.card_id) < String(b.card_id)
	)
	return loaded


func _load_skill_resources() -> Array[SkillNodeData]:
	var loaded: Array[SkillNodeData] = []
	var directory := DirAccess.open("res://Resources/Skills")
	if directory == null:
		return loaded
	directory.list_dir_begin()
	var file_name: String = directory.get_next()
	while not file_name.is_empty():
		if not directory.current_is_dir() and file_name.ends_with(".tres"):
			var resource: Resource = load("res://Resources/Skills/%s" % file_name)
			var skill: SkillNodeData = resource as SkillNodeData
			if skill != null:
				loaded.append(skill)
		file_name = directory.get_next()
	directory.list_dir_end()
	loaded.sort_custom(
		func(a: SkillNodeData, b: SkillNodeData) -> bool:
			return String(a.node_id) < String(b.node_id)
	)
	return loaded


# Card copy count is retained for UI and pair bonus checks.
func get_deck_tier(deck_id: StringName) -> int:
	var tier := 0
	for card: CardData in card_slots:
		if card != null and card.card_id == deck_id:
			tier += 1
	return tier


func get_active_gadget_name() -> String:
	var gadget: GadgetDef = get_active_gadget()
	if gadget == null:
		return "No Slot I gadget"
	return gadget.gadget_name


func get_active_gadget_scene() -> PackedScene:
	var gadget: GadgetDef = get_active_gadget()
	return gadget.scene if gadget != null else null


func get_active_gadget() -> GadgetDef:
	var entry: SlotEntry = card_slots[0].get_entry(0) if card_slots[0] else null
	return entry.gadget if entry != null else null


func get_active_gadget_id() -> StringName:
	var gadget: GadgetDef = get_active_gadget()
	return gadget.get_id() if gadget != null else &""


func has_gadget(gadget_id: StringName) -> bool:
	return not gadget_id.is_empty() and get_active_gadget_id() == gadget_id


func has_card_in_slot(slot: int, card_id: StringName) -> bool:
	return (
		slot >= 0
		and slot < card_slots.size()
		and card_slots[slot] != null
		and card_slots[slot].card_id == card_id
	)


func add_strength_resolve(amount: float, cap: float) -> float:
	_strength_resolve = minf(_strength_resolve + maxf(amount, 0.0), maxf(cap, 0.0))
	return _strength_resolve


func get_strength_resolve() -> float:
	return _strength_resolve


func clear_strength_resolve() -> void:
	_strength_resolve = 0.0
	_temporary_modifiers.erase(&"strength_resolve")
	_request_refresh()


func get_bullet_time() -> BulletTime:
	if not is_instance_valid(player):
		return null
	return player.get_node_or_null("Component/BulletTime") as BulletTime

func get_perk_context() -> PerkContext:
	if _perk_context == null:
		_perk_context = PerkContext.new(player, player_stats, self)
	return _perk_context


func get_gadget_values(card: CardData, gadget: GadgetDef) -> Vector2:
	return _get_gadget_values(card, gadget)


func start_gadget_cooldown(seconds: float) -> void:
	signature_cooldown_left = maxf(seconds, 1.0)
	_signature_cooldown_max = signature_cooldown_left
	_signature_cooldown_displayed = ceili(signature_cooldown_left)
	signature_cooldown_changed.emit(signature_cooldown_left, _signature_cooldown_max)
	
func get_effect_requirement_reason(effect: PerkEffect) -> String:
	if effect == null or effect.requires_gadget.is_empty():
		return ""
	if has_gadget(effect.requires_gadget):
		return ""
	return "Requires Slot I gadget: %s" % effect.requires_gadget


func activate_signature(user: PlayerController = null) -> bool:
	if user != null and (not is_instance_valid(player) or player != user):
		bind_player(user)
	if not is_instance_valid(player):
		_bind_player()
	if not is_instance_valid(player) or card_slots[0] == null:
		return false
	if _active_gadget_behavior == null:
		return false
	return _active_gadget_behavior.activate()


func get_unspent_skill_points() -> int:
	return maxi(0, starting_skill_points - _get_spent_skill_points())


func get_skill_node(node_id: StringName) -> SkillNodeData:
	for skill: SkillNodeData in skill_nodes:
		if skill != null and skill.node_id == node_id:
			return skill
	return null


func get_skill_rank(node_id: StringName) -> int:
	return int(purchased_skill_ranks.get(node_id, 0))


func get_skill_point_cost_next_rank(node_id: StringName) -> int:
	var skill := get_skill_node(node_id)
	if skill == null:
		return 0
	match get_skill_rank(node_id):
		0:
			return skill.basic_point_cost
		1:
			return skill.ace_point_cost
	return 0


func is_skill_tier_unlocked(branch: SkillNodeData.Branch, tier: int) -> bool:
	if tier <= 1:
		return true
	if _has_basic_skill_in_tier(branch, tier - 1):
		return true
	return tier >= 3 and _has_aced_tier(branch, tier - 2)


func can_purchase_skill_rank(node_id: StringName) -> bool:
	var skill := get_skill_node(node_id)
	if skill == null or get_skill_rank(node_id) >= 2:
		return false
	if get_unspent_skill_points() < get_skill_point_cost_next_rank(node_id):
		return false
	if not is_skill_tier_unlocked(skill.branch, skill.tier):
		return false
	for prerequisite_id: StringName in skill.prerequisite_ids:
		if get_skill_rank(prerequisite_id) == 0:
			return false
	return true


func purchase_skill_rank(node_id: StringName) -> bool:
	if not can_purchase_skill_rank(node_id):
		return false
	purchased_skill_ranks[node_id] = get_skill_rank(node_id) + 1
	_refresh_player_stats()
	return true


func reset_build() -> void:
	card_slots = [null, null, null]
	wildcard_slot = null
	_wildcard_random_bonus = null
	purchased_skill_ranks.clear()
	signature_cooldown_left = 0.0
	_temporary_modifiers.clear()
	_refresh_player_stats()


func debug_set_skill_rank(node_id: StringName, rank: int) -> bool:
	if get_skill_node(node_id) == null:
		return false
	purchased_skill_ranks[node_id] = clampi(rank, 0, 2)
	if int(purchased_skill_ranks[node_id]) == 0:
		purchased_skill_ranks.erase(node_id)
	_refresh_player_stats()
	return true


func debug_grant_all_skills() -> void:
	for skill: SkillNodeData in skill_nodes:
		if skill != null:
			purchased_skill_ranks[skill.node_id] = 2
	_refresh_player_stats()


func debug_reset_signature_cooldown() -> void:
	signature_cooldown_left = 0.0
	_signature_cooldown_displayed = 0
	signature_cooldown_changed.emit(signature_cooldown_left, _signature_cooldown_max)


func debug_activate_signature() -> bool:
	return activate_signature(player)


func set_debug_seed(seed_value: int) -> void:
	wildcard_rng.seed = seed_value
	if wildcard_slot != null:
		_wildcard_random_bonus = _roll_wildcard_bonus(wildcard_slot)
		_refresh_player_stats()


func claim_legacy_stumble_focus(enemy: Node) -> bool:
	if enemy == null:
		return false
	var frame: int = Engine.get_process_frames()
	if frame != _legacy_stumble_focus_frame:
		_legacy_stumble_focus_frame = frame
		_legacy_stumble_focus_enemy_ids.clear()
	var enemy_id: int = enemy.get_instance_id()
	if _legacy_stumble_focus_enemy_ids.has(enemy_id):
		return false
	_legacy_stumble_focus_enemy_ids[enemy_id] = true
	return true


func get_active_effects() -> Array[PerkEffect]:
	return _active_effects.duplicate()


func apply_temp_modifier(
	source_id: StringName, modifier: StatModifier, duration: float, max_stacks: int = 1
) -> void:
	if modifier == null or duration <= 0.0:
		push_warning("Temporary modifiers require a modifier and a positive duration.")
		return
	var stack_limit: int = maxi(max_stacks, 1)
	if _temporary_modifiers.has(source_id):
		var temporary: Dictionary = _temporary_modifiers[source_id]
		temporary["stacks"] = mini(int(temporary["stacks"]) + 1, stack_limit)
		temporary["remaining"] = duration
		temporary["max_stacks"] = stack_limit
	else:
		_temporary_modifiers[source_id] = {
			"modifier": modifier,
			"remaining": duration,
			"stacks": 1,
			"max_stacks": stack_limit,
		}
	_request_refresh()


func remove_temp_modifier(source_id: StringName) -> void:
	if not _temporary_modifiers.has(source_id):
		return
	_temporary_modifiers.erase(source_id)
	_request_refresh()


func _bind_player() -> void:
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group(&"player") as PlayerController
	if is_instance_valid(player):
		player_stats = player.player_stats


func _bind_player_after_ready() -> void:
	_bind_player()
	_refresh_player_stats()


func _refresh_player_stats() -> void:
	_refresh_queued = false
	var perk_modifiers: Array[StatModifier] = []
	var skill_modifiers: Array[StatModifier] = []
	var desired_effects: Dictionary = {}

	for slot: int in range(card_slots.size()):
		var card: CardData = card_slots[slot]
		if card == null:
			continue
		var entry: SlotEntry = card.get_entry(slot)
		if entry != null:
			perk_modifiers.append_array(entry.modifiers)
			_add_desired_effect(desired_effects, card.card_id, slot, entry.effect)

	var active_card: CardData = card_slots[0]
	var active_gadget: GadgetDef = get_active_gadget()
	if active_card != null and active_gadget != null:
		if card_slots[1] != null and card_slots[1].card_id == active_card.card_id:
			perk_modifiers.append_array(active_gadget.tier_2_upgrades)
		if card_slots[2] != null and card_slots[2].card_id == active_card.card_id:
			perk_modifiers.append_array(active_gadget.tier_3_upgrades)

	var seen_pair_cards: Dictionary = {}
	for card: CardData in card_slots:
		if card == null or seen_pair_cards.has(card.card_id):
			continue
		seen_pair_cards[card.card_id] = true
		if card.pair_bonus != null and get_deck_tier(card.card_id) >= 2:
			perk_modifiers.append_array(card.pair_bonus.modifiers)
			_add_desired_effect(desired_effects, card.card_id, -1, card.pair_bonus.effect)

	if wildcard_slot != null:
		perk_modifiers.append_array(wildcard_slot.bonus_modifiers)
		if _wildcard_random_bonus != null:
			perk_modifiers.append(_wildcard_random_bonus)
		perk_modifiers.append_array(wildcard_slot.penalty_modifiers)
		_add_desired_effect(desired_effects, wildcard_slot.wildcard_id, -1, wildcard_slot.effect)

	for skill: SkillNodeData in skill_nodes:
		if skill == null:
			continue
		var rank := get_skill_rank(skill.node_id)
		if rank == 1 or (rank >= 2 and not skill.ace_replaces_basic):
			skill_modifiers.append_array(skill.basic_stat_modifiers)
		if rank >= 2:
			skill_modifiers.append_array(skill.ace_stat_modifiers)
	for source_id: StringName in _temporary_modifiers:
		var temporary: Dictionary = _temporary_modifiers[source_id]
		var modifier: StatModifier = temporary["modifier"]
		for _stack: int in range(int(temporary["stacks"])):
			perk_modifiers.append(modifier)

	if is_instance_valid(player_stats):
		player_stats.set_build_modifiers(perk_modifiers, skill_modifiers)
	_sync_gadget_state()
	_reconcile_effects(desired_effects)
	build_changed.emit()


func _request_refresh() -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	call_deferred("_flush_queued_refresh")


func _flush_queued_refresh() -> void:
	if not _refresh_queued:
		return
	_refresh_player_stats()


func _add_desired_effect(
	desired_effects: Dictionary, source_id: StringName, slot_index: int, effect: PerkEffect
) -> void:
	if effect != null and get_effect_requirement_reason(effect).is_empty():
		var key: StringName = StringName(
			"%s:%d:%s" % [source_id, slot_index, effect.effect_id]
		)
		desired_effects[key] = effect


func _sync_gadget_state() -> void:
	var card: CardData = card_slots[0]
	var gadget: GadgetDef = get_active_gadget()
	var signature: StringName
	if card != null and gadget != null:
		signature = StringName("%s:%s" % [card.card_id, gadget.get_id()])
	if signature != _active_gadget_signature:
		if _active_gadget_behavior != null:
			_active_gadget_behavior.deactivate()
		_active_gadget_behavior = null
		_active_gadget_signature = signature
		if card != null and gadget != null:
			_active_gadget_behavior = GadgetBehavior.new(self, card, gadget)
			signature_cooldown_left = 0.0
			_signature_cooldown_displayed = 0
			signature_cooldown_changed.emit(0.0, _signature_cooldown_max)

	var bullet_time: BulletTime = get_bullet_time()
	if bullet_time != null:
		var is_bullet_time_gadget: bool = (
			gadget != null
			and gadget.kind == GadgetDef.Kind.TOGGLE_RESOURCE
			and gadget.get_id() == &"bullet_time"
		)
		bullet_time.configure_from_gadget(
			gadget.params if is_bullet_time_gadget else {}, is_bullet_time_gadget
		)


func _reconcile_effects(desired_effects: Dictionary) -> void:
	if _perk_context == null:
		_perk_context = PerkContext.new(player, player_stats, self)
	else:
		_perk_context.player = player
		_perk_context.player_stats = player_stats

	for key: StringName in _effects_by_key.keys():
		if not desired_effects.has(key):
			var removed: PerkEffect = _effects_by_key[key]
			removed.deactivate()
			_effects_by_key.erase(key)

	for key: StringName in desired_effects:
		if _effects_by_key.has(key):
			continue
		var effect: PerkEffect = (desired_effects[key] as PerkEffect).duplicate(true) as PerkEffect
		var key_parts: PackedStringArray = String(key).split(":")
		if key_parts.size() >= 2:
			var slot_index: int = key_parts[1].to_int()
			if slot_index >= 0 and "slot_index" in effect:
				effect.set(&"slot_index", slot_index)
		effect.activate(_perk_context)
		_effects_by_key[key] = effect

	_active_effects.clear()
	for effect: PerkEffect in _effects_by_key.values():
		_active_effects.append(effect)


func _get_gadget_values(card: CardData, gadget: GadgetDef) -> Vector2:
	var modifiers: Array[StatModifier] = []
	for slot: int in range(1, card_slots.size()):
		if card_slots[slot] != null and card_slots[slot].card_id == card.card_id:
			var entry: SlotEntry = card.get_entry(slot)
			if entry != null:
				modifiers.append_array(entry.gadget_modifiers)
	var cooldown: float = StatModifier.apply_to_value(
		&"gadget_cooldown_multiplier", gadget.cooldown, modifiers
	)
	var radius: float = StatModifier.apply_to_value(&"gadget_radius_multiplier", gadget.radius, modifiers)
	return Vector2(cooldown, radius)


func _roll_wildcard_bonus(wildcard: WildcardData) -> StatModifier:
	var valid_options: Array[StatModifier] = []
	for modifier: StatModifier in wildcard.random_bonus_options:
		if modifier != null:
			valid_options.append(modifier)
	if valid_options.is_empty():
		return null
	return valid_options[wildcard_rng.randi_range(0, valid_options.size() - 1)]


func _apply_signature_effect(effect_id: StringName, tier: int, radius: float) -> bool:
	var enemies := _get_enemies_in_radius(radius)
	match effect_id:
		&"momentum_dash":
			var direction: Vector3 = -player.global_transform.basis.z
			player.velocity.x += direction.x * (7.0 + float(tier))
			player.velocity.z += direction.z * (7.0 + float(tier))
		&"objective_lock_field":
			for enemy: BaseEnemy in enemies:
				_apply_enemy_suppression(enemy, 0.35 + 0.1 * float(tier))
			EventBus.on_objective_tick.emit(player, null)
		&"disruption_pulse":
			for enemy: BaseEnemy in enemies:
				_apply_enemy_suppression(enemy, 0.45 + 0.1 * float(tier))
				_damage_enemy(enemy, 8.0, 0.6)
		&"stumble_inversion":
			for enemy: BaseEnemy in enemies:
				_damage_enemy(enemy, 35.0 + 5.0 * float(tier - 1), 1.5)
		&"tempo_pin":
			for enemy: BaseEnemy in enemies:
				_apply_enemy_suppression(enemy, 0.5 + 0.1 * float(tier))
		&"sympathetic_link":
			pass
		&"breach_ram":
			var direction: Vector3 = -player.global_transform.basis.z
			player.velocity.x += direction.x * (8.0 + 2.0 * float(tier))
			player.velocity.z += direction.z * (8.0 + 2.0 * float(tier))
			for enemy: BaseEnemy in enemies:
				_damage_enemy(enemy, 35.0, 1.5)
		&"armor_sunder":
			pass
		&"execution_reap":
			for enemy: BaseEnemy in enemies:
				if enemy.is_stumbling or enemy.is_broken():
					_damage_enemy(enemy, 100.0 + 25.0 * float(tier - 1), 1.0)
		&"rapid_regen":
			_restore_player_armor(12.0 + 4.0 * float(tier - 1))
			_restore_active_magazine_fraction(0.25)
		&"empress_supply_cache":
			_restore_player_armor(12.0 + 4.0 * float(tier - 1))
			_restore_active_magazine_fraction(0.25)
			_restore_active_reserve_ammo(0.2 + 0.05 * float(tier - 1))
		&"aegis_bastion":
			pass
		&"weapon_blessing":
			pass
		&"damage_inversion":
			pass
		&"opening_sight":
			_apply_temporary_modifier(
				_make_modifier({"crit_chance": 0.12 + 0.04 * float(tier - 1)}), 3.0 + float(tier)
			)
		&"phantom_slip":
			player_stats.notify_slide_or_vault()
			player.increase_tiredness(-12.0)
			_apply_temporary_modifier(
				_make_modifier({"dodge_chance": 0.12, "crit_chance": 0.08}), 2.0 + float(tier)
			)
		_:
			push_warning("Unsupported signature gadget effect: %s" % effect_id)
			return false
	return true


func _get_enemies_in_radius(radius: float) -> Array[BaseEnemy]:
	var result: Array[BaseEnemy] = []
	var seen: Dictionary = {}
	for enemy_variant: Variant in get_tree().get_nodes_in_group(&"normal_enemies"):
		var enemy := enemy_variant as BaseEnemy
		if enemy == null or enemy.is_dead or seen.has(enemy):
			continue
		if player.global_position.distance_to(enemy.global_position) > radius:
			continue
		seen[enemy] = true
		result.append(enemy)
	return result


func _apply_enemy_suppression(enemy: BaseEnemy, amount: float) -> void:
	if enemy.morale == null:
		return
	enemy.morale.shock = clampf(enemy.morale.shock + amount, 0.0, 1.0)
	enemy.morale.fear = clampf(enemy.morale.fear + amount * 0.5, 0.0, 1.0)


func _damage_enemy(
	enemy: BaseEnemy, damage: float, impact: float, armor_penetration: float = 0.0
) -> void:
	var health: HealthComponent = enemy.health_component
	if health == null or not health.is_alive:
		return
	var info := DamageInfo.new(damage, player, "perk")
	info.impact_multiplier = impact
	info.armor_penetration = armor_penetration
	info.impact_position = enemy.global_position + Vector3.UP
	info.impact_direction = (enemy.global_position - player.global_position).normalized()
	health.take_damage_with_info(info)


func _restore_player_armor(amount: float) -> void:
	if not is_instance_valid(player):
		return
	var health: HealthComponent = player.health_component
	if health == null or amount <= 0.0:
		return
	var previous: float = health.current_armor
	health.current_armor = minf(health.armor_value, previous + amount)
	if health.current_armor != previous:
		health.armor_changed.emit(health.current_armor, health.armor_value)


func _restore_active_magazine_fraction(fraction: float) -> void:
	if not is_instance_valid(player) or player.weapon_controller == null:
		return
	var weapon_data: WeaponData = player.weapon_controller.active_weapon_data
	var weapon: Weapon = player.weapon_controller.current_weapon
	if weapon_data == null or weapon == null:
		return
	var capacity: int = weapon.get_calculated_magazine_capacity()
	var amount: int = roundi(float(capacity) * clampf(fraction, 0.0, 1.0))
	weapon_data.ammo_in_magazine = mini(weapon_data.ammo_in_magazine + amount, capacity)
	player.weapon_controller.update_weapon_ui()


func _restore_active_reserve_ammo(fraction: float) -> void:
	if not is_instance_valid(player) or player.weapon_controller == null:
		return
	var weapon_data: WeaponData = player.weapon_controller.active_weapon_data
	var weapon: Weapon = player.weapon_controller.current_weapon
	if weapon_data == null or weapon == null:
		return
	var capacity: int = weapon.max_ammo
	var amount: int = roundi(float(capacity) * clampf(fraction, 0.0, 0.5))
	weapon_data.reserve_ammo = mini(weapon_data.reserve_ammo + amount, capacity)
	EventBus.weapon_ammo_changed.emit(
		weapon_data.ammo_in_magazine, weapon_data.reserve_ammo, 0.0
	)
	player.weapon_controller.update_weapon_ui()


func _apply_temporary_modifier(modifier: StatModifier, duration: float) -> void:
	_temporary_modifier_sequence += 1
	apply_temp_modifier(StringName("legacy_temp_%d" % _temporary_modifier_sequence), modifier, duration)


func _restore_focus(amount: float) -> void:
	var bullet_time: BulletTime = get_bullet_time()
	if bullet_time != null and has_gadget(&"bullet_time"):
		bullet_time.add_focus(amount)


func _has_basic_skill_in_tier(branch: SkillNodeData.Branch, tier: int) -> bool:
	for skill: SkillNodeData in skill_nodes:
		if skill != null and skill.branch == branch and skill.tier == tier:
			if get_skill_rank(skill.node_id) >= 1:
				return true
	return false


func _has_aced_tier(branch: SkillNodeData.Branch, tier: int) -> bool:
	var found := 0
	for skill: SkillNodeData in skill_nodes:
		if skill != null and skill.branch == branch and skill.tier == tier:
			found += 1 if get_skill_rank(skill.node_id) >= 2 else 0
	return found >= SKILLS_PER_TIER


func _get_spent_skill_points() -> int:
	var spent := 0
	for node_id: StringName in purchased_skill_ranks:
		var skill := get_skill_node(node_id)
		if skill == null:
			continue
		var rank := get_skill_rank(node_id)
		if rank >= 1:
			spent += skill.basic_point_cost
		if rank >= 2:
			spent += skill.ace_point_cost
	return spent


func _make_deck_roster() -> Array[PerkDeckData]:
	var decks: Array[PerkDeckData] = []
	var deck: PerkDeckData

	deck = _make_deck(&"DECK_00", "Momentum Runner", "Zero-Cooldown Dive Phase", &"momentum_dash")
	deck.tier_1_modifiers.append(
		_make_modifier({"swiftness": 8.0, "stamina_drain_multiplier": -0.1})
	)
	deck.tier_1_modifiers.append(
		_make_modifier({}, {}, [&"dive_no_cooldown", &"dive_tiredness_free"])
	)
	deck.tier_2_modifiers.append(_make_modifier({"stamina_drain_multiplier": -0.1}))
	deck.tier_2_modifiers.append(
		_make_modifier({}, {}, [&"dive_momentum_extended", &"carry_swiftness"])
	)
	deck.tier_3_modifiers.append(
		_make_modifier({}, {}, [&"movement_chain_crit", &"objective_progress_bonus"])
	)
	decks.append(deck)

	deck = _make_deck(
		&"DECK_01", "Disruption Emitter", "Aim & Morale Scramble", &"disruption_pulse"
	)
	deck.tier_1_modifiers.append(
		_make_modifier({}, {}, [&"disruption_unlocked", &"enemy_aim_scramble"])
	)
	deck.tier_2_modifiers.append(
		_make_modifier({}, {}, [&"disruption_extra_charge", &"disruption_recharge_on_stagger"])
	)
	deck.tier_3_modifiers.append(
		_make_modifier({}, {}, [&"disrupted_target_bonus_damage", &"broken_token_priority_reduced"])
	)
	decks.append(deck)

	deck = _make_deck(&"DECK_02", "Precision & Bullet Time", "Opening Sight", &"opening_sight")
	deck.tier_1_modifiers.append(
		_make_modifier({"crit_chance": 0.03}, {}, [&"crit_while_aiming", &"crit_while_bullet_time"])
	)
	deck.tier_2_modifiers.append(_make_modifier({"crit_multiplier": 0.25}, {}, [&"aim_steadiness"]))
	deck.tier_3_modifiers.append(
		_make_modifier({}, {}, [&"crit_extends_disruption", &"crit_refunds_focus"])
	)
	decks.append(deck)

	deck = _make_deck(&"DECK_03", "Regen Accelerator", "Rapid Regen Cycle", &"rapid_regen")
	deck.tier_1_modifiers.append(
		_make_modifier({"armor_regeneration_delay": -0.75, "armor_regeneration_rate": 1.0})
	)
	deck.tier_2_modifiers.append(
		_make_modifier({"armor_regeneration_rate": 1.5}, {}, [&"armor_pulse_on_stumble"])
	)
	deck.tier_3_modifiers.append(
		_make_modifier({}, {}, [&"armor_cycle_damage_buff", &"armor_cycle_stagger_resist"])
	)
	decks.append(deck)

	deck = _make_deck(&"DECK_04", "Mount & Hold Bastion", "Aegis Bastion", &"aegis_bastion")
	deck.tier_1_modifiers.append(
		_make_modifier({"max_armor": 20.0, "damage_mitigation": 0.05}, {}, [&"mounted_poise"])
	)
	deck.tier_2_modifiers.append(
		_make_modifier(
			{"recoil_stability": 0.9, "armor_regeneration_delay": -0.4}, {}, [&"anchored_poise"]
		)
	)
	deck.tier_3_modifiers.append(
		_make_modifier({}, {}, [&"hold_ground_counter_stagger", &"objective_protection"])
	)
	decks.append(deck)

	deck = _make_deck(
		&"DECK_05", "Objective Bastion", "Objective Lock Field", &"objective_lock_field"
	)
	deck.tier_1_modifiers.append(
		_make_modifier({"objective_interaction_speed": 0.15}, {}, [&"objective_lock_field"])
	)
	deck.tier_2_modifiers.append(
		_make_modifier({"damage_mitigation": 0.05}, {}, [&"objective_interact_armor"])
	)
	deck.tier_3_modifiers.append(
		_make_modifier({"objective_interaction_speed": 0.2}, {}, [&"objective_kill_focus_refund"])
	)
	decks.append(deck)

	deck = _make_deck(&"DECK_06", "Link & Follow-Up", "Sympathetic Link", &"sympathetic_link")
	deck.tier_1_modifiers.append(_make_modifier({}, {}, [&"sympathetic_link"]))
	deck.tier_2_modifiers.append(
		_make_modifier({"weapon_handling": 0.1}, {}, [&"link_shock_spread"])
	)
	deck.tier_3_modifiers.append(
		_make_modifier({}, {}, [&"linked_kill_chain_shock", &"linked_kill_focus_refund"])
	)
	decks.append(deck)

	deck = _make_deck(&"DECK_07", "Kinetic Breacher", "Breach Ram", &"breach_ram")
	deck.tier_1_modifiers.append(
		_make_modifier({"impact_multiplier": 0.2, "dive_speed": 1.1}, {}, [&"breach_ram"])
	)
	deck.tier_2_modifiers.append(
		_make_modifier({"dive_land_slide": 1.2}, {}, [&"dive_stagger_protection"])
	)
	deck.tier_3_modifiers.append(
		_make_modifier({}, {}, [&"breach_burst_damage", &"breach_area_stumble"])
	)
	decks.append(deck)

	deck = _make_deck(
		&"DECK_08", "Grit & Poise", "Damage / Resource Inversion", &"damage_inversion"
	)
	deck.tier_1_modifiers.append(
		_make_modifier(
			{"fall_damage_scale": 0.8, "stamina_drain_multiplier": -0.1}, {}, [&"stagger_poise"]
		)
	)
	deck.tier_2_modifiers.append(
		_make_modifier({}, {}, [&"heavy_hit_tiredness_recovery", &"stumble_to_poise"])
	)
	deck.tier_3_modifiers.append(
		_make_modifier({}, {}, [&"pressure_stagger_pulse", &"next_burst_crit"])
	)
	decks.append(deck)

	deck = _make_deck(&"DECK_09", "Flank & Swiftness Crit", "Phantom Slip", &"phantom_slip")
	deck.tier_1_modifiers.append(
		_make_modifier({"dodge_chance": 0.10}, {}, [&"crit_swiftness_enabled", &"phantom_slip"])
	)
	deck.tier_2_modifiers.append(
		_make_modifier({"spread_multiplier": 0.9}, {}, [&"flank_awareness_break"])
	)
	deck.tier_3_modifiers.append(
		_make_modifier({"damage_modifier": 0.1}, {}, [&"moving_crit_cooldown"])
	)
	decks.append(deck)

	deck = _make_deck(
		&"DECK_10", "Ragdoll / Stumble Driver", "Physics Stumble Inversion", &"stumble_inversion"
	)
	deck.tier_1_modifiers.append(
		_make_modifier({"impact_multiplier": 0.25}, {}, [&"stumble_intensity_bonus"])
	)
	deck.tier_2_modifiers.append(
		_make_modifier(
			{}, {}, [&"lower_fall_threshold", &"shorter_stumble_immunity", &"ragdoll_impulse_bonus"]
		)
	)
	deck.tier_3_modifiers.append(
		_make_modifier({}, {}, [&"stumble_morale_fear", &"ragdoll_collision_damage"])
	)
	decks.append(deck)

	deck = _make_deck(&"DECK_11", "Armor Breaker", "Armor Sunder", &"armor_sunder")
	deck.tier_1_modifiers.append(
		_make_modifier({"armor_penetration_bonus": 0.15}, {}, [&"armor_sunder"])
	)
	deck.tier_2_modifiers.append(
		_make_modifier({"armor_penetration_bonus": 0.15}, {}, [&"burst_armor_shred"])
	)
	deck.tier_3_modifiers.append(
		_make_modifier({}, {}, [&"armor_break_knockdown", &"armor_break_defense"])
	)
	decks.append(deck)

	deck = _make_deck(&"DECK_12", "Tempo & Token Suppressor", "Token & Tempo Pin", &"tempo_pin")
	deck.tier_1_modifiers.append(
		_make_modifier(
			{"bullet_time_drain_multiplier": -0.1},
			{},
			[&"token_priority_reduced", &"tempo_suppression"]
		)
	)
	deck.tier_2_modifiers.append(
		_make_modifier({"bullet_time_regen_multiplier": 0.15}, {}, [&"stagger_focus_refund"])
	)
	deck.tier_3_modifiers.append(
		_make_modifier({}, {}, [&"bullet_time_exit_slow", &"broken_spread_penalty"])
	)
	decks.append(deck)

	deck = _make_deck(&"DECK_13", "Execution Reaver", "Execution Reap", &"execution_reap")
	deck.tier_1_modifiers.append(
		_make_modifier(
			{"damage_modifier": 0.08}, {}, [&"impaired_target_damage", &"execution_resource_refund"]
		)
	)
	deck.tier_2_modifiers.append(
		_make_modifier({}, {}, [&"execution_focus_armor_refund", &"execution_morale_fear"])
	)
	deck.tier_3_modifiers.append(
		_make_modifier(
			{"damage_modifier": 0.1}, {}, [&"execution_chain_damage", &"execution_chain_sustain"]
		)
	)
	decks.append(deck)

	return decks


func _cards_from_legacy_decks(decks: Array[PerkDeckData]) -> Array[CardData]:
	var result: Array[CardData] = []
	var major_arcana: Dictionary = {
		&"DECK_00": ["The Fool", "0 - The Fool"],
		&"DECK_01": ["The Magician", "I - The Magician"],
		&"DECK_02": ["The High Priestess", "II - The High Priestess"],
		&"DECK_03": ["The Empress", "III - The Empress"],
		&"DECK_04": ["The Emperor", "IV - The Emperor"],
		&"DECK_05": ["The Hierophant", "V - The Hierophant"],
		&"DECK_06": ["The Lovers", "VI - The Lovers"],
		&"DECK_07": ["The Chariot", "VII - The Chariot"],
		&"DECK_08": ["Strength", "VIII - Strength"],
		&"DECK_09": ["The Hermit", "IX - The Hermit"],
		&"DECK_10": ["Wheel of Fortune", "X - Wheel of Fortune"],
		&"DECK_11": ["Justice", "XI - Justice"],
		&"DECK_12": ["The Hanged Man", "XII - The Hanged Man"],
		&"DECK_13": ["Death", "XIII - Death"],
	}
	for deck: PerkDeckData in decks:
		if deck == null:
			continue
		var card := CardData.new()
		card.card_id = deck.deck_id
		if major_arcana.has(deck.deck_id):
			var arcana: Array = major_arcana[deck.deck_id]
			card.display_name = String(arcana[0])
			card.arcana_tag = String(arcana[1])
		else:
			card.display_name = deck.display_name
			card.arcana_tag = deck.archetype_tag
		card.role_summary = deck.role_summary
		for slot: int in range(3):
			var entry := SlotEntry.new()
			entry.role = slot as SlotEntry.Role
			entry.summary = deck.get_tier_summary(slot + 1)
			entry.modifiers.assign(deck.get_modifiers_for_tier(slot + 1))
			card.slot_entries.append(entry)
		var identity: SlotEntry = card.get_entry(0)
		identity.gadget = GadgetDef.new()
		identity.gadget.gadget_name = deck.signature_gadget_name
		identity.gadget.effect_id = deck.signature_effect
		identity.gadget.cooldown = deck.gadget_cooldown
		identity.gadget.radius = deck.gadget_radius
		identity.gadget.scene = deck.role_gadget_scene
		var support: SlotEntry = card.get_entry(1)
		support.gadget_modifiers.append(
			_make_modifier(
				{}, {&"gadget_cooldown_multiplier": 0.85, &"gadget_radius_multiplier": 1.25}
			)
		)
		var payoff: SlotEntry = card.get_entry(2)
		payoff.gadget_modifiers.append(
			_make_modifier(
				{}, {&"gadget_cooldown_multiplier": 0.8235294, &"gadget_radius_multiplier": 1.2}
			)
		)
		card.pair_bonus = null
		var deck_effect: PerkEffect = _make_deck_effect(deck.deck_id)
		if deck_effect != null:
			for slot: int in range(3):
				card.get_entry(slot).effect = deck_effect
		result.append(card)
	return result


func _make_deck_effect(deck_id: StringName) -> PerkEffect:
	var effect: PerkEffect
	match deck_id:
		&"DECK_03":
			effect = RegenAcceleratorEffect.new()
		&"DECK_09":
			effect = PhantomSlipEffect.new()
		&"DECK_13":
			effect = ExecutionReaverEffect.new()
		_:
			effect = LEGACY_DECK_EFFECT_SCRIPT.new() as PerkEffect
			effect.set(&"deck_id", deck_id)
	effect.effect_id = deck_id
	effect.internal_cooldown = 0.5
	match deck_id:
		&"DECK_01":
			effect.effect_traits = {&"is_manual_cycle": 1.0, &"handling": 0.5}
		&"DECK_02":
			effect.effect_traits = {&"shot_weight": 0.7, &"penetration": 0.6}
		&"DECK_03":
			effect.effect_traits = {&"magazine": 0.7}
		&"DECK_04":
			effect.effect_traits = {&"handling": 0.8}
		&"DECK_05":
			effect.effect_traits = {&"cadence": 0.5}
		&"DECK_06":
			effect.effect_traits = {&"shot_weight": 0.6}
		&"DECK_07":
			effect.effect_traits = {&"handling": 0.4, &"cadence": 0.3}
		&"DECK_08":
			effect.effect_traits = {&"handling": 0.7}
		&"DECK_09":
			effect.effect_traits = {&"cadence": 0.2, &"shot_weight": 0.3}
		&"DECK_10":
			effect.effect_traits = {&"shot_weight": 0.5}
		&"DECK_11":
			effect.effect_traits = {&"penetration": 0.7}
		&"DECK_12":
			effect.effect_traits = {&"cadence": 0.4}
	return effect


func _make_demo_wildcards() -> Array[WildcardData]:
	var result: Array[WildcardData] = []
	var wildcard := WildcardData.new()
	wildcard.wildcard_id = &"wildcard_overclock"
	wildcard.display_name = "Overclock"
	wildcard.summary = "Deal more damage and gain a random boost, but take more damage."
	wildcard.bonus_modifiers.append(_make_modifier({"damage_modifier": 0.1}))
	wildcard.random_bonus_options.append(_make_modifier({"movement_speed": 0.05}))
	wildcard.random_bonus_options.append(_make_modifier({"crit_chance": 0.03}))
	wildcard.random_bonus_options.append(_make_modifier({"reload_speed": 0.05}))
	wildcard.penalty_modifiers.append(_make_modifier({"damage_reduction": -0.05}))
	result.append(wildcard)

	wildcard = WildcardData.new()
	wildcard.wildcard_id = &"wildcard_fortified"
	wildcard.display_name = "Fortified"
	wildcard.summary = "Gain armor and a random boost at the cost of movement speed."
	wildcard.bonus_modifiers.append(_make_modifier({"max_armor": 20.0}))
	wildcard.random_bonus_options.append(_make_modifier({"damage_reduction": 0.03}))
	wildcard.random_bonus_options.append(_make_modifier({"armor_regeneration_rate": 1.0}))
	wildcard.penalty_modifiers.append(_make_modifier({"movement_speed": -0.08}))
	result.append(wildcard)

	wildcard = WildcardData.new()
	wildcard.wildcard_id = &"wildcard_focus"
	wildcard.display_name = "Focused"
	wildcard.summary = "Improve critical chance and gain a random boost, but reduce armor recovery."
	wildcard.bonus_modifiers.append(_make_modifier({"crit_chance": 0.05}))
	wildcard.random_bonus_options.append(_make_modifier({"damage_modifier": 0.05}))
	wildcard.random_bonus_options.append(_make_modifier({"recoil_stability": 0.05}))
	wildcard.penalty_modifiers.append(_make_modifier({"armor_regeneration_rate": -1.0}))
	result.append(wildcard)
	return result


func _make_demo_skills() -> Array[SkillNodeData]:
	var result: Array[SkillNodeData] = []
	var titles: Array = [
		[
			["Recoil Discipline", "Quick Cycling"],
			["Weapon Handling", "Reload Rhythm"],
			["Measured Trigger", "Handling Mastery"],
			["Melee Edge", "Precision Strike"],
		],
		[
			["Kinetic Conditioning", "Swiftness Training"],
			["Evasive Footwork", "Efficient Sprint"],
			["Fluid Handling", "Concentrated Aim"],
			["Quickdraw Specialist", "Mobile Overdrive"],
		],
		[
			["Reinforced Plating", "Armor Recovery"],
			["Concussive Impact", "Rapid Regeneration"],
			["Heavy Weapon Discipline", "Objective Guard"],
			["Unyielding", "Last Stand"],
		],
		[
			["Objective Specialist", "Tactical Economy"],
			["Suppression Recovery", "Field Repair"],
			["Combat Logistics", "Fast Interaction"],
			["Mission Control", "Team Sustain"],
		],
	]
	var descriptions: Array = [
		[
			"Improves weapon handling and recoil.",
			"Improves stamina efficiency and loadout swiftness.",
			"Improves armor sustain and impact response.",
			"Improves objective utility and combat recovery.",
		],
		[
			"Gain an additional stat bonus when this node is Aced.",
			"Gain an additional stat bonus when this node is Aced.",
			"Gain an additional stat bonus when this node is Aced.",
			"Gain an additional stat bonus when this node is Aced.",
		],
		[
			"Builds on lower-tier weapon and melee tuning.",
			"Builds on lower-tier mobility and handling.",
			"Builds on lower-tier armor and stagger tuning.",
			"Builds on lower-tier fieldcraft utility.",
		],
		[
			"Tier 4 Swords specialization node.",
			"Tier 4 Wands specialization node.",
			"Tier 4 Pentacles specialization node.",
			"Tier 4 specialization node.",
		],
	]
	for branch: int in range(4):
		for tier: int in range(4):
			for choice: int in range(SKILLS_PER_TIER):
				var node_id := StringName("skill_%d_%d_%d" % [branch, tier + 1, choice + 1])
				var skill := SkillNodeData.new()
				skill.node_id = node_id
				skill.display_name = titles[branch][tier][choice]
				skill.branch = branch as SkillNodeData.Branch
				skill.tier = tier + 1
				skill.basic_point_cost = 1
				skill.ace_point_cost = 2
				skill.description = descriptions[min(tier, descriptions.size() - 1)][branch]
				skill.basic_stat_modifiers = [_skill_modifier(branch, tier + 1, choice, false)]
				skill.ace_stat_modifiers = [_skill_modifier(branch, tier + 1, choice, true)]
				result.append(skill)
	return result


func _skill_modifier(branch: int, tier: int, choice: int, ace: bool) -> StatModifier:
	var modifier := StatModifier.new()
	var scale: float = 1.5 if ace else 1.0
	match branch:
		SkillNodeData.Branch.SWORDS:
			match tier:
				1:
					if choice == 0:
						modifier.multipliers[&"recoil_stability"] = 0.95 if not ace else 0.85
					else:
						modifier.flat_modifiers[&"reload_speed"] = 0.05 * scale
				2:
					if choice == 0:
						modifier.flat_modifiers[&"weapon_handling"] = 0.08 * scale
					else:
						modifier.multipliers[&"spread_multiplier"] = 0.95 if not ace else 0.85
				3:
					modifier.multipliers[&"recoil_multiplier"] = 0.95 if not ace else 0.85
					if choice == 1:
						modifier.flat_modifiers[&"melee_damage_modifier"] = 0.08 * scale
				4:
					modifier.flat_modifiers[&"melee_speed"] = 0.05 * scale
					modifier.flat_modifiers[&"melee_reach"] = 0.05 * scale
		SkillNodeData.Branch.WANDS:
			match tier:
				1:
					if choice == 0:
						modifier.multipliers[&"stamina_drain_multiplier"] = 0.9 if not ace else 0.75
					else:
						modifier.flat_modifiers[&"swiftness"] = 6.0 * scale
				2:
					if choice == 0:
						modifier.flat_modifiers[&"dodge_chance"] = 0.04 * scale
					else:
						modifier.multipliers[&"reload_speed"] = 0.95 if not ace else 0.85
				3:
					if choice == 0:
						modifier.flat_modifiers[&"weapon_handling"] = 0.1 * scale
					else:
						modifier.multipliers[&"spread_multiplier"] = 0.9 if not ace else 0.75
						modifier.multipliers[&"recoil_stability"] = 0.95 if not ace else 0.85
				4:
					if choice == 0:
						modifier.flat_modifiers[&"dodge_chance"] = 0.05 * scale
					else:
						modifier.flat_modifiers[&"crit_chance"] = 0.03 * scale
					modifier.flat_modifiers[&"movement_speed"] = 0.05 * scale
		SkillNodeData.Branch.PENTACLES:
			match tier:
				1:
					if choice == 0:
						modifier.flat_modifiers[&"max_armor"] = 10.0 * scale
					else:
						modifier.flat_modifiers[&"armor_regeneration_delay"] = -0.25 * scale
				2:
					if choice == 0:
						modifier.flat_modifiers[&"impact_multiplier"] = 0.15 * scale
					else:
						modifier.flat_modifiers[&"armor_regeneration_rate"] = 1.0 * scale
				3:
					if choice == 0:
						modifier.multipliers[&"recoil_stability"] = 0.9 if not ace else 0.75
					else:
						modifier.flat_modifiers[&"objective_interaction_speed"] = 0.1 * scale
				4:
					if choice == 0:
						modifier.flat_modifiers[&"damage_mitigation"] = 0.03 * scale
					else:
						modifier.multipliers[&"fall_damage_scale"] = 0.9 if not ace else 0.75
		SkillNodeData.Branch.CUPS:
			match tier:
				1:
					if choice == 0:
						modifier.flat_modifiers[&"objective_interaction_speed"] = 0.15 * scale
					else:
						modifier.multipliers[&"ammo_pickup_multiplier"] = 1.1 if not ace else 1.25
				2:
					if choice == 0:
						modifier.flat_modifiers[&"armor_regeneration_rate"] = 0.5 * scale
					else:
						modifier.flat_modifiers[&"armor_regeneration_delay"] = -0.25 * scale
				3:
					if choice == 0:
						modifier.flat_modifiers[&"bullet_time_regen_multiplier"] = 0.1 * scale
					else:
						modifier.flat_modifiers[&"objective_interaction_speed"] = 0.1 * scale
				4:
					if choice == 0:
						modifier.flat_modifiers[&"objective_interaction_speed"] = 0.1 * scale
					else:
						modifier.flat_modifiers[&"armor_regeneration_rate"] = 0.5 * scale
	return modifier


func _make_deck(
	deck_id: StringName, title: String, signature: String, effect: StringName
) -> PerkDeckData:
	var deck := PerkDeckData.new()
	deck.deck_id = deck_id
	deck.display_name = title
	deck.archetype_tag = String(deck_id)
	deck.signature_gadget_name = signature
	deck.signature_effect = effect
	deck.role_summary = title
	deck.tier_1_summary = "Signature rule-breaker and core hook."
	deck.tier_2_summary = "Support upgrade or cross-pick escalation."
	deck.tier_3_summary = "Payoff and capstone interaction."
	deck.gadget_cooldown = 20.0
	deck.gadget_radius = 6.0
	return deck


func _make_modifier(
	flat: Dictionary = {}, multipliers: Dictionary = {}, flags: Array[StringName] = []
) -> StatModifier:
	var modifier := StatModifier.new()
	for stat_name: Variant in flat:
		modifier.flat_modifiers[StringName(stat_name)] = float(flat[stat_name])
	for stat_name: Variant in multipliers:
		modifier.multipliers[StringName(stat_name)] = float(multipliers[stat_name])
	modifier.rule_flags.append_array(flags)
	return modifier
