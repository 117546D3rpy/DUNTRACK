extends Control
## Вкладка «Инвентарь»: панель «Вывод», деньги, добавление предметов,
## список с дрэгом и карточка предмета.

## Высота строки задаётся в настройках (App.ui_row_height).
const ITEM_CARD_SCENE := preload("res://scenes/item_card.tscn")

const CURRENCY_TITLES := {
	"pp": "Платиновые (пм)",
	"gp": "Золотые (зм)",
	"ep": "Электрум (эм)",
	"sp": "Серебряные (см)",
	"cp": "Медные (мм)",
}

## Курс валют берётся из Rules (SRD); отдельные константы не нужны.

var _summary_box: VBoxContainer
var _money_bar: HBoxContainer
var _money_bar_buttons: Dictionary = {}
var _money_overlay: Control
var _money_values: Dictionary = {}
## Обменник: исходная и целевая валюты, количество (v1.11).
var _exchange_panel: Control
var _exchange_box: VBoxContainer
var _exchange_from_zone: Button
var _exchange_to_zone: Button
var _exchange_amount_edit: LineEdit
var _exchange_target_edit: LineEdit
var _exchange_target_amount := 0
var _exchange_currencies: Array = ["gp", "sp"]
var _exchange_amount := 1
var _exchange_chips: Dictionary = {}
var _currency_ghost: Label
var _chip_currency := ""
var _chip_from_slot := -1
var _chip_active := false
var _chip_dragging := false
var _chip_last_global := Vector2.ZERO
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
## Блоки/строки контейнеров для определения цели перетаскивания.
var _container_blocks: Dictionary = {}
var _drop_container_id: String = ""
## Свёрнутые контейнеры: быстрый тап скрывает/показывает содержимое.
var _collapsed_containers: Dictionary = {}
var _hold_timer: Timer
var _pressed_id: String = ""
var _press_global := Vector2.ZERO
## Текущая позиция пальца в координатах канвы — призрак ходит ровно по ней.
var _pointer_global := Vector2.ZERO
var _drag_id: String = ""
var _dragging := false
var _drag_axis := ""
var _drag_delta := Vector2.ZERO
var _card: Control = null


func _ready() -> void:
	_build()
	App.changed.connect(_refresh)
	visibility_changed.connect(_on_visibility_changed)
	_refresh()


func _on_visibility_changed() -> void:
	if not visible:
		_hide_suggestions()


func _hide_suggestions() -> void:
	if _suggest_grid != null:
		_clear(_suggest_grid)
		_suggest_grid.visible = false


func _build() -> void:
	## «Вывод» и деньги закреплены сверху; добавление и список листаются.
	var page_column := VBoxContainer.new()
	page_column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page_column.add_theme_constant_override("separation", 6)
	add_child(page_column)

	# 1. Вывод
	var summary_panel := PanelContainer.new()
	page_column.add_child(summary_panel)
	_summary_box = _panel_column(summary_panel)

	# 2. Деньги
	var money_panel := PanelContainer.new()
	page_column.add_child(money_panel)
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

	## Листаемая часть страницы: добавление и список.
	_scroll = AutoScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page_column.add_child(_scroll)
	var column := ScrollSwipe.new()
	column.scroll = _scroll
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 6)
	_scroll.add_child(column)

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

	# 4. Список — просто продолжение листаемой страницы.
	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 2)
	column.add_child(_list_box)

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

	var close_row := HBoxContainer.new()
	close_row.add_theme_constant_override("separation", 6)
	panel_column.add_child(close_row)
	var exchange := Button.new()
	exchange.text = "Обменник"
	exchange.custom_minimum_size = Vector2(0, 88)
	exchange.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	exchange.add_theme_font_size_override("font_size", 20)
	exchange.pressed.connect(_open_exchange)
	close_row.add_child(exchange)
	var close := Button.new()
	close.text = "Готово"
	close.custom_minimum_size = Vector2(0, 88)
	close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close.add_theme_font_size_override("font_size", 20)
	close.pressed.connect(func() -> void: _money_overlay.visible = false)
	close_row.add_child(close)

	_build_exchange_panel(panel)


