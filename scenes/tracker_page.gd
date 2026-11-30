extends Control
## Вкладка «Трекер» v1.3: крупные рельсы с единым шагом (§4), тугой драг
## с вибрацией, прокрутка только за правой кромкой (EdgeScrollContainer).
## Здоровье (разряды, временные хиты, кости хитов, кнопки отдыха),
## ячейки заклинаний с цифрой уровня слева, статус и ресурсы классов.

const COUNTER_ROW_SCENE := preload("res://scenes/counter_row.tscn")
const RAIL_SCENE := preload("res://scenes/tracker_rail.tscn")

const HP_STEPS := [100, 10, 1]
const HIT_DIE_ORDER := ["d6", "d8", "d10", "d12"]

var _digit_labels: Array[Label] = []
var _hp_rails: Array[TrackerRail] = []
var _hp_max_label: Label
var _temp_tens_rail: TrackerRail
var _temp_units_rail: TrackerRail
var _temp_value_label: Label

var _hit_dice_box: VBoxContainer
var _hit_dice_rails: Dictionary = {}
var _hit_dice_signature: Dictionary = {}

var _rest_short: Button
var _rest_long: Button
var _long_rest_dialog: ConfirmationDialog

var _slots_panel: PanelContainer
var _slots_grid: HFlowContainer
var _slots_signature: Array = []
var _slot_rails: Dictionary = {}
var _pact_rail: TrackerRail = null

var _stats_panel: PanelContainer
var _concentration_rail: TrackerRail
var _exhaustion_rail: TrackerRail
var _death_success_rail: TrackerRail
var _death_fail_rail: TrackerRail

var _resources_panel: PanelContainer
var _resources_box: VBoxContainer
var _empty_label: Label

var _resource_ids: Array = []
var _resource_rows: Dictionary = {}


func _ready() -> void:
	_build()
	App.changed.connect(_refresh)
	App.settings_changed.connect(_on_settings_changed)
	_refresh()


func _build() -> void:
	var scroll := EdgeScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(scroll)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 6)
	# Правая кромка занята краевой прокруткой (§4) — контент не должен уходить под неё.
	margin.add_theme_constant_override("margin_right",
			6 + int(EdgeScrollContainer.EDGE_WIDTH))
	scroll.add_child(margin)

	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	_build_health(column)
	_build_slots(column)
	_build_stats(column)
	_build_resources(column)

	_empty_label = Label.new()
	_empty_label.text = "Выберите класс во вкладке Настройки"
	_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.add_theme_font_size_override("font_size", 20)
	column.add_child(_empty_label)

	_long_rest_dialog = ConfirmationDialog.new()
	_long_rest_dialog.title = "Долгий отдых"
	_long_rest_dialog.dialog_text = "Восстановить здоровье, ячейки, договор, ресурсы и кости хитов?"
	_long_rest_dialog.ok_button_text = "Отдохнуть"
	_long_rest_dialog.cancel_button_text = "Отмена"
	_long_rest_dialog.confirmed.connect(_on_long_rest_confirmed)
	add_child(_long_rest_dialog)
	_long_rest_dialog.theme = get_theme()


# --- Здоровье ---------------------------------------------------------------

