class_name SpellBrowserPopup
extends Control
## Полноэкранный словарь заклинаний (v1.15): поиск, фильтры по уровню,
## школе, классу и книге, карточка и действия подготовки.

signal closed

const FILTER_BLOCKS := [
	{"key": "level", "title": "Уровень"},
	{"key": "school", "title": "Школа"},
	{"key": "class", "title": "Класс"},
	{"key": "book", "title": "Книга"},
]

const SCHOOL_ORDER := [
	"воплощение", "вызов", "иллюзия", "ограждение", "очарование",
	"некромантия", "прорицание", "преобразование",
]

var _title: Label
var _context_select: OptionButton
var _limits_panel: PanelContainer
var _limits_label: Label
var _context_hint: Label
var _search: LineEdit
var _filter_scroll: ScrollContainer
var _filters_box: VBoxContainer
var _list: ItemList
var _margin: MarginContainer
var _entries: Array = []
var _syn_cache: Array = []
## Нормализованные id классов, доступных для контекста действий.
var _context_classes: Array = []
var _context_index := 0
var _selected: Dictionary = {}
var _block_checks: Dictionary = {}
var _block_chips: Dictionary = {}
var _base_title := "Заклинания"
var _card: SpellCard


func _ready() -> void:
	if _list == null:
		_build()
	visible = false


## class_id — класс для действий (пусто = без действий);
## class_filter — сразу включить фильтр по классу (подсказка уровня).
func open(title: String, entries: Array, class_id: String = "",
		class_filter: String = "") -> void:
	if _list == null:
		_build()
	_base_title = title
	_entries = entries
	_syn_cache.clear()
	for entry in _entries:
		if entry is Dictionary:
			_syn_cache.append(SpellDB.normalized_synonyms(entry))
		else:
			_syn_cache.append(PackedStringArray())
	## Класс действий выбирается сразу, фильтр класса включается по умолчанию.
	_context_classes = App.casting_classes()
	_context_index = maxi(0, _context_classes.find(class_id))
	_selected.clear()
	var context := _context_class()
	var class_default := context if not context.is_empty() else class_filter
	if not class_default.is_empty():
		_selected["class"] = [class_default]
	if not App.spell_book_filters.is_empty():
		_selected["book"] = App.spell_book_filters.duplicate()
	_rebuild_context_options()
	_build_filters()
	visible = true
	_search.text = ""
	_refresh("")
	_search.grab_focus()
	lift_for_keyboard(_keyboard_canvas_height())


func lift_for_keyboard(keyboard_height: float) -> void:
	if _margin == null:
		return
	var shift := maxf(0.0, keyboard_height) * 0.5
	_margin.offset_top = -shift
	_margin.offset_bottom = -shift


func _keyboard_canvas_height() -> float:
	var physical := float(DisplayServer.virtual_keyboard_get_height())
	if physical <= 0.0:
		return 0.0
	var window := get_window()
	if window == null or window.size.y <= 0:
		return physical
	return physical * get_viewport_rect().size.y / float(window.size.y)


