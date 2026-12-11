extends "res://tests/test_case.gd"
## Инвентарь: добавление, вес, деньги, заряды, перестановка, удаление,
## копирование параметров и блокировка настроек.


func _db_item(overrides: Dictionary = {}) -> Dictionary:
	var base := {
		"id": "longsword",
		"name": "Длинный меч",
		"category": "weapon",
		"weight_lb": 3.0,
		"price_cp": 1500,
		"rarity": null,
		"attunement": false,
		"consumable": false,
		"charges_max": null,
		"description": "Оружие с универсальным хватом.",
		"formula": "1к8 (рубящий)",
		"effects": {
			"damage_dice": "1к8",
			"damage_type": "рубящий",
			"weapon_stat": "str",
			"attack_bonus": 0,
			"damage_bonus": 0,
			"ac_base": null,
			"dex_cap": null,
			"ac_bonus": 0,
			"dc_bonus": 0,
		},
	}
	for key in overrides.keys():
		base[key] = overrides[key]
	return base


func _ring(id_name: String) -> ItemInstance:
	var db := _db_item({
		"id": id_name,
		"name": "Кольцо защиты",
		"category": "magic",
		"attunement": true,
	})
	return ItemInstance.from_db(db)


func test_container_weight_rules() -> bool:
	var inventory := InventoryState.new()
	var box := ItemInstance.from_db(_db_item({
		"id": "chest", "name": "Сундук", "category": "gear",
		"weight_lb": 25.0, "container": true}))
	var rope := ItemInstance.from_db(_db_item({
		"id": "rope", "name": "Верёвка", "category": "gear",
		"weight_lb": 10.0}))
	box.contents.append(rope)
	inventory.add_item(box)
	assert_eq(box.inventory_weight(), 35.0, "обычный контейнер тяжелеет на содержимое")
	assert_eq(inventory.item_weight(), 35.0, "содержимое не считается дважды")

	var bag := ItemInstance.from_db(_db_item({
		"id": "bag", "name": "Сумка хранения", "category": "magic",
		"weight_lb": 15.0, "container": true, "fixed_weight": true}))
	var bag_rope := ItemInstance.from_db(_db_item({
		"id": "rope2", "name": "Верёвка", "category": "gear",
		"weight_lb": 10.0}))
	bag.contents.append(bag_rope)
	assert_eq(bag.inventory_weight(), 15.0, "сумка хранения всегда 15 фунтов")

	var kit := ItemInstance.from_db(_db_item({
		"id": "kit", "name": "Набор", "category": "gear",
		"weight_lb": 35.0, "container": true,
		"weight_includes_contents": true}))
	var kit_rope := ItemInstance.from_db(_db_item({
		"id": "rope3", "name": "Верёвка", "category": "gear",
		"weight_lb": 10.0}))
	## Описанное содержимое уже входит в вес набора.
	kit_rope.included_in_weight = true
	kit.contents.append(kit_rope)
	assert_eq(kit.inventory_weight(), 35.0, "вес набора уже включает содержимое")

	var copy := ItemInstance.from_dict(kit.to_dict())
	assert_eq(copy.contents.size(), 1, "содержимое сохраняется в сейв")
	assert_eq(copy.inventory_weight(), 35.0, "вес после загрузки тот же")
	return true


func test_dictionary_kit_contents_load_into_inventory() -> bool:
	var saved_inventory := App.inventory
	var saved_character := App.character
	App.inventory = InventoryState.new()
	App.character = CharacterState.new()
	var kit_db: Dictionary = App.item_db.find_exact("Набор путешественника")
	assert_false(kit_db.is_empty(), "набор найден в словаре")
	var item: ItemInstance = App.add_item_from_db(kit_db)
	assert_true(item.container, "набор — контейнер")
	assert_true(item.has_contents(), "у набора есть содержимое")
	assert_eq(item.contents.size(), 1, "в наборе только рюкзак")
	if item.contents.size() == 1:
		var backpack: ItemInstance = item.contents[0]
		assert_true(backpack.container, "рюкзак — контейнер")
		assert_true(backpack.has_contents(), "остальное лежит в рюкзаке")
	assert_eq(item.inventory_weight(), float(kit_db.get("weight_lb", 0.0)),
			"вес набора равен весу из словаря (содержимое уже включено)")
	var bag_db: Dictionary = App.item_db.find_exact("Сумка хранения")
	var bag: ItemInstance = App.add_item_from_db(bag_db)
	assert_true(bool(bag.fixed_weight), "сумка хранения не тяжелеет")
	App.inventory = saved_inventory
	App.character = saved_character
	return true


