extends Control
## Вкладка «Инвентарь»: панель «Вывод», деньги, добавление предметов,
## список с дрэгом и карточка предмета.

const ROW_HEIGHT := 96
const ITEM_CARD_SCENE := preload("res://scenes/item_card.tscn")

const CURRENCY_TITLES := {
	"pp": "Платиновые (пм)",
	"gp": "Золотые (зм)",
	"ep": "Электрум (эм)",
	"sp": "Серебряные (см)",
	"cp": "Медные (мм)",
}

var _summary_box: VBoxContainer
var _money_bar: HBoxContainer
var _money_bar_buttons: Dictionary = {}
var _money_overlay: Control
var _money_values: Dictionary = {}
var _search_edit: LineEdit
var _suggest_grid: GridContainer
var _pending_box: HBoxContainer
var _pending_label: Label
## Выбран модификатор («Оружие +2» и т.п.) — ждём выбора базового предмета.
var _pending_modifier: Dictionary = {}
var _pending_source: Dictionary = {}
var _list_box: VBoxContainer
var _scroll: ScrollContainer
var _ghost: PanelContainer
var _ghost_label: Label
var _ghost_center := Vector2.ZERO

var _rows: Dictionary = {}
var _hold_timer: Timer
var _pressed_id: String = ""
var _press_global := Vector2.ZERO
var _drag_id: String = ""
var _dragging := false
var _drag_axis := ""
var _drag_delta := Vector2.ZERO
var _card: Control = null


func _ready() -> void:
	_build()
	App.changed.connect(_refresh)
	_refresh()


func _build() -> void:
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.add_theme_constant_override("separation", 6)
	add_child(column)

	# 1. Вывод
	var summary_panel := PanelContainer.new()
	column.add_child(summary_panel)
	_summary_box = _panel_column(summary_panel)

	# 2. Деньги
	var money_panel := PanelContainer.new()
	column.add_child(money_panel)
	var money_margin := _margin()
	money_panel.add_child(money_margin)
	_money_bar = HBoxContainer.new()
	_money_bar.add_theme_constant_override("separation", 2)
	money_margin.add_child(_money_bar)
	for currency in ["pp", "gp", "ep", "sp", "cp"]:
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, 88)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 18)
		# Тап — попап ±, долгое нажатие — точный ввод (§5).
		LongPress.attach(button, _open_money, _open_money_entry.bind(currency))
		_money_bar.add_child(button)
		_money_bar_buttons[currency] = button

	# 3. Добавление
	var add_panel := PanelContainer.new()
	column.add_child(add_panel)
	var add_column := _panel_column(add_panel)
	var add_title := Label.new()
	add_title.text = "Добавить предмет"
	add_title.theme_type_variation = "HeaderLabel"
	add_title.add_theme_font_size_override("font_size", 20)
	add_column.add_child(add_title)
	var search_row := HBoxContainer.new()
	search_row.add_theme_constant_override("separation", 4)
	add_column.add_child(search_row)
	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "Название предмета"
	_search_edit.custom_minimum_size = Vector2(0, 88)
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_edit.add_theme_font_size_override("font_size", 20)
	_search_edit.text_changed.connect(_update_suggestions)
	_search_edit.text_submitted.connect(func(_text: String) -> void: _on_add_pressed())
	search_row.add_child(_search_edit)
	## Маленькая кнопка справа: открыть весь словарь предметов.
	var browse_button := Button.new()
	browse_button.text = "Все"
	browse_button.tooltip_text = "Открыть весь словарь"
	browse_button.custom_minimum_size = Vector2(72, 88)
	browse_button.add_theme_font_size_override("font_size", 16)
	browse_button.pressed.connect(_open_dictionary)
	search_row.add_child(browse_button)
	## Подсказка при выборе модификатора: какую основу выбрать (§5).
	_pending_box = HBoxContainer.new()
	_pending_box.add_theme_constant_override("separation", 6)
	_pending_box.visible = false
	_pending_label = Label.new()
	_pending_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pending_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pending_label.add_theme_font_size_override("font_size", 16)
	_pending_label.add_theme_color_override("font_color", AppTheme.INK_SOFT)
	_pending_box.add_child(_pending_label)
	var pending_cancel := Button.new()
	pending_cancel.text = "Отмена"
	pending_cancel.custom_minimum_size = Vector2(0, 64)
	pending_cancel.add_theme_font_size_override("font_size", 16)
	pending_cancel.pressed.connect(_cancel_modifier)
	_pending_box.add_child(pending_cancel)
	add_column.add_child(_pending_box)
	_suggest_grid = GridContainer.new()
	_suggest_grid.columns = 2
	_suggest_grid.add_theme_constant_override("h_separation", 4)
	_suggest_grid.add_theme_constant_override("v_separation", 4)
	_suggest_grid.visible = false
	add_column.add_child(_suggest_grid)
	var add_button := Button.new()
	add_button.text = "Добавить"
	add_button.custom_minimum_size = Vector2(0, 88)
	add_button.add_theme_font_size_override("font_size", 22)
	add_button.pressed.connect(_on_add_pressed)
	add_column.add_child(add_button)

	# 4. Список
	_scroll = AutoScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size = Vector2(0, 160)
	column.add_child(_scroll)
	_list_box = ScrollSwipe.new()
	_list_box.scroll = _scroll
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 2)
	_scroll.add_child(_list_box)

	# Призрак строки при перетаскивании
	_ghost = PanelContainer.new()
	_ghost.visible = false
	_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ghost.custom_minimum_size = Vector2(340, 64)
	var ghost_margin := _margin()
	_ghost.add_child(ghost_margin)
	_ghost_label = Label.new()
	_ghost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ghost_label.add_theme_font_size_override("font_size", 20)
	_ghost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ghost_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ghost_margin.add_child(_ghost_label)
	add_child(_ghost)

	_hold_timer = Timer.new()
	_hold_timer.one_shot = true
	_hold_timer.wait_time = 0.45
	_hold_timer.timeout.connect(_start_drag)
	add_child(_hold_timer)

	_build_money_overlay()


