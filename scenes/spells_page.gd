extends Control
## Вкладка «Заклинания» (v1.15): мои заклинания по уровням, счётчики
## подготовки по классам, книга волшебника, переподготовка и словарь.

var _column: VBoxContainer
var _banner: PanelContainer
var _banner_label: Label
var _counters: HFlowContainer
var _buttons_row: HFlowContainer
var _book_button: Button
var _prepare_button: Button
var _list_box: VBoxContainer
var _empty_label: Label
var _browser: SpellBrowserPopup
var _hint_acknowledged := false


func _ready() -> void:
	_build()
	App.changed.connect(_refresh)
	_refresh()


func _build() -> void:
	var scroll := AutoScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(scroll)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 6)
	scroll.add_child(margin)

	_column = ScrollSwipe.new()
	_column.scroll = scroll
	_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_column.add_theme_constant_override("separation", 8)
	margin.add_child(_column)

	_build_banner()
	_build_header()
	_list_box = VBoxContainer.new()
	_list_box.add_theme_constant_override("separation", 8)
	_column.add_child(_list_box)
	_empty_label = _hint("Откройте переподготовку и добавьте заклинания.")
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_label.custom_minimum_size.x = 240
	_column.add_child(_empty_label)


func _build_banner() -> void:
	_banner = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.95, 0.88, 0.66, 0.85)
	style.border_color = AppTheme.BRASS
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	_banner.add_theme_stylebox_override("panel", style)
	_banner.visible = false
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_banner.add_child(row)
	_banner_label = Label.new()
	_banner_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_banner_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_label.add_theme_font_size_override("font_size", 17)
	_banner_label.add_theme_color_override("font_color", AppTheme.INK)
	row.add_child(_banner_label)
	var choose := Button.new()
	choose.text = "Выбрать"
	choose.custom_minimum_size = Vector2(130, 56)
	choose.add_theme_font_size_override("font_size", 17)
	choose.pressed.connect(_on_banner_choose)
	row.add_child(choose)
	var hide := Button.new()
	hide.text = "Скрыть"
	hide.custom_minimum_size = Vector2(100, 56)
	hide.add_theme_font_size_override("font_size", 17)
	hide.pressed.connect(_on_banner_hide)
	row.add_child(hide)
	_column.add_child(_banner)


func _build_header() -> void:
	var panel := PanelContainer.new()
	_column.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	margin.add_child(column)
	column.add_child(_title("Мои заклинания"))

	_counters = HFlowContainer.new()
	_counters.add_theme_constant_override("h_separation", 6)
	_counters.add_theme_constant_override("v_separation", 4)
	column.add_child(_counters)

	_buttons_row = HFlowContainer.new()
	_buttons_row.add_theme_constant_override("h_separation", 6)
	_buttons_row.add_theme_constant_override("v_separation", 6)
	column.add_child(_buttons_row)
	_book_button = _action_button("Книга", _open_book)
	_buttons_row.add_child(_book_button)
	_prepare_button = _action_button("Переподготовить", _open_reprepare)
	_buttons_row.add_child(_prepare_button)
	_buttons_row.add_child(_action_button("+ Своё", _create_custom_spell))


func _refresh() -> void:
	if App.character == null:
		return
	_refresh_banner()
	_refresh_counters()
	_refresh_buttons()
	_rebuild_list()


func _refresh_banner() -> void:
	if _hint_acknowledged:
		_banner.visible = false
		return
	var pending := App.pending_spell_levels()
	if pending.is_empty():
		_banner.visible = false
		return
	var parts: Array = []
	for class_id in pending.keys():
		parts.append("%s %d" % [Rules.class_name_ru(str(class_id)),
				int(pending[class_id])])
	_banner_label.text = "Проверьте новые заклинания: " + ", ".join(parts)
	_banner.visible = true


func _on_banner_choose() -> void:
	_hint_acknowledged = true
	_banner.visible = false
	var class_id := ""
	var pending := App.pending_spell_levels()
	if not pending.is_empty():
		class_id = str(pending.keys()[0])
	App.mark_spell_levels_seen()
	_open_dictionary(class_id, "Новые заклинания", true)


func _on_banner_hide() -> void:
	_hint_acknowledged = true
	_banner.visible = false
	App.mark_spell_levels_seen()


func _refresh_counters() -> void:
	_clear(_counters)
	for class_id in App.casting_classes():
		var class_label := Rules.class_name_ru(class_id)
		var label_text := ""
		if App.uses_preparation(class_id):
			label_text = "%s %d/%d" % [class_label,
					App.prepared_count(class_id), App.prepared_limit(class_id)]
		else:
			var limit := App.known_limit(class_id)
			if limit >= 0:
				label_text = "%s: известно %d/%d" % [class_label,
						App.known_spell_count(class_id), limit]
			else:
				label_text = "%s: известно %d" % [class_label,
						App.known_spell_count(class_id)]
		var cantrip_limit := App.cantrips_limit(class_id)
		var cantrip_count := App.cantrips_count(class_id)
		if cantrip_limit > 0 or cantrip_count > 0:
			label_text += " · заговоры %d/%d" % [cantrip_count, cantrip_limit]
		_counters.add_child(_counter_chip(label_text))
	if _counters.get_child_count() == 0:
		var hint := _hint("Нет классов с заклинаниями — выберите класс в настройках.")
		hint.custom_minimum_size.x = 240
		hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_counters.add_child(hint)


