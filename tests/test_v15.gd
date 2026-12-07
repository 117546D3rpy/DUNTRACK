extends "res://tests/test_case.gd"
## v1.5: модификаторы «+N», «жестокое оружие», шаблоны доспехов и фокусов
## сливаются с выбранным базовым предметом одним экземпляром; у всех
## самостоятельных предметов есть масса.

const WEIGHT_SAVE := "user://test_v15_weights.json"


func _db() -> ItemDB:
	var db := ItemDB.new()
	db.load_file()
	return db


func _base(db: ItemDB, name: String) -> ItemInstance:
	return ItemInstance.from_db(db.find_exact(name))


func _modifier(db: ItemDB, name: String) -> Dictionary:
	return db.find_exact(name)


func test_modifier_entries_are_marked() -> bool:
	var db := _db()
	for name in ["Жестокое оружие", "Адамантовое оружие",
			"Адамантиновый доспех", "Мифрильный доспех",
			"Доспех сопротивления"]:
		var entry := db.find_exact(name)
		assert_false(entry.is_empty(), "в словаре есть «%s»" % name)
		assert_false(ItemInstance.modifier_of(entry).is_empty(),
				"«%s» помечен модификатором" % name)
	## Конкретная база в названии — самостоятельный предмет.
	for name in ["Топор дровосека", "Булава кары", "Молот грома",
			"Танцующий меч", "Дварфский метатель",
			"Доспех неуязвимости", "Доспех уязвимости", "Посох магов"]:
		var standalone := db.find_exact(name)
		assert_false(standalone.is_empty(), "в словаре есть «%s»" % name)
		assert_true(ItemInstance.modifier_of(standalone).is_empty(),
				"«%s» — самостоятельный предмет" % name)
	## «Волшебная палочка боевого мага» — конкретный предмет, не улучшение.
	for name in ["Волшебная палочка боевого мага +1",
			"Волшебная палочка боевого мага +2",
			"Волшебная палочка боевого мага +3"]:
		var wand := db.find_exact(name)
		assert_false(wand.is_empty(), "в словаре есть «%s»" % name)
		assert_true(ItemInstance.modifier_of(wand).is_empty(),
				"«%s» — самостоятельный предмет" % name)
	## Родовые шаблоны +N больше не существуют: вариант выбирается в карточке.
	for name in ["Оружие +1", "Оружие +2", "Оружие +3", "Доспех +1", "Доспех +2",
			"Доспех +3", "Щит +1", "Щит +2", "Щит +3", "Боеприпасы +1",
			"Боеприпас +2", "Боеприпас +3"]:
		assert_true(db.find_exact(name).is_empty(), "шаблона «%s» больше нет" % name)
	return true


func test_every_modifier_applies_to_a_base() -> bool:
	var db := _db()
	var bases := {
		"weapon": ["Рапира", "Дубинка", "Кастет", "Длинный лук", "Боевой топор"],
		"armor": ["Кольчуга", "Латы", "Полулаты"],
		"shield": ["Щит"],
		"ammo": ["Стрелы (20)"],
		"focus": ["Волшебная палочка", "Священный символ"],
	}
	var total := 0
	var checked := 0
	for entry in db.items:
		if not (entry is Dictionary):
			continue
		var modifier := ItemInstance.modifier_of(entry)
		if modifier.is_empty():
			continue
		total += 1
		var target := str(modifier.get("target", ""))
		assert_true(bases.has(target),
				"у «%s» известная цель улучшения: %s" % [entry.get("name", ""), target])
		if not bases.has(target):
			continue
		var base_entry: Dictionary = {}
		var item: ItemInstance = null
		for candidate in bases[target]:
			var found: Dictionary = db.find_exact(str(candidate))
			if found.is_empty():
				continue
			var probe := ItemInstance.from_db(found)
			if ItemInstance.modifier_accepts(modifier, probe):
				base_entry = found
				item = probe
				break
		assert_false(item == null,
				"для «%s» есть подходящая база" % entry.get("name", ""))
		if item == null:
			continue
		var before_name := item.name
		var before_attack := int(item.effects.get("attack_bonus", 0))
		var before_damage := int(item.effects.get("damage_bonus", 0))
		var before_ac := int(item.effects.get("ac_bonus", 0))
		var before_spell := int(item.effects.get("spell_attack_bonus", 0))
		item.apply_modifier(modifier, entry)
		var changed := item.name != before_name \
				or int(item.effects.get("attack_bonus", 0)) != before_attack \
				or int(item.effects.get("damage_bonus", 0)) != before_damage \
				or int(item.effects.get("ac_bonus", 0)) != before_ac \
				or int(item.effects.get("spell_attack_bonus", 0)) != before_spell \
				or item.attunement or item.charges is Dictionary
		assert_true(changed, "улучшение «%s» применилось к «%s»" %
				[entry.get("name", ""), item.name])
		var bonus := int(modifier.get("bonus", 0))
		if bonus > 0:
			match target:
				"weapon", "ammo":
					assert_eq(int(item.effects.get("attack_bonus", 0)), bonus,
							"«%s»: бонус к атаке" % entry.get("name", ""))
					assert_eq(int(item.effects.get("damage_bonus", 0)), bonus,
							"«%s»: бонус к урону" % entry.get("name", ""))
				"armor":
					assert_eq(int(item.effects.get("ac_bonus", 0)), bonus,
							"«%s»: бонус к КД" % entry.get("name", ""))
				"shield":
					assert_eq(int(item.effects.get("ac_bonus", 0)), 2 + bonus,
							"«%s»: щит +2 и магический бонус" % entry.get("name", ""))
				"focus":
					assert_eq(int(item.effects.get("spell_attack_bonus", 0)), bonus,
							"«%s»: бонус к атаке заклинаний" % entry.get("name", ""))
		checked += 1
	assert_true(total >= 35, "в словаре достаточно улучшений: %d" % total)
	assert_eq(checked, total, "проверены все улучшения")
	return true