func _build_health(parent: VBoxContainer) -> void:
	var panel := _make_panel()
	parent.add_child(panel)
	var column := _panel_column(panel, 8, 4)
	column.add_child(_title("Здоровье", 20))

	## Перенос строк: на крупной толщине рельс блоки не помещаются в ширину.
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 10)
	row.add_theme_constant_override("v_separation", 8)
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	column.add_child(row)

	# Текущее HP: крупная цифра и три рельсы-разряда.
	var current := VBoxContainer.new()
	current.add_theme_constant_override("separation", 2)
	row.add_child(current)
	var caption := _caption("Текущее", 13)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	current.add_child(caption)

	var digits_row := HBoxContainer.new()
	digits_row.alignment = BoxContainer.ALIGNMENT_CENTER
	digits_row.add_theme_constant_override("separation", 0)
	current.add_child(digits_row)
	for index in 3:
		var label := Label.new()
		label.text = "0"
		label.custom_minimum_size = Vector2(30, 0)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 46)
		digits_row.add_child(label)
		_digit_labels.append(label)

	_hp_max_label = Label.new()
	_hp_max_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hp_max_label.add_theme_font_size_override("font_size", 14)
	_hp_max_label.add_theme_color_override("font_color", AppTheme.INK_SOFT)
	current.add_child(_hp_max_label)

	var rails_row := HBoxContainer.new()
	rails_row.alignment = BoxContainer.ALIGNMENT_CENTER
	rails_row.add_theme_constant_override("separation", 6)
	current.add_child(rails_row)
	for index in 3:
		var rail := _make_rail(9, 0, HP_STEPS[index])
		rail.value_changed.connect(_set_hp_digit.bind(index))
		rails_row.add_child(rail)
		_hp_rails.append(rail)

	# Временные хиты: десятки + единицы, 0–99.
	var temp_block := VBoxContainer.new()
	temp_block.add_theme_constant_override("separation", 2)
	row.add_child(temp_block)
	var temp_caption := _caption("Временное", 13)
	temp_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	temp_block.add_child(temp_caption)
	var temp_rails := HBoxContainer.new()
	temp_rails.alignment = BoxContainer.ALIGNMENT_CENTER
	temp_rails.add_theme_constant_override("separation", 6)
	temp_block.add_child(temp_rails)
	_temp_tens_rail = _make_rail(9, 0, 10)
	_temp_tens_rail.value_changed.connect(_set_temp_digit.bind(true))
	temp_rails.add_child(_temp_tens_rail)
	_temp_units_rail = _make_rail(9, 0, 1)
	_temp_units_rail.value_changed.connect(_set_temp_digit.bind(false))
	temp_rails.add_child(_temp_units_rail)
	_temp_value_label = Label.new()
	_temp_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_temp_value_label.add_theme_font_size_override("font_size", 18)
	_temp_value_label.add_theme_color_override("font_color", AppTheme.INK_SOFT)
	temp_block.add_child(_temp_value_label)

	# Кости хитов: подпись «к6» слева, рельса остатка.
	var hd_block := VBoxContainer.new()
	hd_block.add_theme_constant_override("separation", 2)
	row.add_child(hd_block)
	var hd_caption := _caption("Кости хитов", 13)
	hd_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hd_block.add_child(hd_caption)
	_hit_dice_box = VBoxContainer.new()
	_hit_dice_box.add_theme_constant_override("separation", 4)
	hd_block.add_child(_hit_dice_box)

	# Кнопки отдыха: иконки солнца и полумесяца рисуются кодом (§14).
	var rest_row := HBoxContainer.new()
	rest_row.add_theme_constant_override("separation", 8)
	column.add_child(rest_row)
	_rest_short = _rest_button("Короткий", _icon_texture("sun"), 18)
	_rest_short.pressed.connect(_on_short_rest)
	rest_row.add_child(_rest_short)
	_rest_long = _rest_button("Долгий", _icon_texture("moon"), 18)
	_rest_long.pressed.connect(_confirm_long_rest)
	rest_row.add_child(_rest_long)


func _refresh_health(character: CharacterState) -> void:
	var digits := [
		character.hp_cur / 100,
		(character.hp_cur / 10) % 10,
		character.hp_cur % 10,
	]
	var leading := true
	for index in 3:
		var digit := int(digits[index])
		var label := _digit_labels[index]
		label.text = str(digit)
		var dim := leading and digit == 0 and index < 2
		label.add_theme_color_override("font_color", AppTheme.INK_DIM if dim else AppTheme.INK)
		if digit != 0:
			leading = false
	for index in 3:
		_hp_rails[index].set_value(int(digits[index]))
	_hp_max_label.text = "макс %d" % character.hp_max
	_temp_tens_rail.set_value(character.temp_hp / 10)
	_temp_units_rail.set_value(character.temp_hp % 10)
	_temp_value_label.text = str(character.temp_hp)
	_rest_short.disabled = character.classes.is_empty()
	_rest_long.disabled = character.classes.is_empty()
	_refresh_hit_dice(character)


