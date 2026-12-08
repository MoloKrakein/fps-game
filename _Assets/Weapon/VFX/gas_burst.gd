class_name GasBurst extends GPUParticles3D
## Uses the particle node's native settings; play() only opens an emission window.
var _burst_tween: Tween


func _ready() -> void:
	one_shot = false
	explosiveness = 0.0
	amount_ratio = 0.0
	emitting = true


## Opens one native particle-emission cycle without clearing particles already alive.
func play() -> void:
	_burst()


func _burst() -> void:
	amount_ratio = 1.0
	if _burst_tween != null and _burst_tween.is_valid():
		_burst_tween.kill()
	_burst_tween = create_tween()
	_burst_tween.tween_interval(lifetime)
	_burst_tween.tween_callback(func() -> void: amount_ratio = 0.0)
