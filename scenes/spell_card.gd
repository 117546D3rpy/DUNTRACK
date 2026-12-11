class_name SpellCard
extends Control
## Полноэкранная карточка заклинания (v1.15): просмотр, действия подготовки
## и редактор своего заклинания в одном окне.

signal closed
signal changed

const SCHOOLS := [
	"воплощение", "вызов", "иллюзия", "ограждение", "очарование",
	"некромантия", "прорицание", "преобразование",
]
const SCHOOL_ENG := {
	"воплощение": "evocation",
	"вызов": "conjuration",
	"иллюзия": "illusion",
	"ограждение": "abjuration",
	"очарование": "enchantment",
	"некромантия": "necromancy",
	"прорицание": "divination",
	"преобразование": "transmutation",
}
const DAMAGE_TYPES := [
	["огонь", "FAIR"], ["холод", "COLD"], ["электричество", "LIGHTNING"],
	["кислота", "ACID"], ["яд", "POISON"], ["некротический", "NECROTIC"],
	["излучение", "RADIANT"], ["психический", "PSYCHIC"],
	["силовое поле", "FORCE"], ["звук", "THUNDER"],
	["дробящий", "BLUDGEONING"], ["колющий", "PIERCING"],
	["рубящий", "SLASHING"],
]

var _body: VBoxContainer
var _scroll: ScrollContainer
var _buttons: VBoxContainer
var _message: Label

var _entry: Dictionary = {}
var _class_id := ""
var _mode := "view"

var _edit_name: LineEdit
var _edit_level: OptionButton
var _edit_school: OptionButton
var _edit_time: LineEdit
var _edit_range: LineEdit
var _edit_duration: LineEdit
var _edit_v: CheckButton
var _edit_s: CheckButton
var _edit_m: LineEdit
var _edit_concentration: CheckButton
var _edit_ritual: CheckButton
var _edit_dice: LineEdit
var _edit_type: OptionButton
var _edit_upcast: LineEdit
var _edit_description: TextEdit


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
	_body.add_theme_constant_override("separation", 6)
	_scroll.add_child(_body)

	_message = Label.new()
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.add_theme_color_override("font_color", AppTheme.DANGER)
	_message.visible = false
	column.add_child(_message)

	_buttons = VBoxContainer.new()
	_buttons.add_theme_constant_override("separation", 4)
	column.add_child(_buttons)


func open_view(entry: Dictionary, class_id: String) -> void:
	_entry = entry
	_class_id = class_id
	_mode = "view"
	_rebuild()


func open_edit(entry: Dictionary) -> void:
	_entry = entry
	_class_id = ""
	_mode = "edit"
	_rebuild()


func _rebuild() -> void:
	if _body == null:
		return
	_message.visible = false
	_clear(_body)
	_clear(_buttons)
	if _mode == "edit":
		_build_editor()
	else:
		_build_view()


# --- Просмотр ---------------------------------------------------------------

func _build_view() -> void:
	_scroll.custom_minimum_size = Vector2(0, 420)
	_body.add_child(_heading(str(_entry.get("name", "")), 26))
	var meta_parts: Array = [level_text(int(_entry.get("level", 0)))]
	var school := str(_entry.get("school", "")).strip_edges()
	if not school.is_empty():
		meta_parts.append(school)
	var source := str(_entry.get("source", "")).strip_edges()
	if not source.is_empty():
		meta_parts.append(source)
	if App.is_custom_spell(_entry):
		meta_parts.append("своё")
	_body.add_child(_text_label(" · ".join(meta_parts), 17, AppTheme.INK_SOFT))
	var status := _status_text()
	if not status.is_empty():
		_body.add_child(_text_label("Статус: " + status, 16, AppTheme.INK))
	var limits := App.spell_limits_text(_class_id)
	if not limits.is_empty():
		_body.add_child(_limits_chip(limits))

	var facts := _facts(_entry)
	for line in facts:
		_body.add_child(_text_label(line, 17, AppTheme.INK))
	var formula := Rules.spell_formula_text(_entry, App.character, _class_id)
	if not formula.is_empty():
		_body.add_child(_text_label("Формула: " + formula, 18, AppTheme.INK))

	var description := str(_entry.get("description", "")).strip_edges()
	_body.add_child(_text_label(description if not description.is_empty()
			else "Без описания", 18, AppTheme.INK))
	var upper := str(_entry.get("upper", "")).strip_edges()
	if not upper.is_empty():
		_body.add_child(_text_label("Усиление ячейкой: " + upper, 17,
				AppTheme.INK_SOFT))

	_add_view_actions()
	_buttons.add_child(_wide_button("Закрыть", _close))


