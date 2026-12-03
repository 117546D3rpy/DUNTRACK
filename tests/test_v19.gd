extends "res://tests/test_case.gd"
## v1.9: изобретатель (половинный кастер от Интеллекта) и инфузии без
## восстановления отдыхом, «Дикая форма» друида, шкала вибрации 0–100,
## локальная библиотека своих предметов, здоровье в начале настроек,
## горизонтальное истощение справа от кнопок отдыха.


const STATS := {"str": 10, "dex": 10, "con": 10, "int": 16, "wis": 10, "cha": 10}


func _res(resources: Array, resource_id: String) -> Dictionary:
	for entry in resources:
		if str(entry.get("id", "")) == resource_id:
			return entry
	return {}


func _labels_under(node: Node, into: Array) -> void:
	for child in node.get_children():
		if child is Label:
			into.append(str((child as Label).text))
		_labels_under(child, into)


func _buttons_under(node: Node, into: Array) -> void:
	for child in node.get_children():
		if child is Button:
			into.append(child)
		_buttons_under(child, into)


func test_artificer_is_int_half_caster() -> bool:
	assert_eq(Rules.class_name_ru("artificer"), "Изобретатель", "имя класса")
	var info := Rules.class_info("artificer")
	assert_eq(str(info.get("caster", "")), "half", "половинный кастер")
	assert_eq(str(info.get("cast_stat", "")), "int", "характеристика — Интеллект")
	assert_eq(Rules.caster_level({"artificer": 4}), 2, "половинный вклад 4 → 2")
	assert_eq(int(Rules.hit_dice_max({"artificer": 3}).get("d8", 0)), 3, "кость к8")

	var hero := CharacterState.new()
	hero.classes = {"artificer": 5}
	Rules.sync_character(hero)
	assert_eq(Rules.magic_stat(hero), "int", "авто-характеристика магии — Инт")
	return true


func test_artificer_infusions_are_manual() -> bool:
	var early := Rules.default_resources({"artificer": 1}, STATS)
	assert_true(_res(early, "cls:artificer:infusions").is_empty(), "инфузии со 2-го уровня")
	var level_two := _res(Rules.default_resources({"artificer": 2}, STATS),
			"cls:artificer:infusions")
	assert_eq(int(level_two.get("max", 0)), 2, "2-й уровень: две инфузии")
	assert_eq(str(level_two.get("name", "")), "Инфузии", "название ресурса")
	assert_eq(str(level_two.get("recharge", "")), "none", "перезарядка вручную")
	assert_eq(int(_res(Rules.default_resources({"artificer": 6}, STATS),
			"cls:artificer:infusions").get("max", 0)), 3, "6-й уровень: три")
	assert_eq(int(_res(Rules.default_resources({"artificer": 18}, STATS),
			"cls:artificer:infusions").get("max", 0)), 6, "18-й уровень: шесть")

	var hero := CharacterState.new()
	hero.classes = {"artificer": 6}
	Rules.sync_character(hero)
	var resource := hero.find_resource("cls:artificer:infusions")
	hero.set_resource_cur("cls:artificer:infusions", 1)
	var short_result := Rules.apply_short_rest(hero)
	assert_eq(int(resource.get("cur", -1)), 1, "короткий отдых не восстанавливает")
	assert_false((short_result.get("resources", []) as Array).has("Инфузии"),
			"инфузий нет в итоге короткого отдыха")
	var long_result := Rules.apply_long_rest(hero)
	assert_eq(int(resource.get("cur", -1)), 1, "долгий отдых не восстанавливает")
	assert_false((long_result.get("resources", []) as Array).has("Инфузии"),
			"инфузий нет в итоге долгого отдыха")
	return true


func test_druid_wild_shape_is_named() -> bool:
	var resource := _res(Rules.default_resources({"druid": 2}, STATS),
			"cls:druid:wild_shape")
	assert_eq(str(resource.get("name", "")), "Дикая форма", "название ресурса друида")
	return true


