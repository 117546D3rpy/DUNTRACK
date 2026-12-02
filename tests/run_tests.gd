extends SceneTree
## Простой тестовый раннер: сканирует tests/test_*.gd, вызывает все test_*,
## печатает итог и завершается с кодом 0 (успех) или 1 (есть провалы).
## Запуск:
##   <godot> --headless --path "Dungeon tracker" -s res://tests/run_tests.gd

const TESTS_DIR := "res://tests"
const TEST_RUNNER_SAVE := "user://test_runner_autosave.json"


func _initialize() -> void:
	## Тесты запускаются на первом кадре: так узлы, добавленные в дерево,
	## успевают получить _ready (смоук-тест оболочки).
	process_frame.connect(_run_all, CONNECT_ONE_SHOT)


func _run_all() -> void:
	## Сейв при закрытии (§10) не должен затронуть файл пользователя:
	## перенаправляем автозагрузку App во временный путь.
	var app_node := root.get_node_or_null("App")
	if app_node != null:
		app_node.set("save_path", TEST_RUNNER_SAVE)
		## Мастер первого запуска (v1.8) в тестах не открываем.
		app_node.set("is_first_launch", false)
		## Настройки приложения — дефолты, не зависим от сейва пользователя.
		app_node.set("rail_thickness", 28)
		app_node.set("rail_spacing", 4)
		app_node.set("vibration", 40.0)
		app_node.set("coins_have_weight", true)
	var directory := DirAccess.open("user://")
	if directory != null and directory.file_exists("test_runner_autosave.json"):
		directory.remove("test_runner_autosave.json")

	var passed := 0
	var failed := 0
	var files := _test_files()
	if files.is_empty():
		printerr("[FAIL] в tests/ нет файлов test_*.gd")
		quit(1)
		return

	for file_name in files:
		var path := TESTS_DIR + "/" + file_name
		var script: GDScript = load(path)
		if script == null:
			printerr("[FAIL] %s :: скрипт не загрузился" % file_name)
			failed += 1
			continue
		var methods := _test_methods(script)
		if methods.is_empty():
			printerr("[FAIL] %s :: нет методов test_*" % file_name)
			failed += 1
			continue
		for method_name in methods:
			var fixture: RefCounted = script.new()
			var failures_before: int = fixture.failure_count
			fixture.run_test(method_name)
			if fixture.failure_count == failures_before:
				passed += 1
				print("[ OK ] %s :: %s" % [file_name, method_name])
			else:
				failed += 1
				printerr("[FAIL] %s :: %s" % [file_name, method_name])

	print("")
	print("Пройдено: %d, провалено: %d" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _test_files() -> PackedStringArray:
	var result := PackedStringArray()
	var directory := DirAccess.open(TESTS_DIR)
	if directory == null:
		return result
	for file_name in directory.get_files():
		if not file_name.begins_with("test_"):
			continue
		if not file_name.ends_with(".gd"):
			continue
		if file_name == "test_case.gd":
			continue
		result.append(file_name)
	result.sort()
	return result


static func _test_methods(script: GDScript) -> Array:
	var names: Array = []
	for method in script.get_script_method_list():
		if str(method.name).begins_with("test_"):
			names.append(method.name)
	names.sort()
	return names
