extends Control

var resolver: PlayerBuildResolver
var player_stats: PlayerStats

var _previous_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_CAPTURED
var _was_tree_paused: bool = false
var _pause_checkbox: CheckBox
var _card_options: Array[OptionButton] = []
var _wildcard_option: OptionButton
var _skill_options: Dictionary = {}
var _stats_list: VBoxContainer
var _flags_label: Label
var _effects_label: Label
var _stat_name_input: LineEdit
var _stat_value_input: LineEdit
var _flag_name_input: LineEdit
var _flag_checkbox: CheckBox
var _seed_input: LineEdit
var _ui_built: bool = false
var _refresh_timer: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not OS.is_debug_build():
		hide()
		set_process(false)
		return
	hide()


func _process(_delta: float) -> void:
	if visible:
		_refresh_timer -= _delta
	if visible and _refresh_timer <= 0.0:
		_refresh_timer = 0.2
		_refresh_runtime()


func toggle() -> void:
	if not OS.is_debug_build():
		return
	if visible:
		close_menu()
		return
	if not _bind_build():
		return
	if not _ui_built:
		_build_ui()
		_ui_built = true
	_was_tree_paused = get_tree().paused
	_previous_mouse_mode = Input.mouse_mode
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_apply_pause_setting()
	_refresh_all()


func close_menu() -> void:
	if not visible:
		return
	get_tree().paused = _was_tree_paused
	Input.mouse_mode = _previous_mouse_mode
	hide()


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_F9:
			close_menu()
			get_viewport().set_input_as_handled()


func _bind_build() -> bool:
	var found_resolver := get_tree().get_first_node_in_group(&"player_build_resolver")
	var found_player := get_tree().get_first_node_in_group(&"player") as PlayerController
	if found_resolver == null or found_player == null:
		push_warning("Debug build menu could not find a player and build resolver.")
		return false
	var found_stats: PlayerStats = found_player.get_node_or_null("PlayerStats") as PlayerStats
	if found_stats == null:
		push_warning("Debug build menu could not find PlayerStats on the player.")
		return false
	resolver = found_resolver as PlayerBuildResolver
	player_stats = found_stats
	resolver.bind_player(found_player)
	if not resolver.build_changed.is_connected(_refresh_all):
		resolver.build_changed.connect(_refresh_all)
	if not player_stats.stats_changed.is_connected(_refresh_stats):
		player_stats.stats_changed.connect(_refresh_stats)
	return true


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.01, 0.02, 0.03, 0.88)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 28.0
	panel.offset_top = 24.0
	panel.offset_right = -28.0
	panel.offset_bottom = -24.0
	add_child(panel)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	panel.add_child(content)
	_build_header(content)
	content.add_child(HSeparator.new())

	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 14)
	content.add_child(columns)
	_build_loadout_and_skills(columns)
	columns.add_child(VSeparator.new())
	_build_stats_and_tools(columns)


