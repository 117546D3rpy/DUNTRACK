extends "res://tests/test_case.gd"
## v1.2: подклассы-кастеры, кости хитов, отдых и дефолты перезарядки.

const STATS := {"str": 10, "dex": 10, "con": 10, "int": 10, "wis": 10, "cha": 10}


func _res(resources: Array, resource_id: String) -> Dictionary:
	for entry in resources:
		if str(entry.get("id", "")) == resource_id:
			return entry
	return {}


func _res_cur(resources: Array, resource_id: String) -> int:
	var entry := _res(resources, resource_id)
	if entry.is_empty():
		return -1
	return int(entry.get("cur", 0))


func _res_recharge(resources: Array, resource_id: String) -> String:
	var entry := _res(resources, resource_id)
	if entry.is_empty():
		return ""
	return str(entry.get("recharge", ""))


func test_caster_level_third_casters() -> bool:
	assert_eq(Rules.caster_level({"fighter": 3}, {"eldritch_knight": 3}), 1,
			"EK 3 даёт +1")
	assert_eq(Rules.caster_level({"fighter": 2, "rogue": 1},
			{"eldritch_knight": 2, "arcane_trickster": 1}), 1,
			"EK 2 + AT 1 даёт +1")
	assert_eq(Rules.caster_level({"fighter": 2}, {"eldritch_knight": 2}), 0,
			"EK 2 не даёт уровня")
	assert_eq(Rules.caster_level({"wizard": 5, "fighter": 3}, {"eldritch_knight": 3}), 6,
			"EK прибавляется к полному кастеру")
	assert_eq(Rules.caster_level({"fighter": 2}, {"eldritch_knight": 5}), 1,
			"лишний уровень EK не ломает формулу")
	return true


func test_spell_slots_include_third_casters() -> bool:
	var with_ek := Rules.spell_slots({"fighter": 3}, {"eldritch_knight": 3})
	assert_eq(with_ek[0], 2, "EK 3 даёт ячейки 1-го круга")
	var without := Rules.spell_slots({"fighter": 3}, {})
	assert_eq(without, [0, 0, 0, 0, 0, 0, 0, 0, 0], "без подкласса ячеек нет")
	var champion := CharacterState.new()
	champion.classes["fighter"] = 3
	champion.set_third_caster("eldritch_knight", 3)
	assert_eq(Rules.spell_slots(champion.classes, champion.third_caster)[0], 2,
			"ячейки персонажа учитывают EK")
	champion.slots_used[0] = 1
	Rules.sync_character(champion)
	assert_eq(int(champion.slots_used[0]), 1, "синхронизация не сбрасывает ячейки EK")
	champion.set_class_level("fighter", 0)
	Rules.sync_character(champion)
	assert_eq(int(champion.slots_used[0]), 0, "без уровней воина ячейки сжаты")
	return true


func test_third_caster_clamped_to_class_level() -> bool:
	var champion := CharacterState.new()
	champion.set_class_level("fighter", 3)
	champion.set_third_caster("eldritch_knight", 5)
	assert_eq(champion.third_caster_level("eldritch_knight"), 3, "EK не выше воина")
	champion.set_third_caster("arcane_trickster", 2)
	assert_eq(champion.third_caster_level("arcane_trickster"), 0, "AT без плута — 0")
	champion.set_class_level("fighter", 1)
	Rules.sync_character(champion)
	assert_eq(champion.third_caster_level("eldritch_knight"), 1,
			"снижение воина клампит EK")
	assert_eq(champion.third_caster_level("arcane_trickster"), 0,
			"AT остаётся нулём")
	return true


func test_hit_dice_maximums() -> bool:
	var maxima := Rules.hit_dice_max({"barbarian": 3, "fighter": 2, "warlock": 2})
	assert_eq(int(maxima["d12"]), 3, "варвар — к12")
	assert_eq(int(maxima["d10"]), 2, "воин — к10")
	assert_eq(int(maxima["d8"]), 2, "колдун — к8")
	assert_eq(int(maxima["d6"]), 0, "к6 нет")
	assert_eq(Rules.hit_dice_total({"barbarian": 3, "fighter": 2, "warlock": 2}), 7,
			"сумма максимумов = уровень")

	var caster := Rules.hit_dice_max({"wizard": 5, "cleric": 2})
	assert_eq(int(caster["d6"]), 5, "волшебник — к6")
	assert_eq(int(caster["d8"]), 2, "жрец — к8")

	var mix := Rules.hit_dice_max({"bard": 1, "monk": 1, "rogue": 1, "druid": 1})
	assert_eq(int(mix["d8"]), 4, "бард/монах/плут/друид складываются в к8")
	return true