func _build_money_overlay() -> void:
	_money_overlay = Control.new()
	_money_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_money_overlay.visible = false
	_money_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_money_overlay)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.65)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_money_overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_money_overlay.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(600, 0)
	center.add_child(panel)
	var panel_column := _panel_column(panel)
	var title := Label.new()
	title.text = "Деньги"
	title.theme_type_variation = "HeaderLabel"
	title.add_theme_font_size_override("font_size", 24)
	panel_column.add_child(title)

	for currency in ["pp", "gp", "ep", "sp", "cp"]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		panel_column.add_child(row)
		var name_label := Label.new()
		name_label.text = str(CURRENCY_TITLES[currency])
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(name_label)
		var minus := _action_button("−")
		HoldRepeat.attach(minus, _change_money.bind(currency, -1), _change_money.bind(currency, -10), 0.5, 0.15, 0.05)
		row.add_child(minus)
		var value := Label.new()
		value.custom_minimum_size = Vector2(100, 0)
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		value.add_theme_font_size_override("font_size", 22)
		value.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(value)
		_money_values[currency] = value
		var plus := _action_button("+")
		HoldRepeat.attach(plus, _change_money.bind(currency, 1), _change_money.bind(currency, 10), 0.5, 0.15, 0.05)
		row.add_child(plus)

	var close := Button.new()
	close.text = "Готово"
	close.custom_minimum_size = Vector2(0, 88)
	close.pressed.connect(func() -> void: _money_overlay.visible = false)
	panel_column.add_child(close)


func _refresh() -> void:
	if App.character == null:
		return
	_refresh_summary()
	_refresh_money()
	if not _dragging:
		_rebuild_list()


