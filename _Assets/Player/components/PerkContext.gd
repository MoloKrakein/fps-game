class_name PerkContext extends RefCounted

var player: PlayerController
var player_stats: PlayerStats
var resolver: PlayerBuildResolver


func _init(
	active_player: PlayerController,
	active_stats: PlayerStats,
	active_resolver: PlayerBuildResolver
) -> void:
	player = active_player
	player_stats = active_stats
	resolver = active_resolver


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


func get_active_weapon() -> Weapon:
	if not is_instance_valid(player) or player.weapon_controller == null:
		return null
	return player.weapon_controller.current_weapon


func get_weapon_fit(traits: Dictionary[StringName, float]) -> float:
	return WeaponTraits.fit(traits, get_active_weapon())
