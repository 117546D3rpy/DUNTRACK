extends "res://tests/test_case.gd"
## Математика §8 ТЗ: модификаторы, мастерство, ячейки, КД, Сл, оружие,
## вместимость, ресурсы классов и синхронизация состояния.


func _item(category: String, effects: Dictionary = {}, equipped: bool = true) -> ItemInstance:
	var item := ItemInstance.new()
	item.category = category
	item.effects = ItemInstance.default_effects()
	for key in effects.keys():
		item.effects[key] = effects[key]
	item.equipped = equipped
	return item


func _hero() -> CharacterState:
	return CharacterState.new()


func _res_max(resources: Array, resource_id: String) -> int:
	for entry in resources:
		if str(entry["id"]) == resource_id:
			return int(entry["max"])
	return -1


func test_modifier_floor() -> bool:
	assert_eq(Rules.modifier(10), 0, "10 → 0")
	assert_eq(Rules.modifier(11), 0, "11 → 0")
	assert_eq(Rules.modifier(8), -1, "8 → -1")
	assert_eq(Rules.modifier(1), -5, "1 → -5")
	assert_eq(Rules.modifier(14), 2, "14 → 2")
	assert_eq(Rules.modifier(15), 2, "15 → 2")
	assert_eq(Rules.modifier(20), 5, "20 → 5")
	return true


func test_proficiency() -> bool:
	assert_eq(Rules.proficiency(1), 2, "уровень 1")
	assert_eq(Rules.proficiency(4), 2, "уровень 4")
	assert_eq(Rules.proficiency(5), 3, "уровень 5")
	assert_eq(Rules.proficiency(8), 3, "уровень 8")
	assert_eq(Rules.proficiency(9), 4, "уровень 9")
	assert_eq(Rules.proficiency(12), 4, "уровень 12")
	assert_eq(Rules.proficiency(13), 5, "уровень 13")
	assert_eq(Rules.proficiency(16), 5, "уровень 16")
	assert_eq(Rules.proficiency(17), 6, "уровень 17")
	assert_eq(Rules.proficiency(20), 6, "уровень 20")
	assert_eq(Rules.proficiency(0), 2, "нулевой уровень считается первым")
	return true


func test_caster_level() -> bool:
	assert_eq(Rules.caster_level({"wizard": 3, "cleric": 1}), 4, "полные складываются")
	assert_eq(Rules.caster_level({"paladin": 3, "ranger": 3}), 3, "половинные делятся на 2")
	assert_eq(Rules.caster_level({"warlock": 5}), 0, "колдун не входит")
	assert_eq(Rules.caster_level({"rogue": 4}), 0, "некастующий класс")
	return true


func test_spell_slot_anchors() -> bool:
	assert_eq(Rules.spell_slots_for_caster_level(1).slice(0, 2), [2, 0], "ур. 1 → [2]")
	assert_eq(Rules.spell_slots_for_caster_level(2).slice(0, 2), [3, 0], "ур. 2 → [3]")
	assert_eq(Rules.spell_slots_for_caster_level(3).slice(0, 3), [4, 2, 0], "ур. 3 → [4,2]")
	assert_eq(Rules.spell_slots_for_caster_level(5).slice(0, 4), [4, 3, 2, 0], "ур. 5 → [4,3,2]")
	assert_eq(Rules.spell_slots_for_caster_level(17)[8], 1, "с 17-го есть ровно одна ячейка 9-го")
	var level_20 := Rules.spell_slots_for_caster_level(20)
	assert_eq(level_20, [4, 3, 3, 3, 3, 2, 2, 1, 1], "ур. 20")
	assert_eq(Rules.spell_slots({"wizard": 5})[0], 4, "ячейки из классов")
	assert_eq(Rules.spell_slots({"rogue": 5}), [0, 0, 0, 0, 0, 0, 0, 0, 0], "нет кастеров")
	return true


func test_pact_magic() -> bool:
	assert_eq(Rules.pact_magic(0), {"level": 0, "count": 0}, "нет колдуна")
	assert_eq(Rules.pact_magic(1), {"level": 1, "count": 1}, "ур. 1")
	assert_eq(Rules.pact_magic(2), {"level": 1, "count": 2}, "ур. 2")
	assert_eq(Rules.pact_magic(9), {"level": 5, "count": 2}, "ур. 9")
	assert_eq(Rules.pact_magic(11), {"level": 5, "count": 3}, "ур. 11, максимум 5-го круга")
	assert_eq(Rules.pact_magic(17), {"level": 5, "count": 4}, "ур. 17")
	return true


