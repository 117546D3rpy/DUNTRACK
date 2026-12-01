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


func test_exhaustion_bar_is_horizontal_next_to_rest() -> bool:
	var saved_character := App.character
	App.character = CharacterState.new()
	App.character.classes = {"fighter": 3}
	Rules.sync_character(App.character)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page)
	var bar: ExhaustionBar = page.get("_exhaustion_bar")
	assert_not_null(bar, "горизонтальная шкала истощения создана")
	assert_is_null(page.get("_exhaustion_rail"), "вертикальной рельсы истощения нет")
	if bar != null:
		assert_eq(ExhaustionBar.MAX_VALUE, 5, "истощение 0–5")
		var row: Node = bar.get_parent().get_parent()
		assert_true(row.get_children().has(page.get("_rest_short")),
				"шкала в одном ряду с коротким отдыхом")
		assert_true(row.get_children().has(page.get("_rest_long")),
				"шкала в одном ряду с долгим отдыхом")
	tree.root.remove_child(page)
	page.free()
	App.character = saved_character
	return true
