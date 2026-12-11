extends "res://tests/test_case.gd"
## v1.15: словарь заклинаний, подклассы, подготовка, книга волшебника,
## известные заклинания и подсказка уровня.

const REFERENCE := "res://tools/api_classes_reference.json"
const SPELLS := "res://data/spells.json"
const CLASSES := "res://data/classes.json"
const APP_CLASSES := [
	"barbarian", "bard", "wizard", "cleric", "druid", "fighter", "monk",
	"paladin", "ranger", "artificer", "rogue", "sorcerer", "warlock",
]


func _load_json(path: String) -> Variant:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _classes_root() -> Dictionary:
	var parsed: Variant = _load_json(CLASSES)
	return parsed if parsed is Dictionary else {}


func _class_info(class_id: String) -> Dictionary:
	var root := _classes_root()
	var classes: Variant = root.get("classes", {})
	if classes is Dictionary:
		var info: Variant = classes.get(class_id, {})
		if info is Dictionary:
			return info
	return {}


func test_spells_dictionary_loads() -> bool:
	var parsed: Variant = _load_json(SPELLS)
	assert_true(parsed is Array, "data/spells.json — массив")
	if not (parsed is Array):
		return true
	var spells: Array = parsed
	assert_true(spells.size() > 900, "заклинаний больше 900: %d" % spells.size())
	var ids := {}
	var classes_root := _classes_root()
	var known_classes: Dictionary = classes_root.get("classes", {})
	var known_subclasses := {}
	for class_id in known_classes.keys():
		for entry in known_classes[class_id].get("subclasses", []):
			known_subclasses[str(entry.get("id", ""))] = true
	var bad_class := ""
	var bad_subclass := ""
	var broken := ""
	for raw in spells:
		if not (raw is Dictionary):
			broken = "запись не объект"
			continue
		var spell_id := str(raw.get("id", ""))
		if spell_id.is_empty() or str(raw.get("name", "")).is_empty() \
				or int(raw.get("level", -1)) < 0:
			broken = spell_id
		if ids.has(spell_id):
			broken = "дубликат id " + spell_id
		ids[spell_id] = true
		for class_id in raw.get("classes", []):
			if not known_classes.has(str(class_id)):
				bad_class = "%s → %s" % [spell_id, class_id]
		for subclass_id in raw.get("subclasses", []):
			if not known_subclasses.has(str(subclass_id)):
				bad_subclass = "%s → %s" % [spell_id, subclass_id]
	assert_eq(broken, "", "у каждой записи есть id/name/level, без дублей")
	assert_eq(bad_class, "", "классы заклинаний известны")
	assert_eq(bad_subclass, "", "подклассы заклинаний известны")
	var spell_db := SpellDB.new()
	assert_true(spell_db.load_file(), "SpellDB загружает словарь")
	assert_true(spell_db.count() > 900, "SpellDB видит все заклинания")
	assert_true(spell_db.validate().is_empty(), "SpellDB не находит ошибок")
	return true


func test_class_names_match_api_reference() -> bool:
	var reference: Variant = _load_json(REFERENCE)
	assert_true(reference is Dictionary, "эталон классов читается")
	if not (reference is Dictionary):
		return true
	var mismatched := ""
	for class_id in APP_CLASSES:
		var api: Dictionary = reference.get(class_id, {})
		var info := _class_info(class_id)
		if str(info.get("name", "")) != str(api.get("name_rus", "")):
			mismatched = "%s: %s ≠ %s" % [class_id, info.get("name", ""),
					api.get("name_rus", "")]
		var build := {}
		for entry in info.get("subclasses", []):
			build[str(entry.get("id", ""))] = str(entry.get("name", ""))
		for archetype in api.get("archetypes", []):
			var sub_id := "%s/%s" % [class_id,
					str(archetype.get("url", "")).rsplit("/", 1)[-1]]
			if build.get(sub_id, "") != str(archetype.get("rus", "")):
				mismatched = "%s: %s ≠ %s" % [sub_id, build.get(sub_id, ""),
						archetype.get("rus", "")]
	assert_eq(mismatched, "", "названия классов и подклассов дословно из API")
	return true


func test_classes_are_exactly_thirteen_without_sidekick() -> bool:
	var root := _classes_root()
	var classes: Dictionary = root.get("classes", {})
	assert_eq(classes.size(), APP_CLASSES.size(), "в приложении ровно 13 классов")
	for class_id in classes.keys():
		assert_false(str(class_id).contains("sidekick"), "sidekick отсутствует: " + str(class_id))
		assert_true(APP_CLASSES.has(str(class_id)), "класс разрешён: " + str(class_id))
	return true


