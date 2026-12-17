@tool
extends EditorScript

const OUTPUT_DIR: String = "res://Resources/Cards"


func _run() -> void:
	var resolver := PlayerBuildResolver.new()
	var cards: Array[CardData] = resolver._load_card_resources()
	if cards.is_empty():
		var decks: Array[PerkDeckData] = resolver._make_deck_roster()
		cards = resolver._cards_from_legacy_decks(decks)
	var absolute_dir: String = ProjectSettings.globalize_path(OUTPUT_DIR)
	var mkdir_error: Error = DirAccess.make_dir_recursive_absolute(absolute_dir)
	if mkdir_error != OK and mkdir_error != ERR_ALREADY_EXISTS:
		push_error("Could not create %s (error %d)." % [OUTPUT_DIR, mkdir_error])
		resolver.free()
		return

	for card: CardData in cards:
		var resource_path: String = "%s/%s.tres" % [OUTPUT_DIR, card.card_id]
		var save_error: Error = ResourceSaver.save(card, resource_path)
		if save_error != OK:
			push_error("Could not export %s (error %d)." % [resource_path, save_error])
		else:
			print("Exported card: ", resource_path)
	resolver.free()