func test_vibration_scale_0_100() -> bool:
	var app: Node = load("res://scripts/autoload/app.gd").new()
	app.character = CharacterState.new()
	app.inventory = InventoryState.new()
	assert_eq(app.vibration, 40, "дефолт — 40")
	app.set_vibration(43)
	assert_eq(app.vibration, 45, "шаг — 5")
	app.set_vibration(999)
	assert_eq(app.vibration, 100, "верх — 100")
	app.set_vibration(-1)
	assert_eq(app.vibration, 0, "низ — 0")
	app.free()
	return true


func test_custom_item_library_survives_inventory_delete() -> bool:
	var path := "user://test_v19_custom.json"
	var app: Node = load("res://scripts/autoload/app.gd").new()
	app.character = CharacterState.new()
	app.inventory = InventoryState.new()
	app.save_path = path

	var item := ItemInstance.new()
	item.id = "t19_custom"
	item.name = "Свой клинок"
	item.category = "weapon"
	item.weight_lb = 2.0
	item.price_cp = 1500
	item.effects = ItemInstance.default_effects()
	item.effects["damage_dice"] = "1к8"
	app.add_item(item)
	app.save_custom_item(item)
	assert_true(item.db_id.begins_with("custom:"), "свой предмет получил id библиотеки")
	assert_eq(app.custom_items.size(), 1, "запись в библиотеке")

	app.delete_item(item.id)
	assert_eq(app.inventory.items.size(), 0, "предмет удалён из инвентаря")
	assert_eq(app.custom_items.size(), 1, "в библиотеке остался")

	assert_true(app.save_to(path), "сейв записан")
	var loaded: Node = load("res://scripts/autoload/app.gd").new()
	loaded.character = CharacterState.new()
	loaded.inventory = InventoryState.new()
	loaded.save_path = path
	assert_true(loaded.load_game(path), "сейв прочитан")
	assert_eq(loaded.custom_items.size(), 1, "библиотека восстановлена")
	if not loaded.custom_items.is_empty():
		var entry: Dictionary = loaded.custom_items[0]
		assert_eq(str(entry.get("name", "")), "Свой клинок", "имя из библиотеки")
		assert_true(bool(entry.get("custom", false)), "метка своего предмета")

		var added: ItemInstance = loaded.add_item_from_db(entry)
		assert_eq(loaded.inventory.items.size(), 1, "из библиотеки снова добавлен")
		assert_eq(added.name, "Свой клинок", "имя добавленного предмета")

		assert_true(loaded.delete_custom_item(str(entry.get("id", ""))),
				"удаление из библиотеки")
		assert_eq(loaded.custom_items.size(), 0, "библиотека пуста")
		assert_eq(loaded.inventory.items.size(), 1, "предмет в инвентаре не тронут")

	var directory := DirAccess.open("user://")
	if directory != null and directory.file_exists("test_v19_custom.json"):
		directory.remove("test_v19_custom.json")
	app.free()
	loaded.free()
	return true


func test_custom_item_deleted_from_description_card() -> bool:
	var saved_items: Array = App.custom_items
	App.custom_items = [{
		"id": "custom:card",
		"name": "Свой посох",
		"category": "gear",
		"description": "Описание своего посоха",
		"custom": true,
	}]
	var tree := Engine.get_main_loop() as SceneTree
	var popup := ItemBrowserPopup.new()
	tree.root.add_child(popup)
	popup.call("open", "Словарь предметов", App.custom_items)
	popup.call("_show_entry_info", 0)
	var buttons: Array = []
	_buttons_under(popup, buttons)
	var delete_button: Button = null
	for button in buttons:
		if str((button as Button).text) == "Удалить из библиотеки":
			delete_button = button
			break
	assert_not_null(delete_button, "в карточке есть удаление из библиотеки")
	if delete_button != null:
		delete_button.pressed.emit()
		assert_eq(App.custom_items.size(), 0, "запись удалена из библиотеки")
	popup.queue_free()
	App.custom_items = saved_items
	return true


func test_health_is_near_start_of_settings() -> bool:
	var saved_character := App.character
	App.character = CharacterState.new()
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/settings_page.tscn").instantiate()
	tree.root.add_child(page)
	var labels: Array = []
	_labels_under(page, labels)
	var hp_index := labels.find("Максимум HP")
	var classes_index := labels.find("Классы")
	assert_true(hp_index >= 0, "здоровье в настройках есть")
	assert_true(classes_index >= 0, "блок классов есть")
	assert_true(hp_index < classes_index, "здоровье выше блоков классов")
	tree.root.remove_child(page)
	page.free()
	App.character = saved_character
	return true