func test_prepared_limit_and_always_prepared() -> bool:
	var stats := {"str": 10, "dex": 10, "con": 10, "int": 16, "wis": 16, "cha": 10}
	assert_eq(Rules.class_prepared_limit("cleric", 5, stats), 8,
			"жрец 5 + мод. Мудрости 3")
	assert_eq(Rules.class_prepared_limit("wizard", 1, stats), 4,
			"волшебник 1 + мод. Интеллекта 3")
	assert_eq(Rules.class_prepared_limit("bard", 5, stats), -1,
			"у барда лимита подготовки нет")
	assert_eq(Rules.class_prepared_limit("paladin", 5, stats), -1,
			"паладин — известный кастер, лимита подготовки нет")
	assert_eq(Rules.class_prepared_limit("wizard", 1,
			{"wis": 8, "int": 8, "cha": 8}), 1, "лимит не ниже 1")

	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("wizard", 5)
	App.character.stats["int"] = 16
	var prepared := App.character.spell_list("prepared", "wizard")
	var fixed := App.always_prepared("wizard")
	assert_true(fixed.is_empty(), "у волшебника без подкласса закреплённых нет")
	var before := App.prepared_count("wizard")
	assert_eq(before, prepared.size(), "счётчик без закреплённых равен списку")
	App.character = saved
	return true


func test_wizard_prepared_only_from_book() -> bool:
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("wizard", 5)
	App.character.stats["int"] = 16
	App.character.spellbook = {"wizard": ["fireball"]}
	App.character.prepared = {"wizard": ["fireball"]}
	assert_true(App.spell_available_for("wizard", App.spell_by_id("fireball")),
			"огненный шар доступен волшебнику")
	## Заклинание 9 уровня недоступно волшебнику 5 уровня.
	assert_false(App.spell_available_for("wizard", App.spell_by_id("wish")),
			"заклинание выше максимума недоступно")
	assert_true(App.toggle_spellbook("wizard", "magic_missile"),
			"запись в книгу добавляет заклинание")
	assert_true(App.character.has_spell("spellbook", "wizard", "magic_missile"),
			"заклинание в книге")
	## Подготовка без записи в книгу запрещена.
	var unlisted := ""
	for raw in App.spell_library_entries():
		if raw is Dictionary and str(raw.get("classes", [])).contains("wizard") \
				and int(raw.get("level", 0)) > 0 and int(raw.get("level", 0)) <= 5 \
				and not App.character.has_spell("spellbook", "wizard", str(raw.get("id", ""))):
			unlisted = str(raw.get("id", ""))
			break
	if not unlisted.is_empty():
		assert_false(App.toggle_spell_prepared("wizard", unlisted),
				"подготовка без книги запрещена")
	App.character = saved
	return true


func test_known_spells_filtered_and_level_hint_once() -> bool:
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("bard", 3)
	App.character.stats["cha"] = 16
	var available_entry := {}
	for raw in App.spell_library_entries():
		if raw is Dictionary and int(raw.get("level", -1)) == 1 \
				and str(raw.get("classes", [])).contains("bard"):
			available_entry = raw
			break
	assert_false(available_entry.is_empty(), "есть заклинание 1 уровня барда")
	if not available_entry.is_empty():
		assert_true(App.toggle_spell_known("bard", str(available_entry.get("id", ""))),
				"заклинание добавлено в известные")
		assert_true(App.character.has_spell("known", "bard",
				str(available_entry.get("id", ""))), "известное сохранено")
	## Подсказка уровня появляется один раз: отметка снимает ожидание.
	assert_true(App.pending_spell_levels().has("bard"), "подсказка нужна после выбора класса")
	App.mark_spell_levels_seen()
	assert_false(App.pending_spell_levels().has("bard"), "повторно подсказка не появляется")
	App.character.set_class_level("bard", 4)
	assert_true(App.pending_spell_levels().has("bard"), "новый уровень снова просит подсказку")
	App.mark_spell_levels_seen()
	assert_false(App.pending_spell_levels().has("bard"), "и снова только один раз")
	App.character = saved
	return true