func _refresh_hit_dice(character: CharacterState) -> void:
	var maxima := Rules.hit_dice_max(character.classes)
	if maxima != _hit_dice_signature:
		_hit_dice_signature = maxima.duplicate()
		_clear(_hit_dice_box)
		_hit_dice_rails.clear()
		for key in HIT_DIE_ORDER:
			var maximum := int(maxima[key])
			if maximum <= 0:
				continue
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 0)
			_hit_dice_box.add_child(row)
			var die_label := Label.new()
			die_label.text = "к" + key.substr(1)
			die_label.custom_minimum_size = Vector2(34, 0)
			die_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			die_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			die_label.add_theme_font_size_override("font_size", 18)
			row.add_child(die_label)
			var rail := _make_rail(maximum, character.hit_die_remaining(key), 1)
			rail.value_changed.connect(_on_hit_die_changed.bind(key, maximum))
			row.add_child(rail)
			_hit_dice_rails[key] = rail
		return
	for key in _hit_dice_rails.keys():
		var rail: TrackerRail = _hit_dice_rails[key]
		rail.set_value(character.hit_die_remaining(key))


func _set_hp_digit(digit: int, digit_index: int) -> void:
	var digits := [
		App.character.hp_cur / 100,
		(App.character.hp_cur / 10) % 10,
		App.character.hp_cur % 10,
	]
	digits[digit_index] = clampi(digit, 0, 9)
	var total := 0
	for index in 3:
		total += int(digits[index]) * int(HP_STEPS[index])
	App.set_hp_cur(total)


func _set_temp_digit(digit: int, tens: bool) -> void:
	var total := int(digit) * (10 if tens else 1)
	total += (App.character.temp_hp % 10) if tens else (App.character.temp_hp / 10 * 10)
	App.set_temp_hp(total)


func _on_hit_die_changed(value: int, key: String, _maximum: int) -> void:
	App.set_hit_die(key, value)


# --- Отдых ------------------------------------------------------------------

func _on_short_rest() -> void:
	var result := App.short_rest()
	App.show_message(_short_rest_summary(result))


func _confirm_long_rest() -> void:
	_long_rest_dialog.popup_centered()


func _on_long_rest_confirmed() -> void:
	var result := App.long_rest()
	App.show_message(_long_rest_summary(result))


func _short_rest_summary(result: Dictionary) -> String:
	var parts: Array = []
	var pact := int(result.get("pact_restored", 0))
	if pact > 0:
		parts.append("договор +%d" % pact)
	var names: Array = result.get("resources", [])
	if not names.is_empty():
		parts.append("ресурсы: " + ", ".join(names))
	if parts.is_empty():
		return "Короткий отдых: всё уже восстановлено"
	return "Короткий отдых: " + ", ".join(parts)


func _long_rest_summary(result: Dictionary) -> String:
	var parts: Array = ["HP %d" % int(result.get("hp", 0)), "ячейки"]
	var pact := int(result.get("pact_restored", 0))
	if pact > 0:
		parts.append("договор +%d" % pact)
	var names: Array = result.get("resources", [])
	if not names.is_empty():
		parts.append("ресурсы: " + ", ".join(names))
	var gained: Dictionary = result.get("hit_dice", {})
	var dice_parts: Array = []
	for key in ["d12", "d10", "d8", "d6"]:
		if gained.has(key):
			dice_parts.append("%dк%s" % [int(gained[key]), key.substr(1)])
	if not dice_parts.is_empty():
		parts.append("кости: " + ", ".join(dice_parts))
	return "Долгий отдых: " + ", ".join(parts)


