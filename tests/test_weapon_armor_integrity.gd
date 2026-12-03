extends "res://tests/test_case.gd"
## Целостность оружия и доспехов: улучшения применяются к подходящим базам,
## характеристики (finesse/dex/str), бонусы и формулы не теряются при
## слиянии улучшений, выборе +N и расчёте атаки/КД.

var _db: ItemDB
var _bases: Array = []


func _load_db() -> ItemDB:
	if _db == null:
		_db = ItemDB.new()
		_db.load_file()
		_bases = []
		for entry in _db.items:
			if not (entry is Dictionary):
				continue
			if str(entry.get("category", "")) == "magic":
				continue
			if not ItemInstance.modifier_of(entry).is_empty():
				continue
			_bases.append(entry)
	return _db


func _character(str_score: int, dex_score: int) -> CharacterState:
	var character := CharacterState.new()
	character.stats = {"str": str_score, "dex": dex_score, "con": 10,
			"int": 10, "wis": 10, "cha": 10}
	return character


func _base_entry(name: String) -> Dictionary:
	var found := _load_db().find_exact(name)
	assert_false(found.is_empty(), "в словаре есть база «%s»" % name)
	return found


## Каждому улучшению находится подходящая немагическая база,
## и слияние не теряет ни кость, ни характеристику, ни бонусы базы.
func test_every_modifier_merges_with_some_base() -> bool:
	var db := _load_db()
	assert_true(_bases.size() > 300, "в словаре есть немагические базы")
	var total := 0
	for entry in db.items:
		if not (entry is Dictionary):
			continue
		var modifier := ItemInstance.modifier_of(entry)
		if modifier.is_empty():
			continue
		total += 1
		var target := str(modifier.get("target", ""))
		var matched: Dictionary = {}
		for base in _bases:
			if ItemInstance.modifier_accepts_db(modifier, base):
				matched = base
				break
		assert_false(matched.is_empty(), "для «%s» есть база" % str(entry.get("name", "")))
		if matched.is_empty():
			continue
		var item := ItemInstance.from_db(matched)
		var label := str(entry.get("name", ""))
		var before_dice := str(item.effects.get("damage_dice", ""))
		var before_stat := str(item.effects.get("weapon_stat", ""))
		var before_ac_base: Variant = item.effects.get("ac_base")
		var before_dex_cap: Variant = item.effects.get("dex_cap")
		item.apply_modifier(modifier, entry)
		var bonus := int(modifier.get("bonus", 0))
		match target:
			"weapon", "ammo":
				if not before_dice.is_empty():
					assert_eq(str(item.effects.get("damage_dice", "")), before_dice,
							"«%s»: кость базы сохранена" % label)
				if not before_stat.is_empty():
					assert_eq(str(item.effects.get("weapon_stat", "")), before_stat,
							"«%s»: характеристика базы сохранена" % label)
				if bonus > 0:
					assert_true(int(item.effects.get("attack_bonus", 0)) >= bonus,
							"«%s»: бонус атаки применён" % label)
					assert_true(int(item.effects.get("damage_bonus", 0)) >= bonus,
							"«%s»: бонус урона применён" % label)
			"armor":
				if before_ac_base != null:
					assert_eq(item.effects.get("ac_base"), before_ac_base,
							"«%s»: КД базы сохранён" % label)
				if before_dex_cap != null:
					assert_eq(item.effects.get("dex_cap"), before_dex_cap,
							"«%s»: лимит Ловкости сохранён" % label)
				if bonus > 0:
					assert_true(int(item.effects.get("ac_bonus", 0)) >= bonus,
							"«%s»: бонус КД применён" % label)
			"shield":
				if bonus > 0:
					assert_eq(int(item.effects.get("ac_bonus", 0)), 2 + bonus,
							"«%s»: щит +2 и магический бонус" % label)
			"focus":
				if bonus > 0:
					assert_true(int(item.effects.get("spell_attack_bonus", 0)) >= bonus,
							"«%s»: бонус заклинаний применён" % label)
	assert_true(total >= 60, "улучшений в словаре достаточно: %d" % total)
	return true


