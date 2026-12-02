extends Control
## Вкладка «Настройки»: персонаж, классы, характеристики, размер, вес,
## максимум HP, лимит настроек, магическая характеристика, ресурсы, сброс.

const CAST_BUTTONS := [
	{"key": "", "label": "Авто"},
	{"key": "int", "label": "Инт"},
	{"key": "wis", "label": "Муд"},
	{"key": "cha", "label": "Хар"},
]

var _name_edit: LineEdit
var _class_labels: Dictionary = {}
var _total_level_label: Label
var _third_labels: Dictionary = {}
var _stat_labels: Dictionary = {}
var _stat_mod_labels: Dictionary = {}
var _size_buttons: Dictionary = {}
var _cast_buttons: Dictionary = {}
var _carry_label: Label
var _carry_edit: LineEdit
var _hp_label: Label
var _attune_label: Label
var _resources_box: VBoxContainer
var _resource_ids: Array = []
var _resource_name_edits: Dictionary = {}
var _resource_max_labels: Dictionary = {}
var _resource_recharge_buttons: Dictionary = {}
var _reset_dialog: ConfirmationDialog
var _rail_thickness_label: Label
var _rail_spacing_label: Label
var _vibration_label: Label
var _updating := false

const THIRD_CASTER_ROWS := [
	{"key": "eldritch_knight", "label": "Мистический рыцарь (воин)"},
	{"key": "arcane_trickster", "label": "Мистический трикстер (плут)"},
]


func _ready() -> void:
	_build()
	App.changed.connect(_refresh)
	_refresh()