## Обменник (v1.11): конвертация по SRD — 1 зм = 10 см, 1 см = 10 мм,
## 1 эм = 5 см, 1 пм = 10 зм. Курс в медяках: мм 1, см 10, эм 50, зм 100, пм 1000.
func _build_exchange_panel(parent: PanelContainer) -> void:
	_exchange_panel = Control.new()
	_exchange_panel.visible = false
	_exchange_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(_exchange_panel)

	## Непрозрачный фон: обменник полностью перекрывает список валют.
	var background := ColorRect.new()
	background.color = AppTheme.PARCHMENT
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_STOP
	_exchange_panel.add_child(background)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	_exchange_panel.add_child(margin)
	_exchange_box = VBoxContainer.new()
	_exchange_box.add_theme_constant_override("separation", 8)
	margin.add_child(_exchange_box)

	var title := Label.new()
	title.text = "Обменник"
	title.theme_type_variation = "HeaderLabel"
	title.add_theme_font_size_override("font_size", 22)
	_exchange_box.add_child(title)

	## Счётчики валют сверху: их перетаскивают в поля «Из» и «В».
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 4)
	_exchange_box.add_child(chips)
	_exchange_chips.clear()
	for currency in ["pp", "gp", "ep", "sp", "cp"]:
		var chip := Button.new()
		chip.custom_minimum_size = Vector2(0, 64)
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.add_theme_font_size_override("font_size", 15)
		chip.gui_input.connect(_on_currency_chip_input.bind(currency))
		chips.add_child(chip)
		_exchange_chips[currency] = chip

	_exchange_pair_row("Из", 0)
	_exchange_pair_row("В", 1)

	_currency_ghost = Label.new()
	_currency_ghost.visible = false
	_currency_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_currency_ghost.add_theme_font_size_override("font_size", 20)
	_currency_ghost.add_theme_color_override("font_color", AppTheme.INK)
	_exchange_panel.add_child(_currency_ghost)

	var do_exchange := Button.new()
	do_exchange.text = "Обменять"
	do_exchange.custom_minimum_size = Vector2(0, 88)
	do_exchange.add_theme_font_size_override("font_size", 20)
	do_exchange.pressed.connect(_apply_exchange)
	_exchange_box.add_child(do_exchange)

	var back := Button.new()
	back.text = "Назад"
	back.custom_minimum_size = Vector2(0, 72)
	back.add_theme_font_size_override("font_size", 18)
	back.pressed.connect(func() -> void:
		_exchange_panel.visible = false)
	_exchange_box.add_child(back)


func _exchange_pair_row(title: String, slot: int) -> Button:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_exchange_box.add_child(row)
	var caption := Label.new()
	caption.text = title
	caption.custom_minimum_size = Vector2(36, 0)
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(caption)
	## Поле — копия блока валюты сверху, того же размера.
	var zone := Button.new()
	zone.custom_minimum_size = Vector2(110, 64)
	zone.add_theme_font_size_override("font_size", 15)
	zone.mouse_filter = Control.MOUSE_FILTER_STOP
	zone.gui_input.connect(_on_exchange_zone_input.bind(slot))
	row.add_child(zone)
	if slot == 0:
		_exchange_from_zone = zone
	else:
		_exchange_to_zone = zone
	var amount := LineEdit.new()
	amount.custom_minimum_size = Vector2(90, 64)
	amount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	amount.alignment = HORIZONTAL_ALIGNMENT_CENTER
	amount.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	amount.add_theme_font_size_override("font_size", 20)
	amount.text = "1"
	TouchFocus.attach(amount)
	var minus := _mini_button("−")
	HoldRepeat.attach(minus,
			_bump_exchange_delta.bind(slot, -1),
			_bump_exchange_delta.bind(slot, -10), 0.5, 0.15, 0.05)
	row.add_child(minus)
	row.add_child(amount)
	var plus := _mini_button("+")
	HoldRepeat.attach(plus,
			_bump_exchange_delta.bind(slot, 1),
			_bump_exchange_delta.bind(slot, 10), 0.5, 0.15, 0.05)
	row.add_child(plus)
	if slot == 0:
		_exchange_amount_edit = amount
		amount.text_changed.connect(_on_exchange_amount_changed)
		amount.text_submitted.connect(func(_text: String) -> void:
			_commit_exchange_amount())
		amount.focus_exited.connect(_commit_exchange_amount)
	else:
		_exchange_target_edit = amount
		amount.text_changed.connect(_on_exchange_target_changed)
		amount.text_submitted.connect(func(_text: String) -> void:
			_commit_exchange_target())
		amount.focus_exited.connect(_refresh_exchange)
	return zone


## Перетаскивание валютного счётчика в поле «Из» или «В».
func _on_currency_chip_input(event: InputEvent, currency: String) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_chip_currency = currency
			_chip_from_slot = -1
			_chip_active = true
			_chip_dragging = false
			_chip_last_global = (event as InputEventScreenTouch).position
			var chip: Control = _exchange_chips.get(currency)
			if chip != null:
				_chip_last_global = chip.get_global_transform() * event.position
		elif _chip_active:
			_chip_active = false
			if _chip_dragging:
				_drop_currency_chip()
			_chip_dragging = false
			_currency_ghost.visible = false
		accept_event()
	elif event is InputEventScreenDrag and _chip_active:
		var chip: Control = _exchange_chips.get(currency)
		if chip != null:
			_chip_last_global = chip.get_global_transform() * event.position
			if not _chip_dragging and (event as InputEventScreenDrag).position.distance_to(Vector2.ZERO) >= 0:
				_chip_dragging = true
				_currency_ghost.text = Rules.CURRENCY_NAMES.get(currency, currency)
				_currency_ghost.visible = true
			_position_currency_ghost()
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_chip_currency = currency
			_chip_from_slot = -1
			_chip_active = true
			_chip_dragging = true
			_chip_last_global = get_global_mouse_position()
			_currency_ghost.text = Rules.CURRENCY_NAMES.get(currency, currency)
			_currency_ghost.visible = true
			_position_currency_ghost()
		elif _chip_active:
			_chip_active = false
			_chip_dragging = false
			_drop_currency_chip()
			_currency_ghost.visible = false
		accept_event()
	elif event is InputEventMouseMotion and _chip_active:
		_chip_last_global = get_global_mouse_position()
		_position_currency_ghost()
		accept_event()


