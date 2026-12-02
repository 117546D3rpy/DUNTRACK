extends "res://tests/test_case.gd"
## v1.3: крупные рельсы с единым шагом, тугой драг с гистерезисом,
## точный ввод, вибрация, настройки приложения и прокрутка краем.

const SETTINGS_SAVE := "user://test_v13_settings.json"
const LEGACY_SAVE := "user://test_v13_legacy.json"


func test_drag_value_hysteresis() -> bool:
	assert_eq(TrackerRail.drag_value(3, 3.0), 3, "внутри лунки — не меняется")
	assert_eq(TrackerRail.drag_value(3, 3.9), 3, "до центра соседней — не меняется")
	assert_eq(TrackerRail.drag_value(3, 4.0), 4, "центр соседней сверху — меняется")
	assert_eq(TrackerRail.drag_value(3, 4.7), 4, "между центрами — предыдущая лунка")
	assert_eq(TrackerRail.drag_value(4, 3.5), 4, "вниз внутри — не меняется")
	assert_eq(TrackerRail.drag_value(4, 3.0), 3, "центр соседней снизу — меняется")
	assert_eq(TrackerRail.drag_value(0, -0.5), 0, "ниже нуля значение не уходит")
	assert_eq(TrackerRail.drag_value(5, 5.0), 5, "точное попадание — без изменений")
	return true


func test_rail_geometry() -> bool:
	var step := TrackerRail.pocket_step(28.0)
	assert_true(is_equal_approx(step, 39.2), "шаг = толщина × 1.4")
	var exhaustion_height := TrackerRail.rail_height_for(5, 28.0)
	assert_true(is_equal_approx(exhaustion_height, 6.0 * step),
			"рельса 0–5: (5+1) × шаг")
	var hp_height := TrackerRail.rail_height_for(9, 28.0)
	assert_true(is_equal_approx(hp_height, 10.0 * step),
			"HP 0–9: (9+1) × шаг")
	assert_true(hp_height > exhaustion_height, "HP-рельса выше рельсы истощения")

	var rail: TrackerRail = load("res://scenes/tracker_rail.tscn").instantiate()
	assert_not_null(rail, "рельса инстанцируется")
	if rail == null:
		return true
	rail.set_thickness(28)
	rail.setup(5, 0)
	assert_true(is_equal_approx(rail.custom_minimum_size.y, exhaustion_height),
			"высота узла 0–5 = (max+1) × шаг")
	rail.setup(9, 0)
	assert_true(is_equal_approx(rail.custom_minimum_size.y, hp_height),
			"высота узла HP = (max+1) × шаг")
	var thin := TrackerRail.rail_height_for(5, 12.0)
	assert_true(is_equal_approx(thin, 6.0 * TrackerRail.pocket_step(12.0)),
			"толщина 12 меняет шаг и высоту")
	assert_true(thin < exhaustion_height, "тонкие рельсы ниже")
	rail.free()
	return true


func test_normalize_count() -> bool:
	assert_eq(Rules.normalize_count("42", 0, 999), 42, "обычное число")
	assert_eq(Rules.normalize_count("4а2", 0, 999), 42, "не-цифры отброшены")
	assert_eq(Rules.normalize_count("1 2", 0, 999), 12, "пробелы отброшены")
	assert_eq(Rules.normalize_count("-5", 0, 999), 5, "минус отброшен")
	assert_eq(Rules.normalize_count("", 0, 999), 0, "пусто = 0")
	assert_eq(Rules.normalize_count("abc", 0, 999), 0, "мусор = 0")
	assert_eq(Rules.normalize_count("10000000", 0, 999999), 999999, "деньги клампятся сверху")
	assert_eq(Rules.normalize_count("999999", 0, 999999), 999999, "верхняя граница денег")
	assert_eq(Rules.normalize_count("120", 0, 100), 100, "заряды/количество клампятся")
	assert_eq(Rules.normalize_count("0", 3, 9), 3, "нижний кламп")
	assert_eq(Rules.normalize_count("5", 3, 9), 5, "внутри диапазона")
	assert_eq(Rules.normalize_count("12", 0, 9), 9, "многозначное сверх максимума")
	return true