func test_exhaustion_bar_is_horizontal_in_stats() -> bool:
	var saved_character := App.character
	App.character = CharacterState.new()
	App.character.classes = {"fighter": 3}
	Rules.sync_character(App.character)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page)
	var bar: HorizontalRail = page.get("_exhaustion_bar")
	assert_not_null(bar, "горизонтальная шкала истощения создана")
	assert_is_null(page.get("_exhaustion_rail"), "вертикальной рельсы истощения нет")
	if bar != null:
		assert_eq(bar.max_value, 5, "истощение 0–5")
		var stats: PanelContainer = page.get("_stats_panel")
		assert_true(stats.is_ancestor_of(bar), "истощение в блоке концентрации")
		var rest: Button = page.get("_rest_short")
		assert_false(rest.get_parent().is_ancestor_of(bar),
				"истощения больше нет в ряду кнопок отдыха")
	tree.root.remove_child(page)
	page.free()
	App.character = saved_character
	return true


func test_dialogs_wrap_and_fit_screen() -> bool:
	var saved_character := App.character
	App.character = CharacterState.new()
	var tree := Engine.get_main_loop() as SceneTree
	var main: Node = load("res://scenes/main.tscn").instantiate()
	tree.root.add_child(main)
	var dialog: AcceptDialog = main.get("_welcome_dialog")
	assert_not_null(dialog, "приветственное окно создано")
	if dialog != null:
		assert_true(dialog.dialog_autowrap, "длинный текст переносится")
		DialogFit.popup(dialog, main)
		assert_true(dialog.visible, "окно показано")
		var viewport_size: Vector2 = main.get_viewport_rect().size
		assert_true(dialog.size.x <= int(viewport_size.x), "ширина не больше экрана")
		assert_true(dialog.size.y <= int(viewport_size.y), "высота не больше экрана")
		assert_true(dialog.position.x >= 0, "окно не уходит влево")
		assert_true(dialog.position.y >= 0, "окно не уходит вверх")
		assert_true(dialog.position.x + dialog.size.x <= int(viewport_size.x) + 1,
				"окно не уходит вправо")
		assert_true(dialog.position.y + dialog.size.y <= int(viewport_size.y) + 1,
				"окно не уходит вниз")
		dialog.hide()
	tree.root.remove_child(main)
	main.free()
	App.character = saved_character
	return true


func _collect_buttons(node: Node, into: Array) -> void:
	for child in node.get_children():
		if child is Button:
			into.append(child)
		_collect_buttons(child, into)


func test_resource_row_uses_horizontal_rail() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var host := Control.new()
	tree.root.add_child(host)
	host.size = Vector2(640, 200)
	var row: Control = load("res://scenes/counter_row.tscn").instantiate()
	host.add_child(row)
	row.call("setup", "u1", "Проведение энергии", 1, 3)
	row.size = Vector2(640, 80)
	var panel_style: StyleBox = row.get_theme_stylebox("panel")
	assert_true(panel_style is StyleBoxEmpty, "у строки ресурса нет рамки")
	var name_label: Label = row.get("_name_label")
	assert_not_null(name_label, "подпись ресурса создана")
	if name_label != null:
		assert_eq(name_label.autowrap_mode, TextServer.AUTOWRAP_WORD_SMART,
				"название переносится по словам")
		assert_false(name_label.clip_text, "название не обрезается")
	assert_is_null(row.get("_value_label"), "старой текстовой подписи значения нет")
	var buttons: Array = []
	_collect_buttons(row, buttons)
	assert_true(buttons.is_empty(), "старых кнопок −/+ в ресурсе нет")
	var rail: HorizontalRail = row.get("_rail")
	assert_not_null(rail, "рельса ресурса создана")
	if rail != null:
		assert_eq(rail.max_value, 3, "рельса обрезана по максимуму ресурса")
		assert_eq(rail.value, 1, "текущее значение на рельсе")
	var min_width := (row as Control).get_combined_minimum_size().x
	assert_true(min_width <= 640.0,
			"длинное название и рельса умещаются в строку ресурса")
	tree.root.remove_child(host)
	host.free()
	return true


