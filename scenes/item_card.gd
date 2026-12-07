extends Control
## Карточка предмета и редактор своего предмета в одном окне.

signal closed

const CATEGORY_NAMES := {
	"weapon": "Оружие",
	"armor": "Доспех",
	"shield": "Щит",
	"ammo": "Боеприпасы",
	"consumable": "Расходуемый",
	"tool": "Инструмент",
	"gear": "Снаряжение",
	"magic": "Магический предмет",
}

## Теги иерархии типов: тип уже показан в шапке, отдельные чипы не нужны.
const TYPE_TAGS := {
	"Оружие": true, "Простое оружие": true, "Воинское оружие": true,
	"Экзотическое оружие": true, "Рукопашное оружие": true,
	"Дальнобойное оружие": true, "Огнестрельное оружие": true,
	"Доспех": true, "Лёгкий доспех": true, "Средний доспех": true,
	"Тяжёлый доспех": true, "Щит": true,
	"Магическая фокусировка": true, "Фокусировка друидов": true,
	"Священный символ": true, "Боеприпасы": true, "Снаряжение": true,
}

var _body: VBoxContainer
var _scroll: ScrollContainer
var _buttons: VBoxContainer
var _message: Label

var _item: ItemInstance
var _mode := "view"
var _is_new := false
var _editor_effects: Dictionary = {}
var _editor_category := "gear"

var _edit_name: LineEdit
var _edit_description: TextEdit
var _edit_formula: LineEdit
var _edit_attune: HorizontalRail
var _edit_price: LineEdit
var _edit_weight: LineEdit
var _edit_consumable: HorizontalRail
var _edit_charges: LineEdit
var _edit_charges_row: HBoxContainer
var _edit_has_charges: HorizontalRail
var _copy_box: VBoxContainer
var _copy_search: LineEdit
var _copy_results: VBoxContainer
var _edit_magic_level: int = 0
var _editor_magic_buttons: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(640, 0)
	panel.add_theme_stylebox_override("panel", _card_style())
	center.add_child(panel)

	var margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	panel.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	_scroll = AutoScrollContainer.new()
	_scroll.custom_minimum_size = Vector2(0, 400)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_scroll)

	_body = ScrollSwipe.new()
	_body.scroll = _scroll
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 8)
	_scroll.add_child(_body)

	_message = Label.new()
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.add_theme_color_override("font_color", AppTheme.DANGER)
	_message.visible = false
	column.add_child(_message)

	_buttons = VBoxContainer.new()
	_buttons.add_theme_constant_override("separation", 4)
	column.add_child(_buttons)


func open_view(item: ItemInstance) -> void:
	_item = item
	_mode = "view"
	_is_new = false
	_rebuild()


func open_edit(item: ItemInstance) -> void:
	_item = item
	_mode = "edit"
	_is_new = false
	_editor_effects = item.effects.duplicate(true)
	_editor_category = item.category
	item.sync_magic_bonus()
	_edit_magic_level = item.magic_bonus
	_rebuild()


func open_new(initial_name: String) -> void:
	var item := ItemInstance.new()
	item.id = ItemInstance.new_id()
	item.name = initial_name
	item.category = "gear"
	item.effects = ItemInstance.default_effects()
	_item = item
	_mode = "edit"
	_is_new = true
	_editor_effects = ItemInstance.default_effects()
	_editor_category = "gear"
	_edit_magic_level = 0
	_rebuild()


func _rebuild() -> void:
	_clear(_body)
	_clear(_buttons)
	_message.visible = false
	if _mode == "edit":
		_build_editor()
	else:
		_build_view()


func _card_style() -> StyleBoxFlat:
	return AppTheme.parchment_style(10)


## Теги-чипы в карточке предмета.
func _tags_row(tags: Array) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 4)
	row.add_theme_constant_override("v_separation", 4)
	for tag in tags:
		row.add_child(_tag_chip(str(tag)))
	return row


## Теги-свойства без иерархии типов (Метательное, Контейнеры, Товары…).
func _visible_tags() -> Array:
	var result: Array = []
	var type_low := _item.item_type.to_lower()
	for tag in _item.tags:
		var text := str(tag)
		if TYPE_TAGS.has(text) or text.to_lower() == type_low:
			continue
		result.append(tag)
	return result