func _exchange_zone(slot: int) -> Button:
	return _exchange_from_zone if slot == 0 else _exchange_to_zone


## Перетаскивание блока из поля «Из»/«В»: обмен полей местами.
func _on_exchange_zone_input(event: InputEvent, slot: int) -> void:
	var currency := str(_exchange_currencies[slot])
	if currency.is_empty():
		return
	var zone := _exchange_zone(slot)
	if zone == null:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_chip_currency = currency
			_chip_from_slot = slot
			_chip_active = true
			_chip_dragging = false
			_chip_last_global = zone.get_global_transform() * event.position
		elif _chip_active and _chip_from_slot == slot:
			_chip_active = false
			if _chip_dragging:
				_drop_currency_chip()
			_chip_from_slot = -1
			_chip_dragging = false
			_currency_ghost.visible = false
		accept_event()
	elif event is InputEventScreenDrag and _chip_active and _chip_from_slot == slot:
		_chip_last_global = zone.get_global_transform() * event.position
		if not _chip_dragging:
			_chip_dragging = true
			_currency_ghost.text = Rules.CURRENCY_NAMES.get(currency, currency)
			_currency_ghost.visible = true
		_position_currency_ghost()
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_chip_currency = currency
			_chip_from_slot = slot
			_chip_active = true
			_chip_dragging = true
			_chip_last_global = get_global_mouse_position()
			_currency_ghost.text = Rules.CURRENCY_NAMES.get(currency, currency)
			_currency_ghost.visible = true
			_position_currency_ghost()
		elif _chip_active and _chip_from_slot == slot:
			_chip_active = false
			_chip_dragging = false
			_drop_currency_chip()
			_chip_from_slot = -1
			_currency_ghost.visible = false
		accept_event()
	elif event is InputEventMouseMotion and _chip_active and _chip_from_slot == slot:
		_chip_last_global = get_global_mouse_position()
		_position_currency_ghost()
		accept_event()


func _position_currency_ghost() -> void:
	if _currency_ghost == null or _exchange_panel == null:
		return
	_currency_ghost.position = _chip_last_global - _exchange_panel.global_position \
			- Vector2(28, 28)


func _drop_currency_chip() -> void:
	if _chip_currency.is_empty():
		return
	var slot := -1
	if _exchange_from_zone != null and _exchange_from_zone.get_global_rect().has_point(_chip_last_global):
		slot = 0
	elif _exchange_to_zone != null and _exchange_to_zone.get_global_rect().has_point(_chip_last_global):
		slot = 1
	if slot < 0:
		_chip_from_slot = -1
		return
	_apply_currency_slot(slot)


## Применить перенос валюты в поле slot: обмен из поля или очистка дубля.
func _apply_currency_slot(slot: int) -> void:
	if _chip_from_slot >= 0:
		## Перетащили блок из другого поля — меняем поля местами.
		if slot != _chip_from_slot:
			var moved: String = str(_exchange_currencies[_chip_from_slot])
			_exchange_currencies[_chip_from_slot] = str(_exchange_currencies[slot])
			_exchange_currencies[slot] = moved
		_chip_from_slot = -1
		_snap_exchange_amount()
		_refresh_exchange()
		return
	var other := 1 - slot
	if _exchange_currencies[other] == _chip_currency:
		## Не ругаемся: просто освобождаем старое поле.
		_exchange_currencies[other] = ""
	_exchange_currencies[slot] = _chip_currency
	_snap_exchange_amount()
	_refresh_exchange()


func _bump_exchange_delta(slot: int, delta: int) -> void:
	if slot == 0:
		## Верхнее поле шагает по стоимости одной единицы нижней валюты.
		var step := maxi(1, Rules.exchange_cost(1,
				str(_exchange_currencies[0]), str(_exchange_currencies[1])))
		var next := 0
		if delta > 0:
			next = (floori(float(_exchange_amount) / float(step)) + 1) * step
		else:
			next = (ceili(float(_exchange_amount) / float(step)) - 1) * step
		_exchange_amount = maxi(0, next)
		_refresh_exchange()
	else:
		var step := Rules.exchange_step(str(_exchange_currencies[0]),
				str(_exchange_currencies[1]))
		var desired := maxi(0, _exchange_target_amount + delta * step)
		_on_exchange_target_changed(str(desired))
		_exchange_target_edit.text = str(_exchange_target_amount)