func test_armor_class() -> bool:
	var hero := _hero()
	hero.stats["dex"] = 14
	assert_eq(Rules.armor_class(hero, []), 12, "без доспеха 10 + Лов")

	hero.stats["dex"] = 16
	var leather := _item("armor", {"ac_base": 11})
	assert_eq(Rules.armor_class(hero, [leather]), 14, "кожаный доспех 11 + Лов")

	var half_plate := _item("armor", {"ac_base": 15, "dex_cap": 2})
	assert_eq(Rules.armor_class(hero, [half_plate]), 17, "полулаты 15 + максимум 2")

	var plate := _item("armor", {"ac_base": 18, "dex_cap": 0})
	assert_eq(Rules.armor_class(hero, [plate]), 18, "латы игнорируют Ловкость")

	var shield := _item("shield")
	assert_eq(Rules.armor_class(hero, [shield]), 15, "щит +2")

	var ring := _item("magic", {"ac_bonus": 1})
	assert_eq(Rules.armor_class(hero, [ring]), 14, "кольцо +1 к КД")

	var unequipped_plate := _item("armor", {"ac_base": 18}, false)
	assert_eq(Rules.armor_class(hero, [unequipped_plate]), 13, "снятый доспех не учитывается")
	return true


func test_armor_class_unarmored_defense() -> bool:
	var barbarian := _hero()
	barbarian.stats["dex"] = 14
	barbarian.stats["con"] = 16
	barbarian.classes["barbarian"] = 1
	assert_eq(Rules.armor_class(barbarian, []), 15, "варвар 10 + Лов + Тел")

	var monk := _hero()
	monk.stats["dex"] = 14
	monk.stats["wis"] = 16
	monk.classes["monk"] = 1
	assert_eq(Rules.armor_class(monk, []), 15, "монах 10 + Лов + Муд")

	var armored_barbarian := _hero()
	armored_barbarian.stats["dex"] = 16
	armored_barbarian.stats["con"] = 16
	armored_barbarian.classes["barbarian"] = 1
	var leather := _item("armor", {"ac_base": 11})
	assert_eq(Rules.armor_class(armored_barbarian, [leather]), 14, "доспех имеет приоритет")
	return true


func test_spell_dc() -> bool:
	var wizard := _hero()
	wizard.classes["wizard"] = 5
	wizard.stats["int"] = 16
	assert_eq(Rules.magic_stat(wizard), "int", "авто-выбор: волшебник → Инт")
	assert_eq(Rules.spell_dc(wizard, []), 14, "8 + 3 мастерства + 3 Инт")

	var items: Array = [_item("magic", {"dc_bonus": 1})]
	assert_eq(Rules.spell_dc(wizard, items), 15, "бонус Сл предмета")

	var martial := _hero()
	martial.classes["fighter"] = 3
	assert_eq(Rules.magic_stat(martial), "", "нет кастера — нет Сл")
	assert_eq(Rules.spell_dc(martial, []), 0, "Сл не считается")

	wizard.cast_stat = "wis"
	assert_eq(Rules.magic_stat(wizard), "wis", "ручной выбор характеристики")
	return true


func test_weapon_attack_and_damage() -> bool:
	var hero := _hero()
	hero.classes["fighter"] = 5
	hero.stats["str"] = 16
	hero.stats["dex"] = 14
	var longsword := _item("weapon", {"damage_dice": "1к8", "weapon_stat": "str"})
	assert_eq(Rules.weapon_attack(longsword, hero), 6, "3 мастерства + 3 Силы")
	assert_eq(Rules.weapon_damage_text(longsword, hero), "1к8+3", "урон 1к8+3")

	longsword.effects["attack_bonus"] = 1
	assert_eq(Rules.weapon_attack(longsword, hero), 7, "+1 к атаке")
	longsword.effects["damage_bonus"] = 2
	assert_eq(Rules.weapon_damage_text(longsword, hero), "1к8+5", "+2 к урону")

	var rapier := _item("weapon", {"damage_dice": "1к8", "weapon_stat": "finesse"})
	assert_eq(Rules.weapon_attack(rapier, hero), 6, "фехтовальное берёт лучшую из Сил/Лов")

	var bow := _item("weapon", {"damage_dice": "1к8", "weapon_stat": "dex"})
	assert_eq(Rules.weapon_attack(bow, hero), 5, "дальнобойное — Ловкость")

	var unarmed := _item("weapon", {"damage_dice": "", "weapon_stat": "str"})
	assert_eq(Rules.weapon_damage_text(unarmed, hero), "+3", "без кости — только число")
	return true


