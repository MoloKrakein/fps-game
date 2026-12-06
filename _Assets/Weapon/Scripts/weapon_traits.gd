class_name WeaponTraits extends RefCounted

const SHOT_WEIGHT_REFERENCE: float = 240.0
const CADENCE_REFERENCE_RPM: float = 900.0
const PENETRATION_REFERENCE: float = 1.0
const MAGAZINE_REFERENCE: int = 30


static func shot_weight(weapon: Weapon) -> float:
	if weapon == null:
		return 0.0
	return clampf(float(weapon.damage * weapon.pellet_count) / SHOT_WEIGHT_REFERENCE, 0.0, 1.0)


static func cadence(weapon: Weapon) -> float:
	if weapon == null:
		return 0.0
	return clampf(weapon.get_fire_rate_rpm() / CADENCE_REFERENCE_RPM, 0.0, 1.0)


static func is_manual_cycle(weapon: Weapon) -> float:
	if weapon == null:
		return 0.0
	return 1.0 if weapon.action_profile != null and weapon.action_profile.is_manual_cycle() else 0.0


static func handling(weapon: Weapon) -> float:
	return clampf(weapon.handling_weight, 0.0, 1.0) if weapon != null else 0.0


static func penetration(weapon: Weapon) -> float:
	return clampf(weapon.armor_penetration / PENETRATION_REFERENCE, 0.0, 1.0) if weapon != null else 0.0


static func magazine(weapon: Weapon) -> float:
	return clampf(float(weapon.get_calculated_magazine_capacity()) / float(MAGAZINE_REFERENCE), 0.0, 1.0) if weapon != null else 0.0


static func fit(effect_traits: Dictionary[StringName, float], weapon: Weapon) -> float:
	if effect_traits.is_empty() or weapon == null:
		return 1.0
	var total_distance: float = 0.0
	var count: float = 0.0
	for trait_name: StringName in effect_traits:
		var desired: float = clampf(effect_traits[trait_name], 0.0, 1.0)
		var actual: float = _trait_value(trait_name, weapon)
		total_distance += absf(actual - desired)
		count += 1.0
	if count <= 0.0:
		return 1.0
	var average_distance: float = total_distance / count
	return clampf(1.0 - average_distance * 0.5, 0.5, 1.5)


static func _trait_value(trait_name: StringName, weapon: Weapon) -> float:
	match trait_name:
		&"shot_weight":
			return shot_weight(weapon)
		&"cadence":
			return cadence(weapon)
		&"is_manual_cycle":
			return is_manual_cycle(weapon)
		&"handling":
			return handling(weapon)
		&"penetration":
			return penetration(weapon)
		&"magazine":
			return magazine(weapon)
	return 1.0