func _build() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.65)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	_margin = MarginContainer.new()
	_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "top", "right", "bottom"]:
		_margin.add_theme_constant_override("margin_" + side, 12)
	add_child(_margin)

	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_margin.add_child(panel)

	var inner := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		inner.add_theme_constant_override("margin_" + side, 12)
	panel.add_child(inner)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	inner.add_child(column)

	_title = Label.new()
	_title.theme_type_variation = "HeaderLabel"
	_title.add_theme_font_size_override("font_size", 22)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_title)

	var context_box := VBoxContainer.new()
	context_box.add_theme_constant_override("separation", 2)
	context_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(context_box)
	_context_select = OptionButton.new()
	_context_select.custom_minimum_size = Vector2(0, 56)
	_context_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_context_select.add_theme_font_size_override("font_size", 17)
	_context_select.item_selected.connect(_on_context_selected)
	context_box.add_child(_context_select)
	_limits_panel = PanelContainer.new()
	_limits_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_limits_panel.custom_minimum_size = Vector2(240, 0)
	var limits_style := StyleBoxFlat.new()
	limits_style.bg_color = Color(0.957, 0.910, 0.796, 0.9)
	limits_style.border_color = Color(0.541, 0.427, 0.231, 0.5)
	limits_style.set_border_width_all(1)
	limits_style.set_corner_radius_all(8)
	limits_style.content_margin_left = 8.0
	limits_style.content_margin_right = 8.0
	limits_style.content_margin_top = 2.0
	limits_style.content_margin_bottom = 2.0
	_limits_panel.add_theme_stylebox_override("panel", limits_style)
	context_box.add_child(_limits_panel)
	_limits_label = Label.new()
	_limits_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_limits_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_limits_label.custom_minimum_size = Vector2(200, 0)
	_limits_label.add_theme_font_size_override("font_size", 16)
	_limits_label.add_theme_color_override("font_color", AppTheme.INK)
	_limits_panel.add_child(_limits_label)
	_context_hint = Label.new()
	_context_hint.text = "Выберите класс для действий"
	_context_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_context_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_context_hint.custom_minimum_size = Vector2(240, 0)
	_context_hint.add_theme_font_size_override("font_size", 15)
	_context_hint.add_theme_color_override("font_color", AppTheme.INK_SOFT)
	_context_hint.visible = false
	context_box.add_child(_context_hint)

	_search = LineEdit.new()
	_search.placeholder_text = "Поиск по словарю"
	_search.custom_minimum_size = Vector2(0, 80)
	_search.add_theme_font_size_override("font_size", 20)
	_search.text_changed.connect(_refresh)
	_search.text_submitted.connect(func(_text: String) -> void: _open_selected())
	TouchFocus.attach(_search)
	column.add_child(_search)

	_filter_scroll = ScrollContainer.new()
	_filter_scroll.custom_minimum_size = Vector2(0, 200)
	_filter_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(_filter_scroll)
	_filters_box = VBoxContainer.new()
	_filters_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filters_box.add_theme_constant_override("separation", 6)
	_filter_scroll.add_child(_filters_box)

	var list_wrap := Control.new()
	list_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_wrap.custom_minimum_size = Vector2(0, 280)
	column.add_child(list_wrap)
	_list = ItemList.new()
	_list.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.add_theme_font_size_override("font_size", 18)
	list_wrap.add_child(_list)
	var overlay := SwipeListOverlay.new()
	overlay.list = _list
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	list_wrap.add_child(overlay)
	overlay.tapped.connect(func(index: int) -> void: _list.select(index))
	overlay.activated.connect(func(index: int) -> void:
		_list.select(index)
		_open_selected())
	## Долгое нажатие — карточка, как у предметов: дабл-клик на телефоне неудобен.
	overlay.long_pressed.connect(func(index: int) -> void:
		_list.select(index)
		_open_selected())

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	column.add_child(buttons)
	var open_button := Button.new()
	open_button.text = "Открыть"
	open_button.custom_minimum_size = Vector2(0, 80)
	open_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	open_button.add_theme_font_size_override("font_size", 20)
	open_button.pressed.connect(_open_selected)
	buttons.add_child(open_button)
	var custom_button := Button.new()
	custom_button.text = "Своё"
	custom_button.custom_minimum_size = Vector2(130, 80)
	custom_button.add_theme_font_size_override("font_size", 18)
	custom_button.pressed.connect(_open_custom_editor)
	buttons.add_child(custom_button)
	var close_button := Button.new()
	close_button.text = "Закрыть"
	close_button.custom_minimum_size = Vector2(140, 80)
	close_button.add_theme_font_size_override("font_size", 18)
	close_button.pressed.connect(_cancel)
	buttons.add_child(close_button)