func test_weapon_plus_applies_attack_and_damage() -> bool:
	var db := _db()
	var item := _base(db, "Рапира")
	item.set_magic_bonus(2)

	assert_eq(item.name, "Рапира +2", "бонус вошёл в название")
	assert_eq(int(item.effects.get("attack_bonus", 0)), 2, "бонус к атаке")
	assert_eq(int(item.effects.get("damage_bonus", 0)), 2, "бонус к урону")
	assert_eq(str(item.effects.get("damage_dice", "")), "1к8", "кость базового оружия сохранена")
	assert_eq(str(item.effects.get("weapon_stat", "")), "finesse", "характеристика сохранена")

	var hero := CharacterState.new()
	hero.stats["dex"] = 16
	assert_eq(int(Rules.weapon_attack(item, hero)),
			Rules.proficiency(0) + 3 + 2, "атака: мастерство + Лов + бонус")
	assert_eq(Rules.weapon_damage_text(item, hero), "1к8+5", "урон: кость + Лов + бонус")
	return true


func test_higher_bonus_does_not_stack() -> bool:
	var db := _db()
	var item := _base(db, "Рапира")
	item.set_magic_bonus(1)
	item.set_magic_bonus(2)
	assert_eq(item.name, "Рапира +2", "новый бонус заменяет, а не суммируется")
	assert_eq(int(item.effects.get("damage_bonus", 0)), 2, "урон +2")

	item.set_magic_bonus(1)
	assert_eq(item.name, "Рапира +1", "можно понизить вариант до +1")
	assert_eq(int(item.effects.get("damage_bonus", 0)), 1, "урон ровно +1")
	item.set_magic_bonus(0)
	assert_eq(item.name, "Рапира", "обычный вариант снимает бонус")
	assert_eq(int(item.effects.get("damage_bonus", 0)), 0, "урон без бонуса")
	return true


func test_vicious_prefix_and_stacking() -> bool:
	var db := _db()
	var vicious := _modifier(db, "Жестокое оружие")

	var rapier := _base(db, "Рапира")
	rapier.set_magic_bonus(2)
	rapier.apply_modifier(ItemInstance.modifier_of(vicious), vicious)
	assert_eq(rapier.name, "Жестокая рапира +2", "пример из задачи")

	var sword := _base(db, "Длинный меч")
	sword.apply_modifier(ItemInstance.modifier_of(vicious), vicious)
	assert_eq(sword.name, "Жестокий длинный меч", "согласование мужского рода")

	sword.apply_modifier(ItemInstance.modifier_of(vicious), vicious)
	assert_eq(sword.name, "Жестокий длинный меч", "повтор не дублирует приставку")
	return true


func test_armor_bonus_and_templates() -> bool:
	var db := _db()
	var armor := _base(db, "Кольчуга")
	armor.set_magic_bonus(3)
	assert_eq(armor.name, "Кольчуга +3", "доспех +3")
	assert_eq(int(armor.effects.get("ac_bonus", 0)), 3, "бонус к КД")
	assert_true(armor.effects.get("ac_base") != null, "база КД сохранена")

	var adamantine := _modifier(db, "Адамантиновый доспех")
	armor.apply_modifier(ItemInstance.modifier_of(adamantine), adamantine)
	assert_eq(armor.name, "Адамантиновая кольчуга +3", "женский род прилагательного")

	var plate := _base(db, "Латный доспех")
	plate.apply_modifier(ItemInstance.modifier_of(adamantine), adamantine)
	assert_eq(plate.name, "Адамантиновые латы", "множественное число сайта")

	var legs := _base(db, "Полулаты")
	legs.apply_modifier(ItemInstance.modifier_of(adamantine), adamantine)
	assert_eq(legs.name, "Адамантиновые полулаты", "множественное число")

	var resistance := _modifier(db, "Доспех сопротивления")
	var chain := _base(db, "Кольчуга")
	chain.apply_modifier(ItemInstance.modifier_of(resistance), resistance)
	assert_eq(chain.name, "Кольчуга сопротивления", "суффикс после основы")
	assert_true(chain.attunement, "доспех сопротивления требует настройки")

	var scale := _base(db, "Чешуйчатый")
	scale.set_magic_bonus(3)
	assert_eq(scale.name, "Чешуйчатый доспех +3", "пример из задачи: чешуйчатый доспех +3")
	return true


## База улучшения из API: «средний или тяжёлый, но не доспех из шкур».
func test_api_base_filter_medium_and_hide_exclusion() -> bool:
	var db := _db()
	var adamantine := ItemInstance.modifier_of(_modifier(db, "Адамантиновый доспех"))
	assert_true(ItemInstance.modifier_accepts_db(adamantine, db.find_exact("Полулаты")),
			"полулаты — средний доспех, адамант подходит")
	assert_true(ItemInstance.modifier_accepts_db(adamantine, db.find_exact("Латы")),
			"латы — тяжёлый доспех, адамант подходит")
	assert_false(ItemInstance.modifier_accepts_db(adamantine, db.find_exact("Шкурный доспех")),
			"шкурный доспех исключён API-строкой")
	assert_false(ItemInstance.modifier_accepts_db(adamantine, db.find_exact("Кожаный доспех")),
			"лёгкий доспех не подходит")

	var mariner := ItemInstance.modifier_of(_modifier(db, "Доспех моряка"))
	assert_eq(str(mariner.get("base_label", "")), "лёгкий, средний или тяжёлый доспех",
			"основа доспеха моряка сохранена из API")
	assert_false(mariner.has("base_filter"), "любой доспех — без фильтра")
	assert_true(ItemInstance.modifier_accepts_db(mariner, db.find_exact("Кожаный доспех")),
			"лёгкий доспех подходит доспеху моряка")
	return true