func test_health_blocks_fit_one_row_for_multiclass() -> bool:
	var saved_character := App.character
	App.character = CharacterState.new()
	App.character.classes = {"wizard": 1, "cleric": 1, "fighter": 1}
	Rules.sync_character(App.character)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page)
	var flow: HFlowContainer = page.get("_health_flow")
	assert_not_null(flow, "контейнер здоровья создан")
	if flow != null:
		var total := 0.0
		var count := 0
		for child in flow.get_children():
			total += (child as Control).get_combined_minimum_size().x
			count += 1
			if child is PanelContainer:
				var style: StyleBox = (child as PanelContainer).get_theme_stylebox("panel")
				if style is StyleBoxFlat:
					assert_eq((style as StyleBoxFlat).border_width_left, 1,
							"рамка тонкая, 1 px")
		total += float(flow.get_theme_constant("h_separation") * maxi(0, count - 1))
		assert_true(total <= 680.0,
				"HP, временные хиты и кости мультикласса помещаются в ряд")
		assert_eq(flow.get_theme_constant("h_separation"), 4, "зазор между блоками уменьшен")
	tree.root.remove_child(page)
	page.free()

	## Четыре типа костей (к6, к8, к10, к12) тоже должны влезть в один ряд.
	App.character.classes["barbarian"] = 1
	Rules.sync_character(App.character)
	var page4: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page4)
	var flow4: HFlowContainer = page4.get("_health_flow")
	if flow4 != null:
		var total4 := 0.0
		var count4 := 0
		for child in flow4.get_children():
			total4 += (child as Control).get_combined_minimum_size().x
			count4 += 1
		total4 += float(flow4.get_theme_constant("h_separation") * maxi(0, count4 - 1))
		assert_true(total4 <= 688.0, "четыре типа костей помещаются в ряд")
	tree.root.remove_child(page4)
	page4.free()
	App.character = saved_character
	return true


func test_death_saves_are_horizontal() -> bool:
	var saved_character := App.character
	App.character = CharacterState.new()
	App.character.classes = {"fighter": 3}
	App.character.death_success = 2
	App.character.death_fail = 1
	Rules.sync_character(App.character)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page)
	var success: HorizontalRail = page.get("_death_success_bar")
	var fail: HorizontalRail = page.get("_death_fail_bar")
	assert_not_null(success, "успех спасбросков — горизонтальная шкала")
	assert_not_null(fail, "провал спасбросков — горизонтальная шкала")
	if success != null and fail != null:
		assert_eq(success.max_value, 3, "успех 0–3")
		assert_eq(fail.max_value, 3, "провал 0–3")
		assert_eq(success.value, 2, "текущий успех")
		assert_eq(fail.value, 1, "текущий провал")
		assert_true(success.get_parent().get_parent() == fail.get_parent().get_parent(),
				"успех и провал стоят в одной колонке")
	tree.root.remove_child(page)
	page.free()
	App.character = saved_character
	return true


func test_horizontal_rails_share_vertical_division_rule() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var rail := HorizontalRail.new()
	tree.root.add_child(rail)
	rail.set_thickness(28)
	rail.setup(3, 0)
	var step := TrackerRail.pocket_step(28.0)
	assert_true(is_equal_approx(rail.division_step(), step),
			"шаг деления = толщина × 1.4, как у вертикальных")
	assert_true(is_equal_approx(rail.rail_length(),
			4.0 * step + 2.0 * TrackerRail.ball_radius(28.0)),
			"длина 0–3 = (3+1) × шаг + поля под шарик")
	assert_true(is_equal_approx(rail.custom_minimum_size.x, rail.rail_length()),
			"минимальная ширина равна длине шкалы")

	rail.set_thickness(12)
	var thin_step := TrackerRail.pocket_step(12.0)
	assert_true(is_equal_approx(rail.division_step(), thin_step),
			"смена толщины меняет шаг")
	assert_true(is_equal_approx(rail.custom_minimum_size.x,
			4.0 * thin_step + 2.0 * TrackerRail.ball_radius(12.0)),
			"длина пересчитана по новой толщине")
	tree.root.remove_child(rail)
	rail.free()
	return true


