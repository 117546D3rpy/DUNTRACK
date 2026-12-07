extends "res://tests/test_case.gd"
## Словарь предметов: загрузка, нормализация, поиск и валидация состава §9.


func test_dictionary_loads_and_validates() -> bool:
	var db := ItemDB.new()
	assert_true(db.load_file(), "словарь загрузился: " + db.load_error)
	assert_true(db.count() >= 250, "всего предметов: %d" % db.count())
	var issues := db.validate()
	assert_eq(issues, [], "валидация без замечаний: " + str(issues))
	assert_true(db.count_category("magic") >= 150, "магических ≥ 150")
	var normal := db.count() - db.count_category("magic")
	assert_true(normal >= 100, "обычных ≥ 100")
	return true


func test_normalize() -> bool:
	assert_eq(ItemDB.normalize("  Длинный   МЕЧ! "), "длинный меч", "регистр и пунктуация")
	assert_eq(ItemDB.normalize("Стёганый доспех"), "стеганый доспех", "ё → е")
	assert_eq(ItemDB.normalize("Клинок, +1"), "клинок 1", "пунктуация заменяется пробелом")
	assert_eq(ItemDB.normalize(""), "", "пустая строка")
	return true


func test_exact_match() -> bool:
	var db := ItemDB.new()
	db.load_file()
	var found := db.find_exact("длинный меч")
	assert_false(found.is_empty(), "точное совпадение без учёта регистра")
	assert_eq(str(found.get("name", "")), "Длинный меч", "имя из словаря")
	assert_eq(str(found.get("category", "")), "weapon", "категория оружия")
	assert_true(int(found.get("price_cp", 0)) > 0, "цена заполнена")
	assert_true(db.find_exact("Такого предмета нет").is_empty(), "нет ложных совпадений")
	assert_true(db.find_exact("").is_empty(), "пустой запрос")
	return true


func test_search_prefix_then_substring() -> bool:
	var db := ItemDB.new()
	db.load_file()
	var results := db.search("длин", 8)
	assert_true(results.size() > 0, "подсказки найдены")
	assert_true(results.size() <= 8, "лимит 8 соблюдён")
	for entry in results:
		assert_true(ItemDB.normalize(str(entry.get("name", ""))).contains("длин"), "каждая подсказка содержит запрос")

	var many := db.search("зелье", 8)
	assert_eq(many.size(), 8, "лимит подсказок")

	var prefix := db.search("кинжал", 8)
	assert_eq(str(prefix[0].get("name", "")), "Кинжал", "префиксное совпадение первым")
	return true


func test_search_synonym_below_name_match() -> bool:
	var path := "user://synonym_items.json"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify([
		{"name": "Рация связи", "name_eng": "Radio", "category": "gear"},
		{"name": "Камень послания", "name_eng": "Sending Stone", "category": "magic",
				"synonyms": ["рация", "переговорник"]},
	]))
	file.close()
	var db := ItemDB.new()
	assert_true(db.load_file(path), "тестовая база загрузилась: " + db.load_error)
	var results := db.search("рация", 8)
	assert_eq(results.size(), 2, "найдены и по имени, и по синониму")
	if results.size() == 2:
		assert_eq(str(results[0].get("name", "")), "Рация связи",
				"совпадение по имени выше синонимного")
		assert_eq(str(results[1].get("name", "")), "Камень послания",
				"синонимное совпадение ниже точного")
	assert_true(db.find_exact("рация").is_empty(), "точный поиск не берёт синоним")
	var directory := DirAccess.open("user://")
	if directory != null and directory.file_exists("synonym_items.json"):
		directory.remove("synonym_items.json")
	return true


