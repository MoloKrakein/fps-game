class_name MeleeProfile extends Resource

const DEFAULT_HIT_MASK: int = 13 # World, wall, and interactable/enemy layers.

@export_category("Melee Stats")
@export var melee_name: String = "Knife"
@export var damage: float = 35.0
@export_range(0, 100) var headshot_multiplier: float = 2.0
@export_range(0.0, 1.0, 0.01) var armor_penetration: float = 0.3
@export var crit_rate: float = 0.0
@export var crit_damage: float = 0.0
@export_range(0.0, 5.0, 0.05) var impact_multiplier: float = 1.0
@export var bypass_armor_gating: bool = false
@export_range(0.0, 100.0, 0.1) var loadout_weight: float = 0.0
@export var stat_modifiers: Array[StatModifier] = []

@export_group("Hit Detection")
@export var reach: float = 1.6
@export var hit_radius: float = 0.35
@export_range(1, 16, 1) var max_targets: int = 3
@export var aim_ray_priority: bool = true
@export_flags_3d_physics var hit_mask_override: int = 0

@export_group("Timing")
@export var holster_time: float = 0.12
@export var windup_time: float = 0.15
@export var strike_time: float = 0.08
@export var recovery_time: float = 0.15
@export var return_time: float = 0.20
@export_range(0.0, 1.0, 0.05) var hit_frame_ratio: float = 0.0
@export var cooldown: float = 0.25

@export_group("Cost & Rules")
@export var tiredness_cost: float = 8.0
@export var allow_while_sprinting: bool = true
@export var allow_while_airborne: bool = true
@export var allow_while_crouched: bool = true
@export var cancel_reload: bool = true
@export var cancel_ads: bool = true

@export_group("Viewmodel Poses")
@export var gun_lowered_position: Vector3 = Vector3(0.25, -0.6, 0.1)
@export var gun_lowered_rotation: Vector3 = Vector3(-0.6, 0.0, 0.4)
@export var knife_hidden_position: Vector3 = Vector3(0.3, -0.5, -0.2)
@export var knife_hidden_rotation: Vector3 = Vector3(0.5, 0.0, 0.0)
@export var knife_windup_position: Vector3 = Vector3(0.25, -0.15, -0.25)
@export var knife_windup_rotation: Vector3 = Vector3(0.3, 0.4, -0.5)
@export var knife_strike_position: Vector3 = Vector3(-0.05, -0.1, -0.55)
@export var knife_strike_rotation: Vector3 = Vector3(-0.2, -0.5, 0.3)
@export var knife_scale: Vector3 = Vector3.ONE

@export_group("Camera Feedback")
@export var cam_kick_pitch: float = 0.6
@export var cam_kick_yaw: float = 0.3
@export var cam_kick_roll: float = 0.8
@export var fov_punch: float = -1.5

@export_group("Model & Sound")
@export var knife_model: PackedScene
@export var sound_profile: MeleeSoundProfile

var stats_component: PlayerStats


func get_calculated_damage() -> float:
	var value: float = damage
	if stats_component != null:
		value *= stats_component.get_stat("damage_modifier", 1.0)
		value *= stats_component.get_stat("melee_damage_modifier", 1.0)
	return maxf(_apply_stat_modifiers(&"damage", value), 0.0)


func get_calculated_reach() -> float:
	var value: float = reach
	if stats_component != null:
		value *= stats_component.get_stat("melee_reach", 1.0)
	return maxf(_apply_stat_modifiers(&"reach", value), 0.1)


func get_calculated_crit_chance() -> float:
	var chance: float = stats_component.get_stat("crit_chance", 0.05) if stats_component else 0.0
	chance += crit_rate
	return clampf(_apply_stat_modifiers(&"crit_chance", chance), 0.0, 0.45)


func get_calculated_crit_multiplier() -> float:
	var multiplier: float = stats_component.get_stat("crit_multiplier", 2.0) if stats_component else 2.0
	multiplier += crit_damage
	return maxf(_apply_stat_modifiers(&"crit_multiplier", multiplier), 1.0)


func get_calculated_impact_multiplier() -> float:
	var multiplier: float = impact_multiplier
	if stats_component != null:
		multiplier *= stats_component.get_stat("impact_multiplier", 1.0)
	return maxf(_apply_stat_modifiers(&"impact_multiplier", multiplier), 0.0)


func get_calculated_armor_penetration() -> float:
	var bonus: float = (
		stats_component.get_stat("armor_penetration_bonus", 0.0) if stats_component else 0.0
	)
	return clampf(armor_penetration + bonus, 0.0, 1.0)


func get_time_multiplier() -> float:
	var speed: float = 1.0
	if stats_component != null:
		speed *= stats_component.get_stat("melee_speed", 1.0)
		speed *= stats_component.get_stat("weapon_handling", 1.0)
	var multiplier: float = 1.0 / maxf(speed, 0.1)
	return maxf(_apply_stat_modifiers(&"melee_time_multiplier", multiplier), 0.05)


func get_phase_time(base_seconds: float) -> float:
	return maxf(base_seconds, 0.0) * get_time_multiplier()


func get_total_duration() -> float:
	return get_phase_time(
		holster_time + windup_time + strike_time + recovery_time + return_time + cooldown
	)


func get_hit_mask() -> int:
	return hit_mask_override if hit_mask_override > 0 else DEFAULT_HIT_MASK


func _apply_stat_modifiers(stat_name: StringName, base_value: float) -> float:
	return StatModifier.apply_to_value(stat_name, base_value, stat_modifiers)
