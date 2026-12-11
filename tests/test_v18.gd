extends "res://tests/test_case.gd"
## v1.8: первый запуск, безопасные поля, подписи без сокращений, магия
## договора, кости в два ряда, подтверждения отдыха, подсказка улучшений,
## описание по долгому нажатию и щит полей ввода (свайп листает страницу).


func _fresh_character(classes: Dictionary) -> CharacterState:
	var character := CharacterState.new()
	character.classes = classes
	Rules.sync_character(character)
	return character


func _restore_app() -> void:
	App.character = _fresh_character({})
	App.inventory = InventoryState.new()


func _labels_under(node: Node, into: Array) -> void:
	for child in node.get_children():
		if child is Label:
			into.append(str((child as Label).text))
		elif child is Button:
			## Текст кнопки («Ок» и подобные) тоже участвует в проверках.
			into.append(str((child as Button).text))
		_labels_under(child, into)


func _find_label(node: Node, text: String) -> bool:
	var labels: Array = []
	_labels_under(node, labels)
	return labels.has(text)


# --- Первый запуск ----------------------------------------------------------

func test_first_launch_opens_settings() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var saved_first := App.is_first_launch
	App.is_first_launch = false
	var main_plain: Node = load("res://scenes/main.tscn").instantiate()
	tree.root.add_child(main_plain)
	assert_eq(int(main_plain.get("_current")), 0, "обычный запуск — трекер")
	tree.root.remove_child(main_plain)
	main_plain.free()

	App.is_first_launch = true
	var main_first: Node = load("res://scenes/main.tscn").instantiate()
	tree.root.add_child(main_first)
	assert_eq(int(main_first.get("_current")), 3, "первый запуск — настройки")
	var welcome: AcceptDialog = main_first.get("_welcome_dialog")
	assert_not_null(welcome, "окно «Соберите персонажа» создано")
	if welcome != null:
		assert_eq(welcome.ok_button_text, "Ок", "кнопка Ок у мастера")
	tree.root.remove_child(main_first)
	main_first.free()
	App.is_first_launch = saved_first
	return true


func test_safe_margins_keep_edges_clear() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var main: Node = load("res://scenes/main.tscn").instantiate()
	tree.root.add_child(main)
	var margins: Dictionary = main.call("_safe_margins")
	for side in ["left", "top", "right", "bottom"]:
		assert_true(float(margins[side]) >= 8.0, "отступ «%s» не меньше 8 px" % side)
		assert_true(float(margins[side]) <= 64.0, "отступ «%s» не больше 64 px" % side)
	assert_true(float(margins["top"]) >= float(margins["left"]), "сверху запас под шторку")
	tree.root.remove_child(main)
	main.free()
	return true


# --- Трекер -----------------------------------------------------------------

func test_tracker_captions_full_words() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	App.character = _fresh_character({"fighter": 3})
	var page: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page)
	assert_true(_find_label(page, "Концентрация"), "подпись «Концентрация»")
	assert_true(_find_label(page, "Истощение"), "подпись «Истощение»")
	assert_true(_find_label(page, "Успех"), "спасброски: успех")
	assert_true(_find_label(page, "Провал"), "спасброски: провал")
	assert_false(_find_label(page, "Конц."), "сокращений больше нет")
	assert_false(_find_label(page, "Спас +"), "сокращений больше нет")
	assert_is_null(page.get("_temp_value_label"), "нолик под временными хитами убран")
	tree.root.remove_child(page)
	page.free()
	_restore_app()
	return true