func _facts(entry: Dictionary) -> Array:
	var lines: Array = []
	var time := str(entry.get("time", "")).strip_edges()
	if not time.is_empty():
		lines.append("Время: " + time)
	var distance := str(entry.get("range", "")).strip_edges()
	if not distance.is_empty():
		lines.append("Дистанция: " + distance)
	lines.append("Компоненты: " + components_text(entry))
	var duration := str(entry.get("duration", "")).strip_edges()
	if not duration.is_empty():
		lines.append("Длительность: " + duration)
	if bool(entry.get("concentration", false)):
		lines.append("Концентрация")
	if bool(entry.get("ritual", false)):
		lines.append("Ритуал")
	return lines


## «В/С/М (материал)»: только включённые компоненты.
static func components_text(entry: Dictionary) -> String:
	var components: Variant = entry.get("components", {})
	var parts: Array = []
	var material := ""
	var has_material := false
	if components is Dictionary:
		if bool(components.get("v", false)):
			parts.append("В")
		if bool(components.get("s", false)):
			parts.append("С")
		var raw_material: Variant = components.get("m", false)
		if raw_material is bool:
			has_material = raw_material
		elif raw_material != null:
			material = str(raw_material).strip_edges()
			has_material = not material.is_empty()
		if has_material:
			parts.append("М")
	if parts.is_empty():
		return "—"
	var text := "/".join(parts)
	if has_material and not material.is_empty():
		text += " (" + material + ")"
	return text


## «В/С/М» без материального описания — для компактных строк списка.
static func components_short(entry: Dictionary) -> String:
	var components: Variant = entry.get("components", {})
	var parts: Array = []
	if components is Dictionary:
		if bool(components.get("v", false)):
			parts.append("В")
		if bool(components.get("s", false)):
			parts.append("С")
		var raw_material: Variant = components.get("m", false)
		var has_material := false
		if raw_material is bool:
			has_material = raw_material
		elif raw_material != null:
			has_material = not str(raw_material).strip_edges().is_empty()
		if has_material:
			parts.append("М")
	if parts.is_empty():
		return "—"
	return "/".join(parts)


static func level_text(level: int) -> String:
	return "Заговор" if level <= 0 else "%d-й уровень" % level


func _status_text() -> String:
	if _class_id.is_empty():
		return ""
	var spell_id := str(_entry.get("id", ""))
	if App.is_spell_pinned(_class_id, spell_id):
		return "Закреплено"
	if App.uses_preparation(_class_id):
		return "Подготовлено" if App.character.has_spell(
				"prepared", _class_id, spell_id) else "Не добавлено"
	if App.character.has_spell("known", _class_id, spell_id):
		return "Известно"
	return "Не добавлено"


func _limits_chip(text: String) -> Control:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.957, 0.910, 0.796, 0.85)
	style.border_color = Color(0.541, 0.427, 0.231, 0.5)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	panel.add_theme_stylebox_override("panel", style)
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", AppTheme.INK)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(label)
	return panel