# --- Ячейки заклинаний ------------------------------------------------------

func _build_slots(parent: VBoxContainer) -> void:
	_slots_panel = _make_panel()
	parent.add_child(_slots_panel)
	var column := _panel_column(_slots_panel, 8, 4)
	## Перенос строк: при крупных рельсах ячейки не помещаются в один ряд.
	_slots_grid = HFlowContainer.new()
	_slots_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slots_grid.alignment = FlowContainer.ALIGNMENT_CENTER
	_slots_grid.add_theme_constant_override("h_separation", 10)
	_slots_grid.add_theme_constant_override("v_separation", 8)
	column.add_child(_slots_grid)


func _refresh_slots(character: CharacterState) -> void:
	var maximums := Rules.spell_slots(character.classes, character.third_caster)
	var pact := Rules.pact_magic(character.class_level("warlock"))
	var pact_count := int(pact["count"])
	var has_slots := false
	for value in maximums:
		if int(value) > 0:
			has_slots = true
	_slots_panel.visible = has_slots or pact_count > 0
	if not _slots_panel.visible:
		return

	var signature: Array = []
	for value in maximums:
		signature.append(int(value))
	signature.append("%d:%d" % [int(pact["level"]), pact_count])
	if signature != _slots_signature:
		_slots_signature = signature
		_rebuild_slots(maximums, pact)
		return

	for level in _slot_rails.keys():
		var maximum := int(maximums[level])
		var rail: TrackerRail = _slot_rails[level]
		rail.set_value(character.slot_remaining(level, maximum))
	if _pact_rail != null:
		_pact_rail.set_value(character.pact_remaining(pact_count))


func _rebuild_slots(maximums: Array, pact: Dictionary) -> void:
	_clear(_slots_grid)
	_slot_rails.clear()
	_pact_rail = null
	var character: CharacterState = App.character

	for level in 9:
		var maximum := int(maximums[level])
		if maximum <= 0:
			continue
		# Цифра уровня — слева от рельсы, вплотную.
		var cell := HBoxContainer.new()
		cell.add_theme_constant_override("separation", 0)
		_slots_grid.add_child(cell)
		var level_label := Label.new()
		level_label.text = str(level + 1)
		level_label.theme_type_variation = "HeaderLabel"
		level_label.custom_minimum_size = Vector2(32, 0)
		level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		level_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		level_label.add_theme_font_size_override("font_size", 32)
		cell.add_child(level_label)
		var rail := _make_rail(maximum, character.slot_remaining(level, maximum), 1)
		rail.value_changed.connect(_on_slot_changed.bind(level, maximum))
		cell.add_child(rail)
		_slot_rails[level] = rail

	var pact_count := int(pact["count"])
	if pact_count > 0:
		var pact_cell := HBoxContainer.new()
		pact_cell.add_theme_constant_override("separation", 0)
		_slots_grid.add_child(pact_cell)
		var pact_letter := Label.new()
		pact_letter.text = "Д"
		pact_letter.theme_type_variation = "HeaderLabel"
		pact_letter.custom_minimum_size = Vector2(32, 0)
		pact_letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pact_letter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		pact_letter.add_theme_font_size_override("font_size", 34)
		pact_cell.add_child(pact_letter)
		var pact_column := VBoxContainer.new()
		pact_column.add_theme_constant_override("separation", 0)
		pact_cell.add_child(pact_column)
		var pact_rail := _make_rail(pact_count, character.pact_remaining(pact_count), 1)
		pact_rail.value_changed.connect(_on_pact_changed.bind(pact_count))
		pact_column.add_child(pact_rail)
		_pact_rail = pact_rail
		var pact_level_label := Label.new()
		pact_level_label.text = "%d ур." % int(pact["level"])
		pact_level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pact_level_label.add_theme_font_size_override("font_size", 12)
		pact_level_label.add_theme_color_override("font_color", AppTheme.INK_SOFT)
		pact_column.add_child(pact_level_label)