## Фильтры баз: мечевые улучшения не липнут к дубинам и кинжалам,
## луковые принимают лук и арбалет, доспешные — только свой вес.
func test_modifier_base_filters_reject_wrong_bases() -> bool:
	var db := _load_db()
	assert_false(ItemInstance.modifier_accepts_db(
			ItemInstance.modifier_of(db.find_exact("Защитник")),
			_base_entry("Дубинка")), "защитник не дубинка")
	assert_false(ItemInstance.modifier_accepts_db(
			ItemInstance.modifier_of(db.find_exact("Клинок удачи")),
			_base_entry("Кинжал")), "клинок удачи не кинжал")
	assert_true(ItemInstance.modifier_accepts_db(
			ItemInstance.modifier_of(db.find_exact("Клинок удачи")),
			_base_entry("Рапира")), "клинок удачи — меч")
	assert_true(ItemInstance.modifier_accepts_db(
			ItemInstance.modifier_of(db.find_exact("Лук скрещенных звезд")),
			_base_entry("Длинный лук")), "лук скрещенных звезд — лук")
	assert_true(ItemInstance.modifier_accepts_db(
			ItemInstance.modifier_of(db.find_exact("Лук скрещенных звезд")),
			_base_entry("Арбалет, лёгкий")), "лук скрещенных звезд — арбалет")
	assert_false(ItemInstance.modifier_accepts_db(
			ItemInstance.modifier_of(db.find_exact("Лук скрещенных звезд")),
			_base_entry("Рапира")), "лук скрещенных звезд не рапира")
	assert_true(ItemInstance.modifier_accepts_db(
			ItemInstance.modifier_of(db.find_exact("Панцирный доспех разума")),
			_base_entry("Латы")), "панцирный — тяжёлый доспех")
	assert_false(ItemInstance.modifier_accepts_db(
			ItemInstance.modifier_of(db.find_exact("Панцирный доспех разума")),
			_base_entry("Кожаный доспех")), "панцирный не лёгкий доспех")
	assert_true(ItemInstance.modifier_accepts_db(
			ItemInstance.modifier_of(db.find_exact("Колотушки кающегося")),
			_base_entry("Кастет")), "колотушки — кастет")
	assert_false(ItemInstance.modifier_accepts_db(
			ItemInstance.modifier_of(db.find_exact("Колотушки кающегося")),
			_base_entry("Рапира")), "колотушки не рапира")
	return true


## Finesse: во всех фехтовальных оружиях словаря характеристика выбирает
## лучшую из Силы и Ловкости и не теряется при улучшении и выборе +N.
func test_finesse_survives_merges_and_magic_bonus() -> bool:
	var db := _load_db()
	var rapier := ItemInstance.from_db(_base_entry("Рапира"))
	assert_eq(str(rapier.effects.get("weapon_stat", "")), "finesse",
			"рапира фехтовальная")
	rapier.apply_modifier(ItemInstance.modifier_of(db.find_exact("Защитник")),
			db.find_exact("Защитник"))
	assert_eq(str(rapier.effects.get("weapon_stat", "")), "finesse",
			"после именованного улучшения рапира осталась фехтовальной")
	assert_eq(str(rapier.effects.get("damage_dice", "")), "1к8",
			"кость рапиры не потеряна")
	rapier.set_magic_bonus(2)
	assert_eq(str(rapier.effects.get("weapon_stat", "")), "finesse",
			"после +N рапира осталась фехтовальной")
	assert_eq(int(rapier.effects.get("attack_bonus", 0)), 5,
			"+3 от защитника и +2 от варианта")

	var finesse_count := 0
	for entry in db.items:
		if not (entry is Dictionary) or not ItemInstance.modifier_of(entry).is_empty():
			continue
		var eff: Dictionary = entry.get("effects") \
				if entry.get("effects") is Dictionary else {}
		if str(eff.get("weapon_stat", "")) != "finesse":
			continue
		finesse_count += 1
		var item := ItemInstance.from_db(entry)
		item.set_magic_bonus(1)
		assert_eq(str(item.effects.get("weapon_stat", "")), "finesse",
				"«%s» осталась фехтовальной после +N" % str(entry.get("name", "")))
		assert_eq(str(item.effects.get("damage_dice", "")),
				str(eff.get("damage_dice", "")),
				"«%s» сохранила свою кость" % str(entry.get("name", "")))
	assert_true(finesse_count >= 8,
			"фехтовального оружия в словаре достаточно: %d" % finesse_count)
	return true