func _tag_chip(text: String) -> Control:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.541, 0.427, 0.231, 0.16)
	style.border_color = Color(0.541, 0.427, 0.231, 0.55)
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 3.0
	style.content_margin_bottom = 3.0
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", AppTheme.INK)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(label)
	return panel


# --- Просмотр ---------------------------------------------------------------

func _build_view() -> void:
	_scroll.custom_minimum_size = Vector2(0, 400)
	_body.add_child(_heading(_item.name, 28))
	var meta := _item.item_type.strip_edges()
	if meta.is_empty():
		meta = str(CATEGORY_NAMES.get(_item.category, _item.category))
	if _item.rarity != null and not str(_item.rarity).is_empty():
		meta += " · " + str(_item.rarity)
	_body.add_child(_text_label(meta, 18, AppTheme.INK_SOFT))
	if not _item.tags.is_empty():
		var visible_tags := _visible_tags()
		if not visible_tags.is_empty():
			_body.add_child(_tags_row(visible_tags))

	var description := _item.description.strip_edges()
	if description.is_empty():
		description = "Без описания"
	_body.add_child(_text_label(description, 18, AppTheme.INK))

	if not _item.formula.is_empty():
		_body.add_child(_text_label("Формула: " + _item.formula, 18, AppTheme.INK))
	_body.add_child(_text_label("Требует настройки: " + ("да" if _item.attunement else "нет"), 18, AppTheme.INK))
	if _item.attunement:
		_body.add_child(_text_label("Настройка: " + ("есть" if _item.attuned else "нет"),
				18, AppTheme.INK))
	_body.add_child(_text_label("Цена: " + _price_text(_item.price_cp), 18, AppTheme.INK))
	if _item.container:
		_body.add_child(_text_label("Вес: " + _weight_text(_item.inventory_weight()),
				18, AppTheme.INK))
	else:
		_body.add_child(_text_label("Вес: " + _weight_text(_item.weight_lb),
				18, AppTheme.INK))
	if _item.container and _item.has_contents():
		_body.add_child(_text_label("Содержимое:", 18, AppTheme.INK_SOFT))
		for child in _item.contents:
			if child is ItemInstance:
				var line := "• %s" % child.name
				if child.count > 1:
					line += " ×%d" % child.count
				_body.add_child(_text_label(line, 17, AppTheme.INK))

	var count_row := HBoxContainer.new()
	count_row.add_theme_constant_override("separation", 6)
	_body.add_child(count_row)
	var count_title := Label.new()
	count_title.text = "Количество"
	count_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	count_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	count_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	count_row.add_child(count_title)
	var count_minus := _small_button("−")
	count_minus.pressed.connect(_adjust_count.bind(-1))
	count_row.add_child(count_minus)
	var count_value := Label.new()
	count_value.text = str(_item.count)
	count_value.custom_minimum_size = Vector2(80, 0)
	count_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	count_value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	count_row.add_child(count_value)
	## Долгое нажатие — точный ввод количества 0..999 (§5).
	LongPress.attach_control(count_value, _open_count_entry)
	var count_plus := _small_button("+")
	count_plus.pressed.connect(_adjust_count.bind(1))
	count_row.add_child(count_plus)

	if _item.has_charges():
		var charge_block := VBoxContainer.new()
		charge_block.add_theme_constant_override("separation", 0)
		_body.add_child(charge_block)
		var charge_head := HBoxContainer.new()
		charge_head.add_theme_constant_override("separation", 4)
		charge_block.add_child(charge_head)
		var charge_title := Label.new()
		charge_title.text = "Заряды"
		charge_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		charge_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		charge_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		charge_head.add_child(charge_title)
		LongPress.attach_control(charge_title, _open_charge_entry)
		var maximum := int(_item.charges.get("max", 0))
		var charge_rail := RailNumber.new()
		charge_rail.setup(maximum, int(_item.charges.get("cur", 0)),
				App.rail_thickness)
		charge_rail.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		charge_rail.value_changed.connect(func(value: int) -> void:
			_item.set_charge(value)
			App.notify_changed())
		charge_block.add_child(charge_rail)

	var equip_text := "Снять" if _item.equipped else "Экипировать"
	if _item.container:
		var actions := HBoxContainer.new()
		actions.add_theme_constant_override("separation", 6)
		var equip_button := _wide_button(equip_text, _toggle_equip)
		equip_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(equip_button)
		var unload_button := _wide_button("Перенести в инвентарь", _unload_container)
		unload_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		unload_button.add_theme_font_size_override("font_size", 18)
		unload_button.disabled = not _item.has_contents()
		actions.add_child(unload_button)
		_buttons.add_child(actions)
	else:
		_buttons.add_child(_wide_button(equip_text, _toggle_equip))
	if _item.attunement:
		_buttons.add_child(_wide_button(
				"Снять настройку" if _item.attuned else "Настроиться",
				_toggle_attune))
	_buttons.add_child(_wide_button("Изменить", _start_edit))
	var delete_button := _wide_button("Удалить", _delete_item)
	delete_button.theme_type_variation = "DangerButton"
	_buttons.add_child(delete_button)
	_buttons.add_child(_wide_button("Закрыть", _close))


