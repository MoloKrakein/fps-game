class_name CardData extends Resource

@export var card_id: StringName
@export var display_name: String = ""
@export var arcana_tag: String = ""
@export var icon: Texture2D
@export_multiline var role_summary: String = ""
@export var slot_entries: Array[SlotEntry] = []
@export var pair_bonus: SlotEntry


func get_entry(slot: int) -> SlotEntry:
	if slot < 0 or slot >= slot_entries.size():
		return null
	return slot_entries[slot]