func test_add_from_dictionary_and_weight() -> bool:
	var inventory := InventoryState.new()
	var sword := ItemInstance.from_db(_db_item())
	inventory.add_item(sword)
	assert_eq(inventory.items.size(), 1, "предмет добавлен")
	assert_eq(sword.total_weight(), 3.0, "вес одного меча")
	sword.count = 2
	assert_eq(sword.total_weight(), 6.0, "количество умножает вес")
	assert_eq(inventory.item_weight(), 6.0, "вес инвентаря")
	sword.count = 0
	assert_eq(sword.total_weight(), 0.0, "нулевое количество не даёт отрицательный вес")
	sword.count = 2
	return true


func test_inventory_renders_container_contents_nested() -> bool:
	var saved_inventory := App.inventory
	var saved_character := App.character
	App.inventory = InventoryState.new()
	App.character = CharacterState.new()
	var kit_db: Dictionary = App.item_db.find_exact("Набор путешественника")
	App.add_item_from_db(kit_db)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/inventory_page.tscn").instantiate()
	tree.root.add_child(page)
	var list: VBoxContainer = page.get("_list_box")
	assert_eq(list.get_child_count(), 1, "один верхний блок контейнера")
	if list.get_child_count() == 1:
		var block: Control = list.get_child(0)
		assert_true(block is VBoxContainer, "контейнер — большой блок")
		var panels: Array = block.find_children("*", "PanelContainer", true, false)
		assert_true(panels.size() > 1, "внутри блока есть строки содержимого")
	tree.root.remove_child(page)
	page.free()
	App.inventory = saved_inventory
	App.character = saved_character
	return true


func test_move_items_into_and_out_of_container() -> bool:
	var inventory := InventoryState.new()
	var chest := ItemInstance.from_db(_db_item({
		"id": "chest", "name": "Сундук", "category": "gear",
		"weight_lb": 25.0, "container": true}))
	var rope := ItemInstance.from_db(_db_item({
		"id": "rope", "name": "Верёвка", "category": "gear",
		"weight_lb": 10.0}))
	inventory.add_item(chest)
	inventory.add_item(rope)
	assert_true(inventory.move_item_to_container(rope.id, chest.id),
			"верёвка переложена в сундук")
	assert_eq(inventory.items.size(), 1, "в списке остался только сундук")
	assert_eq(chest.contents.size(), 1, "содержимое внутри сундука")
	assert_eq(inventory.find_item(rope.id), rope, "вложенный предмет находится по id")
	assert_eq(chest.inventory_weight(), 35.0, "вес контейнера вырос сразу")
	assert_eq(inventory.item_weight(), 35.0, "общий вес без двойного счёта")
	assert_true(inventory.parent_of(rope.id) == chest, "родитель — сундук")
	assert_false(inventory.move_item_to_container(chest.id, chest.id),
			"контейнер нельзя положить в себя")
	assert_true(inventory.move_item_to_top(rope.id, 0), "верёвку достали обратно")
	assert_eq(inventory.items.size(), 2, "верёвка снова на верхнем уровне")
	assert_eq(chest.inventory_weight(), 25.0, "вес контейнера уменьшился")
	assert_eq(inventory.item_weight(), 35.0, "общий вес не изменился")

	var box := ItemInstance.from_db(_db_item({
		"id": "box", "name": "Ящик", "category": "gear",
		"weight_lb": 5.0, "container": true}))
	inventory.add_item(box)
	assert_true(inventory.move_item_to_container(chest.id, box.id),
			"сундук положили в ящик")
	assert_false(inventory.move_item_to_container(box.id, chest.id),
			"нельзя положить контейнер в собственное содержимое")
	return true