func _add_view_actions() -> void:
	var spell_id := str(_entry.get("id", ""))
	var always := not _class_id.is_empty() \
			and App.always_prepared(_class_id).has(spell_id)
	var pinned := not _class_id.is_empty() \
			and App.is_spell_pinned(_class_id, spell_id)
	var available := not _class_id.is_empty() \
			and App.spell_available_for(_class_id, _entry)
	var class_label := Rules.class_name_ru(_class_id) if not _class_id.is_empty() else ""
	if App.is_custom_spell(_entry):
		_buttons.add_child(_wide_button("Изменить", _start_edit))
		var delete := _wide_button("Удалить из библиотеки", _delete_entry)
		delete.theme_type_variation = "DangerButton"
		_buttons.add_child(delete)
	if _class_id.is_empty():
		return
	if always:
		var fixed_button := _wide_button("Закреплено подклассом", func() -> void: pass)
		fixed_button.disabled = true
		_buttons.add_child(fixed_button)
		return
	if available:
		_buttons.add_child(_wide_button(
				"Открепить" if pinned else "Закрепить", _toggle_pinned))
	if not available:
		_body.add_child(_text_label("Недоступно для класса " + class_label + ".",
				16, AppTheme.INK_SOFT))
		return
	## Закреплённое нельзя готовить/снимать, пока не откреплено.
	if pinned:
		return
	if App.uses_preparation(_class_id):
		if App.has_spellbook(_class_id):
			var in_book := App.character.has_spell("spellbook", _class_id, spell_id)
			_buttons.add_child(_wide_button(
					"Убрать из книги" if in_book else "Записать в книгу",
					_toggle_book))
		var prepared := App.character.has_spell("prepared", _class_id, spell_id)
		_buttons.add_child(_wide_button(
				"Снять подготовку" if prepared else "Подготовить",
				_toggle_prepared))
	else:
		var known := App.character.has_spell("known", _class_id, spell_id)
		_buttons.add_child(_wide_button(
				"Убрать из известных" if known else "Добавить в известные",
				_toggle_known))


func _toggle_pinned() -> void:
	if App.toggle_spell_pinned(_class_id, str(_entry.get("id", ""))):
		changed.emit()
		_rebuild()


func _toggle_prepared() -> void:
	if App.toggle_spell_prepared(_class_id, str(_entry.get("id", ""))):
		changed.emit()
		_rebuild()


func _toggle_known() -> void:
	if App.toggle_spell_known(_class_id, str(_entry.get("id", ""))):
		changed.emit()
		_rebuild()


func _toggle_book() -> void:
	if App.toggle_spellbook(_class_id, str(_entry.get("id", ""))):
		changed.emit()
		_rebuild()


func _delete_entry() -> void:
	if App.delete_custom_spell(str(_entry.get("id", ""))):
		changed.emit()
		_close()


# --- Редактор своего заклинания -------------------------------------------