func test_focus_bonus_goes_to_spell_attack() -> bool:
	var db := _db()
	var staff := _base(db, "Волшебная палочка")
	assert_true(staff.is_focus(), "палочка — базовый фокус")
	staff.set_magic_bonus(2)

	assert_eq(staff.name, "Волшебная палочка +2", "название фокуса")
	assert_eq(int(staff.effects.get("spell_attack_bonus", 0)), 2, "бонус к атаке заклинанием")
	assert_eq(int(staff.effects.get("attack_bonus", 0)), 0, "оружие не затронуто")
	assert_eq(int(staff.effects.get("damage_bonus", 0)), 0, "урон оружия не затронут")

	## Палочка боевого мага — самостоятельный предмет со своим бонусом.
	var wand := _base(db, "Волшебная палочка боевого мага +2")
	assert_eq(int(wand.effects.get("spell_attack_bonus", 0)), 2,
			"бонус палочки боевого мага в её эффектах")
	assert_true(wand.db_id.begins_with("volshebnaya"),
			"палочка добавляется как запись словаря, не как улучшение")

	var hero := CharacterState.new()
	hero.cast_stat = "int"
	hero.stats["int"] = 17
	var focus_item := staff
	focus_item.equipped = true
	assert_eq(Rules.spell_attack(hero, [focus_item]),
			Rules.proficiency(0) + 3 + 2, "атака заклинанием с фокусом")
	var wand_hero := CharacterState.new()
	wand_hero.cast_stat = "int"
	wand_hero.stats["int"] = 17
	wand.equipped = true
	assert_eq(Rules.spell_attack(wand_hero, [wand]),
			Rules.proficiency(0) + 3 + 2, "атака заклинанием с палочкой боевого мага")
	return true


func test_magic_variants_for_shield_and_focus() -> bool:
	var db := _db()
	var shield := _base(db, "Щит")
	assert_true(shield.can_select_magic_bonus(), "щиту доступен вариант +N")
	shield.set_magic_bonus(2)
	assert_eq(shield.name, "Щит +2", "название щита")
	assert_eq(int(shield.effects.get("ac_bonus", 0)), 4, "2 щита + 2 магических")

	var focus := _base(db, "Волшебная палочка")
	assert_true(focus.can_select_magic_bonus(), "фокусу доступен вариант +N")
	focus.set_magic_bonus(3)
	assert_eq(focus.name, "Волшебная палочка +3", "название фокуса")
	assert_eq(int(focus.effects.get("spell_attack_bonus", 0)), 3, "атака заклинанием +3")

	var ammo := _base(db, "Стрелы (20)")
	assert_false(ammo.can_select_magic_bonus(), "боеприпасам вариант в карточке не нужен")
	var standalone := _base(db, "Жестокое оружие +1")
	assert_true(standalone.can_select_magic_bonus(),
			"у оружия с «+N» в имени вариант тоже доступен в редакторе")
	return true


func test_item_card_edits_local_copy_and_variant() -> bool:
	var db := _db()
	var tree := Engine.get_main_loop() as SceneTree
	var card: Node = load("res://scenes/item_card.tscn").instantiate()
	tree.root.add_child(card)
	var item := _base(db, "Рапира")
	card.call("open_view", item)
	var view_buttons: Array = []
	_collect_buttons(card, view_buttons)
	var labels: Array = []
	for button in view_buttons:
		labels.append(str((button as Button).text))
	assert_true(labels.has("Изменить"), "у стандартного предмета есть «Изменить»")

	card.call("open_edit", item)
	var buttons: Array = []
	_collect_buttons(card, buttons)
	var plus2: Button = null
	for button in buttons:
		if str((button as Button).text) == "+2":
			plus2 = button
	assert_not_null(plus2, "в редакторе есть кнопка +2")
	if plus2 != null:
		plus2.pressed.emit()
	card.call("_save_editor")
	assert_eq(item.name, "Рапира +2", "вариант применён и сохранён")
	assert_eq(int(item.effects.get("attack_bonus", 0)), 2, "атака +2")

	card.call("open_edit", item)
	buttons.clear()
	_collect_buttons(card, buttons)
	var plus3: Button = null
	for button in buttons:
		if str((button as Button).text) == "+3":
			plus3 = button
	if plus3 != null:
		plus3.pressed.emit()
	card.call("_save_editor")
	assert_eq(item.name, "Рапира +3", "цепочка +2 → +3 работает из редактора")
	assert_eq(int(item.effects.get("attack_bonus", 0)), 3, "атака ровно +3")

	var restored := ItemInstance.from_dict(item.to_dict())
	assert_eq(restored.name, "Рапира +3", "вариант сохраняется в сейве")
	assert_eq(restored.magic_bonus, 3, "номер варианта сохранён")
	restored.set_magic_bonus(1)
	assert_eq(restored.name, "Рапира +1", "цепочка работает и после загрузки")
	assert_eq(int(restored.effects.get("attack_bonus", 0)), 1, "атака ровно +1")

	card.call("open_edit", item)
	buttons.clear()
	_collect_buttons(card, buttons)
	var zero: Button = null
	for button in buttons:
		if str((button as Button).text) == "—":
			zero = button
	if zero != null:
		zero.pressed.emit()
	card.call("_save_editor")
	assert_eq(item.name, "Рапира", "обычный вариант возвращает базовое имя")
	assert_eq(int(item.effects.get("attack_bonus", 0)), 0, "атака без бонуса")
	tree.root.remove_child(card)
	card.free()
	return true