func test_metatelnoe_and_druid_staff_types() -> bool:
	var db := ItemDB.new()
	db.load_file()
	var flask := db.find_exact("Алхимический огонь (фляга)")
	assert_eq(str(flask.get("item_type", "")), "метательное",
			"фляга — метательный предмет")
	var flask_path: Array = flask.get("type_path", [])
	assert_true(flask_path.has("снаряжение") and flask_path.has("метательное"),
			"метательное лежит внутри снаряжения")
	var staff := db.find_exact("Деревянный посох")
	assert_eq(str(staff.get("item_type", "")), "посох",
			"друидский посох остался посохом")
	var staff_path: Array = staff.get("type_path", [])
	assert_true(staff_path.has("посох"), "посох находится выбором «посох»")
	assert_true(staff_path.has("фокусировка друида"),
			"и остаётся в ветке друидов")
	var dagger := db.find_exact("Кинжал")
	assert_true((dagger.get("tags", []) as Array).has("Метательное"),
			"свойство оружия теперь называется «Метательное»")
	return true


func test_container_entries_have_contents() -> bool:
	var db := ItemDB.new()
	db.load_file()
	var bag := db.find_exact("Сумка хранения")
	assert_true(bool(bag.get("container", false)), "сумка — контейнер")
	assert_true(bool(bag.get("fixed_weight", false)), "сумка не тяжелеет")
	var kit := db.find_exact("Набор путешественника")
	assert_true(bool(kit.get("container", false)), "набор — контейнер")
	var kit_contents: Array = kit.get("contents", [])
	assert_eq(kit_contents.size(), 1, "в наборе остался только рюкзак")
	if kit_contents.size() == 1:
		var base_ref: Dictionary = kit_contents[0]
		var base := db.get_by_id(str(base_ref.get("id", "")))
		assert_true(bool(base.get("container", false)),
				"внутри набора — контейнер-упаковка")
		var nested: Array = base_ref.get("contents", [])
		assert_true(nested.size() >= 5, "остальное содержимое лежит в рюкзаке")
		for reference in nested:
			assert_false(db.get_by_id(str(reference.get("id", ""))).is_empty(),
					"вложенное содержимое есть в словаре")
	var tools := db.find_exact("Инструменты алхимика")
	var tool_contents: Array = tools.get("contents", [])
	assert_true(tool_contents.size() >= 5, "у инструментов есть компоненты")
	var backpack := db.find_exact("Рюкзак")
	assert_true(bool(backpack.get("container", false)), "рюкзак — контейнер")
	var flask := db.find_exact("Фляга")
	assert_false(bool(flask.get("container", false)),
			"фляга — сосуд для жидкости, не контейнер")
	var waterskin := db.find_exact("Бурдюк")
	assert_false(bool(waterskin.get("container", false)),
			"бурдюк — сосуд для жидкости, не контейнер")
	assert_false((waterskin.get("tags", []) as Array).has("Контейнеры"),
			"у бурдюка нет тега «Контейнеры»")
	var bottle := db.find_exact("Бутылка, стеклянная")
	assert_false(bool(bottle.get("container", false)),
			"бутылка — сосуд для жидкости")
	var dice := db.find_exact("Набор игровых костей")
	assert_false(bool(dice.get("container", false)),
			"игровой набор — не контейнер")
	assert_eq(dice.get("contents", []), [], "у игрового набора нет вложенности")
	assert_false((dice.get("tags", []) as Array).has("Контейнеры"),
			"тег «Контейнеры» у игрового набора убран")
	return true


func test_dictionary_entries_have_required_fields() -> bool:
	var db := ItemDB.new()
	db.load_file()
	var weapon := db.find_exact("Длинный меч")
	var effects: Dictionary = weapon.get("effects", {})
	assert_eq(str(effects.get("damage_dice", "")), "1к8", "кость урона длинного меча")
	assert_eq(str(effects.get("damage_type", "")), "рубящий", "тип урона")
	var armor := db.find_exact("Латный доспех")
	var armor_effects: Dictionary = armor.get("effects", {})
	assert_eq(int(armor_effects.get("ac_base", 0)), 18, "КД лат")
	assert_eq(int(armor_effects.get("dex_cap", -1)), 0, "латы не добавляют Ловкость")
	var ring := db.find_exact("Кольцо защиты")
	assert_true(bool(ring.get("attunement", false)), "кольцо требует настройку")
	assert_eq(int(ring.get("effects", {}).get("ac_bonus", 0)), 1, "бонус КД кольца")
	return true
