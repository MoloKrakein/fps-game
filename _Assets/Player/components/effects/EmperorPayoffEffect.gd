class_name EmperorPayoffEffect extends PerkEffect
## The Emperor, slot III (Payoff): dominion.
## Holding a mounted position builds shock on enemies that can see you. A fully shocked enemy
## loses its attack token for a while. Dismounting resets everything.

@export var pulse_interval: float = 0.25
@export var scan_radius: float = 30.0
## Shock gained per second by a visible enemy, before weapon fit.
@export var shock_build_rate: float = 0.2
@export var token_lockout_seconds: float = 3.0

var _pulse_left: float = 0.0
var _shock_levels: Dictionary[BaseEnemy, float] = {}


func _init() -> void:
	effect_id = &"emperor_payoff"


func _on_deactivate() -> void:
	_shock_levels.clear()
	_pulse_left = 0.0


func _on_tick(delta: float) -> void:
	var mount: WeaponMount = ctx.weapon_mount()
	if mount == null or not mount.is_mounted():
		_shock_levels.clear()
		_pulse_left = 0.0
		return
	_pulse_left += delta
	if _pulse_left < maxf(pulse_interval, 0.05):
		return
	var elapsed: float = _pulse_left
	_pulse_left = 0.0
	var gain: float = shock_build_rate * get_fit() * elapsed
	for enemy: BaseEnemy in ctx.enemies_in_radius(scan_radius):
		if not enemy.target_visible:
			continue
		var shock: float = minf(float(_shock_levels.get(enemy, 0.0)) + gain, 1.0)
		if shock >= 1.0:
			if enemy.morale != null:
				enemy.morale.shock = 1.0
			enemy.interrupt_attack_token(token_lockout_seconds)
			shock = 0.0
		_shock_levels[enemy] = shock
	for enemy: BaseEnemy in _shock_levels.keys():
		if not is_instance_valid(enemy) or enemy.is_dead:
			_shock_levels.erase(enemy)
