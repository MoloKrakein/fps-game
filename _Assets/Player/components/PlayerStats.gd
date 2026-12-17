class_name PlayerStats extends Node

signal stats_changed(stats: Dictionary)

const STAT_CAPS: Dictionary = {
	&"dodge_chance": Vector2(0.0, 0.55),
	&"crit_chance": Vector2(0.0, 0.45),
}

const BASE_STATS: Dictionary = {
	"max_health": 100.0,
	"max_armor": 50.0,
	"armor_regeneration_rate": 5.0,
	"armor_regeneration_delay": 3.0,
	"damage_mitigation": 0.0,
	"damage_reduction": 0.0,
	"flat_armor_reduction": 0.0,
	"evasion_chance": 0.0,
	"damage_modifier": 1.0,
	"recoil_stability": 1.0,
	"recoil_multiplier": 1.0,
	"reload_speed": 1.0,
	"movement_speed": 1.0,
	"stamina_pool": 100.0,
	"stamina_drain_multiplier": 1.0,
	"stamina_recovery_multiplier": 1.0,
	"dodge_base": 0.0,
	"crit_chance": 0.05,
	"crit_multiplier": 2.0,
	"impact_multiplier": 1.0,
	"weapon_handling": 1.0,
	"spread_multiplier": 1.0,
	"armor_penetration_bonus": 0.0,
	"melee_damage_modifier": 1.0,
	"melee_speed": 1.0,
	"melee_reach": 1.0,
	"melee_damage": 1.0,
	"melee_charge_time": 1.0,
	"melee_knockdown": 0.0,
	"fall_damage_scale": 1.0,
	"objective_interaction_speed": 1.0,
	"ammo_pickup_multiplier": 1.0,
	"dive_speed": 1.0,
	"dive_cooldown": 1.0,
	"dive_land_slide": 1.0,
	"dive_fall_damage": 1.0,
	"bullet_time_drain_multiplier": 1.0,
	"bullet_time_regen_multiplier": 1.0,
}

@export_category("Base Stats")
@export var base_health: float = 100.0
@export var base_armor: float = 50.0
@export var base_armor_regeneration_delay: float = 3.0
@export var base_armor_regeneration_rate: float = 5.0
@export var armor_rig: ArmorRigResource

var stats: Dictionary = {}
var active_flags: Dictionary = {}
var equipped_weapons: Array[WeaponData] = []
var _melee_loadout_weight: float = 0.0

var _build_perk_modifiers: Array[StatModifier] = []
var _build_skill_modifiers: Array[StatModifier] = []
var _manual_stat_overrides: Dictionary = {}
var _manual_flags: Dictionary = {}
var _is_sprinting: bool = false
var _is_sliding: bool = false
var _is_vaulting: bool = false
var _is_aiming: bool = false
var _is_mounted: bool = false
var _is_in_bullet_time: bool = false
func _ready() -> void:
	recalculate_stats()


func get_stat(stat_name: String, default_value: float = 1.0) -> float:
	return float(stats.get(stat_name, default_value))


func get_base_stat_value(stat_name: String) -> float:
	var base_swiftness: float = clampf(100.0 - _get_loadout_weight(), 0.0, 100.0)
	match stat_name:
		"max_health":
			return base_health
		"max_armor":
			return armor_rig.armor_value if armor_rig else base_armor
		"armor_regeneration_delay":
			return base_armor_regeneration_delay
		"armor_regeneration_rate":
			return base_armor_regeneration_rate
		"loadout_weight":
			return _get_loadout_weight()
		"armor_weight":
			return armor_rig.loadout_weight if armor_rig else 0.0
		"swiftness":
			return base_swiftness
		"movement_speed":
			return lerpf(0.85, 1.20, base_swiftness / 100.0)
		"stamina_drain_multiplier":
			return maxf(0.1, 1.0 - base_swiftness * 0.004)
		"stamina_recovery_multiplier":
			return 1.0 + base_swiftness * 0.004
		"dodge_chance":
			return 0.0
	return float(BASE_STATS.get(stat_name, 0.0))