## Модификатор характеристики: finesse берёт лучшую, dex — только Ловкость,
## str — только Силу.
func test_weapon_stat_modifier_matches_stat_key() -> bool:
	var db := _load_db()
	var finesse := ItemInstance.from_db(_base_entry("Рапира"))
	var dex_weapon := ItemInstance.from_db(_base_entry("Длинный лук"))
	var str_weapon := ItemInstance.from_db(_base_entry("Боевой топор"))

	assert_eq(Rules.weapon_stat_modifier(finesse, _character(8, 16)), 3,
			"finesse берёт Ловкость")
	assert_eq(Rules.weapon_stat_modifier(finesse, _character(16, 8)), 3,
			"finesse берёт Силу, если она лучше")
	assert_eq(Rules.weapon_stat_modifier(dex_weapon, _character(8, 16)), 3,
			"лук стреляет Ловкостью")
	assert_eq(Rules.weapon_stat_modifier(dex_weapon, _character(16, 8)), -1,
			"лук не использует Силу")
	assert_eq(Rules.weapon_stat_modifier(str_weapon, _character(16, 8)), 3,
			"топор бьёт Силой")
	assert_eq(Rules.weapon_stat_modifier(str_weapon, _character(8, 16)), -1,
			"топор не использует Ловкость")
	return true


## Атака = мастерство + модификатор характеристики + бонус оружия.
func test_attack_math_sums_proficiency_stat_and_bonus() -> bool:
	var character := _character(8, 16)
	character.classes = {"fighter": 5}
	var bow := ItemInstance.from_db(_base_entry("Длинный лук"))
	assert_eq(Rules.weapon_attack(bow, character), 6, "лук: 3 мастерство + 3 лов")
	bow.set_magic_bonus(2)
	assert_eq(Rules.weapon_attack(bow, character), 8, "лук +2: добавились ровно 2")
	bow.set_magic_bonus(1)
	assert_eq(Rules.weapon_attack(bow, character), 7, "+2 → +1 снимает ровно 1")

	var rapier := ItemInstance.from_db(_base_entry("Рапира"))
	assert_eq(Rules.weapon_attack(rapier, character), 6,
			"фехтовальная рапира взяла Ловкость")
	return true


## КД: база + Ловкость (с лимитом), щит +2, магический бонус поверх.
func test_armor_class_math_keeps_base_and_bonuses() -> bool:
	var db := _load_db()
	var character := _character(10, 14)
	var mail := ItemInstance.from_db(_base_entry("Кольчуга"))
	mail.equipped = true
	assert_eq(Rules.armor_class(character, [mail]), 16, "кольчуга не даёт Лов")
	var leather := ItemInstance.from_db(_base_entry("Кожаный доспех"))
	leather.equipped = true
	assert_eq(Rules.armor_class(character, [leather]), 13, "кожаный + Лов 2")
	var shield := ItemInstance.from_db(_base_entry("Щит"))
	shield.equipped = true
	assert_eq(Rules.armor_class(character, [leather, shield]), 15,
			"щит добавляет +2")
	var mail_magic := ItemInstance.from_db(_base_entry("Кольчуга"))
	mail_magic.equipped = true
	mail_magic.apply_modifier(ItemInstance.modifier_of(
			db.find_exact("Демонический доспех")), db.find_exact("Демонический доспех"))
	assert_eq(Rules.armor_class(character, [mail_magic]), 17,
			"демонический доспех: 16 база +1 бонус")
	mail_magic.set_magic_bonus(1)
	assert_eq(Rules.armor_class(character, [mail_magic]), 18,
			"магический +1 поверх улучшения")
	var lats := ItemInstance.from_db(_base_entry("Латы"))
	lats.equipped = true
	assert_eq(Rules.armor_class(_character(10, 18), [lats]), 18,
			"тяжёлый доспех игнорирует Ловкость 18")
	return true