func _refresh_buttons() -> void:
	var has_book := false
	var has_prepared := false
	for class_id in App.casting_classes():
		if App.has_spellbook(class_id):
			has_book = true
		if App.uses_preparation(class_id):
			has_prepared = true
	_book_button.visible = has_book
	_prepare_button.visible = has_prepared


## Класс для действий по умолчанию: первый кастер персонажа.
func _default_class() -> String:
	var classes := App.casting_classes()
	return str(classes[0]) if not classes.is_empty() else ""


func _book_class() -> String:
	for class_id in App.casting_classes():
		if App.has_spellbook(class_id):
			return str(class_id)
	return ""


func _prepared_class() -> String:
	for class_id in App.casting_classes():
		if App.uses_preparation(class_id):
			return str(class_id)
	return ""


# --- Список -----------------------------------------------------------------

func _rebuild_list() -> void:
	_clear(_list_box)
	var items := _my_spells()
	_empty_label.visible = items.is_empty()
	if items.is_empty():
		_empty_label.text = "Откройте переподготовку и добавьте заклинания." \
				if not App.casting_classes().is_empty() \
				else "Выберите класс с заклинаниями в настройках."
		return
	var groups := {}
	for item in items:
		var level := int((item["entry"] as Dictionary).get("level", 0))
		if not groups.has(level):
			groups[level] = []
		groups[level].append(item)
	for level in range(0, 10):
		if not groups.has(level):
			continue
		_list_box.add_child(_level_block(level, groups[level]))


## Только подготовленные (или известные) и закреплённые подклассом.
func _my_spells() -> Array:
	var seen := {}
	var result: Array = []
	for class_id in App.casting_classes():
		var fixed := App.pinned_spells(class_id)
		var ids: Array = []
		if App.uses_preparation(class_id):
			ids = App.character.spell_list("prepared", class_id)
		else:
			ids = App.character.spell_list("known", class_id)
		for spell_id in fixed:
			if not ids.has(spell_id):
				ids.append(spell_id)
		for spell_id in ids:
			var key := str(spell_id)
			if seen.has(key):
				continue
			var entry := App.spell_by_id(key)
			if entry.is_empty():
				continue
			seen[key] = true
			result.append({
				"entry": entry,
				"class_id": str(class_id),
				"always": fixed.has(key),
			})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var left := a["entry"] as Dictionary
		var right := b["entry"] as Dictionary
		var left_level := int(left.get("level", 0))
		var right_level := int(right.get("level", 0))
		if left_level != right_level:
			return left_level < right_level
		return str(left.get("name", "")) < str(right.get("name", ""))
	)
	return result


func _level_block(level: int, items: Array) -> Control:
	## Как панели основной страницы трекера: обычный пергамент темы.
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	margin.add_child(column)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	column.add_child(header)
	var title := _title("Заговоры" if level <= 0 else "%d-й уровень" % level)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 17)
	header.add_child(title)
	var rail := _level_slot_rail(level)
	if rail != null:
		## Рельса прижата к правому краю, как остальные рельсы приложения.
		rail.size_flags_horizontal = Control.SIZE_SHRINK_END
		rail.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		header.add_child(rail)

	for item in items:
		column.add_child(_spell_row(item))
	return panel


## Горизонтальная рельса ячеек уровня справа от заголовка.
## Значение применяется только по отпусканию (change_committed).
func _level_slot_rail(level: int) -> HorizontalRail:
	if level <= 0:
		return null
	var character: CharacterState = App.character
	var maximums := Rules.spell_slots(character.classes, character.class_subclasses)
	var index := level - 1
	var maximum := 0
	if index >= 0 and index < maximums.size():
		maximum = int(maximums[index])
	var pact := Rules.pact_magic(character.class_level("warlock"))
	var pact_level := int(pact.get("level", 0))
	var pact_count := int(pact.get("count", 0))
	## Если обычных ячеек уровня нет, но договор их покрывает — рельса договора.
	var is_pact := false
	if maximum <= 0:
		if pact_count <= 0 or pact_level < level:
			return null
		maximum = pact_count
		is_pact = true
	var rail := HorizontalRail.new()
	var current := character.pact_remaining(maximum) if is_pact \
			else character.slot_remaining(index, maximum)
	rail.setup(maximum, current)
	rail.set_thickness(App.rail_thickness)
	rail.set_vibration_strength(App.vibration)
	rail.set_fit_width(minf(280.0, get_viewport_rect().size.x * 0.55))
	rail.change_committed.connect(func(value: int) -> void:
		if is_pact:
			App.set_pact_remaining(maximum, value)
		else:
			App.set_slot_remaining(index, maximum, value))
	return rail