func test_carry_capacity() -> bool:
	var hero := _hero()
	hero.stats["str"] = 10
	assert_eq(Rules.carry_capacity(hero), 150.0, "Средний: 15 × 10")
	hero.size = "tiny"
	assert_eq(Rules.carry_capacity(hero), 75.0, "Крошечный ×0.5")
	hero.size = "large"
	assert_eq(Rules.carry_capacity(hero), 300.0, "Крупный ×2")
	hero.size = "gargantuan"
	assert_eq(Rules.carry_capacity(hero), 1200.0, "Громадный ×8")
	hero.carry_override = 42.5
	assert_eq(Rules.carry_capacity(hero), 42.5, "ручное переопределение")
	return true


func test_default_resources_per_class() -> bool:
	var stats := {"str": 10, "dex": 10, "con": 10, "int": 10, "wis": 10, "cha": 10}

	var barbarian := Rules.default_resources({"barbarian": 5}, stats)
	assert_eq(_res_max(barbarian, "cls:barbarian:rage"), 3, "ярость на 5-м")
	assert_eq(_res_max(Rules.default_resources({"barbarian": 17}, stats), "cls:barbarian:rage"), 6, "ярость на 17-м")

	var low_cleric := Rules.default_resources({"cleric": 1}, stats)
	assert_eq(_res_max(low_cleric, "cls:cleric:channel_divinity"), -1, "жрец 1-го без проведения")
	var cleric := Rules.default_resources({"cleric": 6}, stats)
	assert_eq(_res_max(cleric, "cls:cleric:channel_divinity"), 2, "жрец 6-го")

	var bard_plain := Rules.default_resources({"bard": 1}, stats)
	assert_eq(_res_max(bard_plain, "cls:bard:inspiration"), 1, "бард: мод. Харизмы, минимум 1")
	stats["cha"] = 16
	var bard_smart := Rules.default_resources({"bard": 1}, stats)
	assert_eq(_res_max(bard_smart, "cls:bard:inspiration"), 3, "бард: мод. Харизмы")

	assert_eq(_res_max(Rules.default_resources({"monk": 4}, stats), "cls:monk:ki"), 4, "ки = уровень")
	assert_eq(_res_max(Rules.default_resources({"sorcerer": 3}, stats), "cls:sorcerer:sorcery_points"), 3, "очки чародейства")

	var paladin := Rules.default_resources({"paladin": 3}, stats)
	assert_eq(_res_max(paladin, "cls:paladin:lay_on_hands"), 15, "наложение рук 5 × 3")
	assert_eq(_res_max(paladin, "cls:paladin:channel_divinity"), 1, "проведение с 3-го")

	var fighter := Rules.default_resources({"fighter": 1}, stats)
	assert_eq(_res_max(fighter, "cls:fighter:second_wind"), 1, "второе дыхание")
	assert_eq(_res_max(fighter, "cls:fighter:action_surge"), -1, "всплеск только со 2-го")
	assert_eq(_res_max(Rules.default_resources({"fighter": 17}, stats), "cls:fighter:action_surge"), 2, "всплеск 2 на 17-м")

	assert_eq(_res_max(Rules.default_resources({"druid": 1}, stats), "cls:druid:wild_shape"), -1, "оборотничество со 2-го")
	assert_eq(_res_max(Rules.default_resources({"druid": 2}, stats), "cls:druid:wild_shape"), 1, "дикая форма на 2-м — 1")
	assert_eq(_res_max(Rules.default_resources({"warlock": 5}, stats), "cls:warlock:any"), -1, "у колдуна нет ресурса")
	return true