## Формулы: у каждого самостоятельного оружия кость видна в формуле,
## у доспеха — свой КД; бонусы артефакта не съедаются базой.
func test_standalone_formulas_keep_dice_ac_and_bonuses() -> bool:
	var db := _load_db()
	var checked := 0
	for entry in db.items:
		if not (entry is Dictionary) or not ItemInstance.modifier_of(entry).is_empty():
			continue
		var effects: Dictionary = entry.get("effects") if entry.get("effects") is Dictionary else {}
		var formula := str(entry.get("formula", ""))
		var name := str(entry.get("name", ""))
		var dice := str(effects.get("damage_dice", ""))
		var tags: Array = entry.get("tags") if entry.get("tags") is Array else []
		if dice != "" and ("Оружие" in tags
				or str(entry.get("category", "")) == "weapon"):
			checked += 1
			assert_true(formula.contains(dice),
					"«%s»: кость %s в формуле (%s)" % [name, dice, formula])
			var bonus := maxi(int(effects.get("attack_bonus", 0)),
					int(effects.get("damage_bonus", 0)))
			if bonus > 0:
				assert_true(formula.contains("+%d к атаке" % bonus),
						"«%s»: бонус +%d не потерян (%s)" % [name, bonus, formula])
		var ac_base: Variant = effects.get("ac_base")
		if ac_base != null:
			checked += 1
			assert_true(formula.contains("КД %d" % int(ac_base)),
					"«%s»: КД %d в формуле (%s)" % [name, int(ac_base), formula])
			var ac_bonus := int(effects.get("ac_bonus", 0))
			if ac_bonus > 0:
				assert_true(formula.contains("+%d к КД" % ac_bonus),
						"«%s»: бонус КД +%d не потерян (%s)" % [name, ac_bonus, formula])
	assert_true(checked > 300, "проверено формул: %d" % checked)
	return true


## Ловкость в КД: лёгкий доспех без лимита, средний максимум +2,
## тяжёлый не получает Ловкость вообще — по всем записям словаря.
func test_dex_caps_by_armor_weight() -> bool:
	var db := _load_db()
	for entry in db.items:
		if not (entry is Dictionary) or str(entry.get("category", "")) != "armor":
			continue
		var tags: Array = entry.get("tags") if entry.get("tags") is Array else []
		var effects: Dictionary = entry.get("effects") \
				if entry.get("effects") is Dictionary else {}
		var name := str(entry.get("name", ""))
		if "Средний доспех" in tags:
			assert_eq(effects.get("dex_cap"), 2,
					"«%s»: средний доспех даёт максимум +2 от Ловкости" % name)
		elif "Тяжёлый доспех" in tags:
			assert_eq(effects.get("dex_cap"), 0,
					"«%s»: тяжёлый доспех не получает Ловкость" % name)

	var agile := _character(10, 18)
	var halfplate := ItemInstance.from_db(_base_entry("Полулаты"))
	halfplate.equipped = true
	assert_eq(Rules.armor_class(agile, [halfplate]), 17,
			"полулаты: 15 + мин(+4, +2) = 17")
	var lats := ItemInstance.from_db(_base_entry("Латы"))
	lats.equipped = true
	assert_eq(Rules.armor_class(agile, [lats]), 18,
			"латы: Ловкость 18 не добавляется")
	var leather := ItemInstance.from_db(_base_entry("Кожаный доспех"))
	leather.equipped = true
	assert_eq(Rules.armor_class(agile, [leather]), 15,
			"кожаный: 11 + вся Ловкость")

	## Магический доспех не открывает Ловкость там, где её быть не должно.
	var lats_magic := ItemInstance.from_db(_base_entry("Латы"))
	lats_magic.equipped = true
	lats_magic.set_magic_bonus(2)
	assert_eq(Rules.armor_class(agile, [lats_magic]), 20,
			"латы +2: только магический бонус, без Ловкости")
	return true


## Эльфийская кольчуга — это кольчужная рубаха, средний доспех.
## База 13 + Ловкость (макс. +2) + свой +1 = 16 при Ловкости 20.
func test_elven_chainmail_matches_medium_armor() -> bool:
	var mail := ItemInstance.from_db(_base_entry("Эльфийская кольчуга"))
	mail.equipped = true
	var character := _character(10, 20)
	assert_true(mail.effects.get("dex_cap") != null,
			"у кольчужной рубахи есть предел Ловкости")
	assert_eq(mail.effects.get("dex_cap"), 2, "средний доспех: макс. +2")
	assert_eq(int(mail.effects.get("ac_base", 0)), 13, "база КД 13")
	assert_eq(int(mail.effects.get("ac_bonus", 0)), 1, "магический +1")
	assert_eq(Rules.armor_class(character, [mail]), 16,
			"КД с Ловкостью 20: 13 + 2 + 1 = 16")
	mail.set_magic_bonus(1)
	assert_eq(Rules.armor_class(character, [mail]), 17,
			"после варианта +1: 13 + 2 + 2 = 17")
	return true


