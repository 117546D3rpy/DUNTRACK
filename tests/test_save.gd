extends "res://tests/test_case.gd"
## Автосохранение §10: модели переживают JSON туда-обратно, App пишет
## и читает файл целиком.

const TEMP_SAVE := "user://test_dungeon_tracker_save.json"


func test_character_roundtrip() -> bool:
	var hero := CharacterState.new()
	hero.char_name = "Иван"
	hero.classes = {"wizard": 3, "cleric": 1}
	hero.stats = {"str": 8, "dex": 14, "con": 12, "int": 16, "wis": 10, "cha": 9}
	hero.size = "small"
	hero.hp_max = 24
	hero.hp_cur = 11
	hero.temp_hp = 42
	hero.concentration = 1
	hero.exhaustion = 3
	hero.death_success = 2
	hero.death_fail = 1
	hero.class_subclasses = {"wizard": "wizard/evocation"}
	hero.known = {"wizard": ["fireball", "magic_missile"]}
	hero.prepared = {"wizard": ["fireball"]}
	hero.spellbook = {"wizard": ["fireball", "magic_missile"]}
	hero.level_seen = {"wizard": 3}
	hero.hit_dice = {"d6": 3, "d8": 1, "d10": 0, "d12": 0}
	hero.attunement_limit = 2
	hero.cast_stat = "int"
	hero.carry_override = 88.5
	hero.resources = [{"id": "u1", "name": "Проведение", "max": 2, "cur": 1,
			"recharge": "short"}]
	hero.slots_used = [1, 0, 0, 0, 0, 0, 0, 0, 0]
	hero.pact_used = 1

	var parsed: Variant = JSON.parse_string(JSON.stringify(hero.to_dict()))
	assert_true(parsed is Dictionary, "JSON персонажа читается")
	var restored := CharacterState.from_dict(parsed)
	assert_eq(restored.char_name, "Иван", "имя")
	assert_eq(restored.classes, {"wizard": 3, "cleric": 1}, "классы")
	assert_eq(restored.subclass_of("wizard"), "wizard/evocation", "подкласс")
	assert_eq(restored.spell_list("known", "wizard"),
			["fireball", "magic_missile"], "известные заклинания")
	assert_eq(restored.spell_list("prepared", "wizard"), ["fireball"],
			"подготовленные заклинания")
	assert_eq(restored.spell_list("spellbook", "wizard"),
			["fireball", "magic_missile"], "книга заклинаний")
	assert_eq(restored.level_seen_for("wizard"), 3, "подсказка уровня")
	assert_eq(restored.stats["int"], 16, "характеристики")
	assert_eq(restored.size, "small", "размер")
	assert_eq(restored.hp_max, 24, "максимум HP")
	assert_eq(restored.hp_cur, 11, "текущее HP")
	assert_eq(restored.temp_hp, 42, "временные хиты")
	assert_eq(restored.concentration, 1, "концентрация")
	assert_eq(restored.exhaustion, 3, "истощение")
	assert_eq(restored.death_success, 2, "успехи спасбросков")
	assert_eq(restored.death_fail, 1, "провалы спасбросков")
	assert_eq(int(restored.hit_dice["d6"]), 3, "кости хитов к6")
	assert_eq(int(restored.hit_dice["d8"]), 1, "кости хитов к8 (уровень жреца)")
	assert_eq(restored.attunement_limit, 2, "лимит настроек")
	assert_eq(restored.cast_stat, "int", "магическая характеристика")
	assert_eq(restored.carry_override, 88.5, "ручной вес")
	assert_eq(restored.resources.size(), 1, "ресурсы")
	assert_eq(int(restored.resources[0]["cur"]), 1, "текущее ресурса")
	assert_eq(str(restored.resources[0]["recharge"]), "short", "перезарядка ресурса")
	assert_eq(int(restored.slots_used[0]), 1, "потраченные ячейки")
	assert_eq(restored.pact_used, 1, "потраченная магия договора")
	return true


func test_defaults_when_empty() -> bool:
	var hero := CharacterState.from_dict({})
	assert_eq(hero.stats, {"str": 10, "dex": 10, "con": 10, "int": 10, "wis": 10, "cha": 10}, "статы 10")
	assert_eq(hero.classes, {}, "классов нет")
	assert_eq(hero.resources, [], "ресурсов нет")
	assert_eq(hero.attunement_limit, 3, "лимит настроек по умолчанию")
	assert_eq(hero.size, "medium", "размер по умолчанию")
	assert_eq(hero.temp_hp, 0, "временные хиты по умолчанию")
	assert_eq(hero.concentration, 0, "концентрация по умолчанию")
	assert_eq(hero.exhaustion, 0, "истощение по умолчанию")
	assert_eq(hero.death_success, 0, "успехи спасбросков по умолчанию")
	assert_eq(hero.death_fail, 0, "провалы спасбросков по умолчанию")
	assert_eq(hero.hit_dice, {"d6": 0, "d8": 0, "d10": 0, "d12": 0},
			"кости хитов без классов — нули")
	assert_eq(hero.class_subclasses, {}, "подклассов по умолчанию нет")
	assert_eq(hero.known, {}, "известных заклинаний нет")
	assert_eq(hero.prepared, {}, "подготовленных заклинаний нет")
	assert_eq(hero.spellbook, {}, "книги заклинаний нет")
	assert_eq(hero.level_seen, {}, "подсказок уровня нет")
	return true


