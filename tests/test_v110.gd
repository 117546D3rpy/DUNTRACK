extends "res://tests/test_case.gd"
## v1.11: несколько персонажей-конфигураций, обмен валют, удаление при нуле,
## сортировка костей хитов, переименование ресурса волшебника и теги талисмана.


func _labels_under(node: Node, into: Array) -> void:
	for child in node.get_children():
		if child is Label:
			into.append(str((child as Label).text))
		_labels_under(child, into)


func _find_label_prefix(node: Node, prefix: String) -> Label:
	for child in node.get_children():
		if child is Label and str((child as Label).text).begins_with(prefix):
			return child
		var nested := _find_label_prefix(child, prefix)
		if nested != null:
			return nested
	return null


func test_profiles_add_switch_and_shared_settings() -> bool:
	var path := "user://test_v110_profiles.json"
	var app: Node = load("res://scripts/autoload/app.gd").new()
	app.character = CharacterState.new()
	app.inventory = InventoryState.new()
	app.ensure_profile()
	var first_id := str(app.active_profile_id)
	assert_false(app.character_started, "новый персонаж ещё не создан")
	app.start_character()
	assert_true(app.character_started, "кнопка «Создать персонажа» включает редактор")
	app.rename_active_profile("Айрин")
	app.character.hp_max = 30

	var second_id := str(app.add_profile())
	app.rename_active_profile("Борин")
	app.character.hp_max = 40
	assert_eq(app.profiles.size(), 2, "две конфигурации персонажей")
	assert_eq(app.profile_list()[1]["name"], "Борин", "имя второй конфигурации")

	assert_true(app.switch_profile(first_id), "переключение на первую")
	assert_eq(app.character.char_name, "Айрин", "имя первой сохранено")
	assert_eq(app.character.hp_max, 30, "данные первой сохранены")
	app.rail_spacing = 9
	app.coins_have_weight = false

	assert_true(app.save_to(path), "профили сохранены")
	var loaded: Node = load("res://scripts/autoload/app.gd").new()
	loaded.character = CharacterState.new()
	loaded.inventory = InventoryState.new()
	assert_true(loaded.load_game(path), "профили прочитаны")
	assert_eq(loaded.profiles.size(), 2, "обе конфигурации восстановлены")
	assert_eq(loaded.active_profile_name(), "Айрин", "активная конфигурация та же")
	assert_eq(loaded.rail_spacing, 9, "настройки приложения общие для профилей")
	assert_false(loaded.coins_have_weight, "масса монет — общая настройка")
	assert_true(loaded.switch_profile(second_id), "переключение на вторую после загрузки")
	assert_eq(loaded.character.hp_max, 40, "данные второй конфигурации на месте")
	assert_eq(loaded.character.char_name, "Борин", "имя второй сохранено")

	var directory := DirAccess.open("user://")
	if directory != null and directory.file_exists("test_v110_profiles.json"):
		directory.remove("test_v110_profiles.json")
	app.free()
	loaded.free()
	return true


func test_exchange_follows_srd() -> bool:
	assert_eq(Rules.exchange_amount(1, "gp", "sp"), 10, "1 зм = 10 см")
	assert_eq(Rules.exchange_amount(10, "sp", "gp"), 1, "10 см = 1 зм")
	assert_eq(Rules.exchange_amount(1, "pp", "gp"), 10, "1 пм = 10 зм")
	assert_eq(Rules.exchange_amount(1, "ep", "sp"), 5, "1 эм = 5 см")
	assert_eq(Rules.exchange_amount(5, "sp", "ep"), 1, "5 см = 1 эм")
	assert_eq(Rules.exchange_amount(1, "gp", "pp"), 0, "неполная платина не начисляется")
	assert_eq(Rules.exchange_amount(15, "gp", "pp"), 0, "15 зм — не 1 и не 2 пм")
	assert_eq(Rules.exchange_amount(20, "gp", "pp"), 2, "20 зм = 2 пм")
	assert_eq(Rules.exchange_amount(15, "gp", "sp"), 150, "15 зм = 150 см")
	assert_eq(Rules.exchange_cost(10, "gp", "sp"), 1, "10 см стоят 1 зм")
	assert_eq(Rules.exchange_step("gp", "sp"), 10, "шаг в поле «В»: 1 зм = 10 см")
	assert_eq(Rules.exchange_step("sp", "gp"), 1, "шаг не меньше единицы")
	assert_eq(Rules.exchange_step("ep", "sp"), 5, "1 эм = 5 см")
	assert_eq(Rules.exchange_step("pp", "gp"), 10, "1 пм = 10 зм")
	return true