func _build_editor() -> void:
	_scroll.custom_minimum_size = Vector2(0, 620)
	_body.add_child(_heading("Своё заклинание" if _entry.is_empty()
			else "Изменить заклинание", 26))
	_body.add_child(_text_label("Обязательны только название и уровень.",
			16, AppTheme.INK_SOFT))

	_edit_name = _make_edit(str(_entry.get("name", "")))
	_body.add_child(_field_row("Название", _edit_name))

	_edit_level = OptionButton.new()
	_edit_level.custom_minimum_size = Vector2(0, 64)
	_edit_level.add_theme_font_size_override("font_size", 19)
	for level in 10:
		_edit_level.add_item(level_text(level))
	_edit_level.select(clampi(int(_entry.get("level", 0)), 0, 9))
	_body.add_child(_field_row("Уровень", _edit_level))

	_edit_school = OptionButton.new()
	_edit_school.custom_minimum_size = Vector2(0, 64)
	_edit_school.add_theme_font_size_override("font_size", 19)
	_edit_school.add_item("—")
	for school in SCHOOLS:
		_edit_school.add_item(school)
	var current_school := str(_entry.get("school", ""))
	_edit_school.select(maxi(0, SCHOOLS.find(current_school) + 1))
	_body.add_child(_field_row("Школа", _edit_school))

	_edit_time = _make_edit(str(_entry.get("time", "")))
	_edit_time.placeholder_text = "1 действие"
	_body.add_child(_field_row("Время", _edit_time))
	_edit_range = _make_edit(str(_entry.get("range", "")))
	_edit_range.placeholder_text = "60 футов"
	_body.add_child(_field_row("Дистанция", _edit_range))
	_edit_duration = _make_edit(str(_entry.get("duration", "")))
	_edit_duration.placeholder_text = "Мгновенная"
	_body.add_child(_field_row("Длительность", _edit_duration))

	var components: Variant = _entry.get("components", {})
	if not (components is Dictionary):
		components = {}
	var components_row := HBoxContainer.new()
	components_row.add_theme_constant_override("separation", 12)
	_edit_v = _toggle("В", bool(components.get("v", false)))
	_edit_s = _toggle("С", bool(components.get("s", false)))
	components_row.add_child(_edit_v)
	components_row.add_child(_edit_s)
	_body.add_child(_field_row("Компоненты", components_row))
	_edit_m = _make_edit(str(components.get("m", "")))
	_edit_m.placeholder_text = "Материальный компонент (необязательно)"
	_body.add_child(_field_row("Материал", _edit_m))

	var toggles := HBoxContainer.new()
	toggles.add_theme_constant_override("separation", 12)
	_edit_concentration = _toggle("Концентрация",
			bool(_entry.get("concentration", false)))
	_edit_ritual = _toggle("Ритуал", bool(_entry.get("ritual", false)))
	toggles.add_child(_edit_concentration)
	toggles.add_child(_edit_ritual)
	_body.add_child(toggles)

	var dice_row := HBoxContainer.new()
	dice_row.add_theme_constant_override("separation", 8)
	_edit_dice = _make_edit(str(_dice_of(_entry)))
	_edit_dice.placeholder_text = "2к6"
	_edit_dice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dice_row.add_child(_edit_dice)
	_edit_type = OptionButton.new()
	_edit_type.custom_minimum_size = Vector2(190, 64)
	_edit_type.add_theme_font_size_override("font_size", 18)
	_edit_type.add_item("—")
	for pair in DAMAGE_TYPES:
		_edit_type.add_item(str(pair[0]))
	_edit_type.add_item("лечение")
	var current_code := _type_code_of(_entry)
	var current_index := 0
	for index in DAMAGE_TYPES.size():
		if str(DAMAGE_TYPES[index][1]) == current_code:
			current_index = index + 1
	if _heals(_entry):
		current_index = _edit_type.item_count - 1
	_edit_type.select(current_index)
	dice_row.add_child(_edit_type)
	_body.add_child(_field_row("Урон/лечение", dice_row))

	_edit_upcast = _make_edit(str(_entry.get("upper", "")))
	_edit_upcast.placeholder_text = "Например: +1к6 за уровень ячейки"
	_body.add_child(_field_row("Усиление ячейкой", _edit_upcast))

	_edit_description = TextEdit.new()
	_edit_description.text = str(_entry.get("description", ""))
	_edit_description.custom_minimum_size = Vector2(0, 110)
	_edit_description.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_edit_description.add_theme_font_size_override("font_size", 18)
	TouchFocus.attach(_edit_description)
	_body.add_child(_field_label("Описание"))
	_body.add_child(_edit_description)

	_buttons.add_child(_wide_button("Сохранить", _save_editor))
	_buttons.add_child(_wide_button("Отмена", _close))