func test_multiclass_spell_levels() -> bool:
	assert_eq(Rules.class_spell_max_level("wizard", 5, {}), 3,
			"волшебник 5 → 3-й уровень заклинаний")
	assert_eq(Rules.class_spell_max_level("paladin", 5, {}), 2,
			"паладин 5 → 2-й уровень (половинный)")
	assert_eq(Rules.class_spell_max_level("warlock", 9, {}), 5,
			"колдун 9 → 5-й уровень договора")
	assert_eq(Rules.class_spell_max_level("fighter", 5, {}), 0,
			"воин без подкласса не кастер")
	assert_eq(Rules.class_spell_max_level("fighter", 12,
			{"fighter": "fighter/eldritch_knight"}), 2,
			"мистический рыцарь 12 → 2-й уровень")
	## Общий пул ячеек мультикласса не расширяет список класса.
	var slots := Rules.spell_slots({"wizard": 1, "cleric": 5})
	assert_true(int(slots[2]) > 0, "общий пул даёт ячейки 3-го круга")
	assert_eq(Rules.class_spell_max_level("wizard", 1, {}), 1,
			"волшебник 1 всё равно видит только 1-й уровень")
	return true


func test_old_save_migrates_third_caster() -> bool:
	var payload := {
		"name": "Старый рыцарь",
		"classes": {"fighter": 7, "rogue": 3},
		"third_caster": {"eldritch_knight": 7, "arcane_trickster": 3},
		"stats": {"str": 16, "dex": 12, "con": 14, "int": 14, "wis": 10, "cha": 8},
		"resources": [], "slots_used": [1, 0, 0, 0, 0, 0, 0, 0, 0],
	}
	var restored := CharacterState.from_dict(payload)
	assert_eq(restored.subclass_of("fighter"), "fighter/eldritch_knight",
			"уровень EK мигрировал в подкласс воина")
	assert_eq(restored.subclass_of("rogue"), "rogue/arcane_trickster",
			"уровень AT мигрировал в подкласс плута")
	assert_eq(restored.class_level("fighter"), 7, "уровни не потеряны")
	assert_eq(int(restored.slots_used[0]), 1, "потраченные ячейки не потеряны")
	assert_true(Rules.spell_slots(restored.classes, restored.class_subclasses)[0] >= 2,
			"ячейки третьего кастера считаются по подклассу")
	return true


func test_always_prepared_from_subclass() -> bool:
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("cleric", 5)
	App.character.set_class_subclass("cleric", "cleric/light")
	var fixed := App.always_prepared("cleric")
	assert_true(fixed.has("fireball"), "домен Света даёт огненный шар")
	assert_true(fixed.has("burning_hands"), "домен Света даёт огненные ладони")
	assert_true(App.prepared_count("cleric") == 0, "закреплённые не входят в счётчик")
	assert_false(App.toggle_spell_prepared("cleric", "fireball"),
			"закреплённое нельзя снять с подготовки")
	App.character = saved
	return true


func test_subclass_spells_filter_by_class_level() -> bool:
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("cleric", 3)
	App.character.set_class_subclass("cleric", "cleric/light")
	var level_three := App.always_prepared("cleric")
	assert_true(level_three.has("burning_hands"), "домен 1 уровня доступен жрецу 3")
	assert_true(level_three.has("scorching_ray"), "домен 3 уровня доступен жрецу 3")
	assert_false(level_three.has("fireball"),
			"домен 5 уровня не доступен жрецу 3 (фильтр по уровню класса)")
	App.character.set_class_level("cleric", 5)
	assert_true(App.always_prepared("cleric").has("fireball"),
			"на 5 уровне домен 5 круга появляется")
	App.character = saved
	return true


func test_cantrip_and_known_limits() -> bool:
	assert_eq(Rules.class_cantrips_limit("wizard", 1), 3, "волшебник 1 — 3 заговора")
	assert_eq(Rules.class_cantrips_limit("bard", 1), 2, "бард 1 — 2 заговора")
	assert_eq(Rules.class_cantrips_limit("warlock", 1), 2, "колдун 1 — 2 заговора")
	assert_eq(Rules.class_cantrips_limit("paladin", 5), 0, "у паладина заговоров нет")
	assert_eq(Rules.class_known_limit("bard", 1), 4, "бард 1 — 4 известных")
	assert_eq(Rules.class_known_limit("sorcerer", 1), 2, "чародей 1 — 2 известных")
	assert_eq(Rules.class_known_limit("warlock", 1), 2, "колдун 1 — 2 известных")
	assert_eq(Rules.class_known_limit("ranger", 2), 2, "следопыт 2 — 2 известных")
	assert_eq(Rules.class_known_limit("paladin", 5), -1,
			"у паладина лимита известных нет")
	assert_eq(Rules.class_known_limit("fighter", 3,
			"fighter/eldritch_knight"), 3, "EK 3 — 3 известных")
	assert_eq(Rules.class_known_limit("fighter", 20,
			"fighter/eldritch_knight"), 13, "EK 20 — 13 известных")
	assert_eq(Rules.class_known_limit("rogue", 20,
			"rogue/arcane_trickster"), 13, "AT 20 — 13 известных")
	assert_eq(Rules.class_cantrips_limit("fighter", 10,
			"fighter/eldritch_knight"), 3, "EK 10 — 3 заговора")
	assert_eq(Rules.class_cantrips_limit("rogue", 20,
			"rogue/arcane_trickster"), 4, "AT 20 — 4 заговора")
	return true