func test_vibration_mapping() -> bool:
	assert_eq(Rules.vibration_ms(0.0), 0, "0 — вибрация выключена")
	assert_eq(Rules.vibration_ms(10.0), 20, "сила 10 — 20 мс")
	assert_eq(Rules.vibration_ms(40.0), 80, "сила 40 — 80 мс, как прежняя 2")
	assert_eq(Rules.vibration_ms(100.0), 200, "сила 100 — 200 мс")
	assert_eq(Rules.vibration_ms(-3.0), 0, "отрицательная сила — 0")
	return true


func test_number_entry_popup_submits_normalized() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var popup := NumberEntryPopup.new()
	tree.root.add_child(popup)
	popup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var received: Array = [-1]
	popup.submitted.connect(func(value: int) -> void: received[0] = value)
	popup.open("Проверка", 5, 0, 99)
	var edit: LineEdit = popup.get("_edit")
	assert_not_null(edit, "поле ввода создано")
	if edit != null:
		assert_eq(edit.virtual_keyboard_type, LineEdit.KEYBOARD_TYPE_NUMBER,
				"цифровая клавиатура")
		assert_eq(edit.text, "5", "значение предзаполнено")
		edit.text = "12abc"
		popup.call("_submit")
		assert_eq(int(received[0]), 12, "submit нормализует ввод")
	tree.root.remove_child(popup)
	popup.free()
	return true


func test_settings_defaults_and_save() -> bool:
	var app: Node = load("res://scripts/autoload/app.gd").new()
	app.character = CharacterState.new()
	app.inventory = InventoryState.new()
	assert_eq(app.rail_thickness, 28, "толщина рельс по умолчанию")
	assert_eq(app.vibration, 40, "сила вибрации по умолчанию")

	app.set_rail_thickness(12)
	assert_eq(app.rail_thickness, 12, "толщина применена")
	app.set_rail_thickness(100)
	assert_eq(app.rail_thickness, 48, "толщина клампится сверху")
	app.set_vibration(-2)
	assert_eq(app.vibration, 0, "вибрация клампится снизу")
	app.set_vibration(999)
	assert_eq(app.vibration, 100, "вибрация клампится сверху")
	app.set_vibration(43)
	assert_eq(app.vibration, 45, "шаг вибрации — 5")
	app.set_vibration(100)
	assert_eq(app.vibration, 100, "верхняя граница")

	_remove(SETTINGS_SAVE)
	assert_true(app.save_to(SETTINGS_SAVE), "сейв с настройками записан")
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS_SAVE))
	assert_true(raw is Dictionary, "сейв читается как JSON")
	if raw is Dictionary:
		assert_eq(int(raw.get("version", 0)), 5, "версия сейва — 5")
		var settings: Variant = raw.get("settings")
		assert_true(settings is Dictionary, "ключ settings в сейве")
		if settings is Dictionary:
			assert_eq(int(settings.get("rail_thickness", 0)), 48, "толщина в файле")
			assert_eq(int(settings.get("vibration", -1)), 100, "вибрация в файле")

	app.rail_thickness = 28
	app.vibration = 40
	assert_true(app.load_game(SETTINGS_SAVE), "сейв с настройками прочитан")
	assert_eq(app.rail_thickness, 48, "толщина восстановлена")
	assert_eq(app.vibration, 100, "вибрация восстановлена")

	## Сейв v1/v2 без ключа settings — дефолты §6.
	var legacy := {
		"version": 2,
		"character": {},
		"inventory": {"money": {}, "items": []},
	}
	var file := FileAccess.open(LEGACY_SAVE, FileAccess.WRITE)
	file.store_string(JSON.stringify(legacy))
	file.close()
	app.rail_thickness = 48
	app.vibration = 100
	assert_true(app.load_game(LEGACY_SAVE), "старый сейв читается")
	assert_eq(app.rail_thickness, 28, "без settings — дефолт толщины")
	assert_eq(app.vibration, 40, "без settings — дефолт вибрации")

	## Сейв v3 хранил силу 0–5: 2 превращается в 40.
	var old_scale := {
		"version": 3,
		"settings": {"rail_thickness": 28, "vibration": 2},
		"character": {},
		"inventory": {"money": {}, "items": []},
	}
	file = FileAccess.open(LEGACY_SAVE, FileAccess.WRITE)
	file.store_string(JSON.stringify(old_scale))
	file.close()
	assert_true(app.load_game(LEGACY_SAVE), "сейв v3 читается")
	assert_eq(app.vibration, 40, "старая сила 2 мигрирует в 40")

	_remove(SETTINGS_SAVE)
	_remove(LEGACY_SAVE)
	app.free()
	return true