func test_rest_buttons_icon_only_with_confirmations() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	App.character = _fresh_character({"fighter": 3})
	var page: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page)
	var rest_short: Button = page.get("_rest_short")
	var rest_long: Button = page.get("_rest_long")
	assert_not_null(rest_short, "кнопка короткого отдыха")
	assert_not_null(rest_long, "кнопка долгого отдыха")
	if rest_short == null or rest_long == null:
		tree.root.remove_child(page)
		page.free()
		_restore_app()
		return true
	assert_eq(rest_short.text, "", "короткий отдых без подписи")
	assert_eq(rest_long.text, "", "долгий отдых без подписи")
	assert_true(rest_short.icon != null and rest_long.icon != null, "иконки на месте")
	assert_eq(int(rest_short.custom_minimum_size.x), 48, "кнопка квадратная")
	assert_eq(int(rest_short.custom_minimum_size.y), 48, "кнопка квадратная")
	assert_eq(rest_short.size_flags_vertical, Control.SIZE_SHRINK_CENTER,
			"кнопка не растягивается по высоте")
	var rest_block: HBoxContainer = rest_short.get_parent()
	rest_block.size = Vector2(102, 48)
	rest_block.notification(Container.NOTIFICATION_SORT_CHILDREN)
	assert_eq(rest_short.size, Vector2(48, 48), "после раскладки кнопка ровно 48×48")
	assert_true(rest_short.get_parent() == rest_long.get_parent(),
			"кнопки отдыха стоят в одном блоке")
	var health_flow: HFlowContainer = page.get("_health_flow")
	assert_false(health_flow.is_ancestor_of(rest_short),
			"кнопки отдыха не входят в сетку рельс")
	assert_true(_find_label(rest_block, "Здоровье"),
			"кнопки стоят в шапке рядом с надписью «Здоровье»")

	## Оба отдыха сначала спрашивают подтверждение и объясняют, что делают.
	var short_dialog: ConfirmationDialog = page.get("_short_rest_dialog")
	var long_dialog: ConfirmationDialog = page.get("_long_rest_dialog")
	assert_not_null(short_dialog, "диалог короткого отдыха")
	assert_not_null(long_dialog, "диалог долгого отдыха")
	if short_dialog != null:
		assert_true(short_dialog.dialog_text.contains("час"), "диалог объясняет кнопку")
		assert_eq(short_dialog.ok_button_text, "Отдохнуть", "кнопка действия есть")
	if long_dialog != null:
		assert_true(long_dialog.dialog_text.contains("восьми часов"),
				"диалог объясняет кнопку")
	tree.root.remove_child(page)
	page.free()
	_restore_app()
	return true


func test_short_rest_button_opens_confirmation() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	App.character = _fresh_character({"fighter": 3})
	var page: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page)
	App.character.set_resource_cur("second_wind", 0)
	var dialog: ConfirmationDialog = page.get("_short_rest_dialog")
	page.call("_confirm_short_rest")
	if dialog != null:
		assert_eq(dialog.visible, true, "короткий отдых спрашивает подтверждение")
		dialog.hide()
	tree.root.remove_child(page)
	page.free()
	_restore_app()
	return true


func test_pact_magic_highlighted_block() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	App.character = _fresh_character({"warlock": 3})
	var page: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page)
	assert_true(_find_label(page, "Договор 2 ур."),
			"уровень договора в той же строке, сразу после слова")
	var pact_rail: TrackerRail = page.get("_pact_rail")
	if pact_rail != null:
		assert_true(pact_rail.copper_ball, "шарик договора — красная медь")
	tree.root.remove_child(page)
	page.free()
	_restore_app()
	return true


func test_hit_dice_single_row() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	## Три класса — три кости в одном ряду, подписи сверху.
	App.character = _fresh_character({"wizard": 1, "cleric": 1, "fighter": 1})
	var page: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page)
	var box: HBoxContainer = page.get("_hit_dice_box")
	assert_not_null(box, "блок костей хитов")
	if box != null:
		assert_eq(box.get_child_count(), 3, "по ячейке на каждую кость")
		assert_eq(box.alignment, BoxContainer.ALIGNMENT_CENTER, "ряд выровнен по центру")
		var first: Node = box.get_child(0)
		assert_eq(first.get_child_count(), 2, "подпись и рельса в одной ячейке")
		var first_label: Label = null
		for child in first.get_children():
			if child is Label:
				first_label = child
		assert_not_null(first_label, "подпись кости есть")
		if first_label != null:
			assert_eq(first_label.horizontal_alignment, HORIZONTAL_ALIGNMENT_CENTER,
					"подпись кости по центру над рельсой")
	tree.root.remove_child(page)
	page.free()
	_restore_app()
	return true