func _toggle_equip() -> void:
	if _item.equipped:
		App.unequip_item(_item.id)
	else:
		var result: Dictionary = App.equip_item(_item.id)
		if not bool(result.get("ok", false)):
			_show_message(str(result.get("message", "")))
			return
	_rebuild()


## Настройка отдельно от экипировки.
func _toggle_attune() -> void:
	if _item.attuned:
		App.unattune_item(_item.id)
	else:
		var result: Dictionary = App.attune_item(_item.id)
		if not bool(result.get("ok", false)):
			_show_message(str(result.get("message", "")))
			return
	_rebuild()


func _adjust_count(delta: int) -> void:
	var minimum := 0 if _item.is_counted() else 1
	_item.count = maxi(minimum, _item.count + delta)
	if _item.count == 0 and _item.is_counted():
		## Расходник кончился — предмет удаляется (v1.11).
		App.delete_item(_item.id)
		App.show_message("«%s» закончился" % _item.name)
		_close()
		return
	App.notify_changed()
	_rebuild()


func _adjust_charge(delta: int) -> void:
	_item.adjust_charge(delta)
	App.notify_changed()
	_rebuild()


## Долгое нажатие на количество — точный ввод 0..999 (§5).
func _open_count_entry() -> void:
	_open_number_entry("Количество", _item.count, 0, 999,
			func(value: int) -> void:
				_item.count = value
				if _item.count == 0 and _item.is_counted():
					## Расходник кончился — предмет удаляется (v1.11).
					App.delete_item(_item.id)
					App.show_message("«%s» закончился" % _item.name)
					_close()
					return
				App.notify_changed()
				_rebuild())


## Долгое нажатие на заряды — точный ввод 0..max (§5).
func _open_charge_entry() -> void:
	if not _item.has_charges():
		return
	var maximum := int(_item.charges.get("max", 0))
	var current := int(_item.charges.get("cur", 0))
	_open_number_entry("Заряды: %d из %d" % [current, maximum], current, 0, maximum,
			func(value: int) -> void:
				_item.set_charge(value)
				App.notify_changed()
				_rebuild())


func _open_number_entry(title: String, current: int, lo: int, hi: int,
		on_submit: Callable) -> void:
	var popup := NumberEntryPopup.new()
	popup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(popup)
	popup.submitted.connect(func(value: int) -> void:
		on_submit.call(value)
		popup.queue_free())
	popup.cancelled.connect(func() -> void: popup.queue_free())
	popup.open(title, current, lo, hi)


func _start_edit() -> void:
	open_edit(_item)


func _delete_item() -> void:
	App.delete_item(_item.id)
	_close()


## Опустошить контейнер: всё содержимое уходит в обычный инвентарь.
func _unload_container() -> void:
	if App.empty_container(_item.id) > 0:
		App.show_message("Содержимое «%s» перенесено в инвентарь" % _item.name)
	_rebuild()


# --- Редактор ---------------------------------------------------------------