func _refresh_summary() -> void:
	_clear(_summary_box)
	var character: CharacterState = App.character
	var items: Array = App.inventory.items
	_summary_box.add_child(_label("КД: %d" % Rules.armor_class(character, items), 26))

	var stat := Rules.magic_stat(character)
	if not stat.is_empty():
		_summary_box.add_child(_label("Сл заклинаний: %d" % Rules.spell_dc(character, items), 20))
		_summary_box.add_child(_label("Атака заклинанием: %s" % Rules.signed_number(
				Rules.spell_attack(character, items)), 20))

	for item in items:
		if not (item is ItemInstance) or not item.equipped:
			continue
		if not item.is_weapon():
			continue
		var attack := Rules.weapon_attack(item, character)
		var damage := Rules.weapon_damage_text(item, character)
		_summary_box.add_child(_label("%s %s, %s" % [item.name, Rules.signed_number(attack), damage], 18))

	_summary_box.add_child(_label("Настройки: %d/%d" % [
		App.inventory.attunement_count(), character.attunement_limit], 18))
	_summary_box.add_child(_label("Вес: %s / %s фнт" % [
		number_text(App.inventory.total_weight()), number_text(Rules.carry_capacity(character))], 18))


func _refresh_money() -> void:
	for currency in _money_bar_buttons.keys():
		var amount := int(App.inventory.money.get(currency, 0))
		var button: Button = _money_bar_buttons[currency]
		button.text = "%s %d" % [Rules.CURRENCY_NAMES.get(currency, currency), amount]
	for currency in _money_values.keys():
		var value: Label = _money_values[currency]
		value.text = str(int(App.inventory.money.get(currency, 0)))


func _rebuild_list() -> void:
	var previous_scroll := _scroll.scroll_vertical
	_clear(_list_box)
	_rows.clear()
	for item in App.inventory.items:
		var row := _make_row(item)
		_list_box.add_child(row)
		_rows[item.id] = row
	_scroll.scroll_vertical = previous_scroll
	_scroll.set_deferred("scroll_vertical", previous_scroll)


func _make_row(item: ItemInstance) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(0, ROW_HEIGHT)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var margin := _margin()
	panel.add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	margin.add_child(row)

	var title := Label.new()
	title.text = item.name
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.clip_text = true
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(title)

	var weight := Label.new()
	weight.text = _row_weight_text(item)
	weight.custom_minimum_size = Vector2(110, 0)
	weight.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	weight.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	weight.add_theme_font_size_override("font_size", 16)
	weight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(weight)

	if item.has_charges():
		# Заряды: жезлы, палочки, предметы с явным максимумом применений.
		_add_counter(row, item.charges_text(),
				_change_charge.bind(item.id, -1),
				_change_charge.bind(item.id, 1),
				_open_charge_entry.bind(item.id))
	elif item.is_counted():
		# Количество: боеприпасы, зелья, еда, фляги (§5).
		_add_counter(row, str(item.count),
				_change_count.bind(item.id, -1),
				_change_count.bind(item.id, 1),
				_open_count_entry.bind(item.id))

	if item.equipped:
		row.add_child(_mark_dot(true))
	if item.attunement:
		row.add_child(_mark_dot(false))

	panel.gui_input.connect(_on_row_input.bind(item.id, panel))
	return panel


func _on_row_input(event: InputEvent, item_id: String, row: Control) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_begin_press(item_id, row.get_global_transform() * event.position)
		else:
			_finish_press()
	elif event is InputEventScreenDrag:
		_drag_motion(event.relative)
		## Перетаскивание строки не должно одновременно листать список.
		if _dragging:
			row.accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_begin_press(item_id, get_global_mouse_position())
		else:
			_finish_press()
	elif event is InputEventMouseMotion:
		if not _pressed_id.is_empty():
			_drag_motion(event.relative)
		if _dragging:
			row.accept_event()


