extends "res://tests/test_case.gd"
## v1.1: прилипание шарика к лункам (чистая функция) и диапазоны
## новых полей состояния персонажа.

const HEIGHT := 220.0


func test_rail_snap_bottom_and_top() -> bool:
	assert_eq(TrackerRail.snap_value(200.0, HEIGHT, 9), 0, "низ рельсы — 0")
	assert_eq(TrackerRail.snap_value(20.0, HEIGHT, 9), 9, "верх рельсы — максимум")
	assert_eq(TrackerRail.snap_value(110.0, HEIGHT, 9), 5, "середина — ближайшая лунка")
	return true


func test_rail_snap_sticks_to_every_pocket() -> bool:
	for value in 10:
		var y := TrackerRail.value_position(value, 9, HEIGHT)
		assert_eq(TrackerRail.snap_value(y, HEIGHT, 9), value, "точная лунка %d" % value)
		assert_eq(TrackerRail.snap_value(y + 4.0, HEIGHT, 9), value, "прилипание +4 px к лунке %d" % value)
		if value < 9:
			assert_eq(TrackerRail.snap_value(y - 4.0, HEIGHT, 9), value, "прилипание −4 px к лунке %d" % value)
	return true


func test_rail_snap_edges_and_zero() -> bool:
	assert_eq(TrackerRail.snap_value(-500.0, HEIGHT, 9), 9, "выше рельсы — максимум")
	assert_eq(TrackerRail.snap_value(1000.0, HEIGHT, 9), 0, "ниже рельсы — 0")
	assert_eq(TrackerRail.snap_value(100.0, HEIGHT, 0), 0, "максимум 0 — значение 0")
	assert_eq(TrackerRail.snap_value(100.0, 10.0, 9), 0, "слишком низкая рельса — 0")
	return true


func test_rail_scene_setup_and_signal() -> bool:
	var rail: TrackerRail = load("res://scenes/tracker_rail.tscn").instantiate()
	assert_not_null(rail, "рельса инстанцируется")
	if rail == null:
		return true
	rail.setup(3, 5)
	assert_eq(rail.max_value, 3, "максимум рельсы")
	assert_eq(rail.value, 3, "значение ограничено максимумом")
	var received: Array = [-1]
	rail.value_changed.connect(func(next_value: int) -> void: received[0] = next_value)
	rail.set_value(1, true)
	assert_eq(rail.value, 1, "значение установлено")
	assert_eq(int(received[0]), 1, "сигнал изменения")
	rail.set_value(1, true)
	assert_eq(int(received[0]), 1, "повторное значение не сигналит")
	rail.set_value(-2, true)
	assert_eq(rail.value, 0, "нижняя граница")
	rail.free()
	return true


func test_new_character_field_ranges() -> bool:
	var hero := CharacterState.new()
	hero.set_temp_hp(99)
	assert_eq(hero.temp_hp, 99, "temp_hp сверху ограничен 99")
	hero.set_temp_hp(150)
	assert_eq(hero.temp_hp, 99, "temp_hp 150 сжимается до 99")
	hero.set_temp_hp(-3)
	assert_eq(hero.temp_hp, 0, "temp_hp снизу ограничен 0")
	hero.set_concentration(5)
	assert_eq(hero.concentration, 1, "concentration 0–1")
	hero.set_concentration(-1)
	assert_eq(hero.concentration, 0, "concentration не ниже 0")
	hero.set_exhaustion(9)
	assert_eq(hero.exhaustion, 6, "exhaustion 0–6")
	hero.set_exhaustion(-2)
	assert_eq(hero.exhaustion, 0, "exhaustion не ниже 0")
	hero.set_death_success(7)
	assert_eq(hero.death_success, 3, "death_success 0–3")
	hero.set_death_fail(-5)
	assert_eq(hero.death_fail, 0, "death_fail не ниже 0")
	hero.set_hp_cur(150)
	assert_eq(hero.hp_cur, 150, "HP выше максимума разрешено (как на доске)")
	hero.set_hp_cur(2000)
	assert_eq(hero.hp_cur, 999, "HP ограничено тремя разрядами")
	return true


func test_new_fields_clamped_when_loaded() -> bool:
	var hero := CharacterState.from_dict({
		"hp_max": 20, "hp_cur": 20,
		"temp_hp": 150, "concentration": -4, "exhaustion": 11,
		"death_success": 9, "death_fail": -1,
	})
	assert_eq(hero.temp_hp, 99, "temp_hp из файла ограничен 99")
	assert_eq(hero.concentration, 0, "concentration из файла ограничен")
	assert_eq(hero.exhaustion, 6, "exhaustion из файла ограничен")
	assert_eq(hero.death_success, 3, "death_success из файла ограничен")
	assert_eq(hero.death_fail, 0, "death_fail из файла ограничен")
	var within := CharacterState.from_dict({"temp_hp": 42})
	assert_eq(within.temp_hp, 42, "temp_hp 42 сохраняется")
	return true


func test_rail_pocket_labels_with_step() -> bool:
	assert_eq(TrackerRail.pocket_label(0, 1), "0", "единицы: лунка 0")
	assert_eq(TrackerRail.pocket_label(9, 1), "9", "единицы: лунка 9")
	assert_eq(TrackerRail.pocket_label(1, 10), "10", "десятки: 10")
	assert_eq(TrackerRail.pocket_label(9, 10), "90", "десятки: 90")
	assert_eq(TrackerRail.pocket_label(1, 100), "100", "сотни: 100")
	assert_eq(TrackerRail.pocket_label(9, 100), "900", "сотни: 900")
	var rail: TrackerRail = load("res://scenes/tracker_rail.tscn").instantiate()
	rail.setup(9, 0, 180.0, 10)
	assert_eq(rail.step, 10, "шаг подписи сохраняется в рельсе")
	assert_eq(rail.max_value, 9, "значение рельсы — индекс лунки, не подпись")
	rail.free()
	return true
