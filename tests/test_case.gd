extends RefCounted
## Базовый класс тестов: помощники проверок и счётчик неудач.
## Тестовые методы называются test_*, вызываются раннером и обязаны
## заканчиваться «return true» — иначе прерванный ошибкой тест
## нельзя отличить от завершённого.

var failure_count: int = 0

var _current_test: String = ""


func run_test(method_name: String) -> void:
	_current_test = "%s :: %s" % [get_script().get_path().get_file(), method_name]
	var completed: bool = call(method_name)
	if not completed:
		_fail("тест прерван ошибкой выполнения или не завершён (нет return true)")


func assert_eq(got: Variant, expected: Variant, context: String) -> void:
	if got != expected:
		_fail("ожидалось «%s», получено «%s» — %s" % [str(expected), str(got), context])


func assert_true(condition: bool, context: String) -> void:
	if not condition:
		_fail("условие ложно — %s" % context)


func assert_false(condition: bool, context: String) -> void:
	if condition:
		_fail("условие истинно — %s" % context)


func assert_not_null(value: Variant, context: String) -> void:
	if value == null:
		_fail("получен null — %s" % context)


func assert_is_null(value: Variant, context: String) -> void:
	if value != null:
		_fail("ожидался null, получено «%s» — %s" % [str(value), context])


func _fail(message: String) -> void:
	failure_count += 1
	printerr("[FAIL] %s: %s" % [_current_test, message])