func test_zero_quantity_deletes_item() -> bool:
	var saved_inventory := App.inventory
	var saved_character := App.character
	App.inventory = InventoryState.new()
	App.character = CharacterState.new()
	var item := ItemInstance.new()
	item.id = "t110_zero"
	item.name = "Стрела"
	item.category = "ammo"
	item.count = 1
	item.effects = ItemInstance.default_effects()
	App.inventory.add_item(item)

	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/inventory_page.tscn").instantiate()
	tree.root.add_child(page)
	page.call("_change_count", item.id, -1)
	assert_is_null(App.inventory.find_item(item.id), "предмет с нулём удалён")

	tree.root.remove_child(page)
	page.free()
	App.inventory = saved_inventory
	App.character = saved_character
	return true


func test_hit_dice_sorted_by_count_then_size() -> bool:
	var saved_character := App.character
	App.character = CharacterState.new()
	App.character.classes = {"wizard": 3, "cleric": 4, "fighter": 2, "barbarian": 1}
	Rules.sync_character(App.character)
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page)
	var box: HBoxContainer = page.get("_hit_dice_box")
	assert_not_null(box, "ряд костей создан")
	if box != null:
		var labels: Array = []
		for block in box.get_children():
			var block_labels: Array = []
			_labels_under(block, block_labels)
			if not block_labels.is_empty():
				labels.append(block_labels[0])
		assert_eq(labels, ["к8", "к6", "к10", "к12"],
				"больше костей левее; при равенстве крупнее кость")
	tree.root.remove_child(page)
	page.free()
	App.character = saved_character
	return true


func test_wizard_resource_and_talisman_tags() -> bool:
	var wizard := Rules.default_resources({"wizard": 1},
			{"str": 10, "dex": 10, "con": 10, "int": 10, "wis": 10, "cha": 10})
	var name := ""
	for entry in wizard:
		if str(entry.get("id", "")) == "cls:wizard:arcane_recovery":
			name = str(entry.get("name", ""))
	assert_eq(name, "Магическое восстановление", "ресурс волшебника переименован")

	var db := ItemDB.new()
	db.load_file()
	var talisman := db.find_exact("Талисман абсолютного зла")
	assert_false(talisman.is_empty(), "талисман есть в словаре")
	var tags: Array = talisman.get("tags", [])
	assert_false(tags.has("Муз. инструменты"), "талисман — не музыкальный инструмент")
	assert_true(tags.has("Снаряжение"), "талисман — снаряжение")
	return true


func test_empty_search_hides_suggestions() -> bool:
	var saved_inventory := App.inventory
	var saved_character := App.character
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/inventory_page.tscn").instantiate()
	tree.root.add_child(page)
	var grid: GridContainer = page.get("_suggest_grid")
	assert_not_null(grid, "сетка подсказок создана")
	if grid != null:
		page.call("_update_suggestions", "меч")
		page.call("_update_suggestions", "")
		assert_false(grid.visible, "очистка поля скрывает подсказки")
	tree.root.remove_child(page)
	page.free()
	App.inventory = saved_inventory
	App.character = saved_character
	return true


func test_empty_character_keeps_slots_and_stats() -> bool:
	var saved_character := App.character
	App.character = CharacterState.new()
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page)
	var slots: PanelContainer = page.get("_slots_panel")
	var stats: PanelContainer = page.get("_stats_panel")
	var exhaustion: HorizontalRail = page.get("_exhaustion_bar")
	assert_true(slots != null and not slots.visible,
			"блок ячеек скрыт, если заклинаний нет")
	assert_true(page.get("_empty_label") == null, "подсказки про класс больше нет")
	assert_true(stats != null and stats.visible, "истощение и спасброски видны без уровней")
	assert_not_null(exhaustion, "шкала истощения создана без уровней")
	tree.root.remove_child(page)
	page.free()
	App.character = saved_character
	return true