func _save_editor() -> void:
	var name := _edit_name.text.strip_edges()
	if name.is_empty():
		_show_message("Укажите название заклинания")
		return
	var level := maxi(0, _edit_level.selected)
	var school_index := _edit_school.selected - 1
	var school: String = SCHOOLS[school_index] if school_index >= 0 else ""
	var components := {
		"v": _edit_v.button_pressed,
		"s": _edit_s.button_pressed,
		"m": _edit_m.text.strip_edges(),
	}
	var dice := _normalize_dice(_edit_dice.text)
	var type_index := _edit_type.selected - 1
	var healing := type_index >= DAMAGE_TYPES.size()
	var code := ""
	var type_label := ""
	if type_index >= 0 and not healing:
		code = str(DAMAGE_TYPES[type_index][1])
		type_label = str(DAMAGE_TYPES[type_index][0])
	var rolls: Array = []
	var formula := ""
	if not dice.is_empty():
		rolls.append({
			"dice": dice,
			"types": [code] if not code.is_empty() else [],
			"healing": healing,
		})
		formula = dice + " " + ("лечение" if healing else type_label)
	formula = formula.strip_edges()
	var class_list: Array = []
	if _entry.get("classes") is Array:
		class_list = (_entry.get("classes") as Array).duplicate()
	var entry := {
		"id": str(_entry.get("id", "")),
		"name": name,
		"name_eng": str(_entry.get("name_eng", "")),
		"level": level,
		"school": school,
		"school_eng": SCHOOL_ENG.get(school, ""),
		"time": _edit_time.text.strip_edges(),
		"range": _edit_range.text.strip_edges(),
		"duration": _edit_duration.text.strip_edges(),
		"concentration": _edit_concentration.button_pressed,
		"ritual": _edit_ritual.button_pressed,
		"components": components,
		"classes": class_list,
		"subclasses": [],
		"source": "Своё",
		"description": _edit_description.text,
		"upper": _edit_upcast.text.strip_edges(),
		"formula": formula,
		"damage": {"rolls": rolls, "upcast": dice},
		"synonyms": [],
		"custom": true,
	}
	var saved := App.save_custom_spell(entry)
	_entry = saved
	_mode = "view"
	changed.emit()
	_rebuild()


func _start_edit() -> void:
	_mode = "edit"
	_rebuild()


func _dice_of(entry: Dictionary) -> String:
	var damage: Variant = entry.get("damage", {})
	if not (damage is Dictionary):
		return ""
	var rolls: Variant = damage.get("rolls")
	if not (rolls is Array):
		return ""
	for roll in rolls:
		if roll is Dictionary:
			return str(roll.get("dice", ""))
	return ""


func _type_code_of(entry: Dictionary) -> String:
	var damage: Variant = entry.get("damage", {})
	if not (damage is Dictionary):
		return ""
	var rolls: Variant = damage.get("rolls")
	if not (rolls is Array):
		return ""
	for roll in rolls:
		if roll is Dictionary and not bool(roll.get("healing", false)):
			var types: Variant = roll.get("types", [])
			if types is Array and not types.is_empty():
				return str(types[0])
	return ""


func _heals(entry: Dictionary) -> bool:
	var damage: Variant = entry.get("damage", {})
	if not (damage is Dictionary):
		return false
	var rolls: Variant = damage.get("rolls")
	if not (rolls is Array):
		return false
	for roll in rolls:
		if roll is Dictionary and bool(roll.get("healing", false)):
			return true
	return false


static func _normalize_dice(text: String) -> String:
	var clean := text.strip_edges().to_lower().replace(" ", "")
	var found := RegEx.create_from_string(r"(\d*)\s*[кd]\s*(\d+)").search(clean)
	if found == null:
		return ""
	var count := found.get_string(1)
	if count.is_empty():
		count = "1"
	return "%sк%s" % [count, found.get_string(2)]


# --- Служебное --------------------------------------------------------------

func _show_message(text: String) -> void:
	_message.text = text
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
	return _text_label(text, 16, AppTheme.INK_SOFT)


func _field_row(title: String, field: Control) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	column.add_child(_field_label(title))
	column.add_child(field)
	return column


func _make_edit(value: String) -> LineEdit:
	var field := LineEdit.new()
	field.text = value
	field.custom_minimum_size = Vector2(0, 64)
	field.add_theme_font_size_override("font_size", 19)
	field.select_all_on_focus = true
	TouchFocus.attach(field)
	return field


func _toggle(text: String, pressed: bool) -> CheckButton:
	var button := CheckButton.new()
	button.text = text
	button.button_pressed = pressed
	button.add_theme_font_size_override("font_size", 18)
	return button


func _wide_button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 80)
	button.add_theme_font_size_override("font_size", 21)
	button.pressed.connect(action)
	return button


func _clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