func _begin_press(item_id: String, global_position: Vector2) -> void:
	_pressed_id = item_id
	_press_global = global_position
	_drag_delta = Vector2.ZERO
	_drag_axis = ""
	_dragging = false
	_drag_id = ""
	_hold_timer.start()


func _start_drag() -> void:
	if _pressed_id.is_empty():
		return
	## Свайп для прокрутки не должен превращаться в перетаскивание строки.
	if _drag_delta.length() > 12.0:
		_reset_press()
		return
	var item: ItemInstance = App.inventory.find_item(_pressed_id)
	if item == null:
		return
	_dragging = true
	_drag_id = _pressed_id
	_drag_axis = ""
	_drag_delta = Vector2.ZERO
	_ghost_center = _press_global
	_ghost_label.text = item.name
	_ghost.modulate = Color.WHITE
	_ghost.visible = true
	_update_ghost_position()


func _drag_motion(relative: Vector2) -> void:
	if _pressed_id.is_empty():
		return
	_drag_delta += relative
	if not _dragging:
		return
	_ghost_center += relative
	if _drag_axis.is_empty():
		if absf(_drag_delta.x) > 12.0 or absf(_drag_delta.y) > 12.0:
			_drag_axis = "x" if absf(_drag_delta.x) > absf(_drag_delta.y) else "y"
	_update_ghost_position()
	var deleting := _is_delete_hover()
	_ghost.modulate = Color(1.0, 0.45, 0.45) if (_drag_axis == "x" and deleting) else Color.WHITE
	if _drag_axis == "y":
		var target := _target_index(_ghost_center.y)
		var current: int = App.inventory.index_of(_drag_id)
		if target >= 0 and target != current:
			if App.inventory.move_item(_drag_id, target):
				var row: Control = _rows.get(_drag_id)
				if row != null and row.get_parent() == _list_box:
					_list_box.move_child(row, target)


func _finish_press() -> void:
	_hold_timer.stop()
	var was_dragging := _dragging
	var drag_id := _drag_id
	var axis := _drag_axis
	var deleting := _is_delete_hover()
	var pressed := _pressed_id
	var moved := _drag_delta.length()
	_reset_press()
	if was_dragging:
		if axis == "x" and deleting and not drag_id.is_empty():
			App.delete_item(drag_id)
			_refresh()
		else:
			App.notify_changed()
		return
	if not pressed.is_empty() and moved <= 12.0:
		var item: ItemInstance = App.inventory.find_item(pressed)
		if item != null:
			_open_card(item)


func _reset_press() -> void:
	_pressed_id = ""
	_drag_id = ""
	_dragging = false
	_drag_axis = ""
	_drag_delta = Vector2.ZERO
	_ghost.visible = false
	_ghost.modulate = Color.WHITE


func _is_delete_hover() -> bool:
	var rect := _scroll.get_global_rect()
	return _ghost_center.x < rect.position.x - 40.0 or _ghost_center.x > rect.position.x + rect.size.x + 40.0


func _target_index(global_y: float) -> int:
	var count := _list_box.get_child_count()
	if count == 0:
		return -1
	for index in count:
		var row: Control = _list_box.get_child(index)
		var rect := row.get_global_rect()
		if global_y < rect.position.y + rect.size.y * 0.5:
			return index
	return count - 1


func _update_ghost_position() -> void:
	_ghost.size = Vector2(340, 64)
	_ghost.position = _ghost_center - get_global_position() - _ghost.size * 0.5


func _update_suggestions(text: String) -> void:
	_clear(_suggest_grid)
	if not _pending_modifier.is_empty():
		_show_modifier_bases(text)
		return
	var query := text.strip_edges()
	if query.is_empty():
		_suggest_grid.visible = false
		return
	var results: Array = App.item_db.search(query, 8)
	for entry in results:
		var button := Button.new()
		button.text = str(entry.get("name", ""))
		button.custom_minimum_size = Vector2(0, 88)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.clip_text = true
		button.add_theme_font_size_override("font_size", 17)
		button.pressed.connect(_use_suggestion.bind(str(entry.get("name", ""))))
		_suggest_grid.add_child(button)
	_suggest_grid.visible = not results.is_empty()