func _exchange_source_step() -> int:
	var from_cur := str(_exchange_currencies[0])
	var to_cur := str(_exchange_currencies[1])
	if from_cur.is_empty() or to_cur.is_empty():
		return 1
	return maxi(1, Rules.exchange_cost(1, from_cur, to_cur))


func _snap_exchange_amount() -> void:
	_exchange_amount = _floor_exchange_amount(_exchange_amount)


func _floor_exchange_amount(value: int) -> int:
	var step := _exchange_source_step()
	return (maxi(0, value) / step) * step


func _commit_exchange_amount() -> void:
	_snap_exchange_amount()
	if _exchange_amount_edit != null:
		_exchange_amount_edit.text = str(_exchange_amount)
	_on_exchange_amount_changed(str(_exchange_amount))


func _refresh_exchange() -> void:
	if not _exchange_amount_edit.has_focus():
		_snap_exchange_amount()
	var from_cur := str(_exchange_currencies[0])
	var to_cur := str(_exchange_currencies[1])
	var from_text := "Перетащите"
	if not from_cur.is_empty():
		from_text = "%s %d" % [Rules.CURRENCY_NAMES.get(from_cur, ""),
				int(App.inventory.money.get(from_cur, 0))]
	var to_text := "Перетащите"
	if not to_cur.is_empty():
		to_text = "%s %d" % [Rules.CURRENCY_NAMES.get(to_cur, ""),
				int(App.inventory.money.get(to_cur, 0))]
	_exchange_from_zone.text = from_text
	_exchange_to_zone.text = to_text
	_exchange_amount_edit.editable = not from_cur.is_empty()
	_exchange_target_edit.editable = not to_cur.is_empty()
	for currency in _exchange_chips.keys():
		var chip: Button = _exchange_chips[currency]
		chip.text = "%s %d" % [Rules.CURRENCY_NAMES.get(currency, currency),
				int(App.inventory.money.get(currency, 0))]
	var produced := _exchange_result()
	_exchange_target_amount = produced
	if not _exchange_amount_edit.has_focus():
		_exchange_amount_edit.text = str(_exchange_amount) if not from_cur.is_empty() else ""
	if not _exchange_target_edit.has_focus():
		_exchange_target_edit.text = str(produced) if not to_cur.is_empty() else ""


func _on_exchange_amount_changed(text: String) -> void:
	if str(_exchange_currencies[0]).is_empty() or str(_exchange_currencies[1]).is_empty():
		_exchange_amount = 0
		return
	var value := Rules.normalize_count(text, 0, 999999)
	_exchange_amount = _floor_exchange_amount(value)
	if _exchange_target_edit != null:
		_exchange_target_amount = _exchange_result()
		if not _exchange_target_edit.has_focus():
			_exchange_target_edit.text = str(_exchange_target_amount)


func _on_exchange_target_changed(text: String) -> void:
	if str(_exchange_currencies[0]).is_empty() or str(_exchange_currencies[1]).is_empty():
		_exchange_target_amount = 0
		return
	var requested := maxi(0, Rules.normalize_count(text, 0, 999999))
	var step := Rules.exchange_step(str(_exchange_currencies[0]),
			str(_exchange_currencies[1]))
	requested = (requested / step) * step
	var available := int(App.inventory.money.get(_exchange_currencies[0], 0))
	var maximum := Rules.exchange_amount(available,
			str(_exchange_currencies[0]), str(_exchange_currencies[1]))
	var produced := mini(requested, maximum)
	_exchange_target_amount = produced
	_exchange_amount = Rules.exchange_cost(produced,
			str(_exchange_currencies[0]), str(_exchange_currencies[1]))
	if _exchange_amount_edit != null and not _exchange_amount_edit.has_focus():
		_exchange_amount_edit.text = str(_exchange_amount)
	if _exchange_target_edit != null and not _exchange_target_edit.has_focus():
		_exchange_target_edit.text = str(produced)


func _commit_exchange_target() -> void:
	_on_exchange_target_changed(_exchange_target_edit.text)
	_exchange_target_edit.text = str(_exchange_target_amount)


func _exchange_result() -> int:
	var from_cur := str(_exchange_currencies[0])
	var to_cur := str(_exchange_currencies[1])
	if from_cur.is_empty() or to_cur.is_empty() or from_cur == to_cur:
		return 0
	var available := int(App.inventory.money.get(from_cur, 0))
	return Rules.exchange_amount(mini(_exchange_amount, available),
			str(_exchange_currencies[0]), str(_exchange_currencies[1]))


func _apply_exchange() -> void:
	var from_key: String = str(_exchange_currencies[0])
	var to_key: String = str(_exchange_currencies[1])
	if from_key.is_empty() or to_key.is_empty():
		App.show_message("Перетащите валюту в оба поля")
		return
	if _exchange_amount <= 0:
		App.show_message("Сумма слишком мала для обмена")
		return
	var produced := _exchange_result()
	if produced <= 0:
		App.show_message("Не хватает монет для обмена")
		return
	## Без потерь: тратим ровно столько, сколько уходит в целевые монеты.
	var spent := Rules.exchange_cost(produced, from_key, to_key)
	var available := int(App.inventory.money.get(from_key, 0))
	spent = mini(spent, available)
	App.inventory.money[from_key] = available - spent
	App.inventory.money[to_key] = int(App.inventory.money.get(to_key, 0)) + produced
	App.show_message("Обменяно: %d %s → %d %s" % [
			spent, CURRENCY_TITLES[from_key], produced, CURRENCY_TITLES[to_key]])
	_refresh_money()
	_refresh_exchange()
	App.notify_changed()