func _collect_buttons(node: Node, into: Array) -> void:
	for child in node.get_children():
		if child is Button:
			into.append(child)
		_collect_buttons(child, into)


func test_modifier_rejects_wrong_base() -> bool:
	var db := _db()
	var rapier := _base(db, "Рапира")
	var armor_modifier := _modifier(db, "Адамантиновый доспех")
	rapier.apply_modifier(ItemInstance.modifier_of(armor_modifier), armor_modifier)
	assert_eq(rapier.name, "Рапира", "доспех не применяется к оружию")

	var staff := _base(db, "Волшебная палочка")
	var weapon_modifier := _modifier(db, "Булава кары")
	staff.apply_modifier(ItemInstance.modifier_of(weapon_modifier), weapon_modifier)
	assert_eq(staff.name, "Волшебная палочка", "оружие не применяется к фокусу")
	return true


func test_old_save_focus_is_restored() -> bool:
	var restored := ItemInstance.from_dict({
		"name": "Посох",
		"db_id": "posokh",
		"category": "gear",
	})
	assert_true(restored.is_focus(), "старый сейв без поля focus получает его по db_id")
	return true


func test_all_standalone_items_have_weight() -> bool:
	var db := _db()
	var missing: Array = []
	for entry in db.items:
		if not (entry is Dictionary):
			continue
		if not ItemInstance.modifier_of(entry).is_empty():
			continue
		if entry.get("weight_lb") == null:
			missing.append(str(entry.get("name", "")))
	assert_eq(missing.size(), 0, "без массы остались: " + ", ".join(missing))

	var potion := db.find_exact("Зелье полёта")
	assert_true(is_equal_approx(float(potion.get("weight_lb", -1)), 0.25),
			"зелья — карманное барахло, 0.25 фунта")
	var scroll := db.find_exact("Свиток заклинания 1 уровня")
	assert_true(is_equal_approx(float(scroll.get("weight_lb", -1)), 0.25),
			"свиток весит столько же, 0.25 фунта")
	var armor := db.find_exact("Доспех неуязвимости")
	assert_true(is_equal_approx(float(armor.get("weight_lb", -1)), 65.0),
			"латному доспеху — масса лат")
	return true


func test_all_items_have_vocabulary_tags() -> bool:
	var db := _db()
	var missing: Array = []
	var unknown: Array = []
	for entry in db.items:
		if not (entry is Dictionary):
			continue
		var tags: Variant = entry.get("tags")
		var item_name := str(entry.get("name", ""))
		if not (tags is Array) or tags.is_empty():
			missing.append(item_name)
			continue
		for tag in tags:
			if not ItemInstance.TAG_VOCABULARY.has(str(tag)):
				unknown.append(item_name + ": " + str(tag))
	assert_eq(missing.size(), 0, "без тегов: " + ", ".join(missing))
	assert_eq(unknown.size(), 0, "неизвестные теги: " + ", ".join(unknown))
	return true


func test_tags_match_item_types() -> bool:
	var db := _db()
	assert_true(_has_tag(db, "Рапира", "Оружие"), "рапира — оружие")
	assert_true(_has_tag(db, "Рапира", "Воинское оружие"), "рапира — воинское")
	assert_true(_has_tag(db, "Рапира", "Рукопашное оружие"), "рапира — рукопашное")
	assert_true(_has_tag(db, "Кольчуга", "Доспех"), "кольчуга — доспех")
	assert_true(_has_tag(db, "Кольчуга", "Тяжёлый доспех"), "кольчуга — тяжёлая")
	assert_true(_has_tag(db, "Стрелы (20)", "Боеприпасы"), "стрелы — боеприпасы")
	assert_true(_has_tag(db, "Рюкзак", "Контейнеры"), "рюкзак — контейнер")
	assert_true(_has_tag(db, "Инструменты кузнеца", "Инструменты ремесленников"),
			"кузнечные инструменты — ремесленные")
	assert_true(_has_tag(db, "Кристалл", "Магическая фокусировка"), "кристалл — фокус")
	assert_true(_has_tag(db, "Зелье полёта", "Еда и напитки"), "зелье — еда и напитки")
	assert_true(_has_tag(db, "Яд, базовый (флакон)", "Яды и противоядия"),
			"яд — яды и противоядия")

	var rapier := ItemInstance.from_db(db.find_exact("Рапира"))
	assert_true(rapier.has_tag("Оружие"), "экземпляр получает теги словаря")
	var restored := ItemInstance.from_dict(rapier.to_dict())
	assert_true(restored.has_tag("Оружие"), "теги сохраняются в сейве")
	return true


func _has_tag(db: ItemDB, item_name: String, tag: String) -> bool:
	var entry := db.find_exact(item_name)
	var tags: Variant = entry.get("tags", [])
	return tags is Array and tags.has(tag)