func test_empty_container_moves_contents_to_inventory() -> bool:
	var inventory := InventoryState.new()
	var chest := ItemInstance.from_db(_db_item({
		"id": "chest", "name": "Сундук", "category": "gear",
		"weight_lb": 25.0, "container": true}))
	var rope := ItemInstance.from_db(_db_item({
		"id": "rope", "name": "Верёвка", "category": "gear",
		"weight_lb": 10.0}))
	inventory.add_item(chest)
	inventory.add_item(rope)
	inventory.move_item_to_container(rope.id, chest.id)
	assert_eq(inventory.empty_container_into_items(chest.id), 1,
			"содержимое перенесено в инвентарь")
	assert_true(chest.contents.is_empty(), "контейнер опустошён")
	assert_eq(inventory.items.size(), 2, "верёвка снова в списке")
	assert_eq(chest.inventory_weight(), 25.0, "вес контейнера вернулся к базовому")
	assert_eq(inventory.item_weight(), 35.0, "общий вес не изменился")
	assert_eq(inventory.index_of(rope.id), 1, "верёвка стоит после контейнера")
	return true


func test_card_has_unload_button_for_container() -> bool:
	var item := ItemInstance.from_db(_db_item({
		"id": "chest", "name": "Сундук", "category": "gear",
		"weight_lb": 25.0, "container": true}))
	item.contents.append(ItemInstance.from_db(_db_item({
		"id": "rope", "name": "Верёвка", "category": "gear",
		"weight_lb": 10.0})))
	var tree := Engine.get_main_loop() as SceneTree
	var card: Control = load("res://scenes/item_card.tscn").instantiate()
	tree.root.add_child(card)
	card.call("open_view", item)
	var found: Button = null
	for node in card.find_children("*", "Button", true, false):
		if (node as Button).text == "Перенести в инвентарь":
			found = node as Button
			break
	assert_true(found != null, "у контейнера есть кнопка переноса")
	if found != null:
		assert_false(found.disabled, "кнопка активна при содержимом")
	tree.root.remove_child(card)
	card.free()
	return true


func test_container_collapses_and_expands_on_tap() -> bool:
	var saved_inventory := App.inventory
	var saved_character := App.character
	App.inventory = InventoryState.new()
	App.character = CharacterState.new()
	var kit_db: Dictionary = App.item_db.find_exact("Набор путешественника")
	var kit: ItemInstance = App.add_item_from_db(kit_db)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/inventory_page.tscn").instantiate()
	tree.root.add_child(page)
	var list: VBoxContainer = page.get("_list_box")
	assert_true(list.get_child(0) is VBoxContainer, "содержимое показано")
	page.call("_toggle_container", kit.id)
	assert_true(list.get_child(0) is PanelContainer,
			"быстрый тап скрыл содержимое")
	page.call("_toggle_container", kit.id)
	assert_true(list.get_child(0) is VBoxContainer,
			"повторный тап показал содержимое")
	tree.root.remove_child(page)
	page.free()
	App.inventory = saved_inventory
	App.character = saved_character
	return true


func test_row_height_follows_setting() -> bool:
	var saved_height := App.ui_row_height
	App.ui_row_height = 84
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/inventory_page.tscn").instantiate()
	tree.root.add_child(page)
	var plain := ItemInstance.from_db(_db_item({
		"id": "rope", "name": "Верёвка", "category": "gear",
		"weight_lb": 10.0}))
	var potion := ItemInstance.from_db(_db_item({
		"id": "potion", "name": "Зелье", "category": "gear",
		"weight_lb": 0.5, "consumable": true}))
	var wand := ItemInstance.from_db(_db_item({
		"id": "wand", "name": "Палочка", "category": "magic",
		"weight_lb": 1.0, "charges_max": 5}))
	wand.charges = {"cur": 5, "max": 5}
	var plain_row: Control = page.call("_make_row", plain)
	var potion_row: Control = page.call("_make_row", potion)
	var wand_row: Control = page.call("_make_row", wand)
	assert_eq(plain_row.custom_minimum_size.y, 84.0,
			"обычный предмет — высота из настроек")
	assert_eq(potion_row.custom_minimum_size.y, 84.0,
			"расходуемый предмет — та же высота")
	assert_eq(wand_row.custom_minimum_size.y, 84.0,
			"предмет с зарядами — та же высота")
	tree.root.remove_child(page)
	page.free()
	App.ui_row_height = saved_height
	return true