func _open_exchange() -> void:
	_exchange_panel.visible = true
	_snap_exchange_amount()
	_refresh_exchange()


func _refresh() -> void:
	if App.character == null:
		return
	_refresh_summary()
	_refresh_money()
	## Не пересобираем список под пальцем: иначе рельса заряда
	## уничтожается после первого шага и drag обрывается.
	if not _dragging and not HorizontalRail.is_dragging_active():
		_rebuild_list()


func _refresh_summary() -> void:
	_clear(_summary_box)
	var character: CharacterState = App.character
	var items: Array = App.inventory.items
	var content := HBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	_summary_box.add_child(content)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.clip_contents = true
	info.add_theme_constant_override("separation", 2)
	content.add_child(info)
	var shield := AcShield.new()
	shield.setup(Rules.armor_class(character, items),
			App.inventory.attunement_count(), character.attunement_limit,
			_has_equipped_shield(items))
	shield.size_flags_horizontal = Control.SIZE_SHRINK_END
	shield.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	content.add_child(shield)

	var stat := Rules.magic_stat(character)
	if not stat.is_empty():
		var spell_flow := HFlowContainer.new()
		spell_flow.add_theme_constant_override("h_separation", 5)
		spell_flow.add_theme_constant_override("v_separation", 5)
		spell_flow.add_child(_stat_badge("Сл заклинаний",
				str(Rules.spell_dc(character, items))))
		spell_flow.add_child(_stat_badge("Атака заклинанием",
				Rules.signed_number(Rules.spell_attack(character, items))))
		info.add_child(spell_flow)

	for item in items:
		if not (item is ItemInstance) or not item.equipped:
			continue
		if not item.is_weapon():
			continue
		var attack := Rules.weapon_attack(item, character)
		var damage := Rules.weapon_damage_text(item, character)
		info.add_child(_label(item.name, 17))
		var weapon_flow := HFlowContainer.new()
		weapon_flow.add_theme_constant_override("h_separation", 5)
		weapon_flow.add_theme_constant_override("v_separation", 5)
		weapon_flow.add_child(_stat_badge("Попадание", Rules.signed_number(attack)))
		weapon_flow.add_child(_stat_badge("Урон", damage))
		info.add_child(weapon_flow)

	var total_weight := App.inventory.total_weight(App.coins_have_weight)
	var capacity := Rules.carry_capacity(character)
	var weight_text := "Вес: %s / %s фнт" % [number_text(total_weight), number_text(capacity)]
	if total_weight > capacity:
		weight_text += " · перегружен"
	info.add_child(_label(weight_text, 18))


## Экипирован ли щит: точка в нижней части виджета КД.
func _has_equipped_shield(items: Array) -> bool:
	for item in items:
		if not (item is ItemInstance) or not item.equipped:
			continue
		if item.category == "shield" or item.has_tag("Щит"):
			return true
	return false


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
	_container_blocks.clear()
	_drop_container_id = ""
	for item in App.inventory.items:
		var row := _make_row(item)
		_list_box.add_child(row)
		_rows[item.id] = row
	_scroll.scroll_vertical = previous_scroll
	_scroll.set_deferred("scroll_vertical", previous_scroll)
	## Пересобранные строки могли не попасть под первичный обход фильтров.
	var swipe := _list_box.get_parent()
	if swipe is ScrollSwipe:
		(swipe as ScrollSwipe).call_deferred("_relax_tree")


