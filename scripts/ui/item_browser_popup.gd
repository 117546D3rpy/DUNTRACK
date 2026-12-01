class_name ItemBrowserPopup
extends Control
## Полноэкранный словарь предметов (v1.5): поиск и список всех записей.
## Используется кнопкой «Все» рядом с полем добавления и выбором основы
## для модификатора. Ничего не меняет само — сообщает выбранную запись.

signal chosen(entry: Dictionary)
signal cancelled

const CATEGORY_NAMES := {
	"weapon": "оружие",
	"armor": "доспех",
	"shield": "щит",
	"ammo": "боеприпасы",
	"gear": "снаряжение",
	"tool": "инструмент",
	"magic": "магия",
}

var _title: Label
var _search: LineEdit
var _filter_row: HFlowContainer
var _list: ItemList
var _margin: MarginContainer
var _entries: Array = []
var _selected_tags: Array = []
var _base_title := "Словарь предметов"


func _ready() -> void:
	if _list == null:
		_build()
	visible = false


func open(title: String, entries: Array) -> void:
	if _list == null:
		_build()
	_base_title = title
	_entries = entries
	_selected_tags.clear()
	_build_filters()
	visible = true
	_search.text = ""
	_refresh("")
	_search.grab_focus()
	lift_for_keyboard(_keyboard_canvas_height())


## Сдвиг панели вверх над виртуальной клавиатурой.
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

	_search = LineEdit.new()
	_search.placeholder_text = "Поиск по словарю"
	_search.custom_minimum_size = Vector2(0, 88)
	_search.add_theme_font_size_override("font_size", 20)
	_search.text_changed.connect(_refresh)
	_search.text_submitted.connect(func(_text: String) -> void: _choose_selected())
	column.add_child(_search)

	## Чипы-фильтры по тегам (оружие, доспех, контейнеры…).
	_filter_row = HFlowContainer.new()
	_filter_row.add_theme_constant_override("h_separation", 4)
	_filter_row.add_theme_constant_override("v_separation", 4)
	column.add_child(_filter_row)

	var list_wrap := Control.new()
	list_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_wrap.custom_minimum_size = Vector2(0, 480)
	column.add_child(list_wrap)
	_list = ItemList.new()
	_list.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.add_theme_font_size_override("font_size", 20)
	list_wrap.add_child(_list)
	## ItemList не листается пальцем — оверлей обрабатывает свайп и тап.
	var overlay := SwipeListOverlay.new()
	overlay.list = _list
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	list_wrap.add_child(overlay)
	overlay.tapped.connect(func(index: int) -> void: _list.select(index))
	overlay.activated.connect(func(index: int) -> void:
		_list.select(index)
		_choose_selected())
	## Долгое нажатие — описание предмета, без добавления (v1.8).
	overlay.long_pressed.connect(func(index: int) -> void: _show_entry_info(index))

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	column.add_child(buttons)
	var add_button := Button.new()
	add_button.text = "Добавить"
	add_button.custom_minimum_size = Vector2(0, 88)
	add_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_button.add_theme_font_size_override("font_size", 20)
	add_button.pressed.connect(_choose_selected)
	buttons.add_child(add_button)
	var close_button := Button.new()
	close_button.text = "Закрыть"
	close_button.custom_minimum_size = Vector2(180, 88)
	close_button.add_theme_font_size_override("font_size", 18)
	close_button.pressed.connect(_cancel)
	buttons.add_child(close_button)


func _refresh(text: String) -> void:
	if _list == null:
		return
	_list.clear()
	var norm := ItemDB.normalize(text.strip_edges())
	for entry in _entries:
		if not (entry is Dictionary):
			continue
		var item_name := str(entry.get("name", ""))
		if not norm.is_empty() and not ItemDB.normalize(item_name).contains(norm):
			continue
		if not _matches_tags(entry):
			continue
		var category := str(entry.get("category", ""))
		var suffix := ""
		if CATEGORY_NAMES.has(category):
			suffix = "  ·  " + str(CATEGORY_NAMES[category])
		var index := _list.add_item(item_name + suffix)
		_list.set_item_metadata(index, entry)
	_title.text = "%s (%d)" % [_base_title, _list.item_count]


func _matches_tags(entry: Dictionary) -> bool:
	if _selected_tags.is_empty():
		return true
	var entry_tags: Variant = entry.get("tags", [])
	if not (entry_tags is Array):
		return false
	for tag in _selected_tags:
		if entry_tags.has(tag):
			return true
	return false


func _build_filters() -> void:
	if _filter_row == null:
		return
	_clear_children(_filter_row)
	var available: Array = []
	for entry in _entries:
		if not (entry is Dictionary):
			continue
		var entry_tags: Variant = entry.get("tags", [])
		if not (entry_tags is Array):
			continue
		for tag in entry_tags:
			if not available.has(tag):
				available.append(tag)
	available.sort_custom(_tag_order)
	for tag in available:
		var chip := Button.new()
		chip.text = str(tag)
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
		chip.set_pressed_no_signal(_selected_tags.has(tag))
		chip.toggled.connect(_on_tag_toggled.bind(str(tag)))
		_filter_row.add_child(chip)
	if not available.is_empty():
		var reset := Button.new()
		reset.text = "Сбросить"
		reset.custom_minimum_size = Vector2(0, 36)
		reset.add_theme_font_size_override("font_size", 13)
		reset.pressed.connect(_clear_tags)
		_filter_row.add_child(reset)
	_filter_row.visible = not available.is_empty()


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


