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
var _filter_scroll: ScrollContainer
var _filters_box: VBoxContainer
var _list: ItemList
var _margin: MarginContainer
var _entries: Array = []
## Нормализованные синонимы каждой записи, параллельно _entries.
var _syn_cache: Array = []
## Выбранные значения фильтров: ключ блока → массив меток.
var _selected: Dictionary = {}
var _block_checks: Dictionary = {}
var _block_chips: Dictionary = {}
var _base_title := "Словарь предметов"

## Блоки фильтров: внутри блока варианты по ИЛИ, между блоками — по И.
const FILTER_BLOCKS := [
	{"key": "rarity", "title": "Редкость"},
	{"key": "type", "title": "Тип предмета"},
	{"key": "attunement", "title": "Настройка"},
	{"key": "consumable", "title": "Расходуемый при использовании"},
	{"key": "charges", "title": "Есть заряды"},
	{"key": "curse", "title": "Проклятие"},
]

## Порядок чипов редкости; «базовый» — все немагические базы.
const RARITY_ORDER := ["обычный", "необычный", "редкий", "очень редкий",
		"легендарный", "артефакт", "редкость не определена",
		"редкость варьируется", "базовый"]

## Порядок типов: сверху общий тип, ниже его подтипы (плоский список).
const TYPE_ORDER := [
		"оружие", "рукопашное оружие", "простое рукопашное оружие",
		"воинское рукопашное оружие", "экзотическое рукопашное оружие",
		"дальнобойное оружие", "простое дальнобойное оружие",
		"воинское дальнобойное оружие", "экзотическое дальнобойное оружие",
		"огнестрельное оружие",
		"доспех", "лёгкий доспех", "средний доспех", "тяжёлый доспех",
		"щит",
		"фокусировка", "магическая фокусировка", "волшебная палочка", "жезл",
		"посох", "кристалл", "сфера",
		"священный символ", "амулет", "эмблема", "реликварий",
		"фокусировка друида", "веточка омелы", "тотем",
		"тисовая палочка",
		"кольцо", "свиток", "зелье", "боеприпасы", "чудесный предмет",
		"снаряжение", "метательное", "инструмент", "расходуемый предмет",
		"магический предмет"]


func _ready() -> void:
	if _list == null:
		_build()
	visible = false


func open(title: String, entries: Array) -> void:
	if _list == null:
		_build()
	_base_title = title
	_entries = entries
	_syn_cache.clear()
	for entry in _entries:
		if entry is Dictionary:
			_syn_cache.append(ItemDB.normalized_synonyms(entry))
		else:
			_syn_cache.append(PackedStringArray())
	_selected.clear()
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

	## Фильтры — отдельными блоками в прокручиваемой области.
	_filter_scroll = ScrollContainer.new()
	_filter_scroll.custom_minimum_size = Vector2(0, 220)
	_filter_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_filter_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(_filter_scroll)
	_filters_box = VBoxContainer.new()
	_filters_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filters_box.add_theme_constant_override("separation", 6)
	_filter_scroll.add_child(_filters_box)

	var list_wrap := Control.new()
	list_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_wrap.custom_minimum_size = Vector2(0, 300)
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
	## Единая высота строк списков: ItemList добирает её отступом.
	var extra := maxi(0, App.ui_row_height - 30)
	_list.add_theme_constant_override("v_separation", int(extra / 2))
	_list.clear()
	var norm := ItemDB.normalize(text.strip_edges())
	## Сначала совпадения по названию, ниже — по синонимам (скрытое поле).
	var exact: Array = []
	var by_synonym: Array = []
	for index in _entries.size():
		var entry: Variant = _entries[index]
		if not (entry is Dictionary):
			continue
		if not _matches_filters(entry):
			continue
		if norm.is_empty() or _name_matches(entry, norm):
			exact.append(entry)
		elif _synonym_matches(index, norm):
			by_synonym.append(entry)
	for entry in exact:
		_add_entry_row(entry)
	for entry in by_synonym:
		_add_entry_row(entry)
	_title.text = "%s (%d)" % [_base_title, _list.item_count]


## Совпадение по собственным именам записи: русское, английское, алиасы.
func _name_matches(entry: Dictionary, norm: String) -> bool:
	for candidate in _name_candidates(entry):
		if ItemDB.normalize(candidate).contains(norm):
			return true
	return false


func _name_candidates(entry: Dictionary) -> Array:
	var result: Array = [str(entry.get("name", "")), str(entry.get("name_eng", ""))]
	var aliases: Variant = entry.get("aliases")
	if aliases is Array:
		for alias in aliases:
			result.append(str(alias))
	return result


func _synonym_matches(index: int, norm: String) -> bool:
	if index < 0 or index >= _syn_cache.size():
		return false
	var synonyms: Variant = _syn_cache[index]
	if not (synonyms is PackedStringArray):
		return false
	for candidate in synonyms:
		if candidate.contains(norm):
			return true
	return false


func _add_entry_row(entry: Dictionary) -> void:
	var item_name := str(entry.get("name", ""))
	var suffix := ""
	var type_name := _item_type_of(entry)
	if not type_name.is_empty():
		suffix = "  ·  " + type_name
	var index := _list.add_item(item_name + suffix)
	_list.set_item_metadata(index, entry)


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
		"rarity":
			var is_base := _is_base_entry(entry)
			if selected.has("базовый") and is_base:
				return true
			if is_base:
				return false
			return selected.has(_rarity_label(entry))
		"type":
			var path := _type_path(entry)
			for value in selected:
				if path.has(value):
					return true
			return false
		"attunement":
			return selected.has("требуется" if bool(entry.get("attunement", false))
					else "не требуется")
		"consumable":
			return selected.has("да" if bool(entry.get("consumable", false)) else "нет")
		"charges":
			var maximum: Variant = entry.get("charges_max")
			var has_charges := maximum != null and int(maximum) > 0
			return selected.has("да" if has_charges else "нет")
		"curse":
			return selected.has("да" if bool(entry.get("cursed", false)) else "нет")
	return true