func _use_suggestion(item_name: String) -> void:
	_search_edit.text = item_name
	_search_edit.caret_column = item_name.length()


func _on_add_pressed() -> void:
	var query := _search_edit.text.strip_edges()
	if query.is_empty():
		return
	if not _pending_modifier.is_empty():
		_apply_modifier_from_query(query)
		return
	var db_item: Dictionary = App.item_db.find_exact(query)
	if not db_item.is_empty():
		var modifier := ItemInstance.modifier_of(db_item)
		if not modifier.is_empty():
			_start_modifier(db_item)
			return
		App.add_item_from_db(db_item)
		_search_edit.text = ""
		return
	_open_card_new(query)


# --- Модификаторы «+N» / «жестокое оружие» ----------------------------------

## Кнопка «Все»: полноэкранный словарь. В режиме модификатора показывает
## только подходящие основы (§5).
func _open_dictionary() -> void:
	var entries: Array = []
	var title := "Словарь предметов"
	if _pending_modifier.is_empty():
		entries = App.library_entries()
	else:
		title = "Выберите основу для «%s»" % str(_pending_source.get("name", ""))
		for entry in App.item_db.items:
			if not (entry is Dictionary):
				continue
			if not ItemInstance.modifier_of(entry).is_empty():
				continue
			if ItemInstance.modifier_accepts_db(_pending_modifier, entry):
				entries.append(entry)
	var popup := ItemBrowserPopup.new()
	popup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(popup)
	popup.chosen.connect(func(entry: Dictionary) -> void:
		_on_dictionary_chosen(entry)
		popup.queue_free())
	popup.cancelled.connect(func() -> void: popup.queue_free())
	popup.open(title, entries)
	move_child(popup, get_child_count() - 1)


func _on_dictionary_chosen(entry: Dictionary) -> void:
	if not _pending_modifier.is_empty():
		_apply_modifier_to_db(entry)
		return
	if not ItemInstance.modifier_of(entry).is_empty():
		_start_modifier(entry)
		return
	App.add_item_from_db(entry)
	_search_edit.text = ""


## Модификатор не добавляется отдельным предметом: сначала выбираем основу.
func _start_modifier(entry: Dictionary) -> void:
	_maybe_show_modifier_hint()
	_pending_modifier = ItemInstance.modifier_of(entry).duplicate(true)
	_pending_source = entry
	_pending_label.text = "Выберите основу для «%s»:" % str(entry.get("name", ""))
	_pending_box.visible = true
	_search_edit.placeholder_text = "Название базового предмета"
	_search_edit.text = ""
	_search_edit.grab_focus()
	_update_suggestions("")


## При первом выборе улучшения — короткое окно-объяснение (v1.8).
func _maybe_show_modifier_hint() -> void:
	if not App.take_modifier_hint():
		return
	var dialog := AcceptDialog.new()
	dialog.title = "Улучшения предметов"
	dialog.dialog_text = \
			"«Танцующий меч», «Защитник», «Жестокое оружие» и подобные — это улучшения, " \
			+ "а не отдельные предметы.\n\nСейчас нужно выбрать основу: название " \
			+ "и бонусы сольются с ней в один предмет. Бонус +1/+2/+3 выбирается " \
			+ "отдельно в карточке любого оружия, доспеха, щита или фокуса. " \
			+ "Улучшение останется в словаре, и его можно применить снова."
	dialog.ok_button_text = "Ок"
	add_child(dialog)
	dialog.theme = get_theme()
	DialogFit.configure(dialog)
	dialog.confirmed.connect(func() -> void: dialog.queue_free())
	DialogFit.popup(dialog, self)