func test_old_items_get_weight_on_load() -> bool:
	var app: Node = load("res://scripts/autoload/app.gd").new()
	app.character = CharacterState.new()
	app.inventory = InventoryState.new()
	app.item_db = ItemDB.new()
	app.item_db.load_file()
	var item := ItemInstance.from_dict({
		"id": "old_item",
		"db_id": "rapira",
		"name": "Рапира",
		"category": "weapon",
		"weight_lb": null,
		"count": 1,
	})
	app.inventory.add_item(item)
	_remove(WEIGHT_SAVE)
	assert_true(app.save_to(WEIGHT_SAVE), "сейв со старым предметом записан")

	var loaded: Node = load("res://scripts/autoload/app.gd").new()
	loaded.character = CharacterState.new()
	loaded.inventory = InventoryState.new()
	loaded.item_db = ItemDB.new()
	loaded.item_db.load_file()
	assert_true(loaded.load_game(WEIGHT_SAVE), "сейв прочитан")
	assert_true(is_equal_approx(float(loaded.inventory.items[0].weight_lb), 2.0),
			"масса подтянута из словаря при загрузке")
	assert_true(loaded.inventory.items[0].has_tag("Оружие"),
			"теги подтянуты из словаря при загрузке")

	_remove(WEIGHT_SAVE)
	app.free()
	loaded.free()
	return true


func test_item_browser_filters_and_chooses() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var popup := ItemBrowserPopup.new()
	tree.root.add_child(popup)
	popup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var received: Array = []
	popup.chosen.connect(func(entry: Dictionary) -> void: received.append(entry))
	popup.open("Словарь", [
		{"name": "Рапира", "category": "weapon", "item_type": "воинское рукопашное оружие",
				"type_path": ["оружие", "рукопашное оружие", "воинское рукопашное оружие"],
				"rarity": null, "attunement": false},
		{"name": "Кинжал", "category": "weapon", "item_type": "простое рукопашное оружие",
				"type_path": ["оружие", "рукопашное оружие", "простое рукопашное оружие"],
				"rarity": null, "attunement": true},
		{"name": "Зелье лечения", "category": "gear", "item_type": "зелье",
				"type_path": ["зелье"], "rarity": null, "charges_max": 2},
		{"name": "Кольцо защиты", "category": "magic", "item_type": "кольцо",
				"type_path": ["кольцо"], "rarity": "необычный", "attunement": true},
		{"name": "Амулет здоровья", "category": "magic", "item_type": "чудесный предмет",
				"type_path": ["чудесный предмет"], "rarity": "редкий", "attunement": true},
	])
	var list: ItemList = popup.get("_list")
	var search: LineEdit = popup.get("_search")
	assert_eq(list.item_count, 5, "весь словарь показан")
	var options: Dictionary = popup.call("_filter_options")
	assert_true((options.get("rarity", []) as Array).has("базовый"),
			"чип «базовый» есть при rarity = null в базе")
	popup.call("_on_filter_toggled", true, "type", "рукопашное оружие")
	assert_eq(list.item_count, 2, "фильтр по типу предмета")
	popup.call("_on_filter_toggled", true, "type", "зелье")
	assert_eq(list.item_count, 3, "варианты одного блока складываются по ИЛИ")
	popup.call("_on_filter_toggled", false, "type", "рукопашное оружие")
	assert_eq(list.item_count, 1, "снятие варианта сужает выбор")
	popup.call("_clear_filters")
	assert_eq(list.item_count, 5, "сброс фильтров")
	popup.call("_on_filter_toggled", true, "type", "оружие")
	assert_eq(list.item_count, 2, "общий тип «оружие» включает все подтипы")
	popup.call("_clear_filters")
	popup.call("_on_filter_toggled", true, "rarity", "необычный")
	assert_eq(list.item_count, 1, "фильтр по редкости")
	popup.call("_on_filter_toggled", true, "attunement", "требуется")
	assert_eq(list.item_count, 1, "блоки складываются по И")
	popup.call("_clear_filters")
	popup.call("_on_filter_toggled", true, "charges", "да")
	assert_eq(list.item_count, 1, "фильтр «есть заряды»")
	popup.call("_clear_filters")
	popup.call("_on_select_all", true, "type")
	assert_eq(list.item_count, 5, "«Выбрать все» в блоке")
	popup.call("_on_select_all", false, "type")
	assert_eq(list.item_count, 5, "снятие «Выбрать все» очищает блок")
	popup.call("_on_filter_toggled", true, "rarity", "базовый")
	assert_eq(list.item_count, 3, "«базовый» — все немагические базы")
	popup.call("_clear_filters")
	assert_eq(list.item_count, 5, "сброс снимает все блоки")
	search.text = "кин"
	popup.call("_refresh", "кин")
	assert_eq(list.item_count, 1, "поиск фильтрует словарь")
	list.select(0)
	popup.call("_choose_selected")
	assert_eq(received.size(), 1, "выбор передан наружу")
	if received.size() == 1:
		assert_eq(str(received[0].get("name", "")), "Кинжал", "выбрана нужная запись")
	tree.root.remove_child(popup)
	popup.free()
	return true