func test_cantrips_do_not_count_as_prepared() -> bool:
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("wizard", 5)
	App.character.stats["int"] = 16
	var cantrip := ""
	for entry in App.spell_library_entries():
		if entry is Dictionary and int(entry.get("level", -1)) == 0 \
				and str(entry.get("classes", [])).contains("wizard"):
			cantrip = str(entry.get("id", ""))
			break
	assert_false(cantrip.is_empty(), "есть заговор волшебника")
	if not cantrip.is_empty():
		var before := App.prepared_count("wizard")
		assert_true(App.toggle_spell_prepared("wizard", cantrip),
				"заговор волшебника добавляется в подготовку")
		assert_eq(App.prepared_count("wizard"), before,
				"заговор не входит в счётчик подготовки")
		assert_eq(App.cantrips_count("wizard"), 1, "счётчик заговоров видит заговор")
		assert_true(App.spell_limits_text("wizard").contains("Заговоры"),
				"лимиты показывают заговоры")
		assert_true(App.toggle_spell_prepared("wizard", cantrip),
				"заговор снимается с подготовки")
		assert_eq(App.cantrips_count("wizard"), 0, "счётчик заговоров обнулился")
	App.character = saved
	return true


func test_known_limit_text_excludes_cantrips() -> bool:
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("bard", 1)
	var cantrip := ""
	var leveled := ""
	for entry in App.spell_library_entries():
		if not (entry is Dictionary):
			continue
		if not str(entry.get("classes", [])).contains("bard"):
			continue
		var level := int(entry.get("level", -1))
		if level == 0 and cantrip.is_empty():
			cantrip = str(entry.get("id", ""))
		elif level == 1 and leveled.is_empty():
			leveled = str(entry.get("id", ""))
	assert_false(cantrip.is_empty(), "есть заговор барда")
	assert_false(leveled.is_empty(), "есть заклинание 1 уровня барда")
	if not cantrip.is_empty() and not leveled.is_empty():
		App.character.add_spell("known", "bard", cantrip)
		App.character.add_spell("known", "bard", leveled)
		assert_eq(App.known_spell_count("bard"), 1,
				"заговор не входит в известные заклинания 1+")
		var text := App.spell_limits_text("bard")
		assert_true(text.contains("Известно 1/4"),
				"лимит известных считает только заклинания 1+")
		assert_true(text.contains("Заговоры 1/2"),
				"заговоры показаны отдельно")
	App.character = saved
	return true


func test_paladin_is_known_caster() -> bool:
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("paladin", 5)
	App.character.stats["cha"] = 16
	assert_eq(App.prepared_limit("paladin"), -1, "у паладина нет лимита подготовки")
	assert_false(App.uses_preparation("paladin"), "паладин — известный кастер")
	assert_true(App.spell_max_level("paladin") >= 2, "паладин 5 видит 2-й уровень")
	var chosen := ""
	for entry in App.spell_library_entries():
		if entry is Dictionary and int(entry.get("level", 0)) == 1 \
				and str(entry.get("classes", [])).contains("paladin"):
			chosen = str(entry.get("id", ""))
			break
	assert_false(chosen.is_empty(), "есть заклинание паладина 1 уровня")
	if not chosen.is_empty():
		assert_true(App.toggle_spell_known("paladin", chosen),
				"заклинание добавляется в известные")
		assert_true(App.character.has_spell("known", "paladin", chosen),
				"известное паладина сохранено")
		assert_false(App.toggle_spell_prepared("paladin", chosen),
				"подготовка для паладина недоступна")
	App.character = saved
	return true