func _cancel_modifier() -> void:
	_pending_modifier.clear()
	_pending_source.clear()
	_pending_box.visible = false
	_search_edit.placeholder_text = "Название предмета"
	_clear(_suggest_grid)
	_suggest_grid.visible = false


func _finish_modifier(text: String) -> void:
	_pending_modifier.clear()
	_pending_source.clear()
	_pending_box.visible = false
	_search_edit.placeholder_text = "Название предмета"
	_search_edit.text = ""
	_clear(_suggest_grid)
	_suggest_grid.visible = false
	if not text.is_empty():
		App.show_message(text)


## Список подходящих основ: сначала предметы в инвентаре, затем словарь.
func _show_modifier_bases(text: String) -> void:
	var norm := ItemDB.normalize(text.strip_edges())
	var buttons := 0
	for item in App.inventory.items:
		if buttons >= 8:
			break
		if not (item is ItemInstance):
			continue
		if not ItemInstance.modifier_accepts(_pending_modifier, item):
			continue
		if not norm.is_empty() and not ItemDB.normalize(item.name).contains(norm):
			continue
		var button := Button.new()
		button.text = item.name + " · в инвентаре"
		button.custom_minimum_size = Vector2(0, 88)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.clip_text = true
		button.add_theme_font_size_override("font_size", 17)
		button.pressed.connect(_apply_modifier_to_item.bind(item))
		_suggest_grid.add_child(button)
		buttons += 1
	for entry in App.item_db.items:
		if buttons >= 8:
			break
		if not (entry is Dictionary):
			continue
		if not ItemInstance.modifier_of(entry).is_empty():
			continue
		if not ItemInstance.modifier_accepts_db(_pending_modifier, entry):
			continue
		var entry_name := str(entry.get("name", ""))
		if not norm.is_empty() and not ItemDB.normalize(entry_name).contains(norm):
			continue
		var button := Button.new()
		button.text = entry_name
		button.custom_minimum_size = Vector2(0, 88)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.clip_text = true
		button.add_theme_font_size_override("font_size", 17)
		button.pressed.connect(_apply_modifier_to_db.bind(entry))
		_suggest_grid.add_child(button)
		buttons += 1
	_suggest_grid.visible = buttons > 0


func _apply_modifier_from_query(query: String) -> void:
	var norm := ItemDB.normalize(query)
	for item in App.inventory.items:
		if item is ItemInstance and ItemDB.normalize(item.name) == norm \
				and ItemInstance.modifier_accepts(_pending_modifier, item):
			_apply_modifier_to_item(item)
			return
	var entry: Dictionary = App.item_db.find_exact(query)
	if not entry.is_empty():
		if not ItemInstance.modifier_of(entry).is_empty():
			App.show_message("Это модификатор, выберите базовый предмет")
			return
		var probe := ItemInstance.from_db(entry)
		if ItemInstance.modifier_accepts(_pending_modifier, probe):
			_apply_modifier_to_db(entry)
			return
	App.show_message("Выберите основу из подсказок")


func _apply_modifier_to_item(item: ItemInstance) -> void:
	if item == null or not is_instance_valid(item):
		return
	item.apply_modifier(_pending_modifier, _pending_source)
	App.notify_changed()
	_finish_modifier("Применено: %s" % item.name)


func _apply_modifier_to_db(entry: Dictionary) -> void:
	var item := ItemInstance.from_db(entry)
	item.apply_modifier(_pending_modifier, _pending_source)
	App.add_item(item)
	_finish_modifier("Добавлено: %s" % item.name)


func _change_charge(item_id: String, delta: int) -> void:
	App.inventory.adjust_charge(item_id, delta)
	App.notify_changed()


func _change_count(item_id: String, delta: int) -> void:
	var item: ItemInstance = App.inventory.find_item(item_id)
	if item == null:
		return
	item.count = maxi(0, item.count + delta)
	App.notify_changed()


func _change_money(currency: String, delta: int) -> void:
	App.inventory.add_money(currency, delta)
	App.notify_changed()