func test_app_saves_and_loads_file() -> bool:
	var app_script: GDScript = load("res://scripts/autoload/app.gd")
	var app: Node = app_script.new()
	app.character = CharacterState.new()
	app.character.char_name = "Сохранённый"
	app.character.classes = {"wizard": 7}
	app.character.hp_max = 30
	app.character.hp_cur = 17
	app.character.temp_hp = 6
	app.character.concentration = 1
	app.character.exhaustion = 2
	app.character.death_success = 3
	app.character.death_fail = 1
	app.inventory = InventoryState.new()
	app.inventory.money["gp"] = 42
	app.ui_row_height = 88
	app.set_spell_book_filters(["PHB"])
	var sword := ItemInstance.from_db({
		"id": "longsword", "name": "Длинный меч", "category": "weapon",
		"weight_lb": 3.0, "price_cp": 1500, "description": "",
		"formula": "1к8 (рубящий)", "effects": {},
	})
	app.inventory.add_item(sword)

	_remove_save()
	assert_true(app.save_to(TEMP_SAVE), "файл записан")
	assert_true(FileAccess.file_exists(TEMP_SAVE), "файл существует")

	var raw_save: Variant = JSON.parse_string(FileAccess.get_file_as_string(TEMP_SAVE))
	assert_true(raw_save is Dictionary, "сейв читается как JSON")
	if raw_save is Dictionary:
		assert_eq(int(raw_save.get("version", 0)), 6, "версия сейва — 6")

	app.character = CharacterState.new()
	app.inventory = InventoryState.new()
	assert_true(app.load_game(TEMP_SAVE), "файл прочитан")
	assert_eq(app.character.char_name, "Сохранённый", "имя восстановлено")
	assert_eq(app.character.class_level("wizard"), 7, "классы восстановлены")
	assert_eq(app.character.hp_cur, 17, "HP восстановлено")
	assert_eq(app.character.temp_hp, 6, "временные хиты восстановлены")
	assert_eq(app.character.concentration, 1, "концентрация восстановлена")
	assert_eq(app.character.exhaustion, 2, "истощение восстановлено")
	assert_eq(app.character.death_success, 3, "успехи спасбросков восстановлены")
	assert_eq(app.character.death_fail, 1, "провалы спасбросков восстановлены")
	assert_eq(app.inventory.items.size(), 1, "предметы восстановлены")
	assert_eq(app.inventory.items[0].name, "Длинный меч", "предмет тот же")
	assert_eq(int(app.inventory.money["gp"]), 42, "деньги восстановлены")
	assert_eq(app.ui_row_height, 88, "высота строк списков восстановлена")
	assert_true(app.spell_book_filters.has("PHB"),
			"фильтр книг пережил перезапуск")

	assert_false(app.load_game("user://нет_такого_файла.json"), "отсутствие файла — не ошибка загрузки")
	_remove_save()
	app.free()
	return true


func test_v1_save_migrates_to_v5() -> bool:
	## Старый файл без полей v1.1/v1.2 загружается цепочкой v1→v5.
	var path := "user://test_v1_save.json"
	var payload := {
		"version": 1,
		"character": {
			"name": "Старый герой",
			"classes": {"wizard": 3},
			"stats": {"str": 10, "dex": 14, "con": 12, "int": 16, "wis": 10, "cha": 8},
			"size": "medium",
			"hp_max": 20,
			"hp_cur": 14,
			"attunement_limit": 3,
			"cast_stat": "int",
			"carry_override": null,
			"resources": [],
			"slots_used": [1, 0, 0, 0, 0, 0, 0, 0, 0],
			"pact_used": 0,
		},
		"inventory": {
			"money": {"pp": 0, "gp": 5, "ep": 0, "sp": 0, "cp": 0},
			"items": [],
		},
	}
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(payload))
	file.close()

	var app: Node = load("res://scripts/autoload/app.gd").new()
	app.character = CharacterState.new()
	app.inventory = InventoryState.new()
	assert_true(app.load_game(path), "сейв v1 загружается")
	assert_eq(app.character.char_name, "Старый герой", "данные v1 сохранены")
	assert_eq(app.character.hp_cur, 14, "HP из v1")
	assert_eq(app.character.temp_hp, 0, "temp_hp — дефолт")
	assert_eq(app.character.concentration, 0, "concentration — дефолт")
	assert_eq(app.character.exhaustion, 0, "exhaustion — дефолт")
	assert_eq(app.character.death_success, 0, "death_success — дефолт")
	assert_eq(app.character.death_fail, 0, "death_fail — дефолт")
	assert_eq(app.character.class_subclasses, {}, "подклассов — дефолт нет")
	assert_eq(int(app.character.hit_dice["d6"]), 3, "HD волшебника 3 = максимум")
	assert_eq(int(app.character.hit_dice["d8"]), 0, "других костей нет")
	var restoration: Dictionary = app.character.find_resource("cls:wizard:arcane_recovery")
	assert_eq(str(restoration.get("recharge", "")), "long",
			"перезарядка классового ресурса из classes.json")
	assert_eq(int(app.inventory.money["gp"]), 5, "деньги из v1")

	var directory := DirAccess.open("user://")
	if directory != null and directory.file_exists("test_v1_save.json"):
		directory.remove("test_v1_save.json")
	app.free()
	return true


