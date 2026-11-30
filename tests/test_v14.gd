extends "res://tests/test_case.gd"
## v1.4: расходники как счётчики количества. Упаковки «(20)» разбираются
## в штуки с пересчётом веса/цены, одноразовые предметы используют count,
## заряды остаются только у предметов с явным максимумом применений.


func test_pack_name_split() -> bool:
	var arrows := ItemInstance.split_pack("Стрелы (20)")
	assert_eq(str(arrows["name"]), "Стрелы", "упаковка убрана из названия")
	assert_eq(int(arrows["count"]), 20, "количество из скобок")

	var rations := ItemInstance.split_pack("Рационы (1 день)")
	assert_eq(str(rations["name"]), "Рационы (1 день)", "«1 день» — единица, не количество")
	assert_eq(int(rations["count"]), 1, "рацион остаётся одной штукой")

	var plain := ItemInstance.split_pack("Кинжал")
	assert_eq(str(plain["name"]), "Кинжал", "обычное название не меняется")
	assert_eq(int(plain["count"]), 1, "обычный предмет — 1 штука")

	var decimals := ItemInstance.split_pack("Снаряды (2.5)")
	assert_eq(str(decimals["name"]), "Снаряды (2.5)", "нецелое число не разбирается")
	assert_eq(int(decimals["count"]), 1, "нецелое — без количества")
	return true


func test_pack_per_unit_weight_and_price() -> bool:
	var item := ItemInstance.from_db({
		"name": "Стрелы (20)",
		"category": "ammo",
		"weight_lb": 1.0,
		"price_cp": 100,
		"consumable": false,
	})
	assert_eq(item.name, "Стрелы", "название без упаковки")
	assert_eq(item.count, 20, "20 стрел одной записью")
	assert_true(is_equal_approx(item.total_weight(), 1.0),
			"общий вес набора не меняется: 20 × 0.05")
	assert_true(is_equal_approx(float(item.price_cp), 5.0),
			"цена за стрелу = 100 / 20")
	return true


func test_consumable_uses_count_not_charges() -> bool:
	var potion := ItemInstance.from_db({
		"name": "Зелье лечения",
		"category": "gear",
		"weight_lb": 0.5,
		"consumable": true,
	})
	assert_false(potion.has_charges(), "у одноразового зелья нет зарядов")
	assert_true(potion.is_counted(), "зелье считается количеством")
	assert_eq(potion.count, 1, "по умолчанию одна штука")

	var arrows := ItemInstance.from_db({
		"name": "Стрелы (20)",
		"category": "ammo",
		"consumable": false,
	})
	assert_true(arrows.is_counted(), "боеприпасы считаются количеством")
	return true


func test_charges_only_with_explicit_maximum() -> bool:
	var wand := ItemInstance.from_db({
		"name": "Волшебная палочка огненных шаров",
		"category": "magic",
		"consumable": true,
		"charges_max": 7,
	})
	assert_true(wand.has_charges(), "у палочки есть заряды")
	assert_eq(wand.charges_text(), "7/7", "все заряды на месте")

	var hammer := ItemInstance.from_db({
		"name": "Молот грома",
		"category": "magic",
		"consumable": false,
		"charges_max": 5,
	})
	assert_true(hammer.has_charges(), "магический предмет без флага расходника тоже с зарядами")
	assert_eq(hammer.charges_text(), "5/5", "заряды магического предмета")
	return true


func test_legacy_consumable_charges_are_dropped() -> bool:
	var restored := ItemInstance.from_dict({
		"name": "Зелье лечения",
		"category": "gear",
		"consumable": true,
		"count": 2,
		"charges": {"cur": 1, "max": 1},
	})
	assert_false(restored.has_charges(), "искусственные заряды 1/1 удалены")
	assert_eq(restored.count, 2, "количество сохранено")

	var wand := ItemInstance.from_dict({
		"name": "Палочка",
		"category": "magic",
		"consumable": true,
		"charges": {"cur": 3, "max": 7},
	})
	assert_true(wand.has_charges(), "настоящие заряды не удаляются")
	return true


func test_count_zero_roundtrip() -> bool:
	var item := ItemInstance.from_dict({
		"name": "Стрелы",
		"category": "ammo",
		"weight_lb": 0.05,
		"count": 0,
	})
	assert_eq(item.count, 0, "ноль стрел допустим")
	assert_true(is_equal_approx(item.total_weight(), 0.0), "ноль не даёт вес")
	if item.charges != null:
		item.charges["cur"] = 0
	var restored := ItemInstance.from_dict(item.to_dict())
	assert_eq(restored.count, 0, "ноль сохраняется и читается")
	return true


func test_legacy_pack_item_is_split_on_load() -> bool:
	var restored := ItemInstance.from_dict({
		"name": "Стрелы (20)",
		"db_id": "strely_20",
		"category": "ammo",
		"weight_lb": 1.0,
		"price_cp": 100,
		"count": 1,
	})
	assert_eq(restored.name, "Стрелы", "старая запись разобрана при загрузке")
	assert_eq(restored.count, 20, "20 штук после миграции")
	assert_true(is_equal_approx(restored.total_weight(), 1.0), "вес набора сохранён")

	var custom := ItemInstance.from_dict({
		"name": "Стрелы (20)",
		"category": "ammo",
		"count": 1,
	})
	assert_eq(custom.name, "Стрелы (20)", "свой предмет без db_id не переименовывается")
	assert_eq(custom.count, 1, "количество своего предмета не меняется")
	return true


func test_dictionary_rations_are_counted() -> bool:
	var db := ItemDB.new()
	assert_true(db.load_file(), "словарь предметов загружен")
	var rations := db.find_exact("Рационы (1 день)")
	assert_true(bool(rations.get("consumable", false)), "рационы помечены расходником")
	var item := ItemInstance.from_db(rations)
	assert_true(item.is_counted(), "у рационов есть счётчик количества")
	assert_eq(item.name, "Рационы (1 день)", "название с «1 день» не режется")
	return true
