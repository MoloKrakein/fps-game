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

@export_group("Animation")
## Clip played from the knife model's own AnimationPlayer. Empty = auto-detect
## (a clip named like Swing / Attack / Melee / Bash, otherwise the first clip).
@export var swing_animation: StringName = &""
## 1.0 = the speed the clip was authored at. Player melee speed stats scale it further.
@export_range(0.1, 4.0, 0.05) var swing_speed: float = 1.0
## Only used when the clip has no melee_hit() method key: where the hit lands,
## as a fraction of the clip length.
@export_range(0.0, 1.0, 0.01) var hit_frame_ratio: float = 0.5
## Extra lockout after the swing and the gun's return, before the next melee.
@export var cooldown: float = 0.25
## Gameplay-only swing length, used when the knife model has no clip at all.
@export var fallback_swing_time: float = 0.35

@export_group("Gun While Swinging")
## Hide the gun while the knife clip plays and bring it back afterwards.
@export var hide_gun_during_swing: bool = true
## Seconds into the clip before the gun is hidden (cover it with the clip's lead-in).
@export var gun_hide_delay: float = 0.0
## Play the gun's own Equip animation when it comes back.
@export var play_gun_equip_on_return: bool = true

@export_group("Cost & Rules")
@export var tiredness_cost: float = 8.0
@export var allow_while_sprinting: bool = true
@export var allow_while_airborne: bool = true
@export var allow_while_crouched: bool = true
@export var cancel_reload: bool = true
@export var cancel_ads: bool = true

@export_group("Viewmodel")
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


## Multiplier on every duration. Smaller = faster. Driven by melee_speed / weapon_handling.
func get_time_multiplier() -> float:
	var speed: float = 1.0
	if stats_component != null:
		speed *= stats_component.get_stat("melee_speed", 1.0)
		speed *= stats_component.get_stat("weapon_handling", 1.0)
	var multiplier: float = 1.0 / maxf(speed, 0.1)
	return maxf(_apply_stat_modifiers(&"melee_time_multiplier", multiplier), 0.05)


func get_phase_time(base_seconds: float) -> float:
	return maxf(base_seconds, 0.0) * get_time_multiplier()


## Playback speed of the swing clip: the profile's swing_speed, faster with melee stats.
func get_swing_speed() -> float:
	return maxf(swing_speed, 0.05) / get_time_multiplier()


func get_hit_mask() -> int:
	return hit_mask_override if hit_mask_override > 0 else DEFAULT_HIT_MASK


func _apply_stat_modifiers(stat_name: StringName, base_value: float) -> float:
	return StatModifier.apply_to_value(stat_name, base_value, stat_modifiers)