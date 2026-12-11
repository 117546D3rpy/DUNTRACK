extends Control
## Вкладка «Трекер» v1.5: крупные рельсы с единым шагом (§4), тугой драг
## с вибрацией, обычная прокрутка свайпом и тонкий индикатор.
## Здоровье (разряды, временные хиты, кости хитов, кнопки отдыха),
## ячейки заклинаний с цифрой уровня слева, статус и ресурсы классов.

const COUNTER_ROW_SCENE := preload("res://scenes/counter_row.tscn")
const RAIL_SCENE := preload("res://scenes/tracker_rail.tscn")

const HP_STEPS := [100, 10, 1]
const HIT_DIE_ORDER := ["d6", "d8", "d10", "d12"]

var _hp_rails: Array[TrackerRail] = []
var _temp_tens_rail: TrackerRail
var _temp_units_rail: TrackerRail

var _hit_dice_box: HBoxContainer
var _hit_dice_rails: Dictionary = {}
var _hp_rails_row: HBoxContainer
var _temp_rails_row: HBoxContainer
## Контейнер блоков здоровья: HP, временные хиты и кости.
var _health_flow: HFlowContainer
var _health_frames: Array[Control] = []
var _fitting_health := false
var _hit_dice_signature: Dictionary = {}

var _rest_short: Button
var _rest_long: Button
var _short_rest_dialog: ConfirmationDialog
var _long_rest_dialog: ConfirmationDialog

var _slots_panel: PanelContainer
var _slots_grid: HFlowContainer
var _slots_row: SlotsBoard
var _right_overlay: VBoxContainer
var _slots_signature: Array = []
var _slot_rails: Dictionary = {}
var _pact_rail: TrackerRail = null

var _stats_panel: PanelContainer
var _stats_flow: HFlowContainer
## Концентрация, истощение и спасброски — горизонтальные шкалы (v1.9.1).
var _concentration_bar: HorizontalRail
var _death_success_bar: HorizontalRail
var _death_fail_bar: HorizontalRail
## Горизонтальная шкала истощения справа от кнопок отдыха (v1.9).
var _exhaustion_bar: HorizontalRail

var _resources_panel: PanelContainer
var _resources_box: HFlowContainer

var _resource_ids: Array = []
var _resource_rows: Dictionary = {}
var _resource_layout_pending := false


func _ready() -> void:
	_build()
	App.changed.connect(_refresh)
	App.settings_changed.connect(_on_settings_changed)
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

	var column := ScrollSwipe.new()
	column.scroll = scroll
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	_build_health(column)
	_build_slots(column)
	_build_stats(column)
	_build_resources(column)

	_long_rest_dialog = ConfirmationDialog.new()
	_long_rest_dialog.title = "Долгий отдых"
	_long_rest_dialog.dialog_text = \
			"Долгий отдых — не меньше восьми часов сна: восстанавливает здоровье, " \
			+ "все ячейки заклинаний, магию договора, ресурсы и часть костей хитов.\n\nПровести?"
	_long_rest_dialog.ok_button_text = "Отдохнуть"
	_long_rest_dialog.cancel_button_text = "Отмена"
	_long_rest_dialog.confirmed.connect(_on_long_rest_confirmed)
	add_child(_long_rest_dialog)
	_long_rest_dialog.theme = get_theme()
	DialogFit.configure(_long_rest_dialog)

	_short_rest_dialog = ConfirmationDialog.new()
	_short_rest_dialog.title = "Короткий отдых"
	_short_rest_dialog.dialog_text = \
			"Короткий отдых — не меньше часа тишины: восстанавливает ресурсы " \
			+ "с перезарядкой «короткий отдых» и все ячейки магии договора. " \
			+ "Здоровье и обычные ячейки не восстанавливаются.\n\nПровести?"
	_short_rest_dialog.ok_button_text = "Отдохнуть"
	_short_rest_dialog.cancel_button_text = "Отмена"
	_short_rest_dialog.confirmed.connect(_on_short_rest_confirmed)
	add_child(_short_rest_dialog)
	_short_rest_dialog.theme = get_theme()
	DialogFit.configure(_short_rest_dialog)


# --- Здоровье ---------------------------------------------------------------

