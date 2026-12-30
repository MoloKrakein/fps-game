class_name MomentumDashGadget extends GadgetBehavior
## The Fool's gadget: a quick burst of speed in the direction you are moving,
## or forward when you stand still.
##
## Params (GadgetDef.params), with defaults:
##   dash_speed     26.0   peak speed added on top of your movement
##   dash_duration   0.3   seconds; the burst fades out linearly, so the distance is about speed * duration / 2


func _use() -> bool:
	var player: PlayerController = resolver.player
	if player.is_prone and not player.is_diving:
		return false
	player.add_burst(
		_dash_direction(player),
		_param(&"dash_speed", 26.0) * _tier_scale(),
		_param(&"dash_duration", 0.3)
	)
	return true


func _dash_direction(player: PlayerController) -> Vector3:
	var input: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	var direction: Vector3 = player.transform.basis * Vector3(input.x, 0.0, input.y)
	direction.y = 0.0
	if direction.length_squared() < 0.01:
		return _forward_direction()
	return direction.normalized()