func _on_slot_changed(value: int, level: int, maximum: int) -> void:
	App.set_slot_remaining(level, maximum, value)


func _on_pact_changed(value: int, pact_count: int) -> void:
	App.set_pact_remaining(pact_count, value)


# --- Концентрация, истощение, спасброски ------------------------------------

func _build_stats(parent: VBoxContainer) -> void:
	_stats_panel = _make_panel()
	parent.add_child(_stats_panel)
	var column := _panel_column(_stats_panel, 8, 4)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(row)

	_concentration_rail = _rail_block(row, "Конц.", 1, 0)
	_concentration_rail.value_changed.connect(App.set_concentration)
	_exhaustion_rail = _rail_block(row, "Истощ.", 6, 0)
	_exhaustion_rail.value_changed.connect(App.set_exhaustion)
	_death_success_rail = _rail_block(row, "Спас +", 3, 0)
	_death_success_rail.value_changed.connect(App.set_death_success)
	_death_fail_rail = _rail_block(row, "Спас −", 3, 0)
	_death_fail_rail.value_changed.connect(App.set_death_fail)


func _rail_block(parent: HBoxContainer, title: String, maximum: int,
		current: int) -> TrackerRail:
	var block := VBoxContainer.new()
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	block.add_theme_constant_override("separation", 2)
	parent.add_child(block)
	var caption := _caption(title, 13)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	block.add_child(caption)
	var rail := _make_rail(maximum, current, 1)
	rail.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	block.add_child(rail)
	return rail


func _refresh_stats(character: CharacterState) -> void:
	_stats_panel.visible = not character.classes.is_empty()
	if not _stats_panel.visible:
		return
	_concentration_rail.set_value(character.concentration)
	_exhaustion_rail.set_value(character.exhaustion)
	_death_success_rail.set_value(character.death_success)
	_death_fail_rail.set_value(character.death_fail)


# --- Ресурсы класса ---------------------------------------------------------

func _build_resources(parent: VBoxContainer) -> void:
	_resources_panel = _make_panel()
	parent.add_child(_resources_panel)
	var column := _panel_column(_resources_panel, 8, 4)
	column.add_child(_title("Ресурсы", 20))
	_resources_box = VBoxContainer.new()
	_resources_box.add_theme_constant_override("separation", 2)
	column.add_child(_resources_box)


func _refresh_resources(character: CharacterState) -> void:
	var resources: Array = character.resources
	_resources_panel.visible = not resources.is_empty()
	var ids: Array = []
	for resource in resources:
		ids.append(str(resource.get("id", "")))
	if ids != _resource_ids:
		_rebuild_resource_rows(resources)
		return
	for resource in resources:
		var row: Control = _resource_rows.get(str(resource.get("id", "")))
		if row != null:
			row.setup(str(resource.get("id", "")), str(resource.get("name", "")),
					int(resource.get("cur", 0)), int(resource.get("max", 0)))


func _rebuild_resource_rows(resources: Array) -> void:
	_clear(_resources_box)
	_resource_rows.clear()
	_resource_ids.clear()
	for resource in resources:
		var resource_id := str(resource.get("id", ""))
		_resource_ids.append(resource_id)
		var row: Control = COUNTER_ROW_SCENE.instantiate()
		row.setup(resource_id, str(resource.get("name", "")),
				int(resource.get("cur", 0)), int(resource.get("max", 0)))
		row.value_changed.connect(_on_resource_changed)
		row.precise_requested.connect(_on_resource_precise)
		_resources_box.add_child(row)
		_resource_rows[resource_id] = row


func _on_resource_changed(resource_id: String, value: int) -> void:
	App.character.set_resource_cur(resource_id, value)
	App.notify_changed()