func test_auto_scroll_indicator_settings() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var host := Control.new()
	tree.root.add_child(host)
	host.size = Vector2(300, 200)

	var scroll := AutoScrollContainer.new()
	host.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var content := Control.new()
	content.custom_minimum_size = Vector2(300, 800)
	scroll.add_child(content)

	assert_eq(scroll.horizontal_scroll_mode, ScrollContainer.SCROLL_MODE_DISABLED,
			"горизонтальная прокрутка выключена")
	assert_eq(scroll.vertical_scroll_mode, ScrollContainer.SCROLL_MODE_SHOW_NEVER,
			"постоянная полоса не занимает место")
	assert_false(scroll.get_v_scroll_bar().visible, "полоса скрыта")

	var bar := scroll.get_v_scroll_bar()
	bar.max_value = 800
	bar.page = 200
	assert_true(scroll.has_scroll_range(), "есть что прокручивать")
	scroll.scroll_vertical = 300
	assert_true(absf(scroll.scroll_ratio() - 0.5) < 0.06, "индикатор считает позицию")

	host.remove_child(scroll)
	scroll.free()
	tree.root.remove_child(host)
	host.free()
	return true


func test_scroll_swipe_moves_pages() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var host := Control.new()
	tree.root.add_child(host)
	host.size = Vector2(300, 200)
	var scroll := AutoScrollContainer.new()
	host.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var swipe := ScrollSwipe.new()
	swipe.scroll = scroll
	swipe.custom_minimum_size = Vector2(300, 800)
	scroll.add_child(swipe)
	var bar := scroll.get_v_scroll_bar()
	bar.max_value = 800
	bar.page = 200

	var press := InputEventScreenTouch.new()
	press.position = Vector2(100, 100)
	press.pressed = true
	swipe.call("_gui_input", press)
	var drag := InputEventScreenDrag.new()
	drag.position = Vector2(100, 60)
	drag.relative = Vector2(0, -40)
	swipe.call("_gui_input", drag)
	var release := InputEventScreenTouch.new()
	release.position = Vector2(100, 60)
	release.pressed = false
	swipe.call("_gui_input", release)
	assert_true(scroll.scroll_vertical > 0, "свайп пальцем прокручивает страницу")

	## Мелкое движение — это тап, а не прокрутка.
	scroll.scroll_vertical = 0
	press.position = Vector2(100, 100)
	swipe.call("_gui_input", press)
	drag.relative = Vector2(0, -5)
	swipe.call("_gui_input", drag)
	swipe.call("_gui_input", release)
	assert_eq(scroll.scroll_vertical, 0, "движение меньше порога не листает")

	host.remove_child(scroll)
	scroll.free()
	tree.root.remove_child(host)
	host.free()
	return true