func _build_editor() -> void:
	_scroll.custom_minimum_size = Vector2(0, 600)
	_body.add_child(_heading("Свой предмет" if _is_new else "Изменить предмет", 26))
	if not _is_new and not _item.db_id.is_empty():
		_body.add_child(_text_label("Правки только для этого экземпляра инвентаря.",
				16, AppTheme.INK_SOFT))

	_edit_name = _make_edit(_item.name, "Название")
	_body.add_child(_inline_field_row("Название", _edit_name))

	_edit_description = TextEdit.new()
	_edit_description.text = _item.description
	_edit_description.custom_minimum_size = Vector2(0, 96)
	_edit_description.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_edit_description.add_theme_font_size_override("font_size", 18)
	TouchFocus.attach(_edit_description)
	_body.add_child(_field_label("Описание"))
	_body.add_child(_edit_description)

	_edit_formula = _make_edit(_item.formula, "Формула")
	_edit_formula.placeholder_text = "Например: 1к8 (рубящий), +1 к атаке"
	_body.add_child(_inline_field_row("Формула", _edit_formula))

	var attune_row := _toggle_row("Требует настройки", _item.attunement,
			func(_value: bool) -> void: pass)
	_edit_attune = attune_row["rail"]
	_body.add_child(attune_row["row"])

	_edit_price = _make_edit(_money_number(_item.price_cp), "Цена (зм)")
	_edit_price.placeholder_text = "Цена в золотых"
	_body.add_child(_inline_field_row("Цена (зм)", _edit_price))

	_edit_weight = _make_edit(_weight_number(_item.weight_lb), "Вес (фнт)")
	_edit_weight.placeholder_text = "Вес в фунтах"
	_body.add_child(_inline_field_row("Вес (фнт)", _edit_weight))

	var consumable_row := _toggle_row("Расходуемый", _item.consumable,
			func(_value: bool) -> void: pass)
	_edit_consumable = consumable_row["rail"]
	_body.add_child(consumable_row["row"])

	var charges_row := _toggle_row("Есть заряды", _item.has_charges(),
			func(_value: bool) -> void: _update_charges_visibility())
	_edit_has_charges = charges_row["rail"]
	_body.add_child(charges_row["row"])

	_edit_charges = _make_edit(
			str(int(_item.charges.get("max", 0))) if _item.charges is Dictionary else "",
			"Заряды")
	_edit_charges.placeholder_text = "Максимум зарядов"
	_edit_charges_row = _inline_field_row("Заряды", _edit_charges)
	_body.add_child(_edit_charges_row)
	_update_charges_visibility()

	var copy_button := _wide_button("Взять параметры из базы", _toggle_copy_box)
	copy_button.custom_minimum_size = Vector2(0, 72)
	_body.add_child(copy_button)

	_copy_box = VBoxContainer.new()
	_copy_box.visible = false
	_copy_box.add_theme_constant_override("separation", 4)
	_body.add_child(_copy_box)
	_copy_search = LineEdit.new()
	_copy_search.placeholder_text = "Поиск по словарю (только немагические базы)"
	_copy_search.custom_minimum_size = Vector2(0, 64)
	_copy_search.select_all_on_focus = true
	TouchFocus.attach(_copy_search)
	_copy_search.text_changed.connect(_update_copy_results)
	_copy_box.add_child(_copy_search)
	_copy_results = VBoxContainer.new()
	_copy_results.add_theme_constant_override("separation", 2)
	_copy_box.add_child(_copy_results)

	## Вариант +N — внизу редактора, перед сохранением.
	if _item.supports_magic_bonus():
		_body.add_child(_editor_magic_block())

	_buttons.add_child(_wide_button("Сохранить", _save_editor))
	_buttons.add_child(_wide_button("Отмена", _close))


func _toggle_row(text: String, pressed: bool, on_change: Callable) -> Dictionary:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 18)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rail := HorizontalRail.new()
	rail.setup(1, 1 if pressed else 0)
	rail.set_thickness(App.rail_thickness)
	rail.show_numbers = false
	rail.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rail.value_changed.connect(func(value: int) -> void:
		on_change.call(value >= 1))
	var row := AdaptiveRailRow.new()
	row.setup(label, rail, 8)
	return {"row": row, "rail": rail}