func test_implicit_named_improvements() -> bool:
	var db := ItemDB.new()
	db.load_file()
	var blade := db.find_exact("Клинок удачи")
	var armor := db.find_exact("Доспех Зефира")
	assert_false(ItemInstance.modifier_of(blade).is_empty(),
			"Клинок удачи — улучшение, а не самостоятельный предмет")
	assert_eq(str(ItemInstance.modifier_of(blade).get("target", "")), "weapon",
			"Клинок удачи применяется к оружию")
	assert_false(ItemInstance.modifier_of(armor).is_empty(),
			"Доспех Зефира — улучшение")
	assert_eq(str(ItemInstance.modifier_of(armor).get("target", "")), "armor",
			"Доспех Зефира применяется к доспеху")
	return true


func test_create_button_hides_profile_list_until_pressed() -> bool:
	var saved_character := App.character
	var saved_started := App.character_started
	App.character = CharacterState.new()
	App.character_started = false
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/settings_page.tscn").instantiate()
	tree.root.add_child(page)
	var profile_row: Control = page.get("_profile_row")
	var button: Button = page.get("_create_profile_button")
	var name_edit: LineEdit = page.get("_name_edit")
	assert_true(name_edit != null and name_edit.visible,
			"сначала видно поле имени")
	assert_true(profile_row != null and not profile_row.visible,
			"списка профилей до создания нет")
	assert_true(button != null and button.visible,
			"видна кнопка «Создать персонажа»")
	assert_true(button != null and button.disabled,
			"без имени создать персонажа нельзя")
	if name_edit != null:
		name_edit.text = "Айрин"
		page.call("_on_name_changed", "Айрин")
	assert_true(button != null and not button.disabled,
			"после ввода имени кнопка доступна")
	button.pressed.emit()
	assert_true(profile_row.visible, "после создания появился список профилей")
	assert_false(button.visible, "кнопка создания скрыта")
	assert_false(name_edit.visible, "поле имени скрыто после создания")
	assert_eq(name_edit.text, "Айрин", "введённое имя сохранено")

	## «+» → передумали → «Отмена»: профиль не создаётся.
	var add_button: Button = page.get("_add_profile_button")
	var cancel_button: Button = page.get("_cancel_new_profile_button")
	var profiles_before: int = App.profiles.size()
	if add_button != null:
		add_button.pressed.emit()
	assert_true(name_edit.visible, "«+» снова показывает поле имени")
	assert_false(profile_row.visible, "список скрыт при вводе имени")
	assert_true(cancel_button != null and cancel_button.visible,
			"видна кнопка отмены")
	if cancel_button != null:
		cancel_button.pressed.emit()
	assert_true(profile_row.visible, "отмена возвращает список")
	assert_false(name_edit.visible, "после отмены поле имени скрыто")
	assert_eq(App.profiles.size(), profiles_before,
			"отмена не создаёт новый профиль")
	tree.root.remove_child(page)
	page.free()
	App.character = saved_character
	App.character_started = saved_started
	return true


func test_profile_deletion_keeps_one_blank() -> bool:
	var app: Node = load("res://scripts/autoload/app.gd").new()
	app.character = CharacterState.new()
	app.inventory = InventoryState.new()
	app.ensure_profile()
	var first := str(app.active_profile_id)
	app.start_character()
	app.rename_active_profile("Айрин")
	var second := str(app.add_named_profile("Борин"))
	assert_eq(app.profiles.size(), 2, "две конфигурации перед удалением")
	assert_true(app.switch_profile(first), "переключение на первую")
	assert_true(app.delete_profile(first), "первая удалена")
	assert_eq(app.profiles.size(), 1, "осталась одна конфигурация")
	assert_eq(app.character.char_name, "Борин", "активной стала вторая")

	assert_true(app.delete_profile(second), "последняя удалена")
	assert_eq(app.profiles.size(), 1, "вместо последней создан пустой профиль")
	assert_false(app.character_started, "пустой профиль считается несозданным")
	assert_eq(app.character.char_name, "", "имя пустое")
	assert_true(app.character.classes.is_empty(), "классов нет")
	app.free()
	return true