func _build_health(parent: VBoxContainer) -> void:
	var panel := _make_panel()
	parent.add_child(panel)
	var column := _panel_column(panel, 8, 4)

	## Шапка: «Здоровье» слева, кнопки отдыха справа. Под ними — невидимая
	## граница: ряд рельс начинается ниже кнопок и не заходит под них.
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	header.custom_minimum_size = Vector2(0, 48)
	column.add_child(header)
	var health_title := _title("Здоровье", 20)
	health_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	health_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(health_title)
	_rest_short = _rest_button(_icon_texture("sun"))
	_rest_short.pressed.connect(_confirm_short_rest)
	header.add_child(_rest_short)
	_rest_long = _rest_button(_icon_texture("moon"))
	_rest_long.pressed.connect(_confirm_long_rest)
	header.add_child(_rest_long)
	call_deferred("_fit_health_frames")

	## Перенос строк: на крупной толщине рельс блоки не помещаются в ширину.
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", App.rail_spacing)
	row.add_theme_constant_override("v_separation", 8)
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	column.add_child(row)
	_health_flow = row
	_health_flow.resized.connect(_fit_health_frames)

	# Текущее HP: только разрядные рельсы (итог и максимум не дублируем).
	var current := VBoxContainer.new()
	current.add_theme_constant_override("separation", 2)
	_add_health_frame(row, current)
	var caption := _caption("Текущее", 13)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	current.add_child(caption)

	var rails_row := HBoxContainer.new()
	rails_row.alignment = BoxContainer.ALIGNMENT_CENTER
	rails_row.add_theme_constant_override("separation", App.rail_spacing)
	current.add_child(rails_row)
	_hp_rails_row = rails_row
	for index in 3:
		var rail := _make_rail(9, 0, HP_STEPS[index])
		rail.value_changed.connect(_set_hp_digit.bind(index))
		rails_row.add_child(rail)
		_hp_rails.append(rail)

	# Временные хиты: десятки + единицы, 0–99.
	var temp_block := VBoxContainer.new()
	temp_block.add_theme_constant_override("separation", 2)
	_add_health_frame(row, temp_block)
	var temp_caption := _caption("Временное", 13)
	temp_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	temp_block.add_child(temp_caption)
	var temp_rails := HBoxContainer.new()
	temp_rails.alignment = BoxContainer.ALIGNMENT_CENTER
	temp_rails.add_theme_constant_override("separation", App.rail_spacing)
	temp_block.add_child(temp_rails)
	_temp_rails_row = temp_rails
	_temp_tens_rail = _make_rail(9, 0, 10)
	_temp_tens_rail.value_changed.connect(_set_temp_digit.bind(true))
	temp_rails.add_child(_temp_tens_rail)
	_temp_units_rail = _make_rail(9, 0, 1)
	_temp_units_rail.value_changed.connect(_set_temp_digit.bind(false))
	temp_rails.add_child(_temp_units_rail)

	# Кости хитов: один ряд, подпись «к6» по центру над рельсой.
	var hd_block := VBoxContainer.new()
	hd_block.add_theme_constant_override("separation", 2)
	_add_health_frame(row, hd_block)
	var hd_caption := _caption("Кости хитов", 13)
	hd_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hd_block.add_child(hd_caption)
	_hit_dice_box = HBoxContainer.new()
	_hit_dice_box.add_theme_constant_override("separation", App.rail_spacing)
	_hit_dice_box.alignment = BoxContainer.ALIGNMENT_CENTER
	hd_block.add_child(_hit_dice_box)


## Лёгкая рамка вокруг группы здоровья: отделяет текущее, временное и кости.
func _health_frame(content: Control) -> PanelContainer:
	var frame := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_color = Color(0.541, 0.427, 0.231, 0.55)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 2
	style.content_margin_bottom = 2
	frame.add_theme_stylebox_override("panel", style)
	frame.add_child(content)
	return frame


func _add_health_frame(row: HFlowContainer, content: Control) -> void:
	var frame := _health_frame(content)
	_health_frames.append(frame)
	row.add_child(frame)


## Каждая рамка — по своему содержимому плюс постоянный запас 16 px.
## Так нет ни пустых третей, ни прижатых к рамке рельс; при нехватке
## ширины HFlow переносит группы, а не раздувает каждую до самой широкой.
func _fit_health_frames() -> void:
	if _fitting_health or _health_flow == null or _health_frames.is_empty():
		return
	_fitting_health = true
	for frame in _health_frames:
		var content: Control = frame.get_child(0) if frame.get_child_count() > 0 else null
		var natural := content.get_combined_minimum_size().x if content != null else 0.0
		frame.custom_minimum_size.x = ceilf(natural + 16.0)
	_fitting_health = false