func set_stats(stat_name: String, value: float) -> void:
	_manual_stat_overrides[stat_name] = value
	recalculate_stats()


func has_flag(flag_name: String) -> bool:
	return bool(active_flags.get(flag_name, false))


func set_flag(flag_name: String, value: bool) -> void:
	_manual_flags[flag_name] = value
	recalculate_stats()


func set_build_modifiers(
	perk_modifiers: Array[StatModifier], skill_modifiers: Array[StatModifier]
) -> void:
	_build_perk_modifiers.assign(perk_modifiers)
	_build_skill_modifiers.assign(skill_modifiers)
	recalculate_stats()


func set_armor_rig(rig: ArmorRigResource) -> void:
	armor_rig = rig
	recalculate_stats()


func set_loadout_weapons(weapon_data_list: Array[WeaponData]) -> void:
	equipped_weapons = weapon_data_list.duplicate()
	recalculate_stats()


func set_melee_loadout_weight(weight: float) -> void:
	_melee_loadout_weight = maxf(weight, 0.0)
	recalculate_stats()


func set_action_state(sprinting: bool, sliding: bool, vaulting: bool = false) -> void:
	if _is_sprinting == sprinting and _is_sliding == sliding and _is_vaulting == vaulting:
		return
	_is_sprinting = sprinting
	_is_sliding = sliding
	_is_vaulting = vaulting
	recalculate_stats()


func set_combat_state(aiming: bool, mounted: bool, in_bullet_time: bool) -> void:
	if _is_aiming == aiming and _is_mounted == mounted and _is_in_bullet_time == in_bullet_time:
		return
	_is_aiming = aiming
	_is_mounted = mounted
	_is_in_bullet_time = in_bullet_time
	recalculate_stats()


func notify_slide_or_vault() -> void:
	pass


func modify_damage(base_damage: float) -> float:
	return base_damage * get_stat("damage_modifier", 1.0)


func modify_recoil(base_recoil: float) -> float:
	return base_recoil * get_stat("recoil_stability", 1.0)