func test_exchange_source_rounds_down_to_division() -> bool:
	var saved_inventory := App.inventory
	var saved_character := App.character
	App.inventory = InventoryState.new()
	App.character = CharacterState.new()
	App.inventory.money["gp"] = 100
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/inventory_page.tscn").instantiate()
	tree.root.add_child(page)
	page.set("_exchange_currencies", ["gp", "pp"])
	page.call("_open_exchange")
	var edit: LineEdit = page.get("_exchange_amount_edit")
	var target: LineEdit = page.get("_exchange_target_edit")
	assert_not_null(edit, "поле «Из» создано")
	assert_not_null(target, "поле «В» создано")
	if edit != null:
		edit.text = "15"
		page.call("_on_exchange_amount_changed", "15")
		assert_eq(int(page.get("_exchange_amount")), 10,
				"15 зм округляются вниз до 10")
		assert_eq(target.text, "1", "10 зм = 1 пм")
		page.call("_commit_exchange_amount")
		assert_eq(edit.text, "10", "в поле остаётся округлённая сумма")
	tree.root.remove_child(page)
	page.free()
	App.inventory = saved_inventory
	App.character = saved_character
	return true


func test_coin_weight_can_be_disabled() -> bool:
	var inventory := InventoryState.new()
	inventory.money["cp"] = 50
	assert_true(is_equal_approx(inventory.money_weight(), 1.0),
			"50 монет весят 1 фнт")
	assert_true(is_equal_approx(inventory.total_weight(true), 1.0),
			"с включённой массой монеты входят в вес")
	assert_true(is_equal_approx(inventory.total_weight(false), 0.0),
			"без массы монеты ничего не весят")
	inventory.money["cp"] = 0
	return true


func test_delete_edge_zone_is_forgiving() -> bool:
	var saved_inventory := App.inventory
	App.inventory = InventoryState.new()
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/inventory_page.tscn").instantiate()
	tree.root.add_child(page)
	page.set("_pointer_global", Vector2(40.0, 400.0))
	assert_true(bool(page.call("_is_delete_hover")),
			"палец в зоне у левого края — удаление")
	page.set("_pointer_global", Vector2(220.0, 400.0))
	assert_false(bool(page.call("_is_delete_hover")),
			"середина экрана — не удаление")
	tree.root.remove_child(page)
	page.free()
	App.inventory = saved_inventory
	return true


func test_editor_has_charge_toggle_and_clearable_fields() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var card: Node = load("res://scenes/item_card.tscn").instantiate()
	tree.root.add_child(card)
	card.call("open_new", "Проверка")
	var name_edit: LineEdit = card.get("_edit_name")
	var charge_toggle: HorizontalRail = card.get("_edit_has_charges")
	var charges_row: Control = card.get("_edit_charges_row")
	assert_not_null(name_edit, "поле названия создано")
	assert_true(name_edit.select_all_on_focus,
			"при фокусе текст можно сразу удалить")
	assert_not_null(charge_toggle, "тумблер зарядов создан")
	assert_true(charges_row != null and not charges_row.visible,
			"без зарядов поле скрыто")
	if charge_toggle != null:
		charge_toggle.set_value(1)
		card.call("_update_charges_visibility")
	assert_true(charges_row.visible, "тумблер показывает поле зарядов")
	tree.root.remove_child(card)
	card.free()
	return true


func test_settings_coin_toggle_uses_rail_style() -> bool:
	var saved_started := App.character_started
	App.character_started = false
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/settings_page.tscn").instantiate()
	tree.root.add_child(page)
	var toggle: HorizontalRail = page.get("_coins_weight_rail")
	assert_not_null(toggle, "тумблер массы монет создан как рельса")
	if toggle != null:
		assert_eq(toggle.max_value, 1, "у тумблера два положения")
	tree.root.remove_child(page)
	page.free()
	App.character_started = saved_started
	return true