func _refresh_health(character: CharacterState) -> void:
	_configure_hp_rails(character)
	_temp_tens_rail.set_value(character.temp_hp / 10)
	_temp_units_rail.set_value(character.temp_hp % 10)
	_rest_short.disabled = character.classes.is_empty()
	_rest_long.disabled = character.classes.is_empty()
	_refresh_hit_dice(character)


## Рельсы HP: скрываем лишние разряды и ограничиваем их максимумом из настроек.
func _configure_hp_rails(character: CharacterState) -> void:
	var maxima := Rules.hp_digit_maxes(character.hp_max)
	var digits := [
		character.hp_cur / 100,
		(character.hp_cur / 10) % 10,
		character.hp_cur % 10,
	]
	for index in 3:
		var rail := _hp_rails[index]
		var maximum := int(maxima[index])
		rail.visible = maximum > 0
		if maximum <= 0:
			continue
		var current := mini(int(digits[index]), maximum)
		if rail.max_value != maximum:
			rail.setup(maximum, current, HP_STEPS[index])
		else:
			rail.set_value(current)


func _refresh_hit_dice(character: CharacterState) -> void:
	var maxima := Rules.hit_dice_max(character.classes)
	if maxima != _hit_dice_signature:
		_hit_dice_signature = maxima.duplicate()
		_clear(_hit_dice_box)
		_hit_dice_rails.clear()
		## Порядок: больше костей — левее; при равенстве — крупнее кость.
		var order: Array = []
		for key in HIT_DIE_ORDER:
			if int(maxima[key]) > 0:
				order.append(key)
		order.sort_custom(func(a, b):
			var count_diff := int(maxima[b]) - int(maxima[a])
			if count_diff != 0:
				return count_diff < 0
			return HIT_DIE_ORDER.find(str(b)) < HIT_DIE_ORDER.find(str(a)))
		for key in order:
			var maximum := int(maxima[key])
			## Один ряд: подпись сверху, рельса под ней. Все кости остаются
			## на одной линии и не переносятся вниз.
			var block := VBoxContainer.new()
			block.add_theme_constant_override("separation", 2)
			block.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			_hit_dice_box.add_child(block)
			var die_label := Label.new()
			die_label.text = "к" + key.substr(1)
			die_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			die_label.add_theme_font_size_override("font_size", 16)
			die_label.add_theme_color_override("font_color", AppTheme.INK_SOFT)
			block.add_child(die_label)
			var current := character.hit_die_remaining(key)
			var rails: Array = []
			if maximum > 10:
				## Больше десяти — две рельсы, как у здоровья: десятки и единицы.
				var digit_row := HBoxContainer.new()
				digit_row.add_theme_constant_override("separation", App.rail_spacing)
				digit_row.alignment = BoxContainer.ALIGNMENT_CENTER
				block.add_child(digit_row)
				var tens := _make_rail(maximum / 10, current / 10, 10)
				tens.value_changed.connect(_on_hit_die_digit.bind(key, maximum, true))
				digit_row.add_child(tens)
				var units := _make_rail(9, current % 10, 1)
				units.value_changed.connect(_on_hit_die_digit.bind(key, maximum, false))
				digit_row.add_child(units)
				rails = [tens, units]
			else:
				var rail := _make_rail(maximum, current, 1)
				rail.value_changed.connect(_on_hit_die_changed.bind(key, maximum))
				block.add_child(rail)
				rails = [rail]
			_hit_dice_rails[key] = rails
		call_deferred("_fit_health_frames")
		return
	for key in _hit_dice_rails.keys():
		var rails: Array = _hit_dice_rails[key]
		var current := character.hit_die_remaining(key)
		if rails.size() == 2:
			(rails[0] as TrackerRail).set_value(current / 10)
			(rails[1] as TrackerRail).set_value(current % 10)
		elif not rails.is_empty():
			(rails[0] as TrackerRail).set_value(current)
	call_deferred("_fit_health_frames")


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
	App.set_hp_cur(mini(total, App.character.hp_max))


func _set_temp_digit(digit: int, tens: bool) -> void:
	var total := int(digit) * (10 if tens else 1)
	total += (App.character.temp_hp % 10) if tens else (App.character.temp_hp / 10 * 10)
	App.set_temp_hp(total)


