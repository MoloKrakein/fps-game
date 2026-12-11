@tool
extends EditorScript
## Run once: Script editor > open this file > File > Run.
## Rewrites cards 02 to 06 so each slot uses its own small effect instead of the old combined
## effect. It only replaces slots that still hold an old combined effect; other effects
## (for example a TriggerEffect on slot I or III) are left alone.
## Change CARDS_DIR if your card files live somewhere else.

const CARDS_DIR: String = "res://Resources/Cards/"

const OLD_SCRIPTS: Array[String] = [
	"HighPriestessEffect.gd",
	"EmpressEffect.gd",
	"EmperorEffect.gd",
	"HierophantEffect.gd",
	"LoversEffect.gd",
]

## Home weapon categories per card (first draft). Home = 1.25, other = 0.9, pistol and heavy outside home = 0.8.
const HOME_CATEGORIES: Dictionary = {
	"DECK_02": [&"sniper", &"assault_rifle"],
	"DECK_03": [&"shotgun", &"sniper"],
	"DECK_04": [&"heavy", &"assault_rifle"],
	"DECK_05": [&"assault_rifle", &"smg"],
	"DECK_06": [&"shotgun", &"assault_rifle"],
}
const CATEGORIES: Array[StringName] = [
	&"pistol", &"smg", &"assault_rifle", &"sniper", &"shotgun", &"heavy"
]


func _run() -> void:
	var plan: Dictionary = _plan()
	for card_id: String in plan:
		_patch_card(card_id, plan[card_id])


## Per card: the new effect script for slot I, II and III (null = no effect from this tool).
func _plan() -> Dictionary:
	return {
		"DECK_02": [HighPriestessRevealEffect, HighPriestessStillnessEffect, HighPriestessPierceEffect],
		"DECK_03": [null, EmpressSupportEffect, null],
		"DECK_04": [EmperorIdentityEffect, EmperorSupportEffect, EmperorPayoffEffect],
		"DECK_05": [HierophantIdentityEffect, HierophantSupportEffect, HierophantPayoffEffect],
		"DECK_06": [LoversIdentityEffect, LoversSupportEffect, LoversPayoffEffect],
	}


func _patch_card(card_id: String, scripts: Array) -> void:
	var path: String = CARDS_DIR + card_id + ".tres"
	var card: CardData = load(path) as CardData
	if card == null or card.slot_entries.size() < 3:
		push_error("Card not found, or it has fewer than 3 slot entries: " + path)
		return
	for slot: int in range(3):
		var entry: SlotEntry = card.slot_entries[slot]
		var old: PerkEffect = entry.effect
		var new_script: Script = scripts[slot]
		if new_script != null:
			var effect: PerkEffect = new_script.new() as PerkEffect
			if old != null:
				effect.internal_cooldown = old.internal_cooldown
				effect.requires_gadget = old.requires_gadget
			effect.fit_by_category = _fit_for(card_id, old)
			entry.effect = effect
		elif old != null and _is_old_combined_effect(old):
			entry.effect = null
	var error: Error = ResourceSaver.save(card, path)
	if error == OK:
		print("Updated ", path)
	else:
		push_error("Could not save %s (error %d)." % [path, error])


func _is_old_combined_effect(effect: PerkEffect) -> bool:
	var script: Script = effect.get_script() as Script
	if script == null:
		return false
	for name: String in OLD_SCRIPTS:
		if script.resource_path.ends_with(name):
			return true
	return false


## Keeps a fit table you already tuned; otherwise builds the first-draft one.
func _fit_for(card_id: String, old: PerkEffect) -> Dictionary[StringName, float]:
	var fit: Dictionary[StringName, float] = {}
	if old != null and not old.fit_by_category.is_empty():
		for key: StringName in old.fit_by_category:
			fit[key] = old.fit_by_category[key]
		return fit
	var home: Array = HOME_CATEGORIES.get(card_id, [])
	for category: StringName in CATEGORIES:
		if home.has(category):
			fit[category] = 1.25
		elif category == &"pistol" or category == &"heavy":
			fit[category] = 0.8
		else:
			fit[category] = 0.9
	return fit