func test_nested_item_cannot_be_attuned() -> bool:
	var inventory := InventoryState.new()
	var chest := ItemInstance.from_db(_db_item({
		"id": "chest", "name": "Сундук", "category": "gear",
		"weight_lb": 25.0, "container": true}))
	var ring := _ring("ring")
	inventory.add_item(chest)
	inventory.add_item(ring)
	inventory.move_item_to_container(ring.id, chest.id)
	var result := inventory.attune(ring.id, 3)
	assert_false(bool(result.get("ok", true)),
			"вложенный предмет не настраивается")
	assert_true(str(result.get("message", "")).contains("контейнер"),
			"сообщение объясняет причину")
	return true


func test_summary_has_ac_shield_widget() -> bool:
	var saved_inventory := App.inventory
	var saved_character := App.character
	App.inventory = InventoryState.new()
	App.character = CharacterState.new()
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/inventory_page.tscn").instantiate()
	tree.root.add_child(page)
	var box: VBoxContainer = page.get("_summary_box")
	var shields: Array = box.find_children("*", "AcShield", true, false)
	assert_eq(shields.size(), 1, "в панели «Вывод» есть виджет щита")
	if shields.size() == 1:
		var shield: AcShield = shields[0]
		if box.get_child_count() > 0:
			var content := box.get_child(0)
			assert_true(content is HBoxContainer,
					"текст и щит стоят в одной строке")
			if content is HBoxContainer:
				assert_eq((content as HBoxContainer).get_child_count(), 2,
						"слева текст, справа щит")
				assert_true((content as HBoxContainer).get_child(1) is AcShield,
						"щит закреплён последним в строке")
		assert_eq(shield.armor_class, Rules.armor_class(App.character,
				App.inventory.items), "КД совпадает с расчётом")
		assert_eq(shield.attunement_limit, App.character.attunement_limit,
				"кружки настроек используют лимит персонажа")
	tree.root.remove_child(page)
	page.free()
	App.inventory = saved_inventory
	App.character = saved_character
	return true


func test_summary_separates_weapon_attack_and_damage() -> bool:
	var saved_inventory := App.inventory
	var saved_character := App.character
	App.inventory = InventoryState.new()
	App.character = CharacterState.new()
	var sword := ItemInstance.from_db(_db_item())
	sword.equipped = true
	App.inventory.add_item(sword)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/inventory_page.tscn").instantiate()
	tree.root.add_child(page)
	var box: VBoxContainer = page.get("_summary_box")
	var texts: Array = []
	var damage_label: Label = null
	var damage_text := Rules.weapon_damage_text(sword, App.character)
	for node in box.find_children("*", "Label", true, false):
		var label := node as Label
		texts.append(str(label.text))
		if label.text == damage_text:
			damage_label = label
	assert_true(texts.has("Попадание"), "плашка попадания оружия")
	assert_true(texts.has("Урон"), "отдельная плашка урона")
	assert_true(texts.has(Rules.signed_number(Rules.weapon_attack(sword,
			App.character))), "значение попадания вынесено")
	assert_true(texts.has(damage_text), "значение урона вынесено")
	assert_true(damage_label != null, "плашка урона найдена")
	if damage_label != null:
		assert_eq(damage_label.autowrap_mode, TextServer.AUTOWRAP_OFF,
				"формула урона не переносится по символам")
	tree.root.remove_child(page)
	page.free()
	App.inventory = saved_inventory
	App.character = saved_character
	return true


