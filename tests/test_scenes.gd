extends "res://tests/test_case.gd"
## Сцены собираются и оболочка приложения запускается без ошибок.
## Касания headless не проверяются — только сборка дерева.

const SCENE_PATHS := [
	"res://scenes/counter_row.tscn",
	"res://scenes/tracker_rail.tscn",
	"res://scenes/item_card.tscn",
	"res://scenes/tracker_page.tscn",
	"res://scenes/spells_page.tscn",
	"res://scenes/inventory_page.tscn",
	"res://scenes/settings_page.tscn",
	"res://scenes/main.tscn",
]


func test_theme_font_has_cyrillic() -> bool:
	## §14: шрифт темы (PT Serif или SystemFont-запасной) обязан покрывать кириллицу.
	var tree := Engine.get_main_loop() as SceneTree
	var main: Node = load("res://scenes/main.tscn").instantiate()
	tree.root.add_child(main)
	var theme: Theme = main.theme
	assert_not_null(theme, "тема назначена корню main.tscn")
	if theme == null:
		tree.root.remove_child(main)
		main.free()
		return true
	var regular: Font = theme.default_font
	assert_not_null(regular, "у темы есть основной шрифт")
	if regular != null:
		for symbol in ["А", "я", "ё", "Ж", "Ъ"]:
			assert_true(regular.has_char(symbol.unicode_at(0)), "Regular содержит «%s»" % symbol)
	var bold: Font = theme.get_font("font", "HeaderLabel")
	assert_not_null(bold, "у заголовков есть жирный шрифт")
	if bold != null:
		for symbol in ["А", "я", "ё", "Ж", "Ъ"]:
			assert_true(bold.has_char(symbol.unicode_at(0)), "Bold содержит «%s»" % symbol)
	tree.root.remove_child(main)
	main.free()
	return true


func test_scene_files_load() -> bool:
	for path in SCENE_PATHS:
		var scene: PackedScene = load(path)
		assert_not_null(scene, path + " загружается")
		if scene != null:
			var node: Node = scene.instantiate()
			assert_not_null(node, path + " инстанцируется")
			node.free()
	return true