func _build() -> void:
	var scroll := AutoScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(scroll)

	var outer := MarginContainer.new()
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "top", "right", "bottom"]:
		outer.add_theme_constant_override("margin_" + side, 4)
	scroll.add_child(outer)

	var column := ScrollSwipe.new()
	column.scroll = scroll
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	outer.add_child(column)

	# Персонаж
	var character_panel := _make_panel()
	column.add_child(character_panel)
	var character_column := _panel_column(character_panel)
	character_column.add_child(_title("Персонаж"))
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Имя персонажа"
	_name_edit.custom_minimum_size = Vector2(0, 88)
	_name_edit.add_theme_font_size_override("font_size", 20)
	_name_edit.text_changed.connect(_on_name_changed)
	character_column.add_child(_name_edit)

	## Здоровье — почти в самом начале, чтобы его не упустили (v1.9).
	var hp_row := _stepper_row("Максимум HP", _bump_hp)
	_hp_label = hp_row["value"]
	character_column.add_child(hp_row["row"])

	# Классы
	var classes_panel := _make_panel()
	column.add_child(classes_panel)
	var classes_column := _panel_column(classes_panel)
	classes_column.add_child(_title("Классы"))
	classes_column.add_child(_hint("Уровень 0 — класс не взят."))
	_total_level_label = _title("")
	classes_column.add_child(_total_level_label)
	for class_id in Rules.classes_order():
		var built := _stepper_row(Rules.class_name_ru(class_id), func(delta: int) -> void:
			_bump_class(class_id, delta))
		_class_labels[class_id] = built["value"]
		classes_column.add_child(built["row"])

	# Подклассы-кастеры (v1.2, §8.3): вклад floor(суммы / 3) в уровень заклинателя.
	classes_column.add_child(_hint("Подклассы-кастеры: уровень заклинателя +1 за каждые 3 уровня."))
	for entry in THIRD_CASTER_ROWS:
		var subclass_id := str(entry["key"])
		var built := _stepper_row(str(entry["label"]), func(delta: int) -> void:
			_bump_third_caster(subclass_id, delta))
		_third_labels[subclass_id] = built["value"]
		classes_column.add_child(built["row"])

	# Характеристики
	var stats_panel := _make_panel()
	column.add_child(stats_panel)
	var stats_column := _panel_column(stats_panel)
	stats_column.add_child(_title("Характеристики"))
	for stat_key in CharacterState.STAT_KEYS:
		var built := _stepper_row(Rules.STAT_NAMES[stat_key], func(delta: int) -> void:
			_bump_stat(stat_key, delta), true)
		_stat_labels[stat_key] = built["value"]
		_stat_mod_labels[stat_key] = built["suffix"]
		stats_column.add_child(built["row"])

	# Размер
	var size_panel := _make_panel()
	column.add_child(size_panel)
	var size_column := _panel_column(size_panel)
	size_column.add_child(_title("Размер"))
	var size_grid := GridContainer.new()
	size_grid.columns = 3
	size_grid.add_theme_constant_override("h_separation", 4)
	size_grid.add_theme_constant_override("v_separation", 4)
	size_column.add_child(size_grid)
	for size_key in CharacterState.SIZE_KEYS:
		var button := Button.new()
		button.text = str(Rules.SIZE_NAMES[size_key])
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(0, 88)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 17)
		button.pressed.connect(_apply_size.bind(size_key))
		size_grid.add_child(button)
		_size_buttons[size_key] = button

	# Вес и настройки
	var rules_panel := _make_panel()
	column.add_child(rules_panel)
	var rules_column := _panel_column(rules_panel)
	rules_column.add_child(_title("Вес и настройки"))
	_carry_label = _hint("")
	rules_column.add_child(_carry_label)
	_carry_edit = LineEdit.new()
	_carry_edit.placeholder_text = "Ручной вес, пусто = авто"
	_carry_edit.custom_minimum_size = Vector2(0, 88)
	_carry_edit.text_changed.connect(_on_carry_changed)
	rules_column.add_child(_carry_edit)

	var attune_row := _stepper_row("Лимит настроек", _bump_attunement)
	_attune_label = attune_row["value"]
	rules_column.add_child(attune_row["row"])

	# Заклинательная характеристика
	var cast_panel := _make_panel()
	column.add_child(cast_panel)
	var cast_column := _panel_column(cast_panel)
	cast_column.add_child(_title("Заклинательная характеристика"))
	var cast_grid := GridContainer.new()
	cast_grid.columns = 4
	cast_grid.add_theme_constant_override("h_separation", 4)
	cast_column.add_child(cast_grid)
	for entry in CAST_BUTTONS:
		var button := Button.new()
		button.text = str(entry["label"])
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(0, 88)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_set_cast_stat.bind(str(entry["key"])))
		cast_grid.add_child(button)
		_cast_buttons[str(entry["key"])] = button

	# Ресурсы
	var resources_panel := _make_panel()
	column.add_child(resources_panel)
	var resources_column := _panel_column(resources_panel)
	resources_column.add_child(_title("Ресурсы"))
	_resources_box = VBoxContainer.new()
	_resources_box.add_theme_constant_override("separation", 2)
	resources_column.add_child(_resources_box)
	var add_resource := Button.new()
	add_resource.text = "+ Добавить ресурс"
	add_resource.custom_minimum_size = Vector2(0, 88)
	add_resource.pressed.connect(_add_resource)
	resources_column.add_child(add_resource)

	var reset := Button.new()
	reset.text = "Сбросить всё"
	reset.custom_minimum_size = Vector2(0, 88)
	reset.theme_type_variation = "DangerButton"
	reset.pressed.connect(_confirm_reset)
	column.add_child(reset)

	# Настройки приложения (v1.3, §6) — в самом низу вкладки.
	var app_panel := _make_panel()
	column.add_child(app_panel)
	var app_column := _panel_column(app_panel)
	app_column.add_child(_title("Настройки приложения"))
	app_column.add_child(_hint("Толщина рельс 12–48 px; отступ между рельсами 0–16 px; сила вибрации 0–100 с шагом 5 (0 — выключено)."))
	var thickness_row := _stepper_row("Толщина рельс", _bump_rail_thickness)
	_rail_thickness_label = thickness_row["value"]
	app_column.add_child(thickness_row["row"])
	var spacing_row := _stepper_row("Отступ между рельсами", _bump_rail_spacing)
	_rail_spacing_label = spacing_row["value"]
	app_column.add_child(spacing_row["row"])
	var vibration_row := _stepper_row("Сила вибрации", _bump_vibration)
	_vibration_label = vibration_row["value"]
	app_column.add_child(vibration_row["row"])

	_reset_dialog = ConfirmationDialog.new()
	_reset_dialog.title = "Сбросить всё"
	_reset_dialog.dialog_text = "Удалить персонажа, инвентарь и деньги? Действие нельзя отменить."
	_reset_dialog.ok_button_text = "Сбросить"
	_reset_dialog.cancel_button_text = "Отмена"
	_reset_dialog.confirmed.connect(func() -> void: App.reset_all())
	add_child(_reset_dialog)
	_reset_dialog.theme = get_theme()
	DialogFit.configure(_reset_dialog)


