class_name SlotsBoard
extends Control
## Раскладка блока ячеек: сетка занимает всю ширину, правый блок
## (договор + концентрация) прижат к нижнему правому углу.
## Обе части — обычные дети контейнера, без ручных вызовов из страницы.

var grid: Control
var right: Control


func setup(grid_control: Control, right_control: Control) -> void:
	grid = grid_control
	right = right_control
	add_child(grid)
	add_child(right)
	grid.minimum_size_changed.connect(_refresh)
	right.minimum_size_changed.connect(_refresh)
	resized.connect(_layout_children)
	_refresh()


func _refresh() -> void:
	update_minimum_size()
	call_deferred("_layout_children")


func _get_minimum_size() -> Vector2:
	if grid == null:
		return Vector2.ZERO
	var grid_min := grid.get_combined_minimum_size()
	var right_min := right.get_combined_minimum_size() if right != null else Vector2.ZERO
	return Vector2(grid_min.x, maxf(grid_min.y, right_min.y))


func _layout_children() -> void:
	if grid == null or right == null:
		return
	var grid_min := grid.get_combined_minimum_size()
	grid.position = Vector2.ZERO
	grid.size = Vector2(size.x, maxf(size.y, grid_min.y))
	var needed := right.get_combined_minimum_size()
	right.size = needed
	right.position = Vector2(
			maxf(0.0, size.x - needed.x),
			maxf(0.0, size.y - needed.y))