func test_exchange_duplicate_clears_field_and_zones_swap() -> bool:
	var saved_inventory := App.inventory
	App.inventory = InventoryState.new()
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/inventory_page.tscn").instantiate()
	tree.root.add_child(page)
	page.call("_open_exchange")
	var from_zone: Button = page.get("_exchange_from_zone")
	var to_zone: Button = page.get("_exchange_to_zone")

	# Верхний счётчик «зм» кинули в «В», где уже «зм» в «Из» — «Из» пустеет.
	page.set("_exchange_currencies", ["gp", "sp"])
	page.set("_chip_currency", "gp")
	page.set("_chip_from_slot", -1)
	page.call("_apply_currency_slot", 1)
	var currencies: Array = page.get("_exchange_currencies")
	assert_eq(currencies[0], "", "дубль очищает старое поле «Из»")
	assert_eq(currencies[1], "gp", "новая валюта встала в «В»")

	# Перетаскивание блока из «Из» в «В» меняет их местами.
	page.set("_exchange_currencies", ["gp", "sp"])
	page.set("_chip_currency", "gp")
	page.set("_chip_from_slot", 0)
	page.call("_apply_currency_slot", 1)
	currencies = page.get("_exchange_currencies")
	assert_eq(currencies[0], "sp", "после обмена в «Из» серебро")
	assert_eq(currencies[1], "gp", "после обмена в «В» золото")

	# Пустое поле показывает приглашение и блокирует обмен.
	page.set("_exchange_currencies", ["", "gp"])
	page.call("_refresh_exchange")
	assert_true(from_zone.text.contains("Перетащите"),
			"пустое поле показывает приглашение перетащить валюту")
	tree.root.remove_child(page)
	page.free()
	App.inventory = saved_inventory
	return true


func test_pact_label_matches_slot_captions() -> bool:
	var saved_character := App.character
	App.character = CharacterState.new()
	App.character.classes = {"wizard": 3, "warlock": 3}
	var tree := Engine.get_main_loop() as SceneTree
	var page: Node = load("res://scenes/tracker_page.tscn").instantiate()
	tree.root.add_child(page)
	var grid: HFlowContainer = page.get("_slots_grid")
	var pact_label := _find_label_prefix(page, "Договор")
	var slot_label := _find_label_prefix(grid, "1")
	assert_not_null(pact_label, "подпись договора создана")
	assert_not_null(slot_label, "подпись уровня ячеек создана")
	if pact_label != null and slot_label != null:
		assert_eq(pact_label.get_theme_color("font_color"),
				slot_label.get_theme_color("font_color"),
				"договор того же цвета, что номера уровней (не латунный)")
		assert_eq(pact_label.get_theme_font_size("font_size"),
				slot_label.get_theme_font_size("font_size"),
				"размер подписи как у номеров уровней")
		var rail: TrackerRail = null
		for child in pact_label.get_parent().get_children():
			if child is TrackerRail:
				rail = child
		assert_not_null(rail, "рельса договора создана")
		if rail != null:
			assert_eq(rail.size_flags_horizontal, Control.SIZE_SHRINK_CENTER,
					"рельса договора центрирована под подписью")
	tree.root.remove_child(page)
	page.free()
	App.character = saved_character
	return true


func test_bard_and_druid_level_twenty_resources() -> bool:
	var stats := {"str": 10, "dex": 10, "con": 10, "int": 10,
			"wis": 10, "cha": 20}
	var bard := Rules.default_resources({"bard": 20}, stats)
	var inspiration := 0
	for entry in bard:
		if str(entry.get("id", "")).ends_with(":inspiration"):
			inspiration = int(entry.get("max", 0))
	assert_eq(inspiration, 5, "вдохновение барда = модификатор Харизмы (+5)")
	var druid := Rules.default_resources({"druid": 20}, stats)
	var wild := 0
	for entry in druid:
		if str(entry.get("id", "")).ends_with(":wild_shape"):
			wild = int(entry.get("max", 0))
	assert_eq(wild, 10, "дикая форма на 20 уровне — 10 применений")
	var low := Rules.default_resources({"druid": 2}, stats)
	var low_wild := 0
	for entry in low:
		if str(entry.get("id", "")).ends_with(":wild_shape"):
			low_wild = int(entry.get("max", 0))
	assert_eq(low_wild, 1, "дикая форма на 2 уровне — 1 применение")
	return true