func test_hit_dice_remaining_clamped() -> bool:
	var champion := CharacterState.new()
	champion.classes["wizard"] = 3
	champion.hit_dice["d6"] = 5
	Rules.sync_character(champion)
	assert_eq(int(champion.hit_dice["d6"]), 3, "остаток сжат до максимума")

	var loaded := CharacterState.from_dict({"classes": {"wizard": 2},
			"hit_dice": {"d6": 9, "d8": 4}})
	assert_eq(int(loaded.hit_dice["d6"]), 2, "при загрузке остаток сжат")
	assert_eq(int(loaded.hit_dice["d8"]), 0, "чужая кость без класса — 0")

	var defaulted := CharacterState.from_dict({"classes": {"cleric": 4}})
	assert_eq(int(defaulted.hit_dice["d8"]), 4, "без поля HD = максимум по классам")
	return true


func test_resource_recharge_defaults() -> bool:
	var fighter := Rules.default_resources({"fighter": 2}, STATS)
	assert_eq(_res_recharge(fighter, "cls:fighter:second_wind"), "short",
			"второе дыхание — короткий")
	assert_eq(_res_recharge(fighter, "cls:fighter:action_surge"), "short",
			"всплеск действий — короткий")

	var wizard := Rules.default_resources({"wizard": 3}, STATS)
	assert_eq(_res_recharge(wizard, "cls:wizard:arcane_recovery"), "long",
			"восстановление — долгий")

	var barbarian := Rules.default_resources({"barbarian": 3}, STATS)
	assert_eq(_res_recharge(barbarian, "cls:barbarian:rage"), "long", "ярость — долгий")

	var cleric := Rules.default_resources({"cleric": 6}, STATS)
	assert_eq(_res_recharge(cleric, "cls:cleric:channel_divinity"), "short",
			"проведение — короткий")

	var druid := Rules.default_resources({"druid": 2}, STATS)
	assert_eq(_res_recharge(druid, "cls:druid:wild_shape"), "short", "оборотничество — короткий")

	assert_eq(Rules.resource_recharge_default("Второе дыхание"), "short",
			"миграция по имени — короткий")
	assert_eq(Rules.resource_recharge_default("Ярость"), "long", "миграция по имени — долгий")
	assert_eq(Rules.resource_recharge_default("Своё"), "long", "неизвестное — долгий")

	var champion := CharacterState.new()
	var custom := champion.add_resource("Своё", 2)
	assert_eq(str(custom["recharge"]), "long", "пользовательский ресурс — долгий")
	return true


func _rest_hero() -> CharacterState:
	var champion := CharacterState.new()
	champion.classes = {"wizard": 3, "cleric": 6, "warlock": 5}
	champion.hp_max = 30
	champion.hp_cur = 5
	champion.temp_hp = 7
	champion.concentration = 1
	champion.exhaustion = 2
	champion.death_success = 1
	champion.death_fail = 1
	champion.slots_used = [2, 0, 0, 0, 0, 0, 0, 0, 0]
	champion.pact_used = 2
	champion.resources = [
		{"id": "short", "name": "Проведение энергии", "max": 3, "cur": 0, "recharge": "short"},
		{"id": "long", "name": "Восстановление", "max": 1, "cur": 0, "recharge": "long"},
	]
	return champion


func test_short_rest() -> bool:
	var champion := _rest_hero()
	var result := Rules.apply_short_rest(champion)
	assert_eq(champion.hp_cur, 5, "короткий отдых не лечит HP")
	assert_eq(champion.temp_hp, 7, "временные хиты не трогаются")
	assert_eq(int(champion.slots_used[0]), 2, "ячейки не восстанавливаются")
	assert_eq(champion.pact_used, 0, "магия договора — максимум")
	assert_eq(int(result.get("pact_restored", 0)), 2, "итог: договор +2")
	assert_eq(_res_cur(champion.resources, "short"), 3, "короткий ресурс — максимум")
	assert_eq(_res_cur(champion.resources, "long"), 0, "долгий ресурс не тронут")
	assert_eq(int(champion.hit_dice["d6"]), 0, "кости хитов не трогаются")
	assert_eq(champion.concentration, 1, "концентрация не сбрасывается")
	assert_eq(champion.exhaustion, 2, "истощение не сбрасывается")
	var names: Array = result.get("resources", [])
	assert_eq(names.size(), 1, "в итоге один ресурс")
	if not names.is_empty():
		assert_eq(str(names[0]), "Проведение энергии", "имя ресурса в итоге")
	return true