func _make_row(item: ItemInstance) -> Control:
	var collapsed := item.container and bool(_collapsed_containers.get(item.id, false))
	## Счётчик показываем и у стопок без пометки «расходник» (факелы, рационы).
	var show_counter := item.is_counted() or item.count > 1
	## Компактно — всё без зарядов и счётчика, независимо от вложенности.
	var compact := not item.has_charges() and not show_counter
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(0, App.ui_row_height)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var margin := _margin()
	## Новые строки создаются уже после первичного «расслабления» свайпа:
	## пропускаем касания к прокрутке сами, не дожидаясь повторного обхода.
	margin.mouse_filter = Control.MOUSE_FILTER_PASS
	if compact:
		for side in ["left", "top", "right", "bottom"]:
			margin.add_theme_constant_override("margin_" + side, 4)
	panel.add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 2)
	content.mouse_filter = Control.MOUSE_FILTER_PASS
	margin.add_child(content)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	content.add_child(row)

	var title := Label.new()
	title.text = item.name
	title.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	## Без clip_text и overrun: иначе Label со сжатием получает нулевую ширину.
	title.clip_text = false
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if compact:
		title.add_theme_font_size_override("font_size", 16)
	if item.container:
		var arrow := Label.new()
		arrow.text = "▸" if collapsed else "▾"
		arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		arrow.add_theme_font_size_override("font_size", 16 if compact else 18)
		arrow.add_theme_color_override("font_color", AppTheme.INK_SOFT)
		arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(arrow)
	row.add_child(title)

	## Отметки состояния — слева от массы, чтобы не сдвигать её.
	if item.equipped:
		row.add_child(_status_mark("equipped"))
	if item.attuned:
		row.add_child(_status_mark("attuned"))

	## Свободное место после названия и отметок; числа прижаты вправо.
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)

	if item.has_charges():
		## Заряды — обычная горизонтальная рельса отдельной строкой.
		var charge_label := Label.new()
		charge_label.text = "Заряды"
		charge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		charge_label.add_theme_font_size_override("font_size", 16)
		charge_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var charge_rail := RailNumber.new()
		charge_rail.setup(int(item.charges.get("max", 0)),
				int(item.charges.get("cur", 0)), App.rail_thickness)
		charge_rail.value_changed.connect(_set_charge_value.bind(item.id))
		var charge_row := AdaptiveRailRow.new()
		charge_row.setup(charge_label, charge_rail, App.rail_spacing)
		content.add_child(charge_row)
	elif show_counter:
		# Количество: боеприпасы, зелья, еда, факелы, стопки (§5).
		_add_counter(row, str(item.count),
				_change_count.bind(item.id, -1),
				_change_count.bind(item.id, 1),
				_open_count_entry.bind(item.id), compact)

	## Масса — только у предметов без счётчика; у расходников,
	## боеприпасов и стопок она видна в карточке.
	if not show_counter and item.count <= 1:
		var weight := Label.new()
		weight.text = _row_weight_text(item)
		weight.custom_minimum_size = Vector2(80 if compact else 110, 0)
		weight.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		weight.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		weight.add_theme_font_size_override("font_size", 14 if compact else 16)
		weight.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(weight)

	panel.gui_input.connect(_on_row_input.bind(item.id, panel))
	var control: Control = _container_block(item, panel) \
		if item.container and item.has_contents() and not collapsed else panel
	if item.container:
		_container_blocks[item.id] = control
	return control


## Контейнер большим блоком: строка предмета и вложенное содержимое
## с отступом и вертикальной линией.
func _container_block(item: ItemInstance, header: Control) -> Control:
	var block := VBoxContainer.new()
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block.add_theme_constant_override("separation", 2)
	block.mouse_filter = Control.MOUSE_FILTER_PASS
	block.add_child(header)
	var indent_panel := PanelContainer.new()
	indent_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_color = Color(0.541, 0.427, 0.231, 0.45)
	style.set_border_width_all(0)
	style.border_width_left = 2
	style.content_margin_left = 16.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	indent_panel.add_theme_stylebox_override("panel", style)
	var children_box := VBoxContainer.new()
	children_box.add_theme_constant_override("separation", 2)
	children_box.mouse_filter = Control.MOUSE_FILTER_PASS
	for child in item.contents:
		if child is ItemInstance:
			children_box.add_child(_make_row(child))
	indent_panel.add_child(children_box)
	block.add_child(indent_panel)
	return block


func _on_row_input(event: InputEvent, item_id: String, row: Control) -> void:
	## Касание на рельсе заряда не должно открывать карточку предмета.
	if HorizontalRail.is_dragging_active():
		return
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
			var mouse_global := get_global_mouse_position()
			_begin_press(item_id, mouse_global)
			_pointer_global = mouse_global
		else:
			_finish_press()
	elif event is InputEventMouseMotion:
		if not _pressed_id.is_empty():
			_pointer_global = get_global_mouse_position()
			_drag_motion(event.relative)
		if _dragging:
			row.accept_event()


func _input(event: InputEvent) -> void:
	## Пока тянем строку, позицию пальца ловим на уровне страницы:
	## строка может перестать получать drag у края экрана.
	if not _dragging:
		return
	if event is InputEventScreenDrag:
		_track_pointer((event as InputEventScreenDrag).position)
	elif event is InputEventMouseMotion:
		_track_pointer(get_global_mouse_position())
	elif event is InputEventScreenTouch:
		if not (event as InputEventScreenTouch).pressed:
			_track_pointer((event as InputEventScreenTouch).position)
			_finish_press()
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT and not button.pressed:
			_track_pointer(get_global_mouse_position())
			_finish_press()


func _track_pointer(global_position: Vector2) -> void:
	_pointer_global = global_position
	if _dragging:
		## Абсолютное позиционирование: призрак всегда под пальцем, 1:1.
		_ghost_center = _clamp_to_screen(global_position)
		_update_ghost_position()
		_reorder_dragged_row()