func _refresh() -> void:
	if App.character == null:
		return
	_updating = true
	var character: CharacterState = App.character
	if not _name_edit.has_focus():
		_name_edit.text = character.char_name
	for class_id in _class_labels.keys():
		var label: Label = _class_labels[class_id]
		label.text = str(character.class_level(class_id))
	for subclass_id in _third_labels.keys():
		var third_label: Label = _third_labels[subclass_id]
		third_label.text = str(character.third_caster_level(subclass_id))
	_total_level_label.text = "Итоговый уровень: %d" % character.total_level()
	for stat_key in CharacterState.STAT_KEYS:
		var value_label: Label = _stat_labels[stat_key]
		value_label.text = str(character.stat(stat_key))
		var mod_label: Label = _stat_mod_labels[stat_key]
		mod_label.text = "мод. " + Rules.signed_number(Rules.modifier(character.stat(stat_key)))
	for size_key in _size_buttons.keys():
		var button: Button = _size_buttons[size_key]
		button.button_pressed = character.size == size_key
	var auto_capacity := 15.0 * character.stat("str") * float(Rules.SIZE_MULTIPLIERS.get(character.size, 1.0))
	if character.carry_override == null:
		_carry_label.text = "Вместимость: %s фнт (авто)" % number_text(Rules.carry_capacity(character))
		if not _carry_edit.has_focus():
			_carry_edit.text = ""
	else:
		_carry_label.text = "Вместимость: %s фнт (авто), вручную: %s фнт" % [
			number_text(auto_capacity), number_text(Rules.carry_capacity(character))]
		if not _carry_edit.has_focus():
			_carry_edit.text = number_text(float(character.carry_override))
	_hp_label.text = str(character.hp_max)
	_attune_label.text = str(character.attunement_limit)
	if _rail_thickness_label != null:
		_rail_thickness_label.text = str(App.rail_thickness)
	if _rail_spacing_label != null:
		_rail_spacing_label.text = str(App.rail_spacing)
	if _vibration_label != null:
		_vibration_label.text = _vibration_text(App.vibration)
	for key in _cast_buttons.keys():
		var button: Button = _cast_buttons[key]
		button.button_pressed = character.cast_stat == key
	_sync_resources()
	_updating = false


func _sync_resources() -> void:
	var ids: Array = []
	for resource in App.character.resources:
		ids.append(str(resource.get("id", "")))
	if ids != _resource_ids:
		_rebuild_resources()
		return
	for resource in App.character.resources:
		var resource_id := str(resource.get("id", ""))
		var edit: LineEdit = _resource_name_edits.get(resource_id)
		if edit != null and not edit.has_focus():
			edit.text = str(resource.get("name", ""))
		var label: Label = _resource_max_labels.get(resource_id)
		if label != null:
			label.text = str(resource.get("max", 0))
		var recharge_button: Button = _resource_recharge_buttons.get(resource_id)
		if recharge_button != null:
			_apply_recharge_button(recharge_button, App.character.resource_recharge(resource_id))


func _rebuild_resources() -> void:
	_clear(_resources_box)
	_resource_ids.clear()
	_resource_name_edits.clear()
	_resource_max_labels.clear()
	_resource_recharge_buttons.clear()
	for resource in App.character.resources:
		var resource_id := str(resource.get("id", ""))
		_resource_ids.append(resource_id)
		var row := HBoxContainer.new()
		row.custom_minimum_size = Vector2(0, 88)
		row.add_theme_constant_override("separation", 4)
		_resources_box.add_child(row)

		var edit := LineEdit.new()
		edit.text = str(resource.get("name", ""))
		edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		edit.custom_minimum_size = Vector2(0, 88)
		edit.add_theme_font_size_override("font_size", 18)
		edit.text_changed.connect(_on_resource_renamed.bind(resource_id))
		row.add_child(edit)
		_resource_name_edits[resource_id] = edit

		var minus := _step_button("−")
		minus.pressed.connect(_bump_resource_max.bind(resource_id, -1))
		row.add_child(minus)

		var value := Label.new()
		value.text = str(resource.get("max", 0))
		value.custom_minimum_size = Vector2(60, 0)
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		value.add_theme_font_size_override("font_size", 20)
		value.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(value)
		_resource_max_labels[resource_id] = value

		var plus := _step_button("+")
		plus.pressed.connect(_bump_resource_max.bind(resource_id, 1))
		row.add_child(plus)

		var recharge_button := Button.new()
		recharge_button.toggle_mode = false
		recharge_button.custom_minimum_size = Vector2(116, 88)
		recharge_button.add_theme_font_size_override("font_size", 15)
		_apply_recharge_button(recharge_button, App.character.resource_recharge(resource_id))
		recharge_button.pressed.connect(_toggle_resource_recharge.bind(resource_id))
		row.add_child(recharge_button)
		_resource_recharge_buttons[resource_id] = recharge_button

		var remove := Button.new()
		remove.text = "×"
		remove.custom_minimum_size = Vector2(88, 88)
		remove.add_theme_font_size_override("font_size", 22)
		remove.pressed.connect(_remove_resource.bind(resource_id))
		row.add_child(remove)