func _rebuild_context_options() -> void:
	_context_select.clear()
	if _context_classes.is_empty():
		_context_select.add_item("Без класса")
		_context_select.disabled = true
		_update_context_labels()
		return
	_context_select.disabled = false
	for class_id in _context_classes:
		_context_select.add_item(Rules.class_name_ru(str(class_id)))
	_context_select.select(clampi(_context_index, 0,
			maxi(0, _context_classes.size() - 1)))
	_update_context_labels()


func _update_context_labels() -> void:
	var class_id := _context_class()
	var has_class := not class_id.is_empty()
	if _limits_label != null:
		_limits_label.text = App.spell_limits_text(class_id)
		_limits_label.visible = has_class
	if _limits_panel != null:
		_limits_panel.visible = has_class
	if _context_hint != null:
		_context_hint.visible = not has_class


func _context_class() -> String:
	if _context_classes.is_empty():
		return ""
	return str(_context_classes[clampi(_context_index, 0,
			_context_classes.size() - 1)])


func _on_context_selected(index: int) -> void:
	_context_index = index
	var class_id := _context_class()
	if class_id.is_empty():
		_selected.erase("class")
	else:
		_selected["class"] = [class_id]
	_build_filters()
	_update_context_labels()
	_refresh(_search.text)


func _refresh(text: String) -> void:
	if _list == null:
		return
	_update_context_labels()
	_apply_row_height()
	_list.clear()
	var normalized := ItemDB.normalize(text.strip_edges())
	var exact: Array = []
	var by_synonym: Array = []
	for index in _entries.size():
		var entry: Variant = _entries[index]
		if not (entry is Dictionary):
			continue
		if not _matches_filters(entry):
			continue
		if normalized.is_empty() or _name_matches(entry, normalized):
			exact.append(entry)
		elif _synonym_matches(index, normalized):
			by_synonym.append(entry)
	for entry in exact:
		_add_entry_row(entry)
	for entry in by_synonym:
		_add_entry_row(entry)
	_title.text = "%s (%d)" % [_base_title, _list.item_count]


func _name_matches(entry: Dictionary, normalized: String) -> bool:
	for candidate in [str(entry.get("name", "")), str(entry.get("name_eng", ""))]:
		if ItemDB.normalize(candidate).contains(normalized):
			return true
	return false


func _synonym_matches(index: int, normalized: String) -> bool:
	if index < 0 or index >= _syn_cache.size():
		return false
	var cached: Variant = _syn_cache[index]
	if not (cached is PackedStringArray):
		return false
	for candidate in cached:
		if candidate.contains(normalized):
			return true
	return false


## ItemList не задаёт высоту строки напрямую — добираем её отступом.
func _apply_row_height() -> void:
	var extra := maxi(0, App.ui_row_height - 26)
	_list.add_theme_constant_override("v_separation", int(extra / 2))


func _add_entry_row(entry: Dictionary) -> void:
	var spell_id := str(entry.get("id", ""))
	var context := _context_class()
	var marker := ""
	var highlight := Color(0, 0, 0, 0)
	if not context.is_empty():
		if App.is_spell_pinned(context, spell_id):
			marker = "★ "
			highlight = Color(0.541, 0.427, 0.231, 0.32)
		elif App.character.has_spell("prepared", context, spell_id) \
				or App.character.has_spell("known", context, spell_id):
			marker = "✓ "
			highlight = Color(0.541, 0.427, 0.231, 0.20)
	var parts: Array = [marker + str(entry.get("name", ""))]
	var level := int(entry.get("level", 0))
	parts.append("заговор" if level <= 0 else "%d ур." % level)
	var school := str(entry.get("school", "")).strip_edges()
	if not school.is_empty():
		parts.append(school)
	var source := str(entry.get("source", "")).strip_edges()
	if not source.is_empty():
		parts.append(source)
	if not context.is_empty() and not App.spell_available_for(context, entry):
		parts.append("недоступно")
	var index := _list.add_item(" · ".join(parts))
	_list.set_item_metadata(index, entry)
	if highlight.a > 0.0:
		_list.set_item_custom_bg_color(index, highlight)
	if not context.is_empty() and not App.spell_available_for(context, entry):
		_list.set_item_custom_fg_color(index, AppTheme.INK_SOFT)


