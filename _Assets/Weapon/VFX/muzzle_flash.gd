class_name MuzzleFlash extends Node3D

@export var enabled: bool = true
@export var flash_particles: GPUParticles3D
@export var light: OmniLight3D
@export var gas_particles: GPUParticles3D
@export var ejection_gas_particles: GPUParticles3D

var _light_tween: Tween
var _weapon_enabled: bool = true
var _gas_enabled: bool = true

func _ready() -> void:
	if flash_particles:
		flash_particles.one_shot = true
		flash_particles.emitting = false
	if gas_particles :
		gas_particles.one_shot = true
		gas_particles.emitting = false
		gas_particles.amount_ratio = 0.0
	if ejection_gas_particles:
		ejection_gas_particles.one_shot = true
		ejection_gas_particles.emitting = false
		ejection_gas_particles.amount_ratio = 0.0
	if light:
		light.light_energy = 0.0

func configure(weapon: Weapon) -> void:
	_weapon_enabled = weapon.is_muzzle_flash_enabled
	_gas_enabled = weapon.barrel_smoke_enabled

	if flash_particles == null:
		return

	if weapon.muzzle_process_material:
		flash_particles.process_material = weapon.muzzle_process_material
	if weapon.muzzle_flash_mesh:
		flash_particles.draw_pass_1 = weapon.muzzle_flash_mesh

	# flash_particles.scale = Vector3.ONE * weapon.muzzle_flash_scale


func flash(color: Color, intensity: float, duration: float) -> void:
	if _gas_enabled:
		_spawn_particle_effect(gas_particles)
		_spawn_particle_effect(ejection_gas_particles)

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

func _spawn_particle_effect(source: GPUParticles3D) -> void:
	if source == null:
		return

	var effect := source.duplicate() as GPUParticles3D
	if effect == null:
		return

	effect.one_shot = true
	effect.emitting = false
	effect.amount_ratio = 1.0
	effect.finished.connect(effect.queue_free)

	var effect_parent: Node = get_tree().current_scene
	if effect_parent == null:
		effect_parent = source.get_parent()
	if effect_parent == null:
		effect.free()
		return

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

	effect_parent.add_child(effect)
	effect.global_transform = effect_transform
	effect.emitting = true


func _scale_ratio(effect_scale: float, muzzle_scale: float) -> float:
	if is_zero_approx(muzzle_scale):
		return effect_scale
	return effect_scale / muzzle_scale

func _exit_tree() -> void:
	if _light_tween and _light_tween.is_valid():
		_light_tween.kill()
