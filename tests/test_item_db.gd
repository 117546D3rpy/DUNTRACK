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