func test_resource_current_grows_with_max() -> bool:
	var hero := CharacterState.new()
	hero.stats = {"str": 10, "dex": 10, "con": 10, "int": 10,
			"wis": 10, "cha": 10}
	hero.classes = {"bard": 1}
	Rules.sync_character(hero)
	var bard := hero.find_resource("cls:bard:inspiration")
	assert_eq(int(bard.get("max", 0)), 1, "бард 1 уровня, Харизма 10: минимум 1")
	hero.set_stat("cha", 20)
	hero.classes = {"bard": 20}
	Rules.sync_character(hero)
	bard = hero.find_resource("cls:bard:inspiration")
	assert_eq(int(bard.get("max", 0)), 5, "максимум вырос до 5")
	assert_eq(int(bard.get("cur", 0)), 5, "текущие применения тоже выросли")

	var druid := CharacterState.new()
	druid.classes = {"druid": 2}
	Rules.sync_character(druid)
	var wild := druid.find_resource("cls:druid:wild_shape")
	assert_eq(int(wild.get("max", 0)), 1, "дикая форма 2 уровня: 1")
	druid.classes = {"druid": 20}
	Rules.sync_character(druid)
	wild = druid.find_resource("cls:druid:wild_shape")
	assert_eq(int(wild.get("max", 0)), 10, "дикая форма 20 уровня: 10")
	assert_eq(int(wild.get("cur", 0)), 10, "текущие применения — 10")
	return true




func test_adaptive_rail_row_moves_rail_below_text() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var host := Control.new()
	tree.root.add_child(host)
	host.size = Vector2(640, 200)
	var label := Label.new()
	label.text = "Длинное название ресурса"
	label.add_theme_font_size_override("font_size", 17)
	var rail := HorizontalRail.new()
	rail.setup(9, 5)
	rail.set_thickness(28)
	var row := AdaptiveRailRow.new()
	row.setup(label, rail)
	host.add_child(row)
	row.set_available_width(1000.0)
	assert_false(row.uses_vertical_layout(), "при широкой строке рельса справа")
	row.set_available_width(160.0)
	assert_true(row.uses_vertical_layout(), "при тесной строке рельса под текстом")
	tree.root.remove_child(host)
	host.free()
	return true


func test_charge_tens_rail_changes_ten_at_once() -> bool:
	var number := RailNumber.new()
	number.setup(50, 30, 12)
	assert_eq(number.get_child_count(), 2, "50 — десятки и единицы")
	var tens: HorizontalRail = number.get_child(0)
	var units: HorizontalRail = number.get_child(1)
	assert_eq(tens.max_value, 5, "десятки 0…5")
	assert_eq(units.max_value, 9, "единицы 0…9")
	number.call("_on_digit_changed", 4, 1)
	assert_eq(number.value, 40, "десятки двигают на 10")
	number.call("_on_digit_changed", 5, 0)
	assert_eq(number.value, 45, "единицы двигают на 1")
	number.free()
	return true


func test_single_digit_charge_rail_stops_at_max() -> bool:
	var number := RailNumber.new()
	number.setup(3, 2, 12)
	assert_eq(number.get_child_count(), 1, "3 — одна рельса")
	var rail: HorizontalRail = number.get_child(0)
	assert_eq(rail.max_value, 3, "рельса 0…3, а не 0…9")
	assert_eq(number.value, 2, "текущее значение на месте")
	number.call("_on_digit_changed", 3, 0)
	assert_eq(number.value, 3, "последняя лунка доступна")
	number.free()
	return true