func _begin_press(item_id: String, global_position: Vector2) -> void:
	_pressed_id = item_id
	_press_global = global_position
	_pointer_global = global_position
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
	_set_drop_target("")
	## Призрак стартует под текущим положением пальца, а не в точке нажатия.
	_ghost_center = _clamp_to_screen(_pointer_global)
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
	if _drag_axis.is_empty():
		if absf(_drag_delta.x) > 12.0 or absf(_drag_delta.y) > 12.0:
			_drag_axis = "x" if absf(_drag_delta.x) > absf(_drag_delta.y) else "y"
	_update_ghost_position()
	var deleting := _is_delete_hover()
	_ghost.modulate = Color(1.0, 0.45, 0.45) if (_drag_axis == "x" and deleting) else Color.WHITE
	if _drag_axis == "x":
		_set_drop_target("")
		return
	_set_drop_target(_container_under_pointer())
	if _drop_container_id.is_empty():
		_reorder_dragged_row()


## Контейнер под пальцем: берём самый маленький блок (самый глубокий).
func _container_under_pointer() -> String:
	var dragged: ItemInstance = App.inventory.find_item(_drag_id)
	if dragged == null:
		return ""
	var best := ""
	var best_area := INF
	for container_id in _container_blocks.keys():
		if container_id == _drag_id:
			continue
		if _item_contains(dragged, str(container_id)):
			continue
		var control: Variant = _container_blocks[container_id]
		if not (control is Control) or not is_instance_valid(control):
			continue
		var rect := (control as Control).get_global_rect()
		if not rect.has_point(_pointer_global):
			continue
		var area := rect.size.x * rect.size.y
		if area < best_area:
			best_area = area
			best = str(container_id)
	return best


func _item_contains(container: ItemInstance, item_id: String) -> bool:
	for child in container.contents:
		if not (child is ItemInstance):
			continue
		if child.id == item_id or _item_contains(child, item_id):
			return true
	return false


func _set_drop_target(container_id: String) -> void:
	if container_id == _drop_container_id:
		return
	if not _drop_container_id.is_empty():
		var old: Variant = _container_blocks.get(_drop_container_id)
		if old is Control and is_instance_valid(old):
			(old as Control).modulate = Color.WHITE
	_drop_container_id = container_id
	if not container_id.is_empty():
		var target: Variant = _container_blocks.get(container_id)
		if target is Control and is_instance_valid(target):
			(target as Control).modulate = Color(1.0, 0.94, 0.62)


func _reorder_dragged_row() -> void:
	## Вложенные предметы не переставляются внутри контейнера.
	if App.inventory.parent_of(_drag_id) != null:
		return
	var target := _target_index(_ghost_center.y)
	var current: int = App.inventory.index_of(_drag_id)
	if target >= 0 and target != current:
		if App.inventory.move_item(_drag_id, target):
			var row: Control = _rows.get(_drag_id)
			if row != null and row.get_parent() == _list_box:
				_list_box.move_child(row, target)


## Призрак не уходит за край экрана — предмет всегда в поле зрения.
func _clamp_to_screen(global_position: Vector2) -> Vector2:
	var rect := get_viewport_rect()
	var half := _ghost.size * 0.5
	if half == Vector2.ZERO:
		half = Vector2(170, 32)
	return Vector2(
			clampf(global_position.x, rect.position.x + half.x, rect.end.x - half.x),
			clampf(global_position.y, rect.position.y + half.y, rect.end.y - half.y))


func _finish_press() -> void:
	_hold_timer.stop()
	var was_dragging := _dragging
	var drag_id := _drag_id
	var axis := _drag_axis
	var deleting := _is_delete_hover()
	var pressed := _pressed_id
	var moved := _drag_delta.length()
	var drop_id := _drop_container_id
	var target_index := _target_index(_ghost_center.y)
	_reset_press()
	if was_dragging:
		if axis == "x" and deleting and not drag_id.is_empty():
			App.delete_item(drag_id)
			_refresh()
			return
		## Долгое нажатие без движения — открыть карточку.
		if moved <= 12.0 and axis.is_empty() and not deleting:
			var held: ItemInstance = App.inventory.find_item(drag_id)
			if held != null:
				_open_card(held)
			return
		var parent: ItemInstance = App.inventory.parent_of(drag_id)
		if not drop_id.is_empty():
			if parent == null or parent.id != drop_id:
				App.inventory.move_item_to_container(drag_id, drop_id)
				_collapsed_containers.erase(drop_id)
			App.notify_changed()
			return
		if parent != null:
			App.inventory.move_item_to_top(drag_id, target_index)
			App.notify_changed()
			return
		App.notify_changed()
		return
	if not pressed.is_empty() and moved <= 12.0:
		var item: ItemInstance = App.inventory.find_item(pressed)
		if item == null:
			return
		if item.container:
			_toggle_container(item.id)
		else:
			_open_card(item)


## Быстрый тап по контейнеру: показать/скрыть содержимое.
func _toggle_container(item_id: String) -> void:
	if bool(_collapsed_containers.get(item_id, false)):
		_collapsed_containers.erase(item_id)
	else:
		_collapsed_containers[item_id] = true
	_rebuild_list()