func _first_casting_class() -> String:
	var classes := App.casting_classes()
	return str(classes[0]) if not classes.is_empty() else ""


func _spell_row(item: Dictionary) -> Control:
	var entry: Dictionary = item["entry"]
	var class_id := str(item["class_id"])
	var button := Button.new()
	button.custom_minimum_size = Vector2(0, App.ui_row_height)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_stylebox_override("normal",
			_row_style(Color(0.957, 0.910, 0.796, 0.55),
					Color(0.541, 0.427, 0.231, 0.35)))
	button.add_theme_stylebox_override("hover",
			_row_style(Color(0.976, 0.941, 0.847, 0.75),
					Color(0.541, 0.427, 0.231, 0.6)))
	button.add_theme_stylebox_override("pressed",
			_row_style(Color(0.910, 0.847, 0.690, 0.8), AppTheme.BRASS))
	button.pressed.connect(_open_card.bind(entry, class_id))

	var content := HBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_theme_constant_override("separation", 2)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(content)

	var text_column := VBoxContainer.new()
	text_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_column.add_theme_constant_override("separation", 2)
	text_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(text_column)
	var name_label := Label.new()
	name_label.text = str(entry.get("name", ""))
	name_label.add_theme_font_size_override("font_size", 17)
	name_label.add_theme_color_override("font_color", AppTheme.INK)
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_column.add_child(name_label)
	var meta_parts: Array = [SpellCard.components_short(entry)]
	var formula := Rules.spell_formula_text(entry, App.character, class_id)
	if not formula.is_empty():
		meta_parts.append(formula)
	meta_parts.append(Rules.class_name_ru(class_id))
	var meta := Label.new()
	meta.text = " · ".join(meta_parts)
	meta.add_theme_font_size_override("font_size", 13)
	meta.add_theme_color_override("font_color", AppTheme.INK_SOFT)
	meta.clip_text = true
	meta.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_column.add_child(meta)

	if bool(item.get("always", false)):
		var star := Label.new()
		star.text = "★"
		star.add_theme_font_size_override("font_size", 16)
		star.add_theme_color_override("font_color", AppTheme.BRASS)
		star.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		star.size_flags_horizontal = Control.SIZE_SHRINK_END
		star.custom_minimum_size = Vector2(20, 0)
		star.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(star)
	return button


func _row_style(bg: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	return style


# --- Действия ---------------------------------------------------------------

func _open_dictionary(class_id: String = "", title: String = "Словарь заклинаний",
		class_filter: bool = false) -> void:
	if class_id.is_empty():
		class_id = _default_class()
	_open_browser(title, class_id, null, class_id if class_filter else "")


func _open_book() -> void:
	var class_id := _book_class()
	var entries: Array = []
	for spell_id in App.character.spell_list("spellbook", class_id):
		var entry := App.spell_by_id(str(spell_id))
		if not entry.is_empty():
			entries.append(entry)
	_open_browser("Книга заклинаний", class_id, entries)


func _open_reprepare() -> void:
	var class_id := _prepared_class()
	var fixed := App.pinned_spells(class_id)
	var entries: Array = []
	for entry in App.spell_library_entries():
		if not (entry is Dictionary):
			continue
		if fixed.has(str(entry.get("id", ""))):
			continue
		if App.spell_available_for(class_id, entry):
			entries.append(entry)
	_open_browser("Переподготовка", class_id, entries)


func _open_browser(title: String, class_id: String, entries: Variant = null,
		class_filter: String = "") -> void:
	if _browser != null and is_instance_valid(_browser):
		_browser.queue_free()
	_browser = SpellBrowserPopup.new()
	_browser.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_browser)
	_browser.closed.connect(func() -> void:
		if _browser != null:
			_browser.queue_free()
			_browser = null)
	var library: Array = App.spell_library_entries() if entries == null else entries
	_browser.open(title, library, class_id, class_filter)


func _open_card(entry: Dictionary, class_id: String) -> void:
	var card := SpellCard.new()
	card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(card)
	card.closed.connect(func() -> void: card.queue_free())
	card.open_view(entry, class_id)


func _create_custom_spell() -> void:
	var card := SpellCard.new()
	card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(card)
	card.closed.connect(func() -> void: card.queue_free())
	card.open_edit({})


# --- Служебное --------------------------------------------------------------

func _action_button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 64)
	button.add_theme_font_size_override("font_size", 18)
	button.pressed.connect(action)
	return button


func _counter_chip(text: String) -> Control:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.957, 0.910, 0.796, 0.6)
	style.border_color = Color(0.541, 0.427, 0.231, 0.4)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	panel.add_theme_stylebox_override("panel", style)
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", AppTheme.INK)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(label)
	return panel


func _title(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = "HeaderLabel"
	label.add_theme_font_size_override("font_size", 22)
	return label


func _hint(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", AppTheme.INK_SOFT)
	return label


func _clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
