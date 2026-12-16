class_name MuzzleFlash extends Node3D

@export var enabled: bool = true
@export var flash_particles: GPUParticles3D
@export var light: OmniLight3D

var _light_tween: Tween
var _weapon_enabled: bool = true

func _ready() -> void:
	if flash_particles:
		flash_particles.one_shot = true
		flash_particles.emitting = false
	if light:
		light.light_energy = 0.0

func configure(weapon: Weapon) -> void:
	_weapon_enabled = weapon.is_muzzle_flash_enabled

	if flash_particles == null:
		return

	if weapon.muzzle_process_material:
		flash_particles.process_material = weapon.muzzle_process_material
	if weapon.muzzle_flash_mesh:
		flash_particles.draw_pass_1 = weapon.muzzle_flash_mesh

	flash_particles.scale = Vector3.ONE * weapon.muzzle_flash_scale


func flash(color: Color, intensity: float, duration: float) -> void:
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

func _exit_tree() -> void:
	if _light_tween and _light_tween.is_valid():
		_light_tween.kill()
