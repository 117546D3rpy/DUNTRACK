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


func test_equip_attunement_limit() -> bool:
	var inventory := InventoryState.new()
	var first := _ring("ring_a")
	var second := _ring("ring_b")
	inventory.add_item(first)
	inventory.add_item(second)

	var first_result := inventory.equip(first.id, 1)
	assert_true(bool(first_result["ok"]), "первое кольцо надето")
	var second_result := inventory.equip(second.id, 1)
	assert_false(bool(second_result["ok"]), "второе кольцо блокировано")
	assert_true(str(second_result["message"]).contains("Лимит"), "сообщение об отказе")
	assert_false(second.equipped, "предмет не экипирован")

	inventory.unequip(first.id)
	var retry := inventory.equip(second.id, 1)
	assert_true(bool(retry["ok"]), "после снятия настройка возможна")
	assert_eq(inventory.attunement_count(), 1, "счётчик настроек")

	var plain := ItemInstance.from_db(_db_item({"attunement": false}))
	inventory.add_item(plain)
	assert_true(bool(inventory.equip(plain.id, 0)["ok"]), "предмет без настройки не занимает лимит")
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