func test_stats_bars_fill_one_row() -> bool:
	var saved_character := App.character
	App.character = CharacterState.new()
	App.character.classes = {"fighter": 3}
	Rules.sync_character(App.character)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page)
	var flow: HFlowContainer = page.get("_stats_flow")
	assert_not_null(flow, "блок статуса создан")
	if flow != null:
		assert_eq(flow.get_child_count(), 2, "истощение и общая колонка спасбросков")
		var success: HorizontalRail = page.get("_death_success_bar")
		var fail: HorizontalRail = page.get("_death_fail_bar")
		assert_not_null(success, "шкала успеха создана")
		assert_not_null(fail, "шкала провала создана")
		if success != null and fail != null:
			var shared: Node = success.get_parent().get_parent()
			assert_eq(shared, fail.get_parent().get_parent(),
					"провал стоит ровно под успехом")
			assert_true(shared is VBoxContainer,
					"успех и провал сложены вертикальной колонкой")
		var total := 0.0
		for child in flow.get_children():
			total += (child as Control).get_combined_minimum_size().x
		total += float(flow.get_theme_constant("h_separation") * 1)
		assert_true(total <= 688.0, "шкалы помещаются в один ряд при дефолтной толщине")
	tree.root.remove_child(page)
	page.free()
	App.character = saved_character
	return true


func test_nine_spell_levels_fit_one_row() -> bool:
	var saved_character := App.character
	App.character = CharacterState.new()
	App.character.classes = {"wizard": 17}
	Rules.sync_character(App.character)
	var levels := 0
	for value in Rules.spell_slots(App.character.classes):
		if int(value) > 0:
			levels += 1
	assert_eq(levels, 9, "у волшебника 17-го девять уровней ячеек")
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page)
	var grid: HFlowContainer = page.get("_slots_grid")
	assert_not_null(grid, "сетка ячеек создана")
	if grid != null:
		assert_eq(grid.get_child_count(), 9, "девять колонок ячеек")
		var total := 0.0
		for child in grid.get_children():
			total += (child as Control).get_combined_minimum_size().x
			var first: Node = child.get_child(0)
			assert_true(first is Label, "подпись уровня — над рельсой")
		total += float(grid.get_theme_constant("h_separation") * 8)
		assert_true(total <= 688.0, "девять уровней ячеек помещаются в один ряд")
		assert_eq(grid.get_theme_constant("h_separation"), 4, "зазор между ячейками из настроек")
		assert_eq(grid.alignment, FlowContainer.ALIGNMENT_BEGIN,
				"рельсы ячеек идут слева направо, без центрирования")
	var slots_panel: PanelContainer = page.get("_slots_panel")
	var concentration: HorizontalRail = page.get("_concentration_bar")
	assert_not_null(concentration, "шкала концентрации создана")
	if slots_panel != null and concentration != null:
		assert_true(slots_panel.is_ancestor_of(concentration),
				"концентрация стоит в блоке ячеек")
	tree.root.remove_child(page)
	page.free()
	App.character = saved_character
	return true


func test_hit_die_above_ten_uses_tens_and_units() -> bool:
	var saved_character := App.character
	App.character = CharacterState.new()
	App.character.classes = {"wizard": 12}
	Rules.sync_character(App.character)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page)
	var groups: Dictionary = page.get("_hit_dice_rails")
	if groups.has("d6"):
		var rails: Array = groups["d6"]
		assert_eq(rails.size(), 2, "к6 с максимумом 12 — две рельсы")
		if rails.size() == 2:
			var tens: TrackerRail = rails[0]
			var units: TrackerRail = rails[1]
			assert_eq(tens.max_value, 1, "рельса десятков 0–1")
			assert_eq(units.max_value, 9, "рельса единиц 0–9")
			App.set_hit_die("d6", 0)
			tens.set_value(1, true)
			units.set_value(2, true)
			assert_eq(int(App.character.hit_dice["d6"]), 12, "десятки и единицы собраны")
			units.set_value(9, true)
			assert_eq(int(App.character.hit_dice["d6"]), 12, "значение клампится к максимуму")
	tree.root.remove_child(page)
	page.free()
	App.character = saved_character
	return true