func test_item_browser_type_hierarchy_multi_branch() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var popup := ItemBrowserPopup.new()
	tree.root.add_child(popup)
	popup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	popup.open("Словарь", [
		{"name": "Посох", "category": "gear", "item_type": "посох",
				"type_path": ["оружие", "рукопашное оружие",
						"простое рукопашное оружие", "фокусировка",
						"магическая фокусировка", "посох"]},
		{"name": "Кинжал", "category": "weapon",
				"item_type": "простое рукопашное оружие",
				"type_path": ["оружие", "рукопашное оружие",
						"простое рукопашное оружие"]},
		{"name": "Жезл", "category": "gear", "item_type": "жезл",
				"type_path": ["фокусировка", "магическая фокусировка", "жезл"]},
	])
	var list: ItemList = popup.get("_list")
	popup.call("_on_filter_toggled", true, "type", "фокусировка")
	assert_eq(list.item_count, 2, "«фокусировка» находит посох и жезл")
	popup.call("_clear_filters")
	popup.call("_on_filter_toggled", true, "type", "рукопашное оружие")
	assert_eq(list.item_count, 2, "«рукопашное оружие» находит посох и кинжал")
	tree.root.remove_child(popup)
	popup.free()
	return true


func test_item_browser_base_excludes_modifiers() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var popup := ItemBrowserPopup.new()
	tree.root.add_child(popup)
	popup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	popup.open("Словарь", [
		{"name": "Адамантовое оружие", "category": "weapon",
				"item_type": "оружие", "type_path": ["оружие"], "rarity": null,
				"modifier": {"target": "weapon", "label": "Адамантовое оружие"}},
		{"name": "Рапира", "category": "weapon",
				"item_type": "воинское рукопашное оружие",
				"type_path": ["оружие", "рукопашное оружие",
						"воинское рукопашное оружие"], "rarity": null},
	])
	var list: ItemList = popup.get("_list")
	popup.call("_on_filter_toggled", true, "rarity", "базовый")
	assert_eq(list.item_count, 1, "улучшение не считается базой")
	if list.item_count == 1:
		assert_eq(str((list.get_item_metadata(0) as Dictionary).get("name", "")),
				"Рапира", "в «базовом» осталась только основа")
	tree.root.remove_child(popup)
	popup.free()
	return true


func test_item_browser_synonym_results_below_exact() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var popup := ItemBrowserPopup.new()
	tree.root.add_child(popup)
	popup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	popup.open("Словарь", [
		{"name": "Камень послания", "category": "magic",
				"tags": ["Снаряжение"], "synonyms": ["рация"]},
		{"name": "Рация связи", "category": "gear", "tags": ["Снаряжение"]},
	])
	var list: ItemList = popup.get("_list")
	popup.call("_refresh", "раци")
	assert_eq(list.item_count, 2, "найдено по имени и по синониму")
	if list.item_count == 2:
		assert_eq(str((list.get_item_metadata(0) as Dictionary).get("name", "")),
				"Рация связи", "точное совпадение первым")
		assert_eq(str((list.get_item_metadata(1) as Dictionary).get("name", "")),
				"Камень послания", "синонимное совпадение ниже")
	tree.root.remove_child(popup)
	popup.free()
	return true


func test_named_enhancements_are_modifiers() -> bool:
	var db := _db()
	for name in ["Демонический доспех", "Защитник",
			"Язык пламени", "Морозный клинок",
			"Святой мститель", "Живой щит"]:
		var entry := db.find_exact(name)
		assert_false(entry.is_empty(), "в словаре есть «%s»" % name)
		assert_false(ItemInstance.modifier_of(entry).is_empty(),
				"«%s» — улучшение, а не отдельный предмет" % name)
	return true


func test_modifier_prompt_shows_base_label() -> bool:
	var page: Control = load("res://scenes/inventory_page.tscn").instantiate()
	var plain: Variant = page.call("_modifier_prompt", {"name": "Защитник",
			"modifier": {"target": "weapon", "label": "Защитник", "bonus": 3}})
	assert_eq(str(plain), "Выберите основу для «Защитник»:",
			"без базы — прежний текст подсказки")
	var based: Variant = page.call("_modifier_prompt", {"name": "Доспех моряка",
			"modifier": {"target": "armor", "label": "Доспех моряка", "bonus": 0,
					"base_label": "лёгкий, средний или тяжёлый доспех"}})
	assert_eq(str(based),
			"Выберите основу для «Доспех моряка» (лёгкий, средний или тяжёлый доспех):",
			"база улучшения из базы данных показана в подсказке")
	page.free()

	var popup := ItemBrowserPopup.new()
	assert_eq(str(popup.base_info_line({"name": "Камень послания"})), "",
			"у обычного предмета строки об основе нет")
	assert_eq(str(popup.base_info_line({"name": "Доспех моряка",
			"modifier": {"target": "armor", "label": "Доспех моряка", "bonus": 0,
					"base_label": "лёгкий, средний или тяжёлый доспех"}})),
			"Улучшение доспеха (лёгкий, средний или тяжёлый доспех)",
			"основа улучшения показана в карточке записи")
	popup.free()
	return true