func test_v2_save_migrates_to_v5() -> bool:
	var path := "user://test_v2_save.json"
	var payload := {
		"version": 2,
		"character": {
			"name": "Герой v2",
			"classes": {"wizard": 3, "cleric": 2},
			"stats": {"str": 10, "dex": 14, "con": 12, "int": 16, "wis": 10, "cha": 8},
			"size": "medium",
			"hp_max": 20,
			"hp_cur": 9,
			"temp_hp": 5,
			"concentration": 1,
			"exhaustion": 1,
			"death_success": 1,
			"death_fail": 0,
			"attunement_limit": 3,
			"cast_stat": "int",
			"carry_override": null,
			"resources": [{"id": "u1", "name": "Второе дыхание", "max": 1, "cur": 0}],
			"slots_used": [1, 0, 0, 0, 0, 0, 0, 0, 0],
			"pact_used": 0,
		},
		"inventory": {
			"money": {"pp": 0, "gp": 0, "ep": 0, "sp": 0, "cp": 0},
			"items": [],
		},
	}
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(payload))
	file.close()

	var app: Node = load("res://scripts/autoload/app.gd").new()
	app.character = CharacterState.new()
	app.inventory = InventoryState.new()
	assert_true(app.load_game(path), "сейв v2 загружается")
	assert_eq(app.character.temp_hp, 5, "temp_hp v2 сохранён")
	assert_eq(app.character.class_subclasses, {}, "подклассов — дефолт нет")
	assert_eq(int(app.character.hit_dice["d6"]), 3, "HD к6 по волшебнику")
	assert_eq(int(app.character.hit_dice["d8"]), 2, "HD к8 по жрецу")
	assert_eq(app.character.hit_dice["d10"], 0, "HD к10 нет")
	var user_resource: Dictionary = app.character.find_resource("u1")
	assert_eq(str(user_resource.get("recharge", "")), "short",
			"пользовательскому ресурсу перезарядка по имени")
	var wizard_default: Dictionary = app.character.find_resource("cls:wizard:arcane_recovery")
	assert_eq(str(wizard_default.get("recharge", "")), "long",
			"добавленному дефолту — своя перезарядка")

	var directory := DirAccess.open("user://")
	if directory != null and directory.file_exists("test_v2_save.json"):
		directory.remove("test_v2_save.json")
	app.free()
	return true


func test_save_now_on_close_notification() -> bool:
	## §10 (v1.2): закрытие окна пишет сейв немедленно, не дожидаясь дебаунса.
	var app: Node = load("res://scripts/autoload/app.gd").new()
	app.character = CharacterState.new()
	app.character.classes = {"wizard": 2}
	app.character.hit_dice = {"d6": 2, "d8": 0, "d10": 0, "d12": 0}
	app.inventory = InventoryState.new()
	app.save_path = TEMP_SAVE
	_remove_save()

	app._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	assert_true(FileAccess.file_exists(TEMP_SAVE), "сейв записан при закрытии окна")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TEMP_SAVE))
	if parsed is Dictionary:
		assert_eq(int(parsed.get("version", 0)), 6, "сейв при закрытии — v6")

	var directory := DirAccess.open("user://")
	if directory != null and directory.file_exists("test_dungeon_tracker_save.json"):
		directory.remove("test_dungeon_tracker_save.json")
	app.free()
	return true


func test_broken_save_keeps_defaults() -> bool:
	var path := "user://test_broken_save.json"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("{ это не json ")
	file.close()
	var app: Node = load("res://scripts/autoload/app.gd").new()
	app.character = CharacterState.new()
	app.inventory = InventoryState.new()
	assert_false(app.load_game(path), "повреждённый сейв не загружается")
	var directory := DirAccess.open("user://")
	if directory != null and directory.file_exists("test_broken_save.json"):
		directory.remove("test_broken_save.json")
	app.free()
	return true


func _remove_save() -> void:
	var directory := DirAccess.open("user://")
	if directory == null:
		return
	for file_name in ["test_dungeon_tracker_save.json", "test_dungeon_tracker_save.json.tmp"]:
		if directory.file_exists(file_name):
			directory.remove(file_name)