func test_subclass_resources() -> bool:
	var stats := {"str": 10, "dex": 10, "con": 10, "int": 16, "wis": 16, "cha": 10}
	var divination := Rules.default_resources({"wizard": 5}, stats,
			{"wizard": "wizard/divination"})
	assert_eq(_res_max(divination, "cls:wizard:sub:a328_portent"), 2,
			"волшебник прорицания: две кости знамения")
	assert_eq(_res_max(divination, "cls:wizard:sub:a330_the_third_eye"), -1,
			"третий глаз появляется с 10 уровня")
	var high := Rules.default_resources({"wizard": 14}, stats,
			{"wizard": "wizard/divination"})
	assert_eq(_res_max(high, "cls:wizard:sub:a328_portent"), 3,
			"великое знамение добавляет третью кость")

	var grave := Rules.default_resources({"cleric": 6}, stats,
			{"cleric": "cleric/grave"})
	assert_eq(_res_max(grave, "cls:cleric:sub:a91_uses"), 3,
			"глаза могилы: модификатор Мудрости")

	var ancients := Rules.default_resources({"paladin": 6}, stats,
			{"paladin": "paladin/ancients"})
	assert_eq(_res_max(ancients, "cls:paladin:channel_divinity"), 1,
			"проведение энергии остаётся базовым ресурсом")
	var channel := 0
	for entry in ancients:
		if str(entry.get("name", "")).contains("канал") \
				or str(entry.get("name", "")).contains("Проведение"):
			channel += 1
	assert_eq(channel, 1, "трата проведения не добавлена вторым ресурсом")
	return true


func test_sync_character_adds_and_removes_default_resources() -> bool:
	var hero := _hero()
	hero.classes["cleric"] = 1
	Rules.sync_character(hero)
	assert_eq(hero.resources.size(), 0, "на 1-м уровне ресурса нет")

	hero.classes["cleric"] = 6
	Rules.sync_character(hero)
	assert_eq(_res_max(hero.resources, "cls:cleric:channel_divinity"), 2, "ресурс добавлен")

	var custom := hero.add_resource("Своё", 3)
	hero.classes["cleric"] = 0
	Rules.sync_character(hero)
	assert_eq(_res_max(hero.resources, "cls:cleric:channel_divinity"), -1, "дефолт удалён")
	assert_eq(_res_max(hero.resources, str(custom["id"])), 3, "пользовательский сохранён")
	return true


func test_sync_character_clamps_current_values() -> bool:
	var hero := _hero()
	hero.classes["barbarian"] = 12
	Rules.sync_character(hero)
	var rage := hero.find_resource("cls:barbarian:rage")
	assert_eq(int(rage["max"]), 5, "ярость на 12-м = 5")
	hero.set_resource_cur("cls:barbarian:rage", 5)

	hero.classes["barbarian"] = 1
	Rules.sync_character(hero)
	rage = hero.find_resource("cls:barbarian:rage")
	assert_eq(int(rage["max"]), 2, "ярость на 1-м = 2")
	assert_eq(int(rage["cur"]), 2, "текущее сжато до максимума")

	hero.classes["wizard"] = 3
	Rules.sync_character(hero)
	hero.slots_used[0] = 4
	hero.pact_used = 3
	hero.classes["wizard"] = 1
	hero.classes["warlock"] = 1
	Rules.sync_character(hero)
	assert_eq(int(hero.slots_used[0]), 2, "потраченные ячейки сжаты")
	assert_eq(hero.pact_used, 1, "потраченная магия договора сжата")
	return true


func test_character_basics() -> bool:
	var hero := _hero()
	assert_eq(hero.hp_max, 10, "стартовый максимум HP")
	assert_eq(hero.total_level(), 0, "классов нет")
	hero.set_class_level("wizard", 3)
	hero.set_class_level("cleric", 2)
	assert_eq(hero.total_level(), 5, "уровень — сумма классов")
	hero.set_class_level("wizard", 0)
	assert_eq(hero.class_level("wizard"), 0, "уровень 0 убирает класс")
	hero.hp_max = 15
	hero.hp_cur = 15
	hero.adjust_hp(-20)
	assert_eq(hero.hp_cur, 0, "HP не ниже нуля")
	hero.adjust_hp(100)
	assert_eq(hero.hp_cur, 15, "HP не выше максимума")
	return true