func _on_hit_die_changed(value: int, key: String, _maximum: int) -> void:
	App.set_hit_die(key, value)


## Две рельсы для костей > 10: tens — десятки, иначе единицы.
func _on_hit_die_digit(digit: int, key: String, maximum: int, tens_digit: bool) -> void:
	var current := App.character.hit_die_remaining(key)
	var tens := current / 10
	var units := current % 10
	if tens_digit:
		tens = clampi(digit, 0, maximum / 10)
	else:
		units = clampi(digit, 0, 9)
	App.set_hit_die(key, clampi(tens * 10 + units, 0, maximum))


# --- Отдых ------------------------------------------------------------------

## Оба отдыха спрашивают подтверждение: окно объясняет, что делает кнопка.
func _confirm_short_rest() -> void:
	DialogFit.popup(_short_rest_dialog, self)


func _confirm_long_rest() -> void:
	DialogFit.popup(_long_rest_dialog, self)


func _on_short_rest_confirmed() -> void:
	var result := App.short_rest()
	App.show_message(_short_rest_summary(result))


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
	## Сетка ячеек — на всю ширину; договор и концентрация — правый нижний блок.
	var slots_row := SlotsBoard.new()
	_slots_row = slots_row
	column.add_child(slots_row)
	_slots_grid = HFlowContainer.new()
	_slots_grid.alignment = FlowContainer.ALIGNMENT_BEGIN
	_slots_grid.add_theme_constant_override("h_separation", App.rail_spacing)
	_slots_grid.add_theme_constant_override("v_separation", 6)
	_right_overlay = VBoxContainer.new()
	_right_overlay.add_theme_constant_override("separation", 0)
	var concentration_block := VBoxContainer.new()
	concentration_block.add_theme_constant_override("separation", 0)
	_right_overlay.add_child(concentration_block)
	_concentration_bar = _stat_bar_block(concentration_block, "Концентрация", 1)
	_concentration_bar.value_changed.connect(App.set_concentration)
	slots_row.setup(_slots_grid, _right_overlay)


func _refresh_slots(character: CharacterState) -> void:
	var maximums := Rules.spell_slots(character.classes, character.class_subclasses)
	var pact := Rules.pact_magic(character.class_level("warlock"))
	var pact_count := int(pact["count"])
	var has_slots := false
	for value in maximums:
		if int(value) > 0:
			has_slots = true
	var empty := not has_slots and pact_count == 0
	_slots_panel.visible = not empty
	_slots_row.visible = not empty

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
		# Цифра уровня — над рельсой; так девять колонок влезают в ряд.
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 0)
		cell.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_slots_grid.add_child(cell)
		var level_label := Label.new()
		level_label.text = str(level + 1)
		level_label.theme_type_variation = "HeaderLabel"
		level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		level_label.add_theme_font_size_override("font_size", 24)
		cell.add_child(level_label)
		var rail := _make_rail(maximum, character.slot_remaining(level, maximum), 1)
		rail.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		rail.value_changed.connect(_on_slot_changed.bind(level, maximum))
		cell.add_child(rail)
		_slot_rails[level] = rail

	var pact_count := int(pact["count"])
	if pact_count > 0:
		## Магия договора: подпись «Договор N ур.» одной строкой латунным,
		## шарик на рельсе — красная медь.
		var pact_cell := VBoxContainer.new()
		pact_cell.add_theme_constant_override("separation", 0)
		pact_cell.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_slots_grid.add_child(pact_cell)
		var pact_letter := Label.new()
		pact_letter.text = "Договор %d ур." % int(pact["level"])
		pact_letter.theme_type_variation = "HeaderLabel"
		pact_letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pact_letter.add_theme_font_size_override("font_size", 24)
		pact_cell.add_child(pact_letter)
		var pact_rail := _make_rail(pact_count, character.pact_remaining(pact_count), 1)
		pact_rail.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		pact_rail.copper_ball = true
		pact_rail.value_changed.connect(_on_pact_changed.bind(pact_count))
		pact_cell.add_child(pact_rail)
		_pact_rail = pact_rail



func _on_slot_changed(value: int, level: int, maximum: int) -> void:
	App.set_slot_remaining(level, maximum, value)


func _on_pact_changed(value: int, pact_count: int) -> void:
	App.set_pact_remaining(pact_count, value)


# --- Концентрация, истощение, спасброски ------------------------------------