func test_resources_grid_two_columns_no_title() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	App.character = _fresh_character({"fighter": 3})
	var page: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page)
	var panel: PanelContainer = page.get("_resources_panel")
	assert_not_null(panel, "панель ресурсов")
	if panel != null:
		assert_false(_find_label(panel, "Ресурсы"), "надпись «Ресурсы» убрана")
	var flow: HFlowContainer = page.get("_resources_box")
	assert_not_null(flow, "ресурсы в адаптивном потоке")
	if flow != null and flow.get_child_count() > 0:
		var rails: Array = []
		_collect_rails(flow.get_child(0), rails)
		assert_true(rails.size() > 0, "строка ресурса — горизонтальная рельса")
	tree.root.remove_child(page)
	page.free()
	_restore_app()
	return true


func _collect_rails(node: Node, into: Array) -> void:
	for child in node.get_children():
		if child is HorizontalRail:
			into.append(child)
		_collect_rails(child, into)


func _collect_buttons(node: Node, into: Array) -> void:
	for child in node.get_children():
		if child is Button:
			into.append(str((child as Button).text))
		_collect_buttons(child, into)


# --- Поля ввода -------------------------------------------------------------

func test_field_shield_swipes_page_and_taps_keyboard() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var host := Control.new()
	tree.root.add_child(host)
	host.size = Vector2(300, 200)
	var scroll := AutoScrollContainer.new()
	host.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var swipe := ScrollSwipe.new()
	swipe.scroll = scroll
	swipe.custom_minimum_size = Vector2(300, 800)
	scroll.add_child(swipe)
	var field := LineEdit.new()
	swipe.add_child(field)
	TouchFocus.attach(field)
	var bar := scroll.get_v_scroll_bar()
	bar.max_value = 800
	bar.page = 200

	var shield: Control = null
	for child in field.get_children():
		if str(child.get_class()) == "Control" and child is TouchFocus.FieldShield:
			shield = child
	assert_not_null(shield, "щит поверх поля создан")
	if shield == null:
		host.free()
		_restore_app()
		return true

	## Свайп по полю прокручивает страницу, а не молчит.
	var press := InputEventScreenTouch.new()
	press.position = Vector2(50, 100)
	press.pressed = true
	shield.call("_gui_input", press)
	var drag := InputEventScreenDrag.new()
	drag.position = Vector2(50, 60)
	drag.relative = Vector2(0, -40)
	shield.call("_gui_input", drag)
	var release := InputEventScreenTouch.new()
	release.position = Vector2(50, 60)
	release.pressed = false
	shield.call("_gui_input", release)
	assert_true(scroll.scroll_vertical > 0, "свайп по полю листает страницу")

	## Тап по полю открывает клавиатуру (фокус), прокрутка не сбита.
	scroll.scroll_vertical = 0
	press.position = Vector2(50, 100)
	shield.call("_gui_input", press)
	shield.call("_gui_input", release)
	assert_true(field.has_focus(), "тап по полю даёт фокус")
	assert_eq(scroll.scroll_vertical, 0, "тап не листает страницу")

	tree.root.remove_child(host)
	host.free()
	_restore_app()
	return true


# --- Словарь: описание долгим нажатием -------------------------------------

## Заглушка оверлея: headless не строит layout ItemList, индекс фиксирован.
class StubOverlay extends SwipeListOverlay:
	func _index_at(_position: Vector2) -> int:
		return 0