func test_warlock_subclass_is_expanded_not_always_prepared() -> bool:
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("warlock", 5)
	App.character.set_class_subclass("warlock", "warlock/archfey")
	assert_eq(App.always_prepared("warlock"), [],
			"заклинания Архифеи не закреплены")
	assert_eq(Rules.subclass_spells("warlock", "warlock/archfey", 20), [],
			"SPELL_LEVEL не попадает в always_prepared")
	var entry := Rules.subclass_entry("warlock", "warlock/archfey")
	assert_eq(str(entry.get("level_type", "")), "SPELL_LEVEL",
			"тип таблицы Архифеи — SPELL_LEVEL")
	var expanded: Variant = entry.get("expanded", {})
	assert_true(expanded is Dictionary and not (expanded as Dictionary).is_empty(),
			"расширение списка сохранено отдельно")
	var chosen := ""
	if expanded is Dictionary:
		for key in expanded.keys():
			var values: Variant = expanded[key]
			if values is Array and not (values as Array).is_empty():
				chosen = str(values[0])
				break
	assert_false(chosen.is_empty(), "в расширении есть заклинание")
	if not chosen.is_empty():
		assert_true(App.spell_available_for("warlock", App.spell_by_id(chosen)),
				"заклинание покровителя доступно колдуну")
	assert_eq(App.prepared_count("warlock"), 0,
			"расширение не учитывается как подготовка")
	App.character = saved
	return true


func test_manual_pinning() -> bool:
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("wizard", 5)
	App.character.stats["int"] = 16
	var spell_id := ""
	for entry in App.spell_library_entries():
		if entry is Dictionary and int(entry.get("level", 0)) == 1 \
				and str(entry.get("classes", [])).contains("wizard"):
			spell_id = str(entry.get("id", ""))
			break
	assert_false(spell_id.is_empty(), "есть доступное заклинание волшебника")
	if not spell_id.is_empty():
		var before := App.prepared_count("wizard")
		assert_true(App.toggle_spell_pinned("wizard", spell_id),
				"ручное закрепление работает")
		assert_true(App.is_spell_pinned("wizard", spell_id), "заклинание закреплено")
		assert_true(App.pinned_spells("wizard").has(spell_id),
				"закреплённые содержат запись")
		assert_eq(App.prepared_count("wizard"), before,
				"закреплённое не входит в счётчик подготовки")
		assert_false(App.toggle_spell_prepared("wizard", spell_id),
				"закреплённое нельзя подготовить без открепления")
		assert_true(App.toggle_spell_pinned("wizard", spell_id),
				"открепление работает")
		assert_false(App.is_spell_pinned("wizard", spell_id),
				"заклинание больше не закреплено")
	App.character = saved
	return true


func test_pinned_star_in_list() -> bool:
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("wizard", 5)
	App.character.stats["int"] = 16
	App.mark_spell_levels_seen()
	App.character.set_spell_list("prepared", "wizard", ["magic_missile"])
	App.character.set_spell_list("pinned", "wizard", ["magic_missile"])
	var tree := Engine.get_main_loop() as SceneTree
	var main: Node = load("res://scenes/main.tscn").instantiate()
	tree.root.add_child(main)
	App.changed.emit()
	var page: Node = main.find_child("SpellsPage", true, false)
	assert_not_null(page, "страница заклинаний есть")
	if page != null:
		var items: Array = page.call("_my_spells")
		var starred := false
		for item in items:
			if str((item["entry"] as Dictionary).get("id", "")) == "magic_missile" \
					and bool(item.get("always", false)):
				starred = true
		assert_true(starred, "закреплённое показано со звездой в «Моих»")
	tree.root.remove_child(main)
	main.free()
	App.character = saved
	return true


func test_library_default_class_filter_and_book_memory() -> bool:
	App.set_spell_book_filters([])
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("wizard", 5)
	var tree := Engine.get_main_loop() as SceneTree
	var popup := SpellBrowserPopup.new()
	popup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tree.root.add_child(popup)
	popup.open("Словарь", App.spell_library_entries(), "wizard")
	var selected: Dictionary = popup.get("_selected")
	var class_filter: Variant = selected.get("class", [])
	assert_true(class_filter is Array and (class_filter as Array).has("wizard"),
			"фильтр класса включён по умолчанию")
	popup.call("_on_filter_toggled", true, "book", "PHB")
	assert_true(App.spell_book_filters.has("PHB"),
			"выбранная книга запоминается")
	tree.root.remove_child(popup)
	popup.free()

	var again := SpellBrowserPopup.new()
	again.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tree.root.add_child(again)
	again.open("Словарь", App.spell_library_entries(), "wizard")
	var selected_again: Dictionary = again.get("_selected")
	var books: Variant = selected_again.get("book", [])
	assert_true(books is Array and (books as Array).has("PHB"),
			"книга восстановлена при повторном открытии")
	again.call("_clear_filters")
	assert_true(App.spell_book_filters.is_empty(),
			"сброс фильтров очищает память книг")
	tree.root.remove_child(again)
	again.free()
	App.set_spell_book_filters([])
	App.character = saved
	return true