func _matches_filters(entry: Dictionary) -> bool:
	for block in FILTER_BLOCKS:
		var key := str(block["key"])
		var selected: Array = _selected.get(key, [])
		if selected.is_empty():
			continue
		if not _entry_matches(entry, key, selected):
			return false
	return true


func _entry_matches(entry: Dictionary, key: String, selected: Array) -> bool:
	match key:
		"level":
			return selected.has(str(int(entry.get("level", 0))))
		"school":
			var school := str(entry.get("school", "")).strip_edges()
			return selected.has(school if not school.is_empty() else "без школы")
		"class":
			var classes: Array = []
			if entry.get("classes") is Array:
				classes = entry.get("classes")
			## Своё заклинание без списка классов доступно всем.
			if classes.is_empty():
				return true
			for value in selected:
				if classes.has(value):
					return true
			return false
		"book":
			var source := str(entry.get("source", "")).strip_edges()
			return selected.has(source if not source.is_empty() else "без книги")
	return true


func _build_filters() -> void:
	if _filters_box == null:
		return
	_clear_children(_filters_box)
	_block_checks.clear()
	_block_chips.clear()
	var options := _filter_options()
	for block in FILTER_BLOCKS:
		var key := str(block["key"])
		var values: Array = options.get(key, [])
		if values.is_empty():
			continue
		_filters_box.add_child(_filter_block(key, str(block["title"]), values))
	if _selected_any():
		var reset := Button.new()
		reset.text = "Сбросить фильтры"
		reset.custom_minimum_size = Vector2(0, 40)
		reset.add_theme_font_size_override("font_size", 14)
		reset.pressed.connect(_clear_filters)
		_filters_box.add_child(reset)


func _filter_options() -> Dictionary:
	var levels := {}
	var schools := {}
	var classes := {}
	var books := {}
	for entry in _entries:
		if not (entry is Dictionary):
			continue
		levels[str(int(entry.get("level", 0)))] = true
		var school := str(entry.get("school", "")).strip_edges()
		schools[school if not school.is_empty() else "без школы"] = true
		var source := str(entry.get("source", "")).strip_edges()
		books[source if not source.is_empty() else "без книги"] = true
		var entry_classes: Array = []
		if entry.get("classes") is Array:
			entry_classes = entry.get("classes")
		for class_id in entry_classes:
			classes[str(class_id)] = true
	var level_values: Array = []
	for level in 10:
		if levels.has(str(level)):
			level_values.append(str(level))
	var school_values: Array = []
	for school in SCHOOL_ORDER:
		if schools.has(school):
			school_values.append(school)
	for school in schools.keys():
		if not school_values.has(str(school)):
			school_values.append(str(school))
	var class_values: Array = []
	for class_id in Rules.classes_order():
		if classes.has(str(class_id)):
			class_values.append(str(class_id))
	var book_values: Array = books.keys()
	book_values.sort()
	return {
		"level": level_values,
		"school": school_values,
		"class": class_values,
		"book": book_values,
	}


func _filter_block(key: String, title: String, values: Array) -> Control:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.95, 0.91, 0.82, 0.45)
	style.border_color = Color(0.541, 0.427, 0.231, 0.35)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	panel.add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	panel.add_child(column)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	column.add_child(header)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", AppTheme.INK)
	header.add_child(label)
	var check := CheckBox.new()
	check.text = "Выбрать все"
	check.add_theme_font_size_override("font_size", 13)
	header.add_child(check)
	_block_checks[key] = check
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 4)
	flow.add_theme_constant_override("v_separation", 4)
	column.add_child(flow)
	var chips: Array = []
	for value in values:
		var label_text := str(value)
		if key == "level":
			label_text = "заговор" if str(value) == "0" else "%s ур." % str(value)
		elif key == "class":
			label_text = Rules.class_name_ru(str(value))
		var chip := _filter_chip(label_text, str(value), key)
		flow.add_child(chip)
		chips.append({"button": chip, "value": str(value)})
	_block_chips[key] = chips
	check.toggled.connect(_on_select_all.bind(key))
	_sync_block_check(key)
	return panel