func test_attuned_state_survives_save_and_legacy_saves() -> bool:
	var raw := _db_item({"attunement": true, "equipped": true})
	## Старое сохранение не знало отдельного attuned.
	var legacy := ItemInstance.from_dict(raw)
	assert_true(legacy.attuned, "экипированный предмет из старого сейва настроен")
	raw["attuned"] = false
	var modern := ItemInstance.from_dict(raw)
	assert_false(modern.attuned, "явное значение настройки сохраняется")
	modern.attuned = true
	var copy := ItemInstance.from_dict(modern.to_dict())
	assert_true(copy.attuned, "настройка пишется в сейв")
	return true


func test_list_marks_show_equip_and_attunement() -> bool:
	var saved_inventory := App.inventory
	var saved_character := App.character
	App.inventory = InventoryState.new()
	App.character = CharacterState.new()
	var ring := _ring("ring_mark")
	ring.equipped = true
	ring.attuned = true
	App.inventory.add_item(ring)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/inventory_page.tscn").instantiate()
	tree.root.add_child(page)
	var modes: Array = []
	for node in page.find_children("*", "StatusMark", true, false):
		modes.append((node as StatusMark).mode)
	assert_true(modes.has("equipped"), "отметка экипировки")
	assert_true(modes.has("attuned"), "отдельная отметка настройки")
	assert_eq(modes.size(), 2, "две разные отметки")
	tree.root.remove_child(page)
	page.free()
	App.inventory = saved_inventory
	App.character = saved_character
	return true


func test_card_has_attune_button() -> bool:
	var item := _ring("ring_card")
	var tree := Engine.get_main_loop() as SceneTree
	var card: Control = load("res://scenes/item_card.tscn").instantiate()
	tree.root.add_child(card)
	card.call("open_view", item)
	var found := false
	for node in card.find_children("*", "Button", true, false):
		if (node as Button).text == "Настроиться":
			found = true
	assert_true(found, "кнопка настройки в карточке")
	item.attuned = true
	card.call("open_view", item)
	found = false
	for node in card.find_children("*", "Button", true, false):
		if (node as Button).text == "Снять настройку":
			found = true
	assert_true(found, "кнопка снятия настройки")
	tree.root.remove_child(card)
	card.free()
	return true


func test_weight_stays_last_with_status_marks() -> bool:
	var saved_inventory := App.inventory
	var saved_character := App.character
	App.inventory = InventoryState.new()
	App.character = CharacterState.new()
	var item := ItemInstance.from_db(_db_item({
		"id": "marked", "name": "Отмеченный меч", "weight_lb": 3.0,
		"attunement": true}))
	item.equipped = true
	item.attuned = true
	App.inventory.add_item(item)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/inventory_page.tscn").instantiate()
	tree.root.add_child(page)
	var list: VBoxContainer = page.get("_list_box")
	var panel: Control = list.get_child(0)
	var rows: Array = panel.find_children("*", "HBoxContainer", true, false)
	assert_true(rows.size() > 0, "строка предмета найдена")
	if rows.size() > 0:
		var row := rows[0] as HBoxContainer
		var last := row.get_child(row.get_child_count() - 1)
		assert_true(last is Label, "масса — последний элемент строки")
		if last is Label:
			assert_true((last as Label).text.contains("фнт"),
					"последним стоит значение массы")
		var marks_before := false
		var title_index := -1
		for index in row.get_child_count() - 1:
			if row.get_child(index) is StatusMark:
				marks_before = true
			if row.get_child(index) is Label \
					and (row.get_child(index) as Label).text == item.name:
				title_index = index
		assert_true(marks_before, "отметки стоят перед массой")
		assert_true(title_index >= 0, "название найдено в строке")
		if title_index >= 0:
			var name_label := row.get_child(title_index) as Label
			assert_true(name_label.get_combined_minimum_size().x > 40.0,
					"у названия настоящая ширина, а не 1 px")
		if title_index >= 0 and title_index + 1 < row.get_child_count():
			assert_true(row.get_child(title_index + 1) is StatusMark,
					"отметка идёт сразу после названия")
	tree.root.remove_child(page)
	page.free()
	App.inventory = saved_inventory
	App.character = saved_character
	return true