## «Базовый» — немагическая запись без редкости и без правила улучшения.
func _is_base_entry(entry: Dictionary) -> bool:
	return str(entry.get("category", "")) != "magic" \
			and _rarity_text(entry).is_empty() \
			and ItemInstance.modifier_of(entry).is_empty()


## Редкость может быть null — str(null) даёт «<null>», поэтому проверяем явно.
func _rarity_text(entry: Dictionary) -> String:
	var raw: Variant = entry.get("rarity")
	if raw == null:
		return ""
	return str(raw).strip_edges()


func _rarity_label(entry: Dictionary) -> String:
	var rarity := _rarity_text(entry)
	if rarity == "разная":
		return "редкость варьируется"
	if rarity.is_empty():
		return "редкость не определена"
	return rarity


## Путь типа из базы: выбор родителя находит все подтипы.
## У старых записей пути нет — считаем типом сам лист.
func _type_path(entry: Dictionary) -> Array:
	var raw: Variant = entry.get("type_path")
	if raw is Array and not raw.is_empty():
		return raw
	var item_type := _item_type_of(entry)
	return [item_type] if not item_type.is_empty() else []


## Тип предмета: поле сборки, для своих предметов — по категории.
func _item_type_of(entry: Dictionary) -> String:
	var raw: Variant = entry.get("item_type")
	var item_type := "" if raw == null else str(raw).strip_edges()
	if not item_type.is_empty():
		return item_type
	match str(entry.get("category", "")):
		"weapon":
			return "оружие"
		"armor":
			return "доспех"
		"shield":
			return "щит"
		"ammo":
			return "аммуниция"
		"tool":
			return "инструмент"
		"consumable":
			return "расходуемый предмет"
		"magic":
			return "магический предмет"
	return "снаряжение"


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


## Доступные значения каждого блока — только реально встречающиеся.
func _filter_options() -> Dictionary:
	var rarity_present := {}
	var type_present := {}
	var has_base := false
	for entry in _entries:
		if not (entry is Dictionary):
			continue
		if _is_base_entry(entry):
			has_base = true
		else:
			rarity_present[_rarity_label(entry)] = true
		for value in _type_path(entry):
			type_present[str(value)] = true
	var rarities: Array = []
	for label in RARITY_ORDER:
		if rarity_present.has(label) or (label == "базовый" and has_base):
			rarities.append(label)
	var types: Array = type_present.keys()
	types.sort_custom(_type_order)
	return {
		"rarity": rarities,
		"type": types,
		"attunement": ["требуется", "не требуется"],
		"consumable": ["да", "нет"],
		"charges": ["да", "нет"],
		"curse": ["да", "нет"],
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
		var chip := _filter_chip(str(value), key)
		flow.add_child(chip)
		chips.append(chip)
	_block_chips[key] = chips
	check.toggled.connect(_on_select_all.bind(key))
	_sync_block_check(key)
	return panel


func _filter_chip(value: String, key: String) -> Button:
	var chip := Button.new()
	chip.text = value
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


func _type_order(left: Variant, right: Variant) -> bool:
	var left_index := TYPE_ORDER.find(str(left))
	var right_index := TYPE_ORDER.find(str(right))
	if left_index < 0:
		left_index = TYPE_ORDER.size()
	if right_index < 0:
		right_index = TYPE_ORDER.size()
	if left_index == right_index:
		return str(left) < str(right)
	return left_index < right_index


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
	_sync_block_check(key)
	_refresh(_search.text)


func _on_select_all(pressed: bool, key: String) -> void:
	var list: Array = []
	for chip in _block_chips.get(key, []):
		var button: Button = chip
		button.set_pressed_no_signal(pressed)
		if pressed:
			list.append(button.text)
	if list.is_empty():
		_selected.erase(key)
	else:
		_selected[key] = list
	_refresh(_search.text)


func _sync_block_check(key: String) -> void:
	var check: Variant = _block_checks.get(key)
	if not (check is CheckBox):
		return
	var chips: Array = _block_chips.get(key, [])
	var all_selected := not chips.is_empty()
	for chip in chips:
		if not (chip as Button).button_pressed:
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
	_build_filters()
	_refresh(_search.text)


func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


## Строка об основе улучшения, как в базе данных сайта:
## «Улучшение доспеха (лёгкий, средний или тяжёлый доспех)».
func base_info_line(entry: Dictionary) -> String:
	var modifier := ItemInstance.modifier_of(entry)
	if modifier.is_empty():
		return ""
	var target_name: Variant = {
		"weapon": "оружия",
		"armor": "доспеха",
		"shield": "щита",
		"ammo": "боеприпасов",
		"focus": "фокуса",
	}.get(str(modifier.get("target", "")))
	if target_name == null:
		return ""
	var line := "Улучшение " + str(target_name)
	var base_label := str(modifier.get("base_label", ""))
	if not base_label.is_empty():
		line += " (" + base_label + ")"
	return line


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

	var meta := _item_type_of(entry)
	if bool(entry.get("custom", false)):
		meta = "Свой предмет" + (" · " + meta if not meta.is_empty() else "")
	if entry.get("rarity") != null and str(entry.get("rarity", "")) != "":
		meta += " · " + str(entry.get("rarity"))
	if not meta.is_empty():
		column.add_child(_meta_label(meta))
	var base_line := base_info_line(entry)
	if not base_line.is_empty():
		column.add_child(_meta_label(base_line))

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