func _stepper_row(title: String, on_delta: Callable, with_suffix: bool = false) -> Dictionary:
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 88)
	row.add_theme_constant_override("separation", 4)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.add_theme_font_size_override("font_size", 19)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)

	var minus := _step_button("−")
	minus.pressed.connect(func() -> void: on_delta.call(-1))
	row.add_child(minus)

	var value := Label.new()
	value.custom_minimum_size = Vector2(70, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	value.add_theme_font_size_override("font_size", 24)
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(value)

	var plus := _step_button("+")
	plus.pressed.connect(func() -> void: on_delta.call(1))
	row.add_child(plus)

	var suffix: Label = null
	if with_suffix:
		suffix = Label.new()
		suffix.custom_minimum_size = Vector2(120, 0)
		suffix.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		suffix.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		suffix.add_theme_font_size_override("font_size", 16)
		suffix.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(suffix)

	return {"row": row, "value": value, "suffix": suffix}


func _on_name_changed(text: String) -> void:
	if _updating:
		return
	App.character.char_name = text
	App.notify_changed()


func _on_carry_changed(text: String) -> void:
	if _updating:
		return
	var cleaned := text.strip_edges().replace(",", ".")
	if cleaned.is_empty():
		App.set_carry_override(null)
		return
	if cleaned.is_valid_float():
		App.set_carry_override(maxf(0.0, float(cleaned)))


func _on_resource_renamed(text: String, resource_id: String) -> void:
	if _updating:
		return
	App.character.rename_resource(resource_id, text)
	App.notify_changed()


func _bump_class(class_id: String, delta: int) -> void:
	App.set_class_level(class_id, App.character.class_level(class_id) + delta)


func _bump_third_caster(subclass_id: String, delta: int) -> void:
	App.set_third_caster(subclass_id,
			App.character.third_caster_level(subclass_id) + delta)


func _bump_stat(stat_key: String, delta: int) -> void:
	App.set_stat(stat_key, App.character.stat(stat_key) + delta)


func _apply_size(size_key: String) -> void:
	App.set_size(size_key)


func _bump_hp(delta: int) -> void:
	App.set_hp_max(App.character.hp_max + delta)


func _bump_attunement(delta: int) -> void:
	App.set_attunement_limit(App.character.attunement_limit + delta)


func _bump_rail_thickness(delta: int) -> void:
	App.set_rail_thickness(App.rail_thickness + delta)


func _bump_rail_spacing(delta: int) -> void:
	App.set_rail_spacing(App.rail_spacing + delta)


func _bump_vibration(delta: int) -> void:
	App.set_vibration(App.vibration + float(delta) * App.VIBRATION_STEP)


func _vibration_text(value: float) -> String:
	return str(int(roundf(value)))


func _set_cast_stat(stat_key: String) -> void:
	App.set_cast_stat(stat_key)


func _add_resource() -> void:
	App.character.add_resource("Ресурс", 1)
	App.notify_changed()


func _apply_recharge_button(button: Button, recharge: String) -> void:
	if recharge == "short":
		button.text = "Короткий"
	elif recharge == "none":
		button.text = "Вручную"
	else:
		button.text = "Долгий"


func _toggle_resource_recharge(resource_id: String) -> void:
	var current := App.character.resource_recharge(resource_id)
	var next := "short"
	if current == "short":
		next = "long"
	elif current == "long":
		next = "none"
	App.set_resource_recharge(resource_id, next)


func _bump_resource_max(resource_id: String, delta: int) -> void:
	var resource: Dictionary = App.character.find_resource(resource_id)
	if resource.is_empty():
		return
	App.character.set_resource_max(resource_id, int(resource.get("max", 0)) + delta)
	App.notify_changed()


func _remove_resource(resource_id: String) -> void:
	App.character.remove_resource(resource_id)
	App.notify_changed()


func _confirm_reset() -> void:
	DialogFit.popup(_reset_dialog, self)


func _make_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return panel


func _panel_column(panel: PanelContainer) -> VBoxContainer:
	var margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	margin.add_child(column)
	return column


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


func _step_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(88, 88)
	button.add_theme_font_size_override("font_size", 24)
	return button


func _clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func number_text(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(roundf(value)))
	return "%.1f" % value