func test_liquid_vessel_is_not_container() -> bool:
	var flask_db: Dictionary = App.item_db.find_exact("Бурдюк")
	var flask := ItemInstance.from_db(flask_db)
	var rope := ItemInstance.from_db(_db_item({
		"id": "rope", "name": "Верёвка", "category": "gear",
		"weight_lb": 10.0}))
	## Имитация старого сохранения: сосуд был контейнером.
	flask.container = true
	flask.contents.append(rope)
	var spilled: Array = []
	App.call("_migrate_item", flask, spilled)
	assert_false(flask.container, "бурдюк перестал быть контейнером")
	assert_true(flask.contents.is_empty(), "содержимое вытряхнуто")
	assert_eq(spilled.size(), 1, "предмет перенесён в инвентарь")
	assert_false(flask.tags.has("Контейнеры"), "тег контейнера убран")
	## Даже если содержимое останется, вес сосуда не растёт.
	flask.contents.append(rope)
	assert_eq(flask.inventory_weight(), flask.total_weight(),
			"содержимое не влияет на вес не-контейнера")
	return true


func test_nested_container_keeps_weight() -> bool:
	var saved_inventory := App.inventory
	var saved_character := App.character
	App.inventory = InventoryState.new()
	App.character = CharacterState.new()
	var kit_db: Dictionary = App.item_db.find_exact("Набор путешественника")
	var kit: ItemInstance = App.add_item_from_db(kit_db)
	var before := kit.inventory_weight()
	assert_eq(before, float(kit_db.get("weight_lb", 0.0)),
			"набор весит как в словаре")
	var chest := ItemInstance.from_db(_db_item({
		"id": "nested_chest", "name": "Сундук", "category": "gear",
		"weight_lb": 25.0, "container": true}))
	App.inventory.add_item(chest)
	var backpack: ItemInstance = kit.contents[0]
	assert_true(App.inventory.move_item_to_container(chest.id, backpack.id),
			"сундук вложен в рюкзак набора")
	assert_eq(kit.inventory_weight(), before + 25.0,
			"вложенный контейнер не теряет вес")
	App.inventory = saved_inventory
	App.character = saved_character
	return true


func test_extra_item_keeps_weight_after_reload() -> bool:
	var saved_inventory := App.inventory
	var saved_character := App.character
	App.inventory = InventoryState.new()
	App.character = CharacterState.new()
	var kit_db: Dictionary = App.item_db.find_exact("Набор путешественника")
	var kit: ItemInstance = App.add_item_from_db(kit_db)
	var before := kit.inventory_weight()
	var chest := ItemInstance.from_db(_db_item({
		"id": "reload_chest", "name": "Сундук", "category": "gear",
		"weight_lb": 25.0, "container": true}))
	App.inventory.add_item(chest)
	App.inventory.move_item_to_container(chest.id, kit.id)
	assert_eq(kit.inventory_weight(), before + 25.0,
			"добавленный предмет увеличивает вес набора")
	## Загрузка сейва повторяет миграцию: чужая вещь не должна
	## считаться описанной в словаре и терять свой вес.
	var spilled: Array = []
	App.call("_migrate_item", kit, spilled)
	assert_eq(kit.inventory_weight(), before + 25.0,
			"после перезагрузки добавленный предмет по-прежнему весит")
	App.inventory = saved_inventory
	App.character = saved_character
	return true


func test_counted_item_hides_weight_in_row() -> bool:
	var saved_inventory := App.inventory
	var saved_character := App.character
	App.inventory = InventoryState.new()
	App.character = CharacterState.new()
	var potion := ItemInstance.from_db(_db_item({
		"id": "potion_row", "name": "Зелье", "category": "gear",
		"weight_lb": 0.5, "consumable": true}))
	App.inventory.add_item(potion)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/inventory_page.tscn").instantiate()
	tree.root.add_child(page)
	var list: VBoxContainer = page.get("_list_box")
	var panel: Control = list.get_child(0)
	var has_weight := false
	for node in panel.find_children("*", "Label", true, false):
		if (node as Label).text.contains("фнт"):
			has_weight = true
	assert_false(has_weight, "у расходника с счётчиком нет массы в строке")
	tree.root.remove_child(page)
	page.free()
	App.inventory = saved_inventory
	App.character = saved_character
	return true


