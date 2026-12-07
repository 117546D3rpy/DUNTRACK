class_name StatusMark
extends Control
## Отметка состояния предмета: экипировка — концентрический круг,
## настройка — четырёхлучевая звезда.

var mode := "equipped"


func setup(value: String) -> void:
	mode = value
	custom_minimum_size = Vector2(28, 28)
	tooltip_text = "Экипировано" if mode == "equipped" else "Настроено"
	update_minimum_size()
	queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	custom_minimum_size = Vector2(28, 28)


func _draw() -> void:
	var center := size * 0.5
	if mode == "equipped":
		draw_arc(center, 8.0, 0.0, TAU, 32, AppTheme.BRASS, 2.0, true)
		draw_circle(center, 4.5, AppTheme.BRASS, true, -1.0, true)
		return
	var radius := 9.0
	var inner := 3.4
	var star := PackedVector2Array([
		center + Vector2(0.0, -radius),
		center + Vector2(inner, -inner),
		center + Vector2(radius, 0.0),
		center + Vector2(inner, inner),
		center + Vector2(0.0, radius),
		center + Vector2(-inner, inner),
		center + Vector2(-radius, 0.0),
		center + Vector2(-inner, -inner),
		center + Vector2(0.0, -radius),
	])
	draw_polyline(star, AppTheme.BRASS, 1.8, true)
	draw_circle(center, 1.6, AppTheme.BRASS, true, -1.0, true)
