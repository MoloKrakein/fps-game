class_name MuzzleFlash extends Node3D

const BARREL_GAS_POOL_LIMIT: int = 6
const BARREL_GAS_CHANCE: float = 0.65
const BARREL_GAS_COOLDOWN_MSEC: int = 40

const EJECTION_GAS_POOL_LIMIT: int = 4
const EJECTION_GAS_CHANCE: float = 1.0
## Chance of ejection port gas when a manual-action gun is cycled (see eject_smoke()).
const CYCLE_GAS_CHANCE: float = 1.0

@export var enabled: bool = true
@export var flash_particles: GPUParticles3D
@export var light: OmniLight3D
@export var gas_particles: GPUParticles3D
@export var ejection_gas_particles: GPUParticles3D

var _light_tween: Tween
var _weapon_enabled: bool = true
var _gas_enabled: bool = true
## false for pump / bolt-action guns: their ejection port gas comes with the case when the action is cycled.
var _ejection_gas_on_fire: bool = true
var _last_barrel_gas_msec: int = -100000

var _barrel_pool: Array[GPUParticles3D] = []
var _barrel_idx: int = 0
var _ejection_pool: Array[GPUParticles3D] = []
var _ejection_idx: int = 0


func _ready() -> void:
	if flash_particles:
		flash_particles.one_shot = true
		flash_particles.emitting = false
	if gas_particles:
		gas_particles.one_shot = true
		gas_particles.emitting = false
		gas_particles.amount_ratio = 0.0
		_barrel_pool = _build_gas_pool(gas_particles, BARREL_GAS_POOL_LIMIT)
	if ejection_gas_particles:
		ejection_gas_particles.one_shot = true
		ejection_gas_particles.emitting = false
		ejection_gas_particles.amount_ratio = 0.0
		_ejection_pool = _build_gas_pool(ejection_gas_particles, EJECTION_GAS_POOL_LIMIT)
	if light:
		light.light_energy = 0.0


func configure(weapon: Weapon) -> void:
	_weapon_enabled = weapon.is_muzzle_flash_enabled
	_gas_enabled = weapon.barrel_smoke_enabled
	_ejection_gas_on_fire = _vents_ejection_gas_on_fire(weapon)

	if flash_particles == null:
		return

	if weapon.muzzle_process_material:
		flash_particles.process_material = weapon.muzzle_process_material
	if weapon.muzzle_flash_mesh:
		flash_particles.draw_pass_1 = weapon.muzzle_flash_mesh

	# flash_particles.scale = Vector3.ONE * weapon.muzzle_flash_scale


## Does this weapon vent ejection port gas when it FIRES? Automatic weapons do (unchanged). A pump or
## bolt-action gun keeps the fired case in the chamber, so it vents when the case is ejected instead.
## Weapon.eject_smoke_on_fire = false forces the same for any other weapon.
func _vents_ejection_gas_on_fire(weapon: Weapon) -> bool:
	if weapon.action_profile != null and weapon.action_profile.is_manual_cycle():
		return false
	var flag: Variant = weapon.get(&"eject_smoke_on_fire")
	return flag == null or bool(flag)


func flash(color: Color, intensity: float, duration: float) -> void:
	if _gas_enabled:
		if _can_emit_barrel_gas():
			_emit_barrel_gas_capped()
		if _ejection_gas_on_fire and _roll(EJECTION_GAS_CHANCE):
			_emit_ejection_gas_ring()

	if not enabled or not _weapon_enabled or flash_particles == null:
		return

	flash_particles.restart()
	flash_particles.emitting = true

	if light:
		light.light_color = color
		light.light_energy = intensity

		if _light_tween and _light_tween.is_valid():
			_light_tween.kill()

		_light_tween = create_tween().bind_node(self)
		_light_tween.tween_property(light, "light_energy", 0.0, duration).set_trans(Tween.TRANS_LINEAR).set_ease(Tween.EASE_IN)


## Ejection port gas for a gun whose fired case leaves when the player cycles the action (pump, bolt-action,
## charging handle). WeaponActions calls this at the moment the spent case is ejected. Respects the weapon's
## smoke setting, like flash() does.
func eject_smoke() -> void:
	if not _gas_enabled:
		return
	if _roll(CYCLE_GAS_CHANCE):
		_emit_ejection_gas_ring()


func _roll(chance: float) -> bool:
	return chance >= 1.0 or (chance > 0.0 and randf() <= chance)


func _can_emit_barrel_gas() -> bool:
	if not _roll(BARREL_GAS_CHANCE):
		return false
	if BARREL_GAS_COOLDOWN_MSEC <= 0:
		return true
	var now_msec: int = Time.get_ticks_msec()
	if now_msec - _last_barrel_gas_msec < BARREL_GAS_COOLDOWN_MSEC:
		return false
	_last_barrel_gas_msec = now_msec
	return true


func _build_gas_pool(source: GPUParticles3D, limit: int) -> Array[GPUParticles3D]:
	var pool: Array[GPUParticles3D] = []
	if source == null:
		return pool
	var parent: Node = get_tree().current_scene
	if parent == null:
		parent = source.get_parent()
	if parent == null:
		return pool

	for _i in range(maxi(1, limit)):
		var effect := source.duplicate() as GPUParticles3D
		if effect == null:
			continue
		effect.one_shot = true
		effect.emitting = false
		effect.amount_ratio = 1.0
		effect.top_level = true
		parent.add_child.call_deferred(effect)
		pool.append(effect)
	return pool


func _emit_barrel_gas_capped() -> void:
	if _barrel_pool.is_empty() or gas_particles == null:
		return

	# Only emit if a slot is free; skip when the barrel pool is full.
	for effect in _barrel_pool:
		if effect != null and effect.is_inside_tree() and not effect.emitting:
			effect.global_transform = _normalized_effect_transform(gas_particles)
			effect.restart()
			effect.emitting = true
			return


func _emit_ejection_gas_ring() -> void:
	if _ejection_pool.is_empty() or ejection_gas_particles == null:
		return

	var effect: GPUParticles3D = _ejection_pool[_ejection_idx]
	_ejection_idx = (_ejection_idx + 1) % _ejection_pool.size()
	if effect == null or not effect.is_inside_tree():
		return

	effect.global_transform = _normalized_effect_transform(ejection_gas_particles)
	effect.restart()
	effect.emitting = true


func _normalized_effect_transform(source: GPUParticles3D) -> Transform3D:
	var effect_transform := source.global_transform
	var effect_scale := effect_transform.basis.get_scale()
	var muzzle_scale := global_transform.basis.get_scale()
	# Keep the emitter's authored scale while removing the weapon model's scale.
	var relative_scale := Vector3(
		_scale_ratio(effect_scale.x, muzzle_scale.x),
		_scale_ratio(effect_scale.y, muzzle_scale.y),
		_scale_ratio(effect_scale.z, muzzle_scale.z)
	)
	effect_transform.basis = effect_transform.basis.orthonormalized().scaled(relative_scale)
	return effect_transform


func _scale_ratio(effect_scale: float, muzzle_scale: float) -> float:
	if is_zero_approx(muzzle_scale):
		return effect_scale
	return effect_scale / muzzle_scale


func _exit_tree() -> void:
	if _light_tween and _light_tween.is_valid():
		_light_tween.kill()
	for effect in _barrel_pool:
		if effect != null and is_instance_valid(effect):
			effect.queue_free()
	for effect in _ejection_pool:
		if effect != null and is_instance_valid(effect):
			effect.queue_free()
	_barrel_pool.clear()
	_ejection_pool.clear()