func _open_money() -> void:
	_refresh_money()
	_money_overlay.visible = true
	move_child(_money_overlay, get_child_count() - 1)


## Долгое нажатие на валюту — точный ввод 0..999999 (§5).
func _open_money_entry(currency: String) -> void:
	var current := int(App.inventory.money.get(currency, 0))
	_open_number_entry(str(CURRENCY_TITLES.get(currency, currency)), current, 0, 999999,
			func(value: int) -> void:
				App.inventory.set_money(currency, value)
				App.notify_changed())


func _open_charge_entry(item_id: String) -> void:
	var item: ItemInstance = App.inventory.find_item(item_id)
	if item == null or not item.has_charges():
		return
	var maximum := int(item.charges.get("max", 0))
	var current := int(item.charges.get("cur", 0))
	_open_number_entry("Заряды: " + item.name, current, 0, maximum,
			func(value: int) -> void:
				item.set_charge(value)
				App.notify_changed())


## Долгое нажатие на количество — точный ввод 0..999 (§5).
func _open_count_entry(item_id: String) -> void:
	var item: ItemInstance = App.inventory.find_item(item_id)
	if item == null:
		return
	_open_number_entry("Количество: " + item.name, item.count, 0, 999,
			func(value: int) -> void:
				item.count = value
				App.notify_changed())


## Общий вид счётчика: «− значение +», долгое нажатие — точный ввод.
func _add_counter(row: HBoxContainer, text: String, on_minus: Callable,
		on_plus: Callable, on_precise: Callable) -> void:
	var minus := _mini_button("−")
	minus.pressed.connect(on_minus)
	row.add_child(minus)
	var value := Label.new()
	value.text = text
	value.custom_minimum_size = Vector2(64, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	value.add_theme_font_size_override("font_size", 16)
	row.add_child(value)
	LongPress.attach_control(value, on_precise)
	var plus := _mini_button("+")
	plus.pressed.connect(on_plus)
	row.add_child(plus)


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


func _open_card(item: ItemInstance) -> void:
	if _ensure_card() != null:
		_card.open_view(item)


func _open_card_new(initial_name: String) -> void:
	if _ensure_card() != null:
		_card.open_new(initial_name)


func _ensure_card() -> Control:
	if _card != null and is_instance_valid(_card):
		_card.queue_free()
	_card = ITEM_CARD_SCENE.instantiate()
	_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_card)
	_card.closed.connect(_on_card_closed)
	return _card


func _on_card_closed() -> void:
	if _card != null and is_instance_valid(_card):
		_card.queue_free()
	_card = null


func _row_weight_text(item: ItemInstance) -> String:
	if item.weight_lb == null:
		return "—" if item.count <= 1 else "— ×%d" % item.count
	var weight := number_text(item.total_weight())
	if item.count > 1:
		return "%s фнт ×%d" % [weight, item.count]
	return "%s фнт" % weight


func _panel_column(panel: PanelContainer) -> VBoxContainer:
	var margin := _margin()
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	margin.add_child(column)
	return column


func _margin() -> MarginContainer:
	var margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	return margin


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _mark_dot(filled: bool) -> Control:
	## ⬤ экипировки и ⊛ настройки рисуем StyleBox: в шрифте темы этих глифов нет.
	var dot := PanelContainer.new()
	dot.custom_minimum_size = Vector2(28, 28)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = AppTheme.BRASS if filled else Color(0.0, 0.0, 0.0, 0.0)
	style.border_color = AppTheme.BRASS
	style.set_border_width_all(2)
	style.set_corner_radius_all(14)
	dot.add_theme_stylebox_override("panel", style)
	return dot


func _mini_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(64, 64)
	button.add_theme_font_size_override("font_size", 18)
	return button


func _action_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(88, 80)
	button.add_theme_font_size_override("font_size", 22)
	return button


func _clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func number_text(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(roundf(value)))
	return "%.1f" % value