func test_spell_level_block_shows_slot_count() -> bool:
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("wizard", 5)
	App.character.stats["int"] = 16
	App.mark_spell_levels_seen()
	App.character.set_spell_list("prepared", "wizard", ["magic_missile"])
	Rules.sync_character(App.character)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/spells_page.tscn").instantiate()
	tree.root.add_child(page)
	App.changed.emit()
	var list: VBoxContainer = page.get("_list_box")
	assert_true(list.get_child_count() > 0, "уровни заклинаний построены")
	if list.get_child_count() > 0:
		var rails: Array = list.get_child(0).find_children(
				"*", "HorizontalRail", true, false)
		assert_eq(rails.size(), 1, "справа от уровня — горизонтальная рельса")
		if rails.size() == 1:
			var rail := rails[0] as HorizontalRail
			assert_eq(rail.max_value, 4, "у рельсы 4 ячейки")
			assert_eq(rail.value, 4, "все ячейки свободны")
			## Значение применяется по отпусканию, а не во время движения.
			rail.set_value(2)
			assert_eq(App.character.slot_remaining(0, 4), 4,
					"до отпускания ячейки не списываются")
			rail.change_committed.emit(2)
			assert_eq(App.character.slot_remaining(0, 4), 2,
					"после отпускания списано две ячейки")
	tree.root.remove_child(page)
	page.free()
	App.character = saved
	return true


func test_library_highlights_prepared_spell() -> bool:
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("wizard", 5)
	App.mark_spell_levels_seen()
	App.character.set_spell_list("prepared", "wizard", ["magic_missile"])
	var tree := Engine.get_main_loop() as SceneTree
	var popup := SpellBrowserPopup.new()
	popup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tree.root.add_child(popup)
	popup.open("Словарь", App.spell_library_entries(), "wizard")
	var list: ItemList = popup.get("_list")
	var index := -1
	for position in list.item_count:
		var meta: Variant = list.get_item_metadata(position)
		if meta is Dictionary and str((meta as Dictionary).get("id", "")) == "magic_missile":
			index = position
			break
	assert_true(index >= 0, "подготовленное заклинание есть в списке")
	if index >= 0:
		assert_true(list.get_item_custom_bg_color(index).a > 0.0,
				"подготовленное заклинание подсвечено")
	tree.root.remove_child(popup)
	popup.free()
	App.character = saved
	return true


func test_subclass_visibility_by_class_level() -> bool:
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("wizard", 1)
	Rules.sync_character(App.character)
	var tree := Engine.get_main_loop() as SceneTree
	var main: Node = load("res://scenes/main.tscn").instantiate()
	tree.root.add_child(main)
	App.changed.emit()
	var settings: Node = main.find_child("SettingsPage", true, false)
	assert_not_null(settings, "страница настроек есть")
	if settings != null:
		var wizard_select: Button = settings.get("_subclass_selects").get("wizard")
		assert_true(wizard_select != null and not wizard_select.visible,
				"у волшебника 1 уровня выбора нет")
		settings.call("_bump_class", "wizard", 1)
		assert_true(wizard_select.visible, "на 2 уровне выбор появляется")
		assert_true((settings.get("_subclass_classes") as Array).has("wizard"),
				"волшебник попал в активные подклассы")
		settings.call("_bump_class", "cleric", 1)
		var cleric_select: Button = settings.get("_subclass_selects").get("cleric")
		assert_true(cleric_select != null and cleric_select.visible,
				"у жреца 1 уровня выбор есть")
		settings.call("_bump_class", "fighter", 2)
		var fighter_select: Button = settings.get("_subclass_selects").get("fighter")
		assert_true(fighter_select != null and not fighter_select.visible,
				"у воина 2 уровня выбора нет")
		settings.call("_bump_class", "fighter", 1)
		assert_true(fighter_select.visible, "у воина 3 уровня выбор появляется")
		App.set_class_subclass("wizard", "wizard/evocation")
		assert_eq(App.character.subclass_of("wizard"), "wizard/evocation",
				"подкласс выбран")
		settings.call("_bump_class", "wizard", -1)
		assert_eq(App.character.subclass_of("wizard"), "",
				"при снижении ниже порога подкласс сбрасывается")
		assert_false(wizard_select.visible, "и выбор скрывается")
	tree.root.remove_child(main)
	main.free()
	App.character = saved
	return true