func test_named_enhancements_merge_with_base() -> bool:
	var db := _db()

	var rapier := _base(db, "Рапира")
	var adamant := _modifier(db, "Адамантовое оружие")
	rapier.apply_modifier(ItemInstance.modifier_of(adamant), adamant)
	assert_eq(rapier.name, "Адамантовая рапира", "прилагательное согласовано")
	assert_eq(str(rapier.effects.get("damage_dice", "")), "1к8", "кость базового оружия")

	var defender := _modifier(db, "Защитник")
	var defender_rapier := _base(db, "Рапира")
	defender_rapier.apply_modifier(ItemInstance.modifier_of(defender), defender)
	assert_eq(defender_rapier.name, "Рапира +3 (Защитник)", "название улучшения в скобках")
	assert_eq(int(defender_rapier.effects.get("attack_bonus", 0)), 3, "атака +3")
	assert_eq(int(defender_rapier.effects.get("damage_bonus", 0)), 3, "урон +3")

	var mail := _base(db, "Кольчуга")
	var demon := _modifier(db, "Демонический доспех")
	mail.apply_modifier(ItemInstance.modifier_of(demon), demon)
	assert_eq(mail.name, "Кольчуга +1 (Демонический доспех)", "демонический доспех")
	assert_eq(int(mail.effects.get("ac_bonus", 0)), 1, "КД +1")
	assert_true(mail.effects.get("ac_base") != null, "база КД доспеха сохранена")

	var shield := _base(db, "Щит")
	var living := _modifier(db, "Живой щит")
	shield.apply_modifier(ItemInstance.modifier_of(living), living)
	assert_eq(shield.name, "Щит (Живой щит)", "улучшение щита")
	assert_true(shield.attunement, "настройка щита сохранена")

	var flame := _modifier(db, "Язык пламени")
	var sword := _base(db, "Рапира")
	sword.apply_modifier(ItemInstance.modifier_of(flame), flame)
	assert_eq(sword.name, "Рапира (Язык пламени)", "именованное улучшение")

	var lucky := _modifier(db, "Клинок удачи")
	var charged := _base(db, "Рапира")
	charged.apply_modifier(ItemInstance.modifier_of(lucky), lucky)
	assert_eq(charged.name, "Рапира +1 (Клинок удачи)", "бонус и название")
	assert_eq(int(charged.charges.get("max", 0)), 3, "заряды улучшения перешли предмету")
	return true


func test_modifiers_are_reusable() -> bool:
	var db := _db()
	var vicious := _modifier(db, "Жестокое оружие")
	for base_name in ["Рапира", "Кинжал"]:
		var item := _base(db, base_name)
		item.apply_modifier(ItemInstance.modifier_of(vicious), vicious)
		assert_true(item.name.begins_with("Жесток"), "улучшение применено к «%s»" % base_name)
	assert_false(db.find_exact("Жестокое оружие").is_empty(),
			"улучшение остаётся в библиотеке и не расходуется")
	return true


func test_touch_focus_disables_auto_keyboard() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var edit := LineEdit.new()
	tree.root.add_child(edit)
	TouchFocus.attach(edit)
	assert_false(edit.virtual_keyboard_enabled, "клавиатура не всплывает при фокусе")
	var text := TextEdit.new()
	tree.root.add_child(text)
	TouchFocus.attach(text)
	assert_false(text.virtual_keyboard_enabled, "TextEdit тоже ждёт тапа")
	tree.root.remove_child(edit)
	edit.free()
	tree.root.remove_child(text)
	text.free()
	return true


func test_variant_survives_named_improvement() -> bool:
	var db := _db()
	var item := _base(db, "Рапира")
	item.set_magic_bonus(2)
	var vicious := _modifier(db, "Жестокое оружие")
	item.apply_modifier(ItemInstance.modifier_of(vicious), vicious)
	assert_true(item.can_select_magic_bonus(),
			"после именованного улучшения выбор +N остаётся")
	item.set_magic_bonus(3)
	assert_true(item.name.contains("Жесток"), "именованное улучшение в имени сохранено")
	assert_true(item.name.ends_with("+3"), "номер варианта обновлён")
	assert_eq(int(item.effects.get("attack_bonus", 0)), 3, "числовой бонус ровно +3")

	var tree := Engine.get_main_loop() as SceneTree
	var card: Node = load("res://scenes/item_card.tscn").instantiate()
	tree.root.add_child(card)
	card.call("open_edit", item)
	var buttons: Array = []
	_collect_buttons(card, buttons)
	var labels: Array = []
	for button in buttons:
		labels.append(str((button as Button).text))
	assert_true(labels.has("+1") and labels.has("+2") and labels.has("+3"),
			"кнопки +N видны в редакторе после улучшения")
	tree.root.remove_child(card)
	card.free()
	return true


func test_standard_item_edit_is_local() -> bool:
	var db := _db()
	var item := _base(db, "Рапира")
	item.set_magic_bonus(2)
	var tree := Engine.get_main_loop() as SceneTree
	var card: Node = load("res://scenes/item_card.tscn").instantiate()
	tree.root.add_child(card)
	card.call("open_edit", item)
	var name_edit: LineEdit = card.get("_edit_name")
	name_edit.text = "Моя рапира"
	card.call("_save_editor")
	assert_eq(item.name, "Моя рапира +2", "правка имени сохраняет вариант")
	assert_eq(int(item.effects.get("attack_bonus", 0)), 2, "бонус не удвоился")
	assert_false(App.item_db.find_exact("Моя рапира +2").size() > 0,
			"в словарь правка не попала")
	assert_false(App.item_db.find_exact("Рапира").is_empty(),
			"запись словаря не изменилась")
	tree.root.remove_child(card)
	card.free()
	return true


func _remove(path: String) -> void:
	var directory := DirAccess.open("user://")
	if directory != null and directory.file_exists(path.get_file()):
		directory.remove(path.get_file())


func _modifier_accepts_name(db: ItemDB, mod_name: String, base_name: String) -> bool:
	var mod_entry := db.find_exact(mod_name)
	var base_entry := db.find_exact(base_name)
	if mod_entry.is_empty() or base_entry.is_empty():
		return false
	return ItemInstance.modifier_accepts_db(ItemInstance.modifier_of(mod_entry),
			base_entry)