func recalculate_stats() -> void:
	var flat: Dictionary = {}
	var multipliers: Dictionary = {}
	var flags: Dictionary = {}
	var base_values: Dictionary = BASE_STATS.duplicate()
	base_values["max_health"] = base_health
	base_values["max_armor"] = armor_rig.armor_value if armor_rig else base_armor
	base_values["armor_regeneration_delay"] = base_armor_regeneration_delay
	base_values["armor_regeneration_rate"] = base_armor_regeneration_rate

	if armor_rig:
		_collect_modifiers(armor_rig.stat_modifiers, flat, multipliers, flags)

	_collect_modifiers(_build_perk_modifiers, flat, multipliers, flags)
	_collect_modifiers(_build_skill_modifiers, flat, multipliers, flags)
	flags.merge(_manual_flags, true)

	var resolved: Dictionary = {}
	for stat_name: String in base_values:
		var base_value: float = float(base_values[stat_name])
		resolved[stat_name] = (
			(base_value + float(flat.get(stat_name, 0.0))) * float(multipliers.get(stat_name, 1.0))
		)

	var loadout_weight: float = _get_loadout_weight()
	var swiftness: float = clampf(
		100.0 - loadout_weight + float(flat.get("swiftness", 0.0)), 0.0, 100.0
	)
	resolved["swiftness"] = swiftness
	resolved["loadout_weight"] = loadout_weight
	resolved["armor_weight"] = armor_rig.loadout_weight if armor_rig else 0.0

	var move_speed: float = lerpf(0.85, 1.20, swiftness / 100.0)
	move_speed = (
		(move_speed + float(flat.get("movement_speed", 0.0)))
		* float(multipliers.get("movement_speed", 1.0))
	)

	var base_dodge: float = (
		float(resolved.get("dodge_base", 0.0))
		+ float(resolved.get("evasion_chance", 0.0))
		+ float(flat.get("dodge_chance", 0.0))
	)
	var dodge_cap: Vector2 = STAT_CAPS[&"dodge_chance"]
	var dodge: float = clampf(base_dodge, dodge_cap.x, dodge_cap.y)
	resolved["dodge_chance"] = dodge

	var crit_chance: float = float(resolved.get("crit_chance", 0.05))
	if bool(flags.get("crit_swiftness_enabled", false)):
		crit_chance += maxf(swiftness - 40.0, 0.0) * 0.005
	if bool(flags.get("crit_while_aiming", false)) and (_is_aiming or _is_mounted):
		crit_chance += 0.08
	if bool(flags.get("crit_while_bullet_time", false)) and _is_in_bullet_time:
		crit_chance += 0.08
	resolved["crit_chance"] = crit_chance
	if _is_mounted and bool(flags.get("mounted_poise", false)):
		resolved["damage_mitigation"] = float(resolved.get("damage_mitigation", 0.0)) + 0.05
	if _is_mounted and bool(flags.get("anchored_poise", false)):
		resolved["recoil_stability"] = float(resolved.get("recoil_stability", 1.0)) * 0.9
	resolved["movement_speed"] = move_speed
	resolved["reload_speed"] = maxf(0.1, float(resolved.get("reload_speed", 1.0)))
	resolved["stamina_drain_multiplier"] = maxf(
		0.1,
		(
			float(base_values.get("stamina_drain_multiplier", 1.0))
			+ float(flat.get("stamina_drain_multiplier", 0.0))
			- swiftness * 0.004
		)
	)
	resolved["stamina_drain_multiplier"] *= float(multipliers.get("stamina_drain_multiplier", 1.0))
	resolved["stamina_recovery_multiplier"] = (
		(
			float(base_values.get("stamina_recovery_multiplier", 1.0))
			+ float(flat.get("stamina_recovery_multiplier", 0.0))
			+ swiftness * 0.004
		)
		* float(multipliers.get("stamina_recovery_multiplier", 1.0))
	)

	for stat_name: String in _manual_stat_overrides:
		resolved[stat_name] = _manual_stat_overrides[stat_name]
	for stat_name: StringName in STAT_CAPS:
		var stat_key: String = String(stat_name)
		if resolved.has(stat_key):
			var cap: Vector2 = STAT_CAPS[stat_name]
			resolved[stat_key] = clampf(float(resolved[stat_key]), cap.x, cap.y)
	for flag_name: Variant in flags:
		active_flags[flag_name] = bool(flags[flag_name])
	for flag_name: Variant in active_flags.keys():
		if not flags.has(flag_name):
			active_flags.erase(flag_name)

	stats = resolved
	stats_changed.emit(stats.duplicate())


func _get_loadout_weight() -> float:
	var loadout_weight: float = _melee_loadout_weight
	if armor_rig != null:
		loadout_weight += armor_rig.loadout_weight
	for weapon_data: WeaponData in equipped_weapons:
		if weapon_data == null or weapon_data.weapon == null:
			continue
		loadout_weight += weapon_data.weapon.get_loadout_weight(weapon_data)
	return loadout_weight


func _collect_modifiers(
	modifiers: Array[StatModifier], flat: Dictionary, multipliers: Dictionary, flags: Dictionary
) -> void:
	for modifier: StatModifier in modifiers:
		if modifier == null:
			continue
		for stat_name: StringName in modifier.flat_modifiers:
			var key: String = String(stat_name)
			flat[key] = float(flat.get(key, 0.0)) + modifier.flat_modifiers[stat_name]
		for stat_name: StringName in modifier.multipliers:
			var key: String = String(stat_name)
			multipliers[key] = float(multipliers.get(key, 1.0)) * modifier.multipliers[stat_name]
		for flag_name: StringName in modifier.rule_flags:
			flags[String(flag_name)] = true


func reset_stats() -> void:
	_manual_stat_overrides.clear()
	_manual_flags.clear()
	_is_sprinting = false
	_is_sliding = false
	_is_vaulting = false
	_is_aiming = false
	_is_mounted = false
	_is_in_bullet_time = false
	recalculate_stats()