func _make_edit(value: String, _title: String) -> LineEdit:
	var field := LineEdit.new()
	field.text = value
	field.custom_minimum_size = Vector2(0, 64)
	field.add_theme_font_size_override("font_size", 20)
	field.select_all_on_focus = true
	TouchFocus.attach(field)
	return field


func _inline_field_row(title: String, field: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var label := _field_label(title)
	label.custom_minimum_size = Vector2(118, 0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(label)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(field)
	return row


func _update_charges_visibility() -> void:
	if _edit_charges_row == null:
		return
	_edit_charges_row.visible = _edit_has_charges != null 			and int(_edit_has_charges.value) >= 1


func _editor_magic_block() -> VBoxContainer:
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 4)
	block.add_child(_field_label("Улучшение"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	block.add_child(row)
	_editor_magic_buttons.clear()
	for level in [0, 1, 2, 3]:
		var button := Button.new()
		button.text = "—" if level == 0 else "+%d" % level
		button.toggle_mode = true
		button.button_pressed = _edit_magic_level == level
		button.custom_minimum_size = Vector2(0, 72)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 20)
		button.pressed.connect(_set_editor_magic_level.bind(level))
		row.add_child(button)
		_editor_magic_buttons[level] = button
	return block


func _set_editor_magic_level(level: int) -> void:
	_edit_magic_level = clampi(level, 0, ItemInstance.MAX_MAGIC_BONUS)
	for key in _editor_magic_buttons.keys():
		var button: Button = _editor_magic_buttons[key]
		button.button_pressed = int(key) == _edit_magic_level


func _toggle_copy_box() -> void:
	_copy_box.visible = not _copy_box.visible
	if _copy_box.visible:
		_copy_search.grab_focus()


func _update_copy_results(text: String) -> void:
	_clear(_copy_results)
	var query := text.strip_edges()
	if query.is_empty():
		return
	## Улучшения тоже можно взять за основу: например, для «именного кинжала +1»
	## копируем бонусы прямо из «Оружие +1» (v1.8).
	## База — только немагический предмет, не другой артефакт/улучшение.
	for entry in App.item_db.search(query, 8):
		if str(entry.get("category", "")) == "magic":
			continue
		if not ItemInstance.modifier_of(entry).is_empty():
			continue
		var button := Button.new()
		button.text = str(entry.get("name", ""))
		button.custom_minimum_size = Vector2(0, 88)
		button.clip_text = true
		button.add_theme_font_size_override("font_size", 18)
		button.pressed.connect(_copy_from_dictionary.bind(entry))
		_copy_results.add_child(button)


func _copy_from_dictionary(entry: Dictionary) -> void:
	_editor_effects = ItemInstance._merged_effects(entry.get("effects", {}))
	_editor_category = str(entry.get("category", "gear"))
	_edit_description.text = str(entry.get("description", ""))
	_edit_formula.text = str(entry.get("formula", ""))
	_edit_attune.set_value(1 if bool(entry.get("attunement", false)) else 0)
	_edit_weight.text = _weight_number(entry.get("weight_lb"))
	_edit_price.text = _money_number(entry.get("price_cp"))
	_edit_consumable.set_value(1 if bool(entry.get("consumable", false)) else 0)
	var charges_max: Variant = entry.get("charges_max")
	_edit_charges.text = "" if charges_max == null else str(int(charges_max))
	_edit_has_charges.set_value(1 if (charges_max != null and int(charges_max) > 0) else 0)
	_update_charges_visibility()
	_copy_box.visible = false
	_show_message("Параметры взяты из «%s»" % str(entry.get("name", "")))


func _save_editor() -> void:
	var new_name := _edit_name.text.strip_edges()
	if new_name.is_empty():
		_show_message("Укажите название предмета")
		return

	var effects := _editor_effects.duplicate(true)
	var parsed := Rules.parse_formula(_edit_formula.text)
	if parsed["damage_dice"] != null:
		effects["damage_dice"] = parsed["damage_dice"]
	if parsed["attack_bonus"] != null:
		effects["attack_bonus"] = parsed["attack_bonus"]
		effects["damage_bonus"] = parsed["attack_bonus"]
	if parsed["ac_bonus"] != null:
		effects["ac_bonus"] = parsed["ac_bonus"]
	if parsed["ac_base"] != null:
		effects["ac_base"] = parsed["ac_base"]
	if parsed["dex_cap"] != null:
		effects["dex_cap"] = parsed["dex_cap"]
	if str(effects.get("damage_dice", "")) != "" and str(effects.get("weapon_stat", "")) == "":
		effects["weapon_stat"] = "str"

	var category := _editor_category
	if str(effects.get("damage_dice", "")) != "" and category in ["", "gear", "consumable"]:
		category = "weapon"
	if effects.get("ac_base") != null and category in ["", "gear"]:
		category = "armor"

	var charges_text_value := _edit_charges.text.strip_edges()
	var charges: Variant = null
	if int(_edit_has_charges.value) >= 1:
		var maximum := 1
		if charges_text_value.is_valid_int():
			maximum = maxi(0, int(charges_text_value))
		if maximum > 0:
			var current := maximum
			if _item.charges is Dictionary:
				current = mini(int(_item.charges.get("cur", maximum)), maximum)
			charges = {"cur": current, "max": maximum}

	_item.name = new_name
	_item.description = _edit_description.text
	_item.formula = _edit_formula.text.strip_edges()
	_item.attunement = int(_edit_attune.value) >= 1
	if not _item.attunement:
		_item.attuned = false
	_item.consumable = int(_edit_consumable.value) >= 1
	_item.charges = charges
	_item.category = category
	_item.effects = effects
	_item.weight_lb = _parse_number(_edit_weight.text)
	_item.price_cp = _parse_price(_edit_price.text)
	if _item.supports_magic_bonus():
		_item.set_magic_bonus(_edit_magic_level)

	if _is_new:
		App.add_item(_item)
		App.save_custom_item(_item)
	elif App.is_custom_item(_item):
		App.save_custom_item(_item)
	else:
		App.notify_changed()
	_close()


func _parse_number(text: String) -> Variant:
	var cleaned := text.strip_edges().replace(",", ".")
	if cleaned.is_empty():
		return null
	if not cleaned.is_valid_float():
		return null
	var value := float(cleaned)
	if value < 0.0:
		return null
	return value


func _parse_price(text: String) -> Variant:
	var gold: Variant = _parse_number(text)
	if gold == null:
		return null
	return int(roundf(float(gold) * 100.0))


# --- Служебное --------------------------------------------------------------

func _show_message(text: String) -> void:
	_message.text = text
	_message.add_theme_color_override("font_color",
			AppTheme.DANGER if text.contains("Укажите") else Color(0.278, 0.396, 0.208))
	_message.visible = true


func _close() -> void:
	closed.emit()


func _heading(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = "HeaderLabel"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _text_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _field_label(text: String) -> Label:
	return _text_label(text, 18, AppTheme.INK_SOFT)


func _field_row(title: String, field: Control) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	column.add_child(_field_label(title))
	column.add_child(field)
	return column


func _wide_button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 88)
	button.add_theme_font_size_override("font_size", 22)
	button.pressed.connect(action)
	return button


func _small_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(88, 88)
	button.add_theme_font_size_override("font_size", 20)
	return button


func _clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func _price_text(price_cp: Variant) -> String:
	if price_cp == null:
		return "—"
	var value := float(price_cp)
	if value >= 100.0:
		return "%s зм" % _trim(value / 100.0)
	if value >= 10.0:
		return "%s см" % _trim(value / 10.0)
	return "%d мм" % int(value)


func _weight_text(weight_lb: Variant) -> String:
	if weight_lb == null:
		return "—"
	return "%s фнт" % _trim(float(weight_lb))


func _money_number(price_cp: Variant) -> String:
	if price_cp == null:
		return ""
	return _trim(float(price_cp) / 100.0)


func _weight_number(weight_lb: Variant) -> String:
	if weight_lb == null:
		return ""
	return _trim(float(weight_lb))


func _trim(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(roundf(value)))
	return "%.2f" % value