func test_ui_with_character_data() -> bool:
	App.character = CharacterState.new()
	App.inventory = InventoryState.new()
	App.character.char_name = "Тест"
	App.character.classes = {"wizard": 5, "warlock": 3}
	App.character.stats["int"] = 16
	App.character.hp_max = 30
	App.character.hp_cur = 21
	App.character.hit_dice = {"d6": 5, "d8": 0, "d10": 0, "d12": 0}
	Rules.sync_character(App.character)

	var item := ItemInstance.from_db({
		"id": "longsword", "name": "Длинный меч", "category": "weapon",
		"weight_lb": 3.0, "price_cp": 1500, "rarity": null,
		"attunement": false, "consumable": false, "charges_max": null,
		"description": "Оружие.", "formula": "1к8 (рубящий)",
		"effects": {"damage_dice": "1к8", "damage_type": "рубящий", "weapon_stat": "str"},
	})
	App.inventory.add_item(item)
	var equipped: Dictionary = App.inventory.equip(item.id)
	assert_true(bool(equipped["ok"]), "оружие экипировано")
	App.inventory.money["gp"] = 25

	var tree := Engine.get_main_loop() as SceneTree
	var main: Node = load("res://scenes/main.tscn").instantiate()
	tree.root.add_child(main)
	App.changed.emit()

	var inventory_page: Node = main.find_child("InventoryPage", true, false)
	var tracker_page: Node = main.find_child("TrackerPage", true, false)
	var settings_page: Node = main.find_child("SettingsPage", true, false)
	var spells_page: Node = main.find_child("SpellsPage", true, false)
	assert_not_null(inventory_page, "страница инвентаря")
	assert_not_null(tracker_page, "страница трекера")
	assert_not_null(settings_page, "страница настроек")
	assert_not_null(spells_page, "страница заклинаний")

	if inventory_page != null:
		# Добавление из словаря
		var search_edit: LineEdit = inventory_page.get("_search_edit")
		search_edit.text = "Кинжал"
		inventory_page.call("_on_add_pressed")
		assert_eq(App.inventory.items.size(), 2, "предмет добавлен из словаря")
		search_edit.text = ""
		App.inventory.add_money("gp", 5)

		# Карточка и экипировка второго предмета
		var dagger: ItemInstance = null
		for entry in App.inventory.items:
			if entry.name == "Кинжал":
				dagger = entry
		assert_not_null(dagger, "кинжал найден в инвентаре")
		if dagger != null:
			inventory_page.call("_open_card", dagger)
			var card: Node = null
			for child in inventory_page.get_children():
				if str(child.name).begins_with("ItemCard"):
					card = child
			assert_not_null(card, "карточка предмета открыта")
			if card != null:
				card.call("_toggle_equip")
				assert_true(dagger.equipped, "экипировка из карточки")
				card.call("open_edit", dagger)
				card.call("open_new", "Свой предмет")

		# Деньги
		assert_eq(int(App.inventory.money["gp"]), 30, "деньги пополнены касанием")
		inventory_page.call("_open_money")

	if settings_page != null:
		settings_page.call("_bump_class", "wizard", 1)
		assert_eq(App.character.class_level("wizard"), 6, "уровень класса поднят")
		settings_page.call("_bump_stat", "int", 2)
		assert_eq(App.character.stat("int"), 18, "характеристика поднята")
		var auto_capacity := Rules.carry_capacity(App.character)
		assert_true(auto_capacity > 0.0, "вместимость считается")

	if tracker_page != null:
		# HP собирается из рельс-разрядов и ограничен максимумом здоровья.
		tracker_page.call("_set_hp_digit", 3, 1)
		assert_eq(App.character.hp_cur, 30, "HP ограничен максимумом из настроек")
		tracker_page.call("_set_hp_digit", 2, 1)
		assert_eq(App.character.hp_cur, 20, "десятки HP с рельсы")
		tracker_page.call("_set_hp_digit", 1, 2)
		assert_eq(App.character.hp_cur, 21, "HP возвращено рельсой")

		var temp_tens_rail: TrackerRail = tracker_page.get("_temp_tens_rail")
		var temp_units_rail: TrackerRail = tracker_page.get("_temp_units_rail")
		assert_not_null(temp_tens_rail, "рельса десятков временных хитов создана")
		assert_not_null(temp_units_rail, "рельса единиц временных хитов создана")
		if temp_tens_rail != null and temp_units_rail != null:
			temp_tens_rail.set_value(4, true)
			assert_eq(App.character.temp_hp, 40, "десятки временных хитов")
			temp_units_rail.set_value(4, true)
			assert_eq(App.character.temp_hp, 44, "единицы временных хитов")
			temp_tens_rail.set_value(0, true)
			temp_units_rail.set_value(0, true)
			assert_eq(App.character.temp_hp, 0, "временные хиты обнулены")

		var hit_dice_rails: Dictionary = tracker_page.get("_hit_dice_rails")
		assert_true(hit_dice_rails.has("d6"), "рельса костей хитов к6 есть")
		if hit_dice_rails.has("d6"):
			var hit_rail: TrackerRail = (hit_dice_rails["d6"] as Array)[0]
			hit_rail.set_value(2, true)
			assert_eq(int(App.character.hit_dice["d6"]), 2, "остаток костей с рельсы")

		var rest_short: Button = tracker_page.get("_rest_short")
		var rest_long: Button = tracker_page.get("_rest_long")
		assert_not_null(rest_short, "кнопка короткого отдыха")
		assert_not_null(rest_long, "кнопка долгого отдыха")
		if rest_short != null and rest_long != null:
			assert_true(rest_short.icon != null and rest_long.icon != null,
					"иконки отдыха нарисованы кодом")

		var concentration_rail: HorizontalRail = tracker_page.get("_concentration_bar")
		assert_not_null(concentration_rail, "шкала концентрации создана")
		if concentration_rail != null:
			concentration_rail.set_value(1, true)
			assert_eq(App.character.concentration, 1, "концентрация со шкалы")

		var maximum: int = int(Rules.spell_slots(App.character.classes)[0])
		assert_true(maximum > 0, "у волшебника есть ячейки 1-го круга")
		var slot_rails: Dictionary = tracker_page.get("_slot_rails")
		assert_true(slot_rails.has(0), "колонка ячеек 1-го круга есть")
		if maximum > 0:
			tracker_page.call("_on_slot_changed", 0, 0, maximum)
			assert_eq(App.character.slot_remaining(0, maximum), 0, "ячейки потрачены рельсой")
			tracker_page.call("_on_slot_changed", maximum, 0, maximum)
			assert_eq(App.character.slot_remaining(0, maximum), maximum, "ячейки восстановлены")
		var pact_count: int = int(Rules.pact_magic(App.character.class_level("warlock"))["count"])
		if pact_count > 0:
			tracker_page.call("_on_pact_changed", 0, pact_count)
			assert_eq(App.character.pact_remaining(pact_count), 0, "магия договора потрачена")
			tracker_page.call("_on_pact_changed", pact_count, pact_count)
			assert_eq(App.character.pact_remaining(pact_count), pact_count, "магия договора восстановлена")

	tree.root.remove_child(main)
	main.free()
	return true


func test_main_scene_enters_tree() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	assert_not_null(tree, "есть SceneTree")
	if tree == null:
		return true
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main: Node = scene.instantiate()
	tree.root.add_child(main)
	assert_eq(main.get_child_count() > 0, true, "страницы добавлены в оболочку")
	tree.root.remove_child(main)
	main.free()
	return true