func test_rail_values_inside_and_spacing_setting() -> bool:
	assert_true(is_equal_approx(TrackerRail.rail_width(28.0, true), 36.0),
			"цифры внутри рельсы: отдельной колонки справа нет")
	assert_true(TrackerRail.number_font_size(28.0) <= 18,
			"цифры помещаются в лунку")

	var app: Node = load("res://scripts/autoload/app.gd").new()
	app.character = CharacterState.new()
	app.inventory = InventoryState.new()
	assert_eq(app.rail_spacing, 4, "отступ между рельсами по умолчанию")
	app.set_rail_spacing(7)
	assert_eq(app.rail_spacing, 7, "отступ применяется")
	app.set_rail_spacing(99)
	assert_eq(app.rail_spacing, 48, "отступ клампится сверху")
	app.set_rail_spacing(-3)
	assert_eq(app.rail_spacing, 0, "отступ клампится снизу")

	var path := "user://test_v19_spacing.json"
	app.rail_spacing = 9
	assert_true(app.save_to(path), "настройка сохранена")
	var loaded: Node = load("res://scripts/autoload/app.gd").new()
	loaded.character = CharacterState.new()
	loaded.inventory = InventoryState.new()
	assert_true(loaded.load_game(path), "настройка прочитана")
	assert_eq(loaded.rail_spacing, 9, "отступ восстановлен из сейва")
	var directory := DirAccess.open("user://")
	if directory != null and directory.file_exists("test_v19_spacing.json"):
		directory.remove("test_v19_spacing.json")
	app.free()
	loaded.free()
	return true


func test_horizontal_rail_drag_moves_multiple_positions() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var rail := HorizontalRail.new()
	tree.root.add_child(rail)
	rail.setup(50, 0)
	rail.set_thickness(28)
	rail.size = rail.custom_minimum_size
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = Vector2(rail._pocket_x(0), 10)
	rail.call("_gui_input", touch)
	var drag := InputEventScreenDrag.new()
	drag.position = Vector2(rail._pocket_x(7), 10)
	drag.relative = Vector2.ZERO
	rail.call("_gui_input", drag)
	assert_eq(rail.value, 7, "один драг сдвигает на 7 делений")
	var release := InputEventScreenTouch.new()
	release.pressed = false
	rail.call("_gui_input", release)
	tree.root.remove_child(rail)
	rail.free()
	return true


func test_scroll_swipe_does_not_release_horizontal_rail() -> bool:
	var swipe := ScrollSwipe.new()
	var rail := HorizontalRail.new()
	rail.mouse_filter = Control.MOUSE_FILTER_STOP
	swipe.call("_relax_control", rail)
	assert_eq(rail.mouse_filter, Control.MOUSE_FILTER_STOP,
			"горизонтальная рельса сохраняет перехват drag")
	swipe.free()
	rail.free()
	return true


func test_rail_drag_is_not_processed_twice() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var rail := HorizontalRail.new()
	tree.root.add_child(rail)
	rail.setup(50, 0)
	rail.set_thickness(28)
	rail.size = rail.custom_minimum_size
	var press := InputEventScreenTouch.new()
	press.pressed = true
	press.position = rail.get_global_transform() * Vector2(rail._pocket_x(0), 10)
	rail.call("_input", press)
	var drag := InputEventScreenDrag.new()
	drag.position = rail.get_global_transform() * Vector2(rail._pocket_x(7), 10)
	drag.relative = Vector2.ZERO
	rail.call("_input", drag)
	assert_eq(rail.value, 7, "глобальный _input двигает на 7")
	var gui_drag := InputEventScreenDrag.new()
	gui_drag.position = Vector2(rail._pocket_x(1), 10)
	rail.call("_gui_input", gui_drag)
	assert_eq(rail.value, 7, "второй обработчик не перебивает значение")
	var release := InputEventScreenTouch.new()
	release.pressed = false
	rail.call("_input", release)
	tree.root.remove_child(rail)
	rail.free()
	return true