func test_long_rest() -> bool:
	var champion := _rest_hero()
	# Кости потрачены частично, чтобы проверить восстановление floor(max/2).
	champion.hit_dice = {"d6": 0, "d8": 0, "d10": 0, "d12": 0}
	var result := Rules.apply_long_rest(champion)
	assert_eq(champion.hp_cur, 30, "HP — максимум")
	assert_eq(champion.temp_hp, 0, "временные хиты обнулены")
	assert_eq(champion.slots_used, [0, 0, 0, 0, 0, 0, 0, 0, 0], "все ячейки — максимум")
	assert_eq(champion.pact_used, 0, "магия договора — максимум")
	assert_eq(_res_cur(champion.resources, "short"), 3, "короткий ресурс восстановлен")
	assert_eq(_res_cur(champion.resources, "long"), 1, "долгий ресурс восстановлен")
	assert_eq(champion.concentration, 1, "концентрация отдыхом не сбрасывается")
	assert_eq(champion.exhaustion, 2, "истощение отдыхом не сбрасывается")
	assert_eq(champion.death_success, 1, "успехи спасбросков не сбрасываются")
	assert_eq(champion.death_fail, 1, "провалы спасбросков не сбрасываются")
	# d8 максимум 11 (жрец 6 + колдун 5), d6 — 3; всего 14, восстанавливается 7
	# крупными первыми — все 7 уходят в d8.
	assert_eq(int(champion.hit_dice["d8"]), 7, "сначала крупные: d8 получает 7")
	assert_eq(int(champion.hit_dice["d6"]), 0, "до d6 бюджет не дошёл")
	assert_eq(int(result.get("hp", 0)), 30, "итог: HP 30")
	return true


func test_long_rest_hit_dice_largest_first_and_minimum() -> bool:
	var champion := CharacterState.new()
	champion.classes = {"barbarian": 3, "fighter": 2, "warlock": 2}
	champion.hit_dice = {"d6": 0, "d8": 0, "d10": 0, "d12": 0}
	var result := Rules.apply_long_rest(champion)
	# Всего 7, восстанавливается 3: d12 (крупнейшая) получает все 3.
	assert_eq(int(champion.hit_dice["d12"]), 3, "крупная кость первой")
	assert_eq(int(champion.hit_dice["d10"]), 0, "d10 не тронута")
	var gained: Dictionary = result.get("hit_dice", {})
	assert_eq(int(gained.get("d12", 0)), 3, "итог по костям")
	assert_eq(int(gained.get("d10", 0)), 0, "в итоге нет d10")

	var single := CharacterState.new()
	single.classes = {"wizard": 1}
	single.hit_dice = {"d6": 0, "d8": 0, "d10": 0, "d12": 0}
	Rules.apply_long_rest(single)
	assert_eq(int(single.hit_dice["d6"]), 1, "минимум 1 кость даже при max 1")

	var spent_lower := CharacterState.new()
	spent_lower.classes = {"barbarian": 2, "wizard": 2}
	spent_lower.hit_dice = {"d6": 0, "d8": 0, "d10": 0, "d12": 2}
	Rules.apply_long_rest(spent_lower)
	assert_eq(int(spent_lower.hit_dice["d12"]), 2, "полные крупные кости не теряются")
	assert_eq(int(spent_lower.hit_dice["d6"]), 2, "бюджет 2 уходит в свободную d6")
	return true


func test_temp_hp_and_hit_dice_bounds() -> bool:
	var champion := CharacterState.new()
	champion.set_temp_hp(99)
	assert_eq(champion.temp_hp, 99, "temp_hp 0–99")
	champion.set_temp_hp(100)
	assert_eq(champion.temp_hp, 99, "верхний кламп 99")
	champion.set_temp_hp(-1)
	assert_eq(champion.temp_hp, 0, "нижний кламп 0")
	var loaded := CharacterState.from_dict({"temp_hp": 99})
	assert_eq(loaded.temp_hp, 99, "99 из файла сохраняется")
	return true
