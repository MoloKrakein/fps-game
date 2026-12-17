extends WeaponState


func _on_melee_state_state_entered() -> void:
	if weapon_controller != null:
		weapon_controller.melee.start()