func test_stacked_item_gets_counter_in_row() -> bool:
	var saved_inventory := App.inventory
	var saved_character := App.character
	App.inventory = InventoryState.new()
	App.character = CharacterState.new()
	var torch := ItemInstance.from_db(_db_item({
		"id": "torch_row", "name": "Факел", "category": "gear",
		"weight_lb": 1.0}))
	torch.count = 5
	App.inventory.add_item(torch)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/inventory_page.tscn").instantiate()
	tree.root.add_child(page)
	var list: VBoxContainer = page.get("_list_box")
	var panel: Control = list.get_child(0)
	var has_minus := false
	var has_plus := false
	var has_weight := false
	for node in panel.find_children("*", "Button", true, false):
		var button := node as Button
		if button.text == "−":
			has_minus = true
		elif button.text == "+":
			has_plus = true
	for node in panel.find_children("*", "Label", true, false):
		if (node as Label).text.contains("фнт"):
			has_weight = true
	assert_true(has_minus and has_plus, "у стопки есть кнопки количества")
	assert_false(has_weight, "вес стопки виден только в карточке")
	tree.root.remove_child(page)
	page.free()
	App.inventory = saved_inventory
	App.character = saved_character
	return true


func test_money_and_coin_weight() -> bool:
	var inventory := InventoryState.new()
	assert_eq(inventory.total_coins(), 0, "деньги по умолчанию нулевые")
	inventory.add_money("gp", 120)
	inventory.add_money("sp", 30)
	inventory.add_money("cp", 15)
	assert_eq(inventory.total_coins(), 165, "все монеты")
	assert_eq(inventory.money_weight(), 3.3, "монеты весят 165/50")
	inventory.add_money("gp", -500)
	assert_eq(int(inventory.money["gp"]), 0, "деньги не уходят в минус")
	assert_eq(inventory.total_weight(), inventory.money_weight() + inventory.item_weight(), "общий вес")
	return true


func test_charges() -> bool:
	var wand := ItemInstance.from_db(_db_item({
		"name": "Палочка волшебных стрел",
		"category": "magic",
		"consumable": true,
		"charges_max": 7,
	}))
	assert_true(wand.has_charges(), "заряды есть")
	assert_eq(wand.charges_text(), "7/7", "стартовые заряды")
	wand.adjust_charge(-2)
	assert_eq(wand.charges_text(), "5/7", "трата зарядов")
	wand.adjust_charge(-10)
	assert_eq(wand.charges_text(), "0/7", "не ниже нуля")
	wand.adjust_charge(20)
	assert_eq(wand.charges_text(), "7/7", "не выше максимума")

	var inventory := InventoryState.new()
	inventory.add_item(wand)
	inventory.adjust_charge(wand.id, -3)
	assert_eq(wand.charges_text(), "4/7", "заряды через инвентарь")
	return true


func test_equip_and_attunement_are_separate() -> bool:
	var inventory := InventoryState.new()
	var first := _ring("ring_a")
	var second := _ring("ring_b")
	inventory.add_item(first)
	inventory.add_item(second)

	assert_true(bool(inventory.equip(first.id)["ok"]), "первое кольцо надето")
	assert_true(bool(inventory.attune(first.id, 1)["ok"]), "первое настроено")
	assert_eq(inventory.attunement_count(), 1, "настройка заняла слот")

	assert_true(bool(inventory.equip(second.id)["ok"]),
			"второе кольцо можно надеть независимо от настройки")
	var second_result := inventory.attune(second.id, 1)
	assert_false(bool(second_result["ok"]), "второе кольцо не настроить")
	assert_true(str(second_result["message"]).contains("Лимит"), "сообщение об отказе")
	assert_false(second.attuned, "второе кольцо не настроено")

	inventory.unequip(first.id)
	assert_true(first.attuned, "снятие с экипировки не снимает настройку")
	inventory.unattune(first.id)
	assert_eq(inventory.attunement_count(), 0, "настройка снята")
	assert_true(bool(inventory.attune(second.id, 1)["ok"]),
			"освободившийся слот занимает второе кольцо")
	assert_eq(inventory.attunement_count(), 1, "счётчик настроек")

	var plain := ItemInstance.from_db(_db_item({"attunement": false}))
	inventory.add_item(plain)
	assert_true(bool(inventory.equip(plain.id)["ok"]), "обычный предмет надет")
	assert_false(bool(inventory.attune(plain.id, 1)["ok"]),
			"предмет без настройки не настраивается")
	return true