func test_formulas_include_ability_modifier() -> bool:
	var db := SpellDB.new()
	assert_true(db.load_file(), "словарь заклинаний загружен")
	var cure := db.get_by_id("cure_wounds")
	assert_true(str(cure.get("formula", "")).contains("мод."),
			"лечение ран содержит модификатор")
	assert_true(str(cure.get("formula", "")).contains("лечение"),
			"и помечено как лечение")
	var shillelagh := db.get_by_id("shillelagh")
	assert_true(str(shillelagh.get("formula", "")).contains("мод."),
			"дубинка содержит модификатор")
	assert_true(str(shillelagh.get("formula", "")).contains("дробящий"),
			"дубинка содержит тип урона")
	var fireball := db.get_by_id("fireball")
	assert_eq(str(fireball.get("formula", "")), "8к6 огонь",
			"огненный шар без модификатора не изменился")
	var rolls: Variant = cure.get("damage", {}).get("rolls", [])
	assert_true(rolls is Array and not (rolls as Array).is_empty()
			and bool((rolls as Array)[0].get("abilityModifier", false)),
			"abilityModifier сохранён в данных")
	## Модификатор считается по характеристике класса, где взято заклинание.
	var character := CharacterState.new()
	character.classes = {"wizard": 5, "cleric": 5}
	character.stats["int"] = 16
	character.stats["wis"] = 12
	var wizard_text := Rules.spell_formula_text(cure, character, "wizard")
	var cleric_text := Rules.spell_formula_text(cure, character, "cleric")
	assert_false(wizard_text.contains("мод."), "«мод.» заменён числом")
	assert_true(wizard_text.contains("+ 3"), "волшебник: Инт 16 → +3")
	assert_true(cleric_text.contains("+ 1"), "жрец: Муд 12 → +1")
	return true


func test_settings_subclass_picker() -> bool:
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("wizard", 5)
	Rules.sync_character(App.character)
	var tree := Engine.get_main_loop() as SceneTree
	var main: Node = load("res://scenes/main.tscn").instantiate()
	tree.root.add_child(main)
	App.changed.emit()
	var settings: Node = main.find_child("SettingsPage", true, false)
	assert_not_null(settings, "страница настроек есть")
	if settings != null:
		var classes: Array = settings.get("_subclass_classes")
		assert_true(classes.has("wizard"), "для волшебника есть выбор подкласса")
		var options: Array = settings.get("_subclass_options").get("wizard", [])
		assert_true(options.has("wizard/evocation"),
				"в списке есть Школа Воплощения из API")
		App.set_class_subclass("wizard", "wizard/evocation")
		App.changed.emit()
		var select: Button = settings.get("_subclass_selects").get("wizard")
		assert_not_null(select, "кнопка подкласса создана")
		if select != null:
			assert_true(select.text.contains("Школа Воплощения"),
					"выбранный подкласс — точное имя API")
		settings.call("_open_subclass_picker", "wizard")
		var picker: Control = settings.get("_subclass_popup")
		assert_not_null(picker, "список подклассов открывается")
		if picker != null:
			var lists: Array = picker.find_children("*", "ItemList", true, false)
			assert_eq(lists.size(), 1, "подклассы в прокручиваемом списке")
			if lists.size() == 1:
				assert_true((lists[0] as ItemList).item_count > 1,
						"в списке все подклассы волшебника")
	tree.root.remove_child(main)
	main.free()
	App.character = saved
	return true


func test_library_empty_context_message() -> bool:
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	var tree := Engine.get_main_loop() as SceneTree
	var popup := SpellBrowserPopup.new()
	popup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tree.root.add_child(popup)
	popup.open("Словарь", App.spell_library_entries(), "")
	var hint: Label = popup.get("_context_hint")
	assert_not_null(hint, "сообщение о выборе класса создано")
	if hint != null:
		assert_true(hint.visible, "сообщение видно без класса")
		assert_eq(hint.text, "Выберите класс для действий", "текст сообщения")
		assert_true(hint.custom_minimum_size.x >= 200,
				"сообщение не нулевой ширины")
	var limits: Label = popup.get("_limits_label")
	assert_true(limits != null and not limits.visible,
			"строка лимитов скрыта без класса")
	tree.root.remove_child(popup)
	popup.free()
	App.character = saved
	return true


