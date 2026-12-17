class_name WeaponData extends Resource

@export var weapon:Weapon
@export var is_unlocked:bool = false

@export var ammo_in_magazine:int = 0
@export var reserve_ammo:int = 0
@export var is_loaded:bool = false
## Pump / bolt-action weapons: the fired case is still in the chamber (is_loaded is false)
## until the player racks. Stored here so it survives weapon switching.
@export var chamber_spent:bool = false
## Open-bolt weapons: the bolt is cocked open and the gun can fire. Racking sets it, and the last
## round clears it. Ignored by closed-bolt weapons and by profiles set to ALWAYS_READY.
@export var bolt_open:bool = true
## Two-stage actions (WeaponActionProfile.rack_holds_bolt_open): the bolt is held back after the first
## rack until the player releases it with the next rack. The gun cannot fire while this is set.
@export var bolt_held_open:bool = false
## Manual pump action is open. Used by shell-fed weapons that can load a shell directly into the chamber.
@export var action_open:bool = false
## A shell was loaded directly into the chamber; keep firing locked until a rack completes.
@export var must_rack_after_reload: bool = false
@export var fire_mode:Weapon.WeaponFireMode = Weapon.WeaponFireMode.SEMI_AUTO

@export var equipped_attachment_data:Dictionary[Attachment.AttachmentSlot, Attachment] = {
    
}