func _filter_chip(label_text: String, value: String, key: String) -> Button:
	var chip := Button.new()
	chip.text = label_text
	chip.toggle_mode = true
	chip.custom_minimum_size = Vector2(0, 36)
	chip.add_theme_font_size_override("font_size", 13)
	chip.add_theme_stylebox_override("normal",
			_chip_style(Color(0.91, 0.86, 0.74), Color(0.541, 0.427, 0.231, 0.45)))
	chip.add_theme_stylebox_override("hover",
			_chip_style(Color(0.95, 0.90, 0.79), Color(0.541, 0.427, 0.231, 0.65)))
	chip.add_theme_stylebox_override("pressed",
			_chip_style(Color(0.58, 0.46, 0.28), Color(0.42, 0.33, 0.18)))
	chip.add_theme_color_override("font_color", AppTheme.INK)
	chip.add_theme_color_override("font_hover_color", AppTheme.INK)
	chip.add_theme_color_override("font_pressed_color", Color(1, 1, 1))
	var selected: Array = _selected.get(key, [])
	chip.set_pressed_no_signal(selected.has(value))
	chip.toggled.connect(_on_filter_toggled.bind(key, value))
	return chip


func _chip_style(bg: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	return style


func _on_filter_toggled(pressed: bool, key: String, value: String) -> void:
	var list: Array = _selected.get(key, [])
	if pressed:
		if not list.has(value):
			list.append(value)
	else:
		list.erase(value)
	if list.is_empty():
		_selected.erase(key)
	else:
		_selected[key] = list
	if key == "book":
		App.set_spell_book_filters(list)
	_sync_block_check(key)
	_refresh(_search.text)


func _on_select_all(pressed: bool, key: String) -> void:
	var list: Array = []
	for item in _block_chips.get(key, []):
		var button: Button = item["button"]
		var value := str(item["value"])
		button.set_pressed_no_signal(pressed)
		if pressed:
			list.append(value)
	if list.is_empty():
		_selected.erase(key)
	else:
		_selected[key] = list
	if key == "book":
		App.set_spell_book_filters(list)
	_refresh(_search.text)


func _sync_block_check(key: String) -> void:
	var check: Variant = _block_checks.get(key)
	if not (check is CheckBox):
		return
	var chips: Array = _block_chips.get(key, [])
	var all_selected := not chips.is_empty()
	for item in chips:
		if not (item["button"] as Button).button_pressed:
			all_selected = false
			break
	(check as CheckBox).set_pressed_no_signal(all_selected)


func _selected_any() -> bool:
	for key in _selected.keys():
		var list: Variant = _selected[key]
		if list is Array and not list.is_empty():
			return true
	return false


func _clear_filters() -> void:
	_selected.clear()
	App.set_spell_book_filters([])
	_build_filters()
	_refresh(_search.text)


func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


# --- Карточка ---------------------------------------------------------------

func _open_selected() -> void:
	var selected := _list.get_selected_items()
	if selected.is_empty():
		return
	var entry: Variant = _list.get_item_metadata(selected[0])
	if entry is Dictionary:
		_show_card(entry)


func _show_card(entry: Dictionary) -> void:
	if _card == null or not is_instance_valid(_card):
		_card = SpellCard.new()
		_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(_card)
		_card.closed.connect(func() -> void:
			if _card != null:
				_card.queue_free()
				_card = null)
		_card.changed.connect(func() -> void:
			_refresh(_search.text))
	_card.open_view(entry, _context_class())


func _open_custom_editor() -> void:
	if _card == null or not is_instance_valid(_card):
		_show_card({})
	if _card == null:
		return
	_card.open_edit({})


func _cancel() -> void:
	visible = false
	closed.emit()