func test_browser_long_press_shows_description() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var host := Control.new()
	tree.root.add_child(host)
	host.size = Vector2(300, 400)
	var list := ItemList.new()
	host.add_child(list)
	list.size = Vector2(300, 400)
	var overlay := StubOverlay.new()
	overlay.list = list
	host.add_child(overlay)
	overlay.size = Vector2(300, 400)
	list.add_item("Кинжал")

	## Лямбда захватывает примитив по значению — держим словарь-контейнер.
	var pressed := {"index": -1}
	overlay.long_pressed.connect(func(index: int) -> void: pressed["index"] = index)

	var press := InputEventScreenTouch.new()
	press.position = Vector2(50, 20)
	press.pressed = true
	overlay.call("_gui_input", press)
	overlay.call("_on_long_timeout")
	assert_eq(int(pressed["index"]), 0, "долгое нажатие отдаёт запись")

	## После срабатывания отпускание не выбирает строку как тап.
	var release := InputEventScreenTouch.new()
	release.position = Vector2(50, 20)
	release.pressed = false
	overlay.call("_gui_input", release)
	assert_eq(list.get_selected_items().size(), 0, "долгое нажатие не выбирает строку")

	## Драг отменяет долгое нажатие.
	overlay.call("_gui_input", press)
	var drag := InputEventScreenDrag.new()
	drag.position = Vector2(50, 60)
	drag.relative = Vector2(0, -40)
	overlay.call("_gui_input", drag)
	overlay.call("_on_long_timeout")
	assert_eq(int(pressed["index"]), 0, "после драга повторного срабатывания нет")

	host.remove_child(overlay)
	overlay.free()
	host.remove_child(list)
	list.free()
	tree.root.remove_child(host)
	host.free()
	return true


func test_browser_description_card_without_adding() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var popup := ItemBrowserPopup.new()
	tree.root.add_child(popup)
	popup.call("open", "Словарь предметов", App.item_db.items)
	var list: ItemList = popup.get("_list")
	assert_true(list.item_count > 0, "словарь заполнен")
	var before := popup.get_child_count()
	popup.call("_show_entry_info", 0)
	assert_eq(popup.get_child_count(), before + 1, "карточка описания открыта")
	var card: Control = popup.get_child(popup.get_child_count() - 1)
	assert_true(_find_label(card, str(list.get_item_metadata(0).get("name", ""))),
			"название предмета в карточке")
	assert_true(_find_label(card, "Ок"), "кнопка Ок закрывает карточку")
	card.queue_free()
	popup.queue_free()
	return true


# --- Подсказка улучшений ----------------------------------------------------

func test_modifier_hint_shown_once() -> bool:
	var app: Node = load("res://scripts/autoload/app.gd").new()
	app.character = CharacterState.new()
	app.inventory = InventoryState.new()
	app.save_path = "user://test_v18_hint.json"
	assert_true(app.take_modifier_hint(), "первый раз подсказка нужна")
	assert_false(app.take_modifier_hint(), "второй раз не показываем")

	## Флаг сохраняется в настройках и переживает загрузку.
	assert_true(app.save_to(app.save_path), "сейв с флагом записан")
	var loaded: Node = load("res://scripts/autoload/app.gd").new()
	loaded.character = CharacterState.new()
	loaded.inventory = InventoryState.new()
	loaded.save_path = app.save_path
	assert_true(loaded.load_game(app.save_path), "сейв прочитан")
	assert_false(loaded.take_modifier_hint(), "флаг восстановлен из сейва")

	var directory := DirAccess.open("user://")
	if directory != null and directory.file_exists("test_v18_hint.json"):
		directory.remove("test_v18_hint.json")
	app.free()
	loaded.free()
	return true


# --- Свой предмет на основе улучшения --------------------------------------