func test_move_and_remove() -> bool:
	var inventory := InventoryState.new()
	var a := ItemInstance.from_db(_db_item({"name": "А", "id": "a"}))
	var b := ItemInstance.from_db(_db_item({"name": "Б", "id": "b"}))
	var c := ItemInstance.from_db(_db_item({"name": "В", "id": "c"}))
	inventory.add_item(a)
	inventory.add_item(b)
	inventory.add_item(c)

	assert_true(inventory.move_item(a.id, 2), "перестановка вниз")
	assert_eq(inventory.items[2].name, "А", "порядок после перестановки")
	assert_eq(inventory.items[0].name, "Б", "первый сдвинулся")
	assert_false(inventory.move_item(a.id, 2), "тот же индекс — без изменений")

	assert_true(inventory.remove_item(b.id), "удаление")
	assert_eq(inventory.items.size(), 2, "осталось два")
	assert_false(inventory.remove_item("нет-такого"), "удаление несуществующего")
	return true


func test_custom_item_copies_parameters() -> bool:
	var custom := ItemInstance.new()
	custom.id = ItemInstance.new_id()
	custom.name = "Мой клинок"
	custom.category = "gear"
	assert_true(custom.description.is_empty(), "свой предмет без описания")
	custom.copy_params_from(_db_item({
		"attunement": true,
		"price_cp": 2500,
		"weight_lb": 4.0,
	}))
	assert_eq(custom.name, "Мой клинок", "имя не копируется")
	assert_true(custom.description.contains("универсальным"), "описание скопировано")
	assert_eq(custom.formula, "1к8 (рубящий)", "формула скопирована")
	assert_true(custom.attunement, "настройка скопирована")
	assert_eq(custom.weight_lb, 4.0, "вес скопирован")
	assert_eq(custom.price_cp, 2500, "цена предзаполнена")
	assert_eq(custom.category, "weapon", "категория скопирована")
	assert_eq(str(custom.effects["damage_dice"]), "1к8", "эффекты скопированы")
	return true


func test_inventory_roundtrip() -> bool:
	var inventory := InventoryState.new()
	inventory.money["gp"] = 120
	inventory.money["cp"] = 15
	var sword := ItemInstance.from_db(_db_item())
	sword.count = 2
	sword.equipped = true
	inventory.add_item(sword)
	var wand := ItemInstance.from_db(_db_item({
		"name": "Жезл",
		"category": "magic",
		"consumable": true,
		"charges_max": 5,
	}))
	wand.adjust_charge(-2)
	inventory.add_item(wand)

	var text := JSON.stringify(inventory.to_dict())
	var parsed: Variant = JSON.parse_string(text)
	assert_true(parsed is Dictionary, "JSON инвентаря читается")
	var restored := InventoryState.from_dict(parsed)
	assert_eq(restored.items.size(), 2, "оба предмета на месте")
	assert_eq(restored.items[0].name, "Длинный меч", "имя сохранено")
	assert_eq(restored.items[0].count, 2, "количество сохранено")
	assert_true(restored.items[0].equipped, "экипировка сохранена")
	assert_eq(restored.items[1].charges_text(), "3/5", "заряды сохранены")
	assert_eq(int(restored.money["gp"]), 120, "деньги сохранены")
	return true