func test_concrete_base_filters_and_formulas() -> bool:
	var db := _db()
	assert_true(_modifier_accepts_name(db, "Защитник", "Рапира"), "защитник — меч")
	assert_false(_modifier_accepts_name(db, "Защитник", "Дубинка"),
			"защитник не дубинка")
	assert_true(_modifier_accepts_name(db, "Колотушки кающегося", "Кастет"),
			"колотушки — кастет")
	assert_false(_modifier_accepts_name(db, "Колотушки кающегося", "Рапира"),
			"колотушки не меч")
	assert_true(_modifier_accepts_name(db, "Крыло дракона", "Длинный лук"),
			"крыло — лук")
	assert_false(_modifier_accepts_name(db, "Крыло дракона", "Рапира"),
			"крыло не меч")
	assert_true(_modifier_accepts_name(db, "Панцирный доспех разума", "Латы"),
			"панцирный — тяжёлый доспех")
	assert_false(_modifier_accepts_name(db, "Панцирный доспех разума",
			"Кожаный доспех"), "панцирный не лёгкий доспех")
	var giant := db.find_exact("Убийца великанов")
	assert_true(ItemInstance.modifier_of(giant).is_empty(),
			"убийца великанов — самостоятельный двуручный меч")
	assert_true(str(giant.get("formula", "")).begins_with("2к6"),
			"убийца великанов использует кость двуручного меча")
	assert_true(_modifier_accepts_name(db, "Клинок удачи", "Рапира"),
			"клинок — меч")
	assert_false(_modifier_accepts_name(db, "Клинок удачи", "Дубинка"),
			"клинок не дубинка")

	for entry_name in ["Зловещий Коготь", "Осудитель", "Тинкертоп Болтбластер 1000",
			"Топазовый аннигилятор", "Укус зимы", "Бедренная кость святой Марковии"]:
		var entry := db.find_exact(entry_name)
		assert_false(entry.is_empty(), "есть «%s»" % entry_name)
		assert_true(ItemInstance.modifier_of(entry).is_empty(),
				"«%s» — самостоятельный предмет" % entry_name)
		assert_true(str(entry.get("formula", "")).begins_with("1к"),
				"«%s»: формула базы в формуле" % entry_name)

	var solar := db.find_exact("Солнечный клинок")
	assert_true(str(solar.get("formula", "")).contains("+2 к атаке и урону"),
			"базовая кость не съела бонус +2")
	assert_eq(int(solar.get("effects", {}).get("attack_bonus", 0)), 2,
			"бонус атаки в эффектах сохранён")
	assert_eq(int(solar.get("effects", {}).get("damage_bonus", 0)), 2,
			"бонус урона в эффектах сохранён")
	var claw := db.find_exact("Зловещий Коготь")
	assert_true(str(claw.get("formula", "")).contains("+1 к атаке и урону"),
			"у кинжала сохранился +1")

	var oil := db.find_exact("Масло остроты")
	assert_eq(str(oil.get("category", "")), "consumable", "масло — расходник")
	assert_true(bool(oil.get("consumable")), "масло расходуется")
	assert_true(ItemInstance.modifier_of(oil).is_empty(), "масло не улучшение")

	var ammo := db.find_exact("Боеприпасы кровавого искателя")
	assert_eq(str(ammo.get("category", "")), "ammo", "кровавый искатель — боеприпас")
	assert_true(ItemInstance.modifier_of(ammo).is_empty(),
			"кровавый искатель — самостоятельный боеприпас")

	assert_true(_modifier_accepts_name(db, "Лук скрещенных звезд", "Длинный лук"),
			"лук скрещенных звезд — лук")
	assert_true(_modifier_accepts_name(db, "Лук скрещенных звезд",
			"Арбалет, лёгкий"), "лук скрещенных звезд — арбалет")
	assert_false(_modifier_accepts_name(db, "Лук скрещенных звезд", "Рапира"),
			"лук скрещенных звезд не меч")
	var demon := db.find_exact("Демонический доспех")
	assert_eq(str(ItemInstance.modifier_of(demon).get("target", "")), "armor",
			"демонический доспех — улучшение брони")
	assert_eq(int(demon.get("effects", {}).get("ac_bonus", 0)), 1,
			"демонический доспех даёт +1 КД")
	assert_eq(int(demon.get("effects", {}).get("attack_bonus", 0)), 0,
			"демонический доспех не даёт атаку")
	var agony := db.find_exact("Агония")
	assert_true(ItemInstance.modifier_of(agony).is_empty(), "Агония — цеп")
	assert_true(str(agony.get("formula", "")).begins_with("1к8"),
			"Агония использует кость цепа")
	var dart := db.find_exact("Дротик")
	assert_true(str(dart.get("formula", "")).begins_with("1 (колющий)"),
			"дротик наносит 1, а не к4")
	var shard_rapier := db.find_exact("Осколок истинного льда (рапира)")
	var shard_dagger := db.find_exact("Осколок истинного льда (кинжал)")
	assert_false(shard_rapier.is_empty() and shard_dagger.is_empty(),
			"Осколки Истинного льда разделены на два предмета")
	if not shard_rapier.is_empty() and not shard_dagger.is_empty():
		assert_true(str(shard_rapier.get("formula", "")).contains("+3 к атаке"),
				"рапира-осколок +3")
		assert_true(str(shard_dagger.get("formula", "")).contains("+3 к атаке"),
				"кинжал-осколок +3")

	var talisman := db.find_exact("Талисман чистого добра")
	assert_true(bool(talisman.get("focus")), "талисман — фокусировка")
	assert_true(ItemInstance.modifier_of(talisman).is_empty(),
			"талисман — самостоятельный предмет")
	return true