func _build_stats(parent: VBoxContainer) -> void:
	_stats_panel = _make_panel()
	parent.add_child(_stats_panel)
	var column := _panel_column(_stats_panel, 8, 4)
	## Истощение — отдельный блок; успех и провал — в общей колонке,
	## поэтому провал стоит ровно под успехом на любом экране.
	_stats_flow = HFlowContainer.new()
	_stats_flow.add_theme_constant_override("h_separation", App.rail_spacing)
	_stats_flow.add_theme_constant_override("v_separation", 6)
	_stats_flow.alignment = FlowContainer.ALIGNMENT_CENTER
	column.add_child(_stats_flow)

	_exhaustion_bar = _stat_bar_block(_stats_flow, "Истощение", 5)
	_exhaustion_bar.value_changed.connect(App.set_exhaustion)
	var saves := VBoxContainer.new()
	saves.add_theme_constant_override("separation", 6)
	_stats_flow.add_child(saves)
	_death_success_bar = _stat_bar_block(saves, "Успех", 3)
	_death_success_bar.value_changed.connect(App.set_death_success)
	_death_fail_bar = _stat_bar_block(saves, "Провал", 3)
	_death_fail_bar.value_changed.connect(App.set_death_fail)


func _stat_bar_block(parent: Container, title: String,
		maximum: int) -> HorizontalRail:
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 0)
	parent.add_child(block)
	var caption := _caption(title, 13)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	block.add_child(caption)
	var rail := HorizontalRail.new()
	rail.setup(maximum, 0)
	rail.set_thickness(App.rail_thickness)
	rail.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rail.set_vibration_strength(App.vibration)
	block.add_child(rail)
	return rail


func _refresh_stats(character: CharacterState) -> void:
	## Истощение и спасброски видны всегда, даже без уровней (v1.11).
	_stats_panel.visible = true
	_exhaustion_bar.set_value(character.exhaustion)
	_death_success_bar.set_value(character.death_success)
	_death_fail_bar.set_value(character.death_fail)


# --- Ресурсы класса ---------------------------------------------------------

func _build_resources(parent: VBoxContainer) -> void:
	_resources_panel = _make_panel()
	parent.add_child(_resources_panel)
	var column := _panel_column(_resources_panel, 8, 4)
	## Ресурсы в два столбца; заголовок блока не нужен — панели и так читаются.
	_resources_box = HFlowContainer.new()
	_resources_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_resources_box.alignment = FlowContainer.ALIGNMENT_BEGIN
	_resources_box.add_theme_constant_override("h_separation", App.rail_spacing)
	_resources_box.add_theme_constant_override("v_separation", App.rail_spacing)
	_resources_box.resized.connect(_layout_resources_deferred)
	column.add_child(_resources_box)
	## Раскладка обязана пересчитаться, когда страница становится видимой:
	## пока трекер скрыт, ширина контейнера равна нулю.
	visibility_changed.connect(_on_page_visibility_changed)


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
	if not HorizontalRail.is_dragging_active():
		_layout_resources_deferred()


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
		row.minimum_size_changed.connect(_layout_resources_deferred)
		_resource_rows[resource_id] = row
	_force_resource_layout()


## Страницу показали — ширина контейнера стала настоящей.
func _on_page_visibility_changed() -> void:
	if visible and _resources_box.get_child_count() > 0:
		_layout_resources_deferred()


## Подключение ONE_SHOT к process_frame, которое не умирает от ошибки
## «signal already connected»: повторный вызов пока прежний ещё висит —
## просто лишний.
func _schedule_next_frame(callable: Callable) -> void:
	var frame := get_tree().process_frame
	if frame.is_connected(callable):
		return
	frame.connect(callable, CONNECT_ONE_SHOT)


func _layout_resources_deferred() -> void:
	if _resource_layout_pending:
		return
	_resource_layout_pending = true
	call_deferred("_run_resource_layout")


func _run_resource_layout() -> void:
	_resource_layout_pending = false
	_layout_resources()


func _force_resource_layout() -> void:
	_layout_resources_deferred()
	## Второй проход после того, как шрифты и рельсы новых строк
	## окончательно посчитали минимальные размеры.
	_schedule_next_frame(_run_resource_layout)