func _build_header(parent: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var title := Label.new()
	title.text = "DEBUG BUILD MENU  /  F9"
	title.add_theme_font_size_override("font_size", 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	_pause_checkbox = CheckBox.new()
	_pause_checkbox.text = "Pause while open"
	_pause_checkbox.toggled.connect(_on_pause_toggled)
	row.add_child(_pause_checkbox)
	var close_button := Button.new()
	close_button.text = "CLOSE  [ESC]"
	close_button.pressed.connect(close_menu)
	row.add_child(close_button)


func _build_loadout_and_skills(parent: HBoxContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = 530.0
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 6)
	scroll.add_child(column)
	_add_heading(column, "FREE LOADOUT")

	for slot: int in range(3):
		var row := HBoxContainer.new()
		column.add_child(row)
		var label := Label.new()
		label.text = ["I / IDENTITY", "II / SUPPORT", "III / PAYOFF"][slot]
		label.custom_minimum_size.x = 140.0
		row.add_child(label)
		var option := OptionButton.new()
		option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		option.add_item("-- Empty --")
		option.set_item_metadata(0, &"")
		for card: CardData in resolver.cards:
			option.add_item("%s / %s" % [card.display_name, card.arcana_tag])
			option.set_item_metadata(option.item_count - 1, card.card_id)
		option.item_selected.connect(_on_card_selected.bind(slot))
		_card_options.append(option)
		row.add_child(option)

	var wildcard_row := HBoxContainer.new()
	column.add_child(wildcard_row)
	var wildcard_label := Label.new()
	wildcard_label.text = "WILDCARD"
	wildcard_label.custom_minimum_size.x = 140.0
	wildcard_row.add_child(wildcard_label)
	_wildcard_option = OptionButton.new()
	_wildcard_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wildcard_option.add_item("-- None --")
	_wildcard_option.set_item_metadata(0, &"")
	for wildcard: WildcardData in resolver.wildcards:
		_wildcard_option.add_item(wildcard.display_name)
		_wildcard_option.set_item_metadata(
			_wildcard_option.item_count - 1, wildcard.wildcard_id
		)
	_wildcard_option.item_selected.connect(_on_wildcard_selected)
	wildcard_row.add_child(_wildcard_option)

	_add_heading(column, "SKILL RANK OVERRIDES")
	for skill: SkillNodeData in resolver.skill_nodes:
		var skill_row := HBoxContainer.new()
		column.add_child(skill_row)
		var skill_label := Label.new()
		skill_label.text = skill.display_name
		skill_label.tooltip_text = skill.description
		skill_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		skill_row.add_child(skill_label)
		var rank_option := OptionButton.new()
		for rank: int in range(3):
			rank_option.add_item("Rank %d" % rank)
			rank_option.set_item_metadata(rank, rank)
		rank_option.item_selected.connect(_on_skill_rank_selected.bind(skill.node_id, rank_option))
		_skill_options[skill.node_id] = rank_option
		skill_row.add_child(rank_option)
	var skill_buttons := HBoxContainer.new()
	column.add_child(skill_buttons)
	var grant_button := Button.new()
	grant_button.text = "GRANT ALL SKILLS"
	grant_button.pressed.connect(_on_grant_all_skills)
	skill_buttons.add_child(grant_button)
	var reset_button := Button.new()
	reset_button.text = "RESET BUILD"
	reset_button.pressed.connect(_on_reset_build)
	skill_buttons.add_child(reset_button)


func _build_stats_and_tools(parent: HBoxContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 6)
	scroll.add_child(column)
	_add_heading(column, "LIVE STATS  /  BASE → CURRENT (DELTA)")
	_stats_list = VBoxContainer.new()
	column.add_child(_stats_list)
	_add_heading(column, "ACTIVE FLAGS")
	_flags_label = Label.new()
	_flags_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_flags_label)
	_add_heading(column, "LIVE PERK EFFECTS")
	_effects_label = Label.new()
	_effects_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_effects_label)

	_add_heading(column, "DEBUG TOOLS")
	var stat_row := HBoxContainer.new()
	column.add_child(stat_row)
	_stat_name_input = LineEdit.new()
	_stat_name_input.placeholder_text = "Stat name"
	stat_row.add_child(_stat_name_input)
	_stat_value_input = LineEdit.new()
	_stat_value_input.placeholder_text = "Value"
	stat_row.add_child(_stat_value_input)
	var stat_button := Button.new()
	stat_button.text = "Set Stat"
	stat_button.pressed.connect(_on_set_stat)
	stat_row.add_child(stat_button)

	var flag_row := HBoxContainer.new()
	column.add_child(flag_row)
	_flag_name_input = LineEdit.new()
	_flag_name_input.placeholder_text = "Flag name"
	flag_row.add_child(_flag_name_input)
	_flag_checkbox = CheckBox.new()
	_flag_checkbox.text = "Enabled"
	_flag_checkbox.button_pressed = true
	flag_row.add_child(_flag_checkbox)
	var flag_button := Button.new()
	flag_button.text = "Set Flag"
	flag_button.pressed.connect(_on_set_flag)
	flag_row.add_child(flag_button)

	var seed_row := HBoxContainer.new()
	column.add_child(seed_row)
	_seed_input = LineEdit.new()
	_seed_input.placeholder_text = "Seed / reroll wildcard bonus"
	seed_row.add_child(_seed_input)
	var seed_button := Button.new()
	seed_button.text = "Set Seed"
	seed_button.pressed.connect(_on_set_seed)
	seed_row.add_child(seed_button)

	var gadget_row := HBoxContainer.new()
	column.add_child(gadget_row)
	var cooldown_button := Button.new()
	cooldown_button.text = "Reset Gadget Cooldown"
	cooldown_button.pressed.connect(_on_reset_gadget_cooldown)
	gadget_row.add_child(cooldown_button)
	var activate_button := Button.new()
	activate_button.text = "Force Gadget"
	activate_button.pressed.connect(_on_force_gadget)
	gadget_row.add_child(activate_button)


func _add_heading(parent: VBoxContainer, title: String) -> void:
	var label := Label.new()
	label.text = title
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Color("#74c9b0"))
	parent.add_child(label)