## Масса при сборке улучшения и базы: не сумма, а наибольшая из двух.
func test_modifier_and_base_weight_takes_maximum() -> bool:
	var db := _load_db()

	var rapier := ItemInstance.from_db(_base_entry("Рапира"))
	var defender := db.find_exact("Защитник")
	rapier.apply_modifier(ItemInstance.modifier_of(defender), defender)
	assert_true(is_equal_approx(float(rapier.weight_lb), 3.0),
			"рапира 2 фнт + защитник 3 фнт → 3, а не 5")

	var mail := ItemInstance.from_db(_base_entry("Кольчуга"))
	var demon := db.find_exact("Демонический доспех")
	mail.apply_modifier(ItemInstance.modifier_of(demon), demon)
	assert_true(is_equal_approx(float(mail.weight_lb), 65.0),
			"кольчуга 55 фнт + демонический доспех 65 фнт → 65, а не 120")

	var mail2 := ItemInstance.from_db(_base_entry("Кольчуга"))
	var resistance := db.find_exact("Доспех сопротивления")
	mail2.apply_modifier(ItemInstance.modifier_of(resistance), resistance)
	assert_true(is_equal_approx(float(mail2.weight_lb), 55.0),
			"кольчуга 55 фнт + доспех сопротивления 10 фнт → 55")

	var blade := ItemInstance.from_db(_base_entry("Рапира"))
	var vicious := db.find_exact("Жестокое оружие")
	blade.apply_modifier(ItemInstance.modifier_of(vicious), vicious)
	assert_true(is_equal_approx(float(blade.weight_lb), 3.0),
			"жестокое оружие 3 фнт на рапире 2 фнт → 3")
	return true


## Поиск по словарю понимает е/ё: «Шёпот» находится и это кинжал.
func test_dictionary_normalizes_yo_letters() -> bool:
	var db := _load_db()
	var found := db.find_exact("Шёпот")
	assert_false(found.is_empty(), "«Шёпот» находится по точному имени")
	var found_ye := db.find_exact("Шепот")
	assert_false(found_ye.is_empty(), "«Шепот» через «е» тоже находит «Шёпот»")
	if not found.is_empty():
		assert_eq(str(found.get("base_note", "")), "кинжал", "Шёпот — кинжал")
		assert_eq(str(found.get("effects", {}).get("damage_dice", "")), "1к4",
				"у Шёпота кость кинжала")
		assert_eq(str(found.get("effects", {}).get("weapon_stat", "")), "finesse",
				"Шёпот фехтовальный")
	var dark := db.find_exact("Тёмный укус зимы")
	assert_false(dark.is_empty(), "«Тёмный укус зимы» находится")
	if not dark.is_empty():
		assert_eq(str(dark.get("base_note", "")), "двуручный меч",
				"тёмный укус зимы — двуручный меч")
	return true


## Магический предмет с конкретной базой после «Взять параметры из»
## сохраняет кость, характеристику и бонусы.
func test_copy_from_magic_weapon_keeps_core_stats() -> bool:
	var db := _load_db()
	var item := ItemInstance.new()
	item.name = "Именное оружие"
	item.category = "weapon"
	item.effects = ItemInstance.default_effects()
	item.copy_params_from(db.find_exact("Солнечный клинок"))
	assert_eq(str(item.effects.get("damage_dice", "")), "1к8",
			"кость скопирована")
	assert_eq(str(item.effects.get("weapon_stat", "")), "str",
			"характеристика скопирована")
	assert_eq(int(item.effects.get("attack_bonus", 0)), 2, "бонус +2 скопирован")
	assert_true(str(item.formula).contains("1к8"), "формула содержит кость")
	item.set_magic_bonus(1)
	assert_eq(int(item.effects.get("attack_bonus", 0)), 3, "+1 поверх +2")
	assert_eq(str(item.effects.get("weapon_stat", "")), "str",
			"характеристика не слетела")
	return true