func test_custom_item_can_copy_base() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var card: Node = load("res://scenes/item_card.tscn").instantiate()
	tree.root.add_child(card)
	card.call("open_new", "Именной кинжал +1")
	card.call("_toggle_copy_box")
	card.call("_update_copy_results", "Рапира")
	var results: Node = card.get("_copy_results")
	assert_not_null(results, "список основ есть")
	if results != null:
		assert_true(results.get_child_count() > 0, "немагическую базу можно взять за основу")
		if results.get_child_count() > 0:
			var pick: Button = results.get_child(0)
			assert_true(str(pick.text).contains("Рапира"), "в подсказке база")
			pick.pressed.emit()
			var effects: Dictionary = card.get("_editor_effects")
			assert_eq(str(effects.get("damage_dice", "")), "1к8", "кость базы скопирована")
		card.call("_update_copy_results", "Булава кары")
		assert_eq(results.get_child_count(), 0,
				"артефакт/улучшение нельзя взять за основу")
	tree.root.remove_child(card)
	card.free()
	return true


func test_inventory_does_not_rebuild_list_while_charge_rail_drags() -> bool:
	var saved_inventory := App.inventory
	var saved_character := App.character
	App.inventory = InventoryState.new()
	App.character = CharacterState.new()
	var item := ItemInstance.new()
	item.id = "rail_drag"
	item.name = "Посох"
	item.category = "magic"
	item.charges = {"cur": 30, "max": 50}
	App.inventory.add_item(item)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/inventory_page.tscn").instantiate()
	tree.root.add_child(page)

	var list: VBoxContainer = page.get("_list_box")
	var row: Node = list.get_child(0)
	var rails: Array = row.find_children("*", "RailNumber", true, false)
	var number: RailNumber = rails[0]
	var unit_rail: HorizontalRail = number.get_child(1)
	var press := InputEventScreenTouch.new()
	press.pressed = true
	press.position = unit_rail.get_global_transform() * Vector2(
			unit_rail._pocket_x(2), 10)
	unit_rail.call("_input", press)
	assert_true(HorizontalRail.is_dragging_active(), "drag заряда активен")
	page.call("_refresh")
	assert_eq(list.get_child(0), row, "список не пересобрал строку под пальцем")
	var release := InputEventScreenTouch.new()
	release.pressed = false
	release.position = press.position
	unit_rail.call("_input", release)
	tree.root.remove_child(page)
	page.free()
	App.inventory = saved_inventory
	App.character = saved_character
	return true


func test_row_tap_ignored_during_charge_rail_touch() -> bool:
	var saved_inventory := App.inventory
	var saved_character := App.character
	App.inventory = InventoryState.new()
	App.character = CharacterState.new()
	var item := ItemInstance.new()
	item.id = "tap_rail"
	item.name = "Посох"
	item.category = "magic"
	item.charges = {"cur": 5, "max": 10}
	App.inventory.add_item(item)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/inventory_page.tscn").instantiate()
	tree.root.add_child(page)
	var list: VBoxContainer = page.get("_list_box")
	var row: Control = list.get_child(0)
	var rails: Array = row.find_children("*", "RailNumber", true, false)
	var unit_rail: HorizontalRail = (rails[0] as RailNumber).get_child(1)
	var press := InputEventScreenTouch.new()
	press.pressed = true
	press.position = unit_rail.get_global_transform() * Vector2(
			unit_rail._pocket_x(1), 10)
	unit_rail.call("_input", press)
	assert_true(HorizontalRail.is_dragging_active(), "рельса владеет касанием")
	page.call("_on_row_input", press, "tap_rail", row)
	assert_eq(str(page.get("_pressed_id")), "", "строка не начала tap")
	var release := InputEventScreenTouch.new()
	release.pressed = false
	release.position = press.position
	unit_rail.call("_input", release)
	tree.root.remove_child(page)
	page.free()
	App.inventory = saved_inventory
	App.character = saved_character
	return true
