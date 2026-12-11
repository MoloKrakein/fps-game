class_name PerkContext extends RefCounted
## Services for card effects. Effects talk to the game through this object, not through the resolver.

## Duration used for modifiers that stay until removed with remove_modifier().
const UNTIL_REMOVED: float = 86400.0

var player: PlayerController
var player_stats: PlayerStats
var resolver: PlayerBuildResolver

# State that has to be shared between the slot effects of one card (for example Devotion stacks).
var _card_states: Dictionary[StringName, Dictionary] = {}


func _init(
	active_player: PlayerController,
	active_stats: PlayerStats,
	active_resolver: PlayerBuildResolver
) -> void:
	player = active_player
	player_stats = active_stats
	resolver = active_resolver


#region Shared card state
## A dictionary shared by every effect of the same card, whatever slot it is in.
## Use it instead of node metadata or fields on the resolver.
func card_state(card_id: StringName) -> Dictionary:
	if not _card_states.has(card_id):
		_card_states[card_id] = {}
	return _card_states[card_id]


func clear_card_state(card_id: StringName) -> void:
	_card_states.erase(card_id)
#endregion


#region Player and weapon access
func is_player(node: Node) -> bool:
	return node != null and node == player


func weapon_controller() -> WeaponController:
	if not is_instance_valid(player):
		return null
	return player.weapon_controller


func weapon_mount() -> WeaponMount:
	if not is_instance_valid(player):
		return null
	return player.get_node_or_null("Component/WeaponMount") as WeaponMount


func get_active_weapon() -> Weapon:
	var controller: WeaponController = weapon_controller()
	return controller.current_weapon if controller != null else null


func get_weapon_fit(traits: Dictionary[StringName, float]) -> float:
	return WeaponTraits.fit(traits, get_active_weapon())
#endregion


#region Actions
func restore_focus(amount: float) -> void:
	resolver._restore_focus(amount)


func restore_armor(amount: float) -> void:
	resolver._restore_player_armor(amount)


func suppress_enemy(enemy: BaseEnemy, amount: float) -> void:
	resolver._apply_enemy_suppression(enemy, amount)


func damage_enemy(
	enemy: BaseEnemy, damage: float, impact: float, armor_penetration: float = 0.0
) -> void:
	resolver._damage_enemy(enemy, damage, impact, armor_penetration)


func enemies_in_radius(radius: float) -> Array[BaseEnemy]:
	return resolver._get_enemies_in_radius(radius)


func apply_temp_modifier(
	source_id: StringName, modifier: StatModifier, duration: float, max_stacks: int = 1
) -> void:
	resolver.apply_temp_modifier(source_id, modifier, duration, max_stacks)


## A modifier that stays until remove_modifier() is called with the same source id.
func apply_persistent_modifier(source_id: StringName, modifier: StatModifier) -> void:
	resolver.apply_temp_modifier(source_id, modifier, UNTIL_REMOVED, 1)


func remove_modifier(source_id: StringName) -> void:
	resolver.remove_temp_modifier(source_id)
#endregion
