class_name WeaponShotBuff extends RefCounted
## A one-shot buff for the next trigger pull. Cards set WeaponController.next_shot_buff;
## the controller clears it after that shot, hit or miss.

## Who set it, so a card only removes its own buff.
var source: StringName
## Hitscan pellets continue through cover and up to two enemies.
var penetrating: bool = false
var armor_penetration_bonus: float = 0.0
var damage_multiplier: float = 1.0