## Полные строки сверху, короткие ниже; две короткие пакуются в ряд.
## Ширина берётся только из реального контейнера — иначе на первом кадре
## после добавления ресурса получается неверная раскладка.
func _layout_resources() -> void:
	if _resources_box == null or not is_inside_tree():
		return
	## Скрытая страница не пересчитывается: ширина там не настоящая.
	## При показе страницы раскладку запустит visibility_changed.
	if not visible:
		return
	var full_width := _resources_box.size.x
	if full_width <= 1.0:
		_schedule_next_frame(_layout_resources)
		return
	var gap := float(App.rail_spacing)
	var half_width := (full_width - gap) * 0.5
	var inner_half := maxf(1.0, half_width - 8.0)
	var inner_full := maxf(1.0, full_width - 8.0)
	var wide: Array = []
	var short: Array = []
	for row in _resources_box.get_children():
		if not row.has_method("required_width"):
			continue
		## +8 — внутренние поля CounterRow.
		var needed := float(row.required_width()) + 8.0
		if needed <= half_width:
			short.append(row)
		else:
			wide.append(row)
	wide.sort_custom(func(a: Control, b: Control) -> bool:
		return float(a.required_width()) > float(b.required_width()))
	short.sort_custom(func(a: Control, b: Control) -> bool:
		return float(a.required_width()) > float(b.required_width()))
	var ordered: Array = wide + short
	for index in ordered.size():
		var row: Control = ordered[index]
		_resources_box.move_child(row, index)
		var is_half := short.has(row)
		var width := half_width if is_half else full_width
		row.custom_minimum_size.x = width
		row.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		row.set_available_width(inner_half if is_half else inner_full)
	_resources_box.queue_sort()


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
	for group in _hit_dice_rails.values():
		rails.append_array(group)
	rails.append_array(_slot_rails.values())
	if _pact_rail != null:
		rails.append(_pact_rail)
	return rails


## §6: смена толщины/вибрации/отступа перестраивает рельсы немедленно.
func _on_settings_changed() -> void:
	if _health_flow != null:
		_health_flow.add_theme_constant_override("h_separation", App.rail_spacing)
	if _hp_rails_row != null:
		_hp_rails_row.add_theme_constant_override("separation", App.rail_spacing)
	if _temp_rails_row != null:
		_temp_rails_row.add_theme_constant_override("separation", App.rail_spacing)
	if _hit_dice_box != null:
		_hit_dice_box.add_theme_constant_override("separation", App.rail_spacing)
	if _slots_grid != null:
		_slots_grid.add_theme_constant_override("h_separation", App.rail_spacing)
	if _resources_box != null:
		_resources_box.add_theme_constant_override("h_separation", App.rail_spacing)
		_resources_box.add_theme_constant_override("v_separation", App.rail_spacing)
		for row in _resources_box.get_children():
			if row.has_method("apply_style"):
				row.apply_style()
		_layout_resources()
	if _stats_flow != null:
		_stats_flow.add_theme_constant_override("h_separation", App.rail_spacing)
	call_deferred("_fit_health_frames")
	for rail in _all_rails():
		if rail is TrackerRail and is_instance_valid(rail):
			rail.set_thickness(App.rail_thickness)
			rail.set_vibration_strength(App.vibration)
	if _concentration_bar != null and is_instance_valid(_concentration_bar):
		_concentration_bar.set_thickness(App.rail_thickness)
		_concentration_bar.set_vibration_strength(App.vibration)
	if _exhaustion_bar != null and is_instance_valid(_exhaustion_bar):
		_exhaustion_bar.set_thickness(App.rail_thickness)
		_exhaustion_bar.set_vibration_strength(App.vibration)
	if _death_success_bar != null and is_instance_valid(_death_success_bar):
		_death_success_bar.set_thickness(App.rail_thickness)
		_death_success_bar.set_vibration_strength(App.vibration)
	if _death_fail_bar != null and is_instance_valid(_death_fail_bar):
		_death_fail_bar.set_thickness(App.rail_thickness)
		_death_fail_bar.set_vibration_strength(App.vibration)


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
	if _concentration_bar != null:
		_concentration_bar.set_value(character.concentration)


# --- Кнопки отдыха и иконки -------------------------------------------------

## Квадратная кнопка-иконка без подписи: экономит место под здоровьем.
## Фиксированные кнопки отдыха в правом верхнем углу страницы. Наложены
## поверх прокрутки, поэтому не влияют ни на ширину, ни на высоту контента.
func _rest_button(icon: Texture2D) -> Button:
	var button := Button.new()
	button.icon = icon
	button.expand_icon = true
	button.custom_minimum_size = Vector2(48, 48)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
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