## Долгое нажатие на значение ресурса — точный ввод 0..макс (§5).
func _on_resource_precise(resource_id: String, current: int, maximum: int) -> void:
	_open_number_entry("Ресурс: %d из %d" % [current, maximum], current, 0, maximum,
			func(value: int) -> void:
				App.character.set_resource_cur(resource_id, value)
				App.notify_changed())


# --- Рельсы и настройки приложения -----------------------------------------

func _make_rail(maximum: int, current: int, label_step: int = 1) -> TrackerRail:
	var rail: TrackerRail = RAIL_SCENE.instantiate()
	rail.set_thickness(App.rail_thickness)
	rail.set_vibration_strength(App.vibration)
	rail.setup(maximum, current, label_step)
	rail.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	return rail


func _all_rails() -> Array:
	var rails: Array = []
	rails.append_array(_hp_rails)
	if _temp_tens_rail != null:
		rails.append(_temp_tens_rail)
	if _temp_units_rail != null:
		rails.append(_temp_units_rail)
	rails.append_array(_hit_dice_rails.values())
	rails.append_array(_slot_rails.values())
	if _pact_rail != null:
		rails.append(_pact_rail)
	if _concentration_rail != null:
		rails.append(_concentration_rail)
	if _exhaustion_rail != null:
		rails.append(_exhaustion_rail)
	if _death_success_rail != null:
		rails.append(_death_success_rail)
	if _death_fail_rail != null:
		rails.append(_death_fail_rail)
	return rails


## §6: смена толщины/вибрации перестраивает рельсы немедленно.
func _on_settings_changed() -> void:
	for rail in _all_rails():
		if rail is TrackerRail and is_instance_valid(rail):
			rail.set_thickness(App.rail_thickness)
			rail.set_vibration_strength(App.vibration)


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


# --- Обновление -------------------------------------------------------------

func _refresh() -> void:
	var character: CharacterState = App.character
	if character == null:
		return
	_refresh_health(character)
	_refresh_slots(character)
	_refresh_stats(character)
	_refresh_resources(character)
	_empty_label.visible = character.classes.is_empty()


# --- Кнопки отдыха и иконки -------------------------------------------------

func _rest_button(text: String, icon: Texture2D, font_size: int) -> Button:
	var button := Button.new()
	button.text = text
	button.icon = icon
	button.custom_minimum_size = Vector2(0, 88)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", font_size)
	return button


## Иконка §14 рисуется кодом: солнце — круг с лучами, полумесяц — серп двух дуг.
func _icon_texture(kind: String) -> ImageTexture:
	var size := 44
	var color := AppTheme.PARCHMENT_TEXT
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	var center := Vector2(size / 2.0, size / 2.0)
	if kind == "sun":
		for y in size:
			for x in size:
				if Vector2(x + 0.5, y + 0.5).distance_to(center) <= 8.0:
					image.set_pixel(x, y, color)
		for ray in 8:
			var angle := float(ray) * PI / 4.0
			for radius in range(11, 19):
				for width in [-1, 0, 1]:
					var px := int(round(center.x + cos(angle) * radius + sin(angle) * width))
					var py := int(round(center.y + sin(angle) * radius - cos(angle) * width))
					if px >= 0 and px < size and py >= 0 and py < size:
						image.set_pixel(px, py, color)
	else:
		var cut := center + Vector2(7.0, -5.0)
		for y in size:
			for x in size:
				var point := Vector2(x + 0.5, y + 0.5)
				if point.distance_to(center) <= 15.0 and point.distance_to(cut) > 13.0:
					image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)


# --- Служебное --------------------------------------------------------------

func _make_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return panel


func _panel_column(panel: PanelContainer, margin_size: int = 8,
		separation: int = 4) -> VBoxContainer:
	var margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, margin_size)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", separation)
	margin.add_child(column)
	return column


func _title(text: String, font_size: int = 20) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = "HeaderLabel"
	label.add_theme_font_size_override("font_size", font_size)
	return label


func _caption(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", AppTheme.INK_SOFT)
	return label


func _clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