func _on_card_selected(index: int, slot: int) -> void:
	var card_id: StringName = _card_options[slot].get_item_metadata(index)
	if card_id == &"":
		resolver.clear_card_slot(slot)
	else:
		resolver.select_card(slot, card_id)
	_refresh_all()


func _on_wildcard_selected(index: int) -> void:
	var wildcard_id: StringName = _wildcard_option.get_item_metadata(index)
	if wildcard_id == &"":
		resolver.clear_wildcard()
	else:
		resolver.select_wildcard(wildcard_id)
	_refresh_all()


func _on_skill_rank_selected(index: int, node_id: StringName, option: OptionButton) -> void:
	var rank: int = int(option.get_item_metadata(index))
	resolver.debug_set_skill_rank(node_id, rank)


func _on_grant_all_skills() -> void:
	resolver.debug_grant_all_skills()


func _on_reset_build() -> void:
	resolver.reset_build()
	_refresh_all()


func _on_set_stat() -> void:
	if not _stat_value_input.text.is_valid_float():
		push_warning("Enter a valid number for the stat override.")
		return
	player_stats.set_stats(_stat_name_input.text, _stat_value_input.text.to_float())


func _on_set_flag() -> void:
	if _flag_name_input.text.strip_edges().is_empty():
		push_warning("Enter a flag name.")
		return
	player_stats.set_flag(_flag_name_input.text.strip_edges(), _flag_checkbox.button_pressed)


func _on_set_seed() -> void:
	if not _seed_input.text.is_valid_int():
		push_warning("Enter a valid integer seed.")
		return
	resolver.set_debug_seed(_seed_input.text.to_int())


func _on_reset_gadget_cooldown() -> void:
	resolver.debug_reset_signature_cooldown()


func _on_force_gadget() -> void:
	if not resolver.debug_activate_signature():
		push_warning("The gadget is unavailable or still on cooldown.")


func _on_pause_toggled(_enabled: bool) -> void:
	if visible:
		_apply_pause_setting()


func _apply_pause_setting() -> void:
	get_tree().paused = _was_tree_paused or _pause_checkbox.button_pressed


func _refresh_all() -> void:
	if resolver == null or player_stats == null:
		return
	for slot: int in range(_card_options.size()):
		var selected_id: StringName = (
			resolver.card_slots[slot].card_id if resolver.card_slots[slot] else &""
		)
		_select_metadata(_card_options[slot], selected_id)
	_select_metadata(
		_wildcard_option, resolver.wildcard_slot.wildcard_id if resolver.wildcard_slot else &""
	)
	for skill_id: StringName in _skill_options:
		var option: OptionButton = _skill_options[skill_id]
		var rank: int = resolver.get_skill_rank(skill_id)
		option.select(rank)
	_refresh_stats()


func _refresh_stats(_stats: Dictionary = {}) -> void:
	if player_stats == null or _stats_list == null:
		return
	for child: Node in _stats_list.get_children():
		child.queue_free()
	var stat_names: Array[String] = []
	for key: Variant in player_stats.stats:
		stat_names.append(String(key))
	stat_names.sort()
	for stat_name: String in stat_names:
		var base: float = player_stats.get_base_stat_value(stat_name)
		var current: float = player_stats.get_stat(stat_name, base)
		var delta: float = current - base
		var row := Label.new()
		row.text = "%s  %.3f → %.3f  (%+.3f)" % [stat_name, base, current, delta]
		row.add_theme_color_override(
			"font_color",
			Color("#f0c879") if not is_zero_approx(delta) else Color("#c1d5df")
		)
		_stats_list.add_child(row)

	var flags: Array[String] = []
	for key: Variant in player_stats.active_flags:
		if bool(player_stats.active_flags[key]):
			flags.append(String(key))
	flags.sort()
	_flags_label.text = ", ".join(flags) if not flags.is_empty() else "No active flags."

	var effect_lines: PackedStringArray = []
	for effect: PerkEffect in resolver.get_active_effects():
		var last_trigger := (
			"never"
			if effect.last_trigger_time < 0.0
			else "%.2fs ago" % (Time.get_ticks_msec() / 1000.0 - effect.last_trigger_time)
		)
		effect_lines.append(
			"%s  |  last: %s  |  cooldown: %.2fs"
			% [effect.effect_id, last_trigger, effect.cooldown_remaining]
		)
	_effects_label.text = (
		"\n".join(effect_lines) if not effect_lines.is_empty() else "No active effects."
	)


func _refresh_runtime() -> void:
	if resolver == null:
		return
	_refresh_stats()


func _select_metadata(option: OptionButton, value: StringName) -> void:
	for index: int in range(option.item_count):
		if option.get_item_metadata(index) == value:
			option.select(index)
			return