func _tag_order(left: Variant, right: Variant) -> bool:
	var left_index := ItemInstance.TAG_VOCABULARY.find(str(left))
	var right_index := ItemInstance.TAG_VOCABULARY.find(str(right))
	if left_index < 0:
		left_index = ItemInstance.TAG_VOCABULARY.size()
	if right_index < 0:
		right_index = ItemInstance.TAG_VOCABULARY.size()
	return left_index < right_index


func _on_tag_toggled(pressed: bool, tag: String) -> void:
	if pressed:
		if not _selected_tags.has(tag):
			_selected_tags.append(tag)
	else:
		_selected_tags.erase(tag)
	_refresh(_search.text)


func _clear_tags() -> void:
	_selected_tags.clear()
	_build_filters()
	_refresh(_search.text)


func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


func _choose_selected() -> void:
	var selected := _list.get_selected_items()
	if selected.is_empty():
		return
	var entry: Variant = _list.get_item_metadata(selected[0])
	if not (entry is Dictionary):
		return
	visible = false
	chosen.emit(entry)


## Полноэкранная карточка описания (v1.8): читать, не добавляя в инвентарь.
func _show_entry_info(index: int) -> void:
	var entry: Variant = _list.get_item_metadata(index)
	if not (entry is Dictionary):
		return
	var overlay := Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(640, 0)
	center.add_child(panel)
	var panel_margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		panel_margin.add_theme_constant_override("margin_" + side, 12)
	panel.add_child(panel_margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel_margin.add_child(column)

	var title := Label.new()
	title.theme_type_variation = "HeaderLabel"
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_font_size_override("font_size", 24)
	title.text = str(entry.get("name", ""))
	column.add_child(title)

	var meta := str(CATEGORY_NAMES.get(str(entry.get("category", "")), ""))
	if bool(entry.get("custom", false)):
		meta = "Свой предмет" + (" · " + meta if not meta.is_empty() else "")
	if entry.get("rarity") != null and str(entry.get("rarity", "")) != "":
		meta += " · " + str(entry.get("rarity"))
	if not meta.is_empty():
		column.add_child(_meta_label(meta))

	var scroll := AutoScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 420)
	column.add_child(scroll)
	var body := ScrollSwipe.new()
	body.scroll = scroll
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)

	var description := str(entry.get("description", "")).strip_edges()
	if description.is_empty():
		description = "Без описания"
	body.add_child(_meta_label(description))
	if not str(entry.get("formula", "")).is_empty():
		body.add_child(_meta_label("Формула: " + str(entry.get("formula", ""))))
	body.add_child(_meta_label("Требует настройки: " \
			+ ("да" if bool(entry.get("attunement", false)) else "нет")))
	body.add_child(_meta_label("Цена: " + _price_text(entry.get("price_cp")) \
			+ " · Вес: " + _weight_text(entry.get("weight_lb"))))

	## Свой предмет удаляется из локальной библиотеки прямо из карточки (v1.9).
	if bool(entry.get("custom", false)):
		var delete := Button.new()
		delete.text = "Удалить из библиотеки"
		delete.theme_type_variation = "DangerButton"
		delete.custom_minimum_size = Vector2(0, 88)
		delete.add_theme_font_size_override("font_size", 20)
		delete.pressed.connect(func() -> void:
			var entry_id := str(entry.get("id", ""))
			App.delete_custom_item(entry_id)
			_forget_entry(entry_id)
			_refresh(_search.text)
			overlay.queue_free())
		column.add_child(delete)

	var close := Button.new()
	close.text = "Ок"
	close.custom_minimum_size = Vector2(0, 88)
	close.add_theme_font_size_override("font_size", 22)
	close.pressed.connect(func() -> void:
		overlay.queue_free())
	column.add_child(close)


## Убирает удалённую запись из показанного списка без повторного открытия.
func _forget_entry(entry_id: String) -> void:
	for index in range(_entries.size() - 1, -1, -1):
		var value: Variant = _entries[index]
		if value is Dictionary and str(value.get("id", "")) == entry_id:
			_entries.remove_at(index)


func _meta_label(text: String) -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 18)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = text
	return label


func _price_text(price_cp: Variant) -> String:
	if price_cp == null:
		return "—"
	var value := float(price_cp)
	if value >= 100.0:
		var gold := value / 100.0
		if is_equal_approx(gold, roundf(gold)):
			return "%d зм" % int(roundf(gold))
		return "%.2f зм" % gold
	if value >= 10.0:
		return "%.1f см" % (value / 10.0)
	return "%d мм" % int(value)


func _weight_text(weight_lb: Variant) -> String:
	if weight_lb == null:
		return "—"
	var value := float(weight_lb)
	if is_equal_approx(value, roundf(value)):
		return "%d фнт" % int(roundf(value))
	return "%.2f фнт" % value


func _cancel() -> void:
	visible = false
	cancelled.emit()