func _reset_press() -> void:
	_pressed_id = ""
	_drag_id = ""
	_dragging = false
	_drag_axis = ""
	_drag_delta = Vector2.ZERO
	_set_drop_target("")
	_ghost.visible = false
	_ghost.modulate = Color.WHITE


func _is_delete_hover() -> bool:
	## Призрак прижат к экрану, поэтому удаление — по пальцу в зоне у края.
	## Зона в долях экрана, а не 8 «мёртвых» пикселей: на телефоне до самого
	## края палец часто не достаёт из-за жестов системы и скруглений.
	var rect := get_viewport_rect()
	var edge := maxf(32.0, rect.size.x * 0.09)
	return _pointer_global.x <= rect.position.x + edge \
			or _pointer_global.x >= rect.end.x - edge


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
	_hide_suggestions()


func _on_add_pressed() -> void:
	var query := _search_edit.text.strip_edges()
	if query.is_empty():
		_hide_suggestions()
		return
	if not _pending_modifier.is_empty():
		_apply_modifier_from_query(query)
		_hide_suggestions()
		return
	var db_item: Dictionary = App.item_db.find_exact(query)
	if not db_item.is_empty():
		var modifier := ItemInstance.modifier_of(db_item)
		if not modifier.is_empty():
			_start_modifier(db_item)
			return
		App.add_item_from_db(db_item)
		_search_edit.text = ""
		_hide_suggestions()
		return
	_hide_suggestions()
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
		title = _modifier_prompt(_pending_source).trim_suffix(":")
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
	_pending_label.text = _modifier_prompt(entry)
	_pending_box.visible = true
	_search_edit.placeholder_text = "Название базового предмета"
	_search_edit.text = ""
	_search_edit.grab_focus()
	_update_suggestions("")


## «Выберите основу для «Доспех моряка» (лёгкий, средний или тяжёлый доспех):» —
## база улучшения из базы данных показывается рядом с названием.
func _modifier_prompt(entry: Dictionary) -> String:
	var text := "Выберите основу для «%s»:" % str(entry.get("name", ""))
	var base_label := str(ItemInstance.modifier_of(entry).get("base_label", ""))
	if not base_label.is_empty():
		text = "Выберите основу для «%s» (%s):" % [str(entry.get("name", "")), base_label]
	return text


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
	if item.count == 0:
		## Ноль штук — предмет закончился и удаляется (v1.11).
		App.delete_item(item_id)
		App.show_message("«%s» закончился" % item.name)
		return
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
				if item.count == 0:
					App.delete_item(item_id)
					App.show_message("«%s» закончился" % item.name)
				App.notify_changed())


func _set_charge_value(value: int, item_id: String) -> void:
	var item: ItemInstance = App.inventory.find_item(item_id)
	if item == null:
		return
	item.set_charge(value)
	App.notify_changed()


## Общий вид счётчика: «− значение +», долгое нажатие — точный ввод.
func _add_counter(row: HBoxContainer, text: String, on_minus: Callable,
		on_plus: Callable, on_precise: Callable, compact: bool = false) -> void:
	var minus := _mini_button("−", compact)
	minus.pressed.connect(on_minus)
	row.add_child(minus)
	var value := Label.new()
	value.text = text
	value.custom_minimum_size = Vector2(44 if compact else 64, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	value.add_theme_font_size_override("font_size", 14 if compact else 16)
	row.add_child(value)
	LongPress.attach_control(value, on_precise)
	var plus := _mini_button("+", compact)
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
	var weight := number_text(item.inventory_weight())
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


## Плашка значения: подпись сверху, крупное значение снизу.
func _stat_badge(caption: String, value: String) -> Control:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.914, 0.847, 0.690, 0.55)
	style.border_color = Color(0.541, 0.427, 0.231, 0.45)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 7.0
	style.content_margin_right = 7.0
	style.content_margin_top = 3.0
	style.content_margin_bottom = 4.0
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	var caption_label := Label.new()
	caption_label.text = caption
	caption_label.add_theme_font_size_override("font_size", 11)
	caption_label.add_theme_color_override("font_color", AppTheme.INK_SOFT)
	caption_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var value_label := Label.new()
	value_label.text = value
	## Формулу не переносим: «1к8+2» должна оставаться одной строкой.
	value_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	value_label.custom_minimum_size = Vector2(52, 0)
	value_label.add_theme_font_size_override("font_size", 18)
	value_label.add_theme_font_override("font", AppTheme.bold_font())
	value_label.add_theme_color_override("font_color", AppTheme.INK)
	value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(caption_label)
	column.add_child(value_label)
	panel.add_child(column)
	return panel


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _status_mark(mode: String) -> Control:
	var mark := StatusMark.new()
	mark.setup(mode)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return mark


func _mini_button(text: String, compact: bool = false) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(40, 40) if compact else Vector2(64, 64)
	button.add_theme_font_size_override("font_size", 14 if compact else 18)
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