func test_scroll_swipe_inertia() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var host := Control.new()
	tree.root.add_child(host)
	host.size = Vector2(300, 200)
	var scroll := AutoScrollContainer.new()
	host.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var swipe := ScrollSwipe.new()
	swipe.scroll = scroll
	swipe.custom_minimum_size = Vector2(300, 800)
	scroll.add_child(swipe)
	var bar := scroll.get_v_scroll_bar()
	bar.max_value = 800
	bar.page = 200

	var press := InputEventScreenTouch.new()
	press.position = Vector2(100, 100)
	press.pressed = true
	swipe.call("_gui_input", press)
	var drag := InputEventScreenDrag.new()
	drag.position = Vector2(100, 60)
	drag.relative = Vector2(0, -40)
	swipe.call("_gui_input", drag)
	var release := InputEventScreenTouch.new()
	release.position = Vector2(100, 60)
	release.pressed = false
	swipe.call("_gui_input", release)
	var before := scroll.scroll_vertical
	swipe.call("_process", 0.05)
	assert_true(scroll.scroll_vertical > before, "после отпускания есть короткий выбег")

	scroll.scroll_vertical = 0
	press.position = Vector2(100, 100)
	swipe.call("_gui_input", press)
	drag.relative = Vector2(0, -5)
	swipe.call("_gui_input", drag)
	swipe.call("_gui_input", release)
	swipe.call("_process", 0.05)
	assert_eq(scroll.scroll_vertical, 0, "мелкое движение не даёт инерции")

	host.remove_child(scroll)
	scroll.free()
	tree.root.remove_child(host)
	host.free()
	return true


func test_swipe_list_inertia() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var host := Control.new()
	tree.root.add_child(host)
	host.size = Vector2(300, 200)
	var list := ItemList.new()
	host.add_child(list)
	list.size = Vector2(300, 200)
	var overlay := SwipeListOverlay.new()
	overlay.list = list
	host.add_child(overlay)
	overlay.size = Vector2(300, 200)
	var bar := list.get_v_scroll_bar()
	bar.max_value = 800
	bar.page = 200
	bar.value = 0

	var press := InputEventScreenTouch.new()
	press.position = Vector2(100, 100)
	press.pressed = true
	overlay.call("_gui_input", press)
	var drag := InputEventScreenDrag.new()
	drag.position = Vector2(100, 60)
	drag.relative = Vector2(0, -40)
	overlay.call("_gui_input", drag)
	var release := InputEventScreenTouch.new()
	release.position = Vector2(100, 60)
	release.pressed = false
	overlay.call("_gui_input", release)
	var before := float(bar.value)
	overlay.call("_process", 0.05)
	assert_true(float(bar.value) > before, "список словаря тоже получает выбег")

	host.remove_child(overlay)
	overlay.free()
	host.remove_child(list)
	list.free()
	tree.root.remove_child(host)
	host.free()
	return true


func test_hp_digit_maxes() -> bool:
	assert_eq(Rules.hp_digit_maxes(7), [0, 0, 7], "одна рельса единиц до 7")
	assert_eq(Rules.hp_digit_maxes(34), [0, 3, 9], "десятки до 3, единицы до 9")
	assert_eq(Rules.hp_digit_maxes(100), [1, 9, 9], "сотни до 1")
	assert_eq(Rules.hp_digit_maxes(120), [1, 9, 9], "сотни до 1, остальное 9")
	assert_eq(Rules.hp_digit_maxes(999), [9, 9, 9], "полный диапазон")
	return true


func test_scroll_swipe_relaxes_panels_but_not_controls() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var swipe := ScrollSwipe.new()
	tree.root.add_child(swipe)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	swipe.add_child(panel)
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(label)
	var button := Button.new()
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	swipe.add_child(button)
	var rail: TrackerRail = load("res://scenes/tracker_rail.tscn").instantiate()
	swipe.add_child(rail)

	swipe.call("_relax_tree")
	assert_eq(panel.mouse_filter, Control.MOUSE_FILTER_PASS, "панель пропускает touch")
	assert_eq(label.mouse_filter, Control.MOUSE_FILTER_PASS, "метка пропускает touch")
	assert_eq(button.mouse_filter, Control.MOUSE_FILTER_STOP, "кнопка поглощает touch")
	assert_eq(rail.mouse_filter, Control.MOUSE_FILTER_STOP, "рельса поглощает touch")

	tree.root.remove_child(swipe)
	swipe.free()
	return true


func _remove(path: String) -> void:
	var directory := DirAccess.open("user://")
	if directory != null and directory.file_exists(path.get_file()):
		directory.remove(path.get_file())