func test_emulated_mouse_does_not_cancel_touch_drag() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var rail := HorizontalRail.new()
	tree.root.add_child(rail)
	rail.setup(50, 0)
	rail.set_thickness(28)
	rail.size = rail.custom_minimum_size
	var press := InputEventScreenTouch.new()
	press.pressed = true
	press.position = rail.get_global_transform() * Vector2(rail._pocket_x(0), 10)
	rail.call("_input", press)
	var mouse_release := InputEventMouseButton.new()
	mouse_release.button_index = MOUSE_BUTTON_LEFT
	mouse_release.pressed = false
	rail.call("_input", mouse_release)
	var drag := InputEventScreenDrag.new()
	drag.position = rail.get_global_transform() * Vector2(rail._pocket_x(9), 10)
	rail.call("_input", drag)
	assert_eq(rail.value, 9, "mouse-release не обрывает touch-drag")
	var release := InputEventScreenTouch.new()
	release.pressed = false
	rail.call("_input", release)
	tree.root.remove_child(rail)
	rail.free()
	return true


func test_tap_places_caret_in_middle_of_line_edit() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var host := Control.new()
	host.size = Vector2(400, 100)
	tree.root.add_child(host)
	var edit := LineEdit.new()
	edit.text = "abcdefghijklmnopqrstuvwxyz"
	edit.size = Vector2(300, 64)
	host.add_child(edit)
	TouchFocus.place_caret(edit, Vector2(150, 30))
	assert_true(edit.caret_column > 0 and edit.caret_column < edit.text.length(),
			"каретка ставится в середину, а не в начало/конец")
	tree.root.remove_child(host)
	host.free()
	return true


func test_health_frames_have_consistent_padding() -> bool:
	var saved_character := App.character
	App.character = CharacterState.new()
	App.character.classes = {"fighter": 5, "wizard": 3, "cleric": 2}
	Rules.sync_character(App.character)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page)
	page.call("_fit_health_frames")
	var frames: Array = page.get("_health_frames")
	assert_eq(frames.size(), 3, "три рамки здоровья")
	for frame in frames:
		var content: Control = (frame as Control).get_child(0)
		var expected: float = ceilf(content.get_combined_minimum_size().x + 16.0)
		assert_true(is_equal_approx((frame as Control).custom_minimum_size.x, expected),
				"рамка = содержимое + постоянный запас 16 px")
	assert_true((frames[2] as Control).custom_minimum_size.x
			> (frames[0] as Control).custom_minimum_size.x,
			"рамка костей хитов шире, а не прижата к рельсам")
	tree.root.remove_child(page)
	page.free()
	App.character = saved_character
	return true


func test_rail_number_accepts_counter_row_style_api() -> bool:
	var number := RailNumber.new()
	number.setup(20, 5, 16, 1)
	number.set_thickness(20)
	number.set_vibration_strength(40)
	number.show_numbers = true
	number.label_step = 1
	number.set_value(17)
	assert_eq(number.value, 17, "значение цифровой рельсы")
	assert_eq(number.thickness, 20, "толщина применена")
	number.free()
	return true


func test_counter_row_switches_to_digit_rails_above_nine() -> bool:
	var row: Control = load("res://scenes/counter_row.tscn").instantiate()
	row.call("_build")
	row.call("setup", "ki", "Ки", 5, 20)
	row.call("_apply")
	assert_true(row.get("_rail") is RailNumber,
			"ресурс с максимумом 20 — цифровые рельсы")
	var digit_rail: Control = row.get("_rail")
	row.call("setup", "ki", "Ки", 7, 20)
	assert_true(row.get("_rail") == digit_rail,
			"обновление значения не пересобирает цифровую рельсу")
	row.call("setup", "ki", "Ки", 5, 5)
	row.call("_apply")
	assert_true(row.get("_rail") is HorizontalRail,
			"ресурс 0…5 — одна горизонтальная рельса")
	row.free()
	return true


func test_rail_number_does_not_rebuild_on_value_update() -> bool:
	var number := RailNumber.new()
	number.setup(20, 5, 12, 1)
	var first_rail: Control = number.get("_rails")[0]
	number.setup(20, 9, 12, 1)
	assert_true(number.get("_rails")[0] == first_rail,
			"обновление значения не удаляет рельсу")
	number.setup(30, 9, 12, 1)
	assert_true(number.get("_rails")[0] != first_rail,
			"смена максимума пересобирает цифры")
	number.free()
	return true