func test_spells_page_smoke() -> bool:
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("wizard", 5)
	App.character.set_class_subclass("wizard", "wizard/evocation")
	App.character.stats["int"] = 16
	App.character.spellbook = {"wizard": ["fireball", "magic_missile"]}
	App.character.prepared = {"wizard": ["fireball", "magic_missile"]}
	App.mark_spell_levels_seen()
	Rules.sync_character(App.character)

	var tree := Engine.get_main_loop() as SceneTree
	var main: Node = load("res://scenes/main.tscn").instantiate()
	tree.root.add_child(main)
	App.changed.emit()
	var page: Node = main.find_child("SpellsPage", true, false)
	assert_not_null(page, "вкладка «Заклинания» есть в оболочке")
	if page != null:
		var list_box: VBoxContainer = page.get("_list_box")
		assert_not_null(list_box, "список уровней построен")
		if list_box != null:
			assert_true(list_box.get_child_count() > 0, "контейнеры уровней не пусты")
			var levels_with_slots := 0
			for panel in list_box.get_children():
				if panel.get_child_count() == 0:
					continue
				var level_column: Node = panel.get_child(0)
				var rails: Array = level_column.find_children(
						"*", "HorizontalRail", true, false)
				for node in rails:
					assert_true((node as HorizontalRail).max_value > 0,
							"у рельсы ячеек есть деления")
					levels_with_slots += 1
			assert_true(levels_with_slots >= 2,
					"рельсы ячеек построены у уровней с ячейками")
		page.call("_open_dictionary", "wizard")
		var browser: Node = page.get("_browser")
		assert_not_null(browser, "словарь открывается")
		if browser != null:
			var limits: Label = browser.get("_limits_label")
			assert_not_null(limits, "строка лимитов в словаре есть")
			if limits != null:
				assert_true(limits.visible, "строка лимитов видна при открытии")
				assert_true(limits.text.contains("Подготовка"),
						"лимиты показывают подготовку волшебника")
				assert_true(limits.custom_minimum_size.x >= 200,
						"строка лимитов не нулевой ширины")
			browser.call("_refresh", "огненный")
			var list: ItemList = browser.get("_list")
			assert_true(list != null and list.item_count > 0,
					"поиск по словарю находит заклинания")
			browser.call("_on_filter_toggled", true, "level", "3")
			browser.call("_refresh", "")
			var all_level_three := true
			for index in range(0, list.item_count):
				var entry: Variant = list.get_item_metadata(index)
				if entry is Dictionary and int(entry.get("level", 0)) != 3:
					all_level_three = false
			assert_true(all_level_three, "фильтр уровня работает")
			browser.queue_free()
		page.call("_open_book")
		var book_browser: Node = page.get("_browser")
		assert_not_null(book_browser, "книга открывается")
		if book_browser != null:
			var book_list: ItemList = book_browser.get("_list")
			assert_eq(book_list.item_count, 2, "в книге только записанные заклинания")
			book_browser.queue_free()
		page.call("_create_custom_spell")
		var card: Node = null
		for child in page.get_children():
			if child is SpellCard:
				card = child
		assert_not_null(card, "редактор своего заклинания открыт")
		if card != null:
			var name_edit: LineEdit = card.get("_edit_name")
			var level_select: OptionButton = card.get("_edit_level")
			name_edit.text = "Искра теста"
			level_select.select(2)
			card.call("_save_editor")
			assert_eq(App.custom_spells.size(), 1, "своё заклинание сохранено")
			assert_eq(int(App.custom_spells[0].get("level", 0)), 2,
					"уровень своего заклинания сохранён")
			App.delete_custom_spell(str(App.custom_spells[0].get("id", "")))
			card.queue_free()
	tree.root.remove_child(main)
	main.free()
	App.character = saved
	return true


func test_preparation_over_limit_is_allowed() -> bool:
	var saved: CharacterState = App.character
	App.character = CharacterState.new()
	App.character.set_class_level("cleric", 5)
	App.character.stats["wis"] = 16
	var limit := App.prepared_limit("cleric")
	assert_eq(limit, 8, "лимит жреца 5 уровня")
	var added := 0
	for entry in App.spell_library_entries():
		if not (entry is Dictionary):
			continue
		if added >= limit + 1:
			break
		if int(entry.get("level", 0)) <= 0:
			continue
		if App.spell_available_for("cleric", entry):
			if App.toggle_spell_prepared("cleric", str(entry.get("id", ""))):
				added += 1
	assert_eq(added, limit + 1, "сверх лимита подготовка не блокируется")
	assert_eq(App.prepared_count("cleric"), limit + 1, "счётчик показывает больше лимита")
	App.character = saved
	return true
