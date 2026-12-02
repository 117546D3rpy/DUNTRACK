class_name HorizontalRail
extends Control
## Горизонтальная шкала (v1.9.1): уровни 0–max_value, подписи 1..max_value.
## Используется для истощения (0–5) и спасбросков от смерти (0–3).
## Тап и драг ставят ближайший уровень.

signal value_changed(value: int)

const DEFAULT_MAX := 5
const TRACK_COLOR := Color(0.796, 0.718, 0.549)
const POCKET_COLOR := Color(0.749, 0.663, 0.494)
const POCKET_ACTIVE := Color(0.612, 0.533, 0.376)
const NUMBER_COLOR := Color(0.353, 0.275, 0.196)
const BALL_RIM := Color(0.494, 0.506, 0.514)
const BALL_BODY := Color(0.769, 0.776, 0.780)
const BALL_SHINE := Color(0.973, 0.976, 0.976)

var max_value: int = DEFAULT_MAX
var value: int = 0
## Толщина канавки/шарика из настроек приложения, как у вертикальных рельс.
var rail_thickness: int = TrackerRail.DEFAULT_THICKNESS
var vibration_strength: float = 40.0

var _dragging := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	resized.connect(queue_redraw)
	_apply_geometry()
	queue_redraw()


func setup(maximum: int, current: int = 0) -> void:
	max_value = maxi(1, maximum)
	value = clampi(current, 0, max_value)
	_apply_geometry()
	queue_redraw()


func set_thickness(thickness: int) -> void:
	rail_thickness = clampi(thickness,
			int(TrackerRail.MIN_THICKNESS), int(TrackerRail.MAX_THICKNESS))
	_apply_geometry()
	queue_redraw()


## Шаг деления ЕДИНЫЙ с вертикальными рельсами: толщина × 1.4.
func division_step() -> float:
	return TrackerRail.pocket_step(float(rail_thickness))


## Длина шкалы = (уровни + 1) × шаг; от ширины контейнера не зависит.
func rail_length() -> float:
	return division_step() * float(max_value + 1)


func _apply_geometry() -> void:
	## Подписи внутри лунок — высота чуть больше толщины канавки.
	custom_minimum_size = Vector2(rail_length(), float(rail_thickness) + 12.0)
	update_minimum_size()


func set_value(new_value: int, notify: bool = false) -> void:
	var clamped := clampi(new_value, 0, max_value)
	if clamped == value:
		return
	value = clamped
	queue_redraw()
	if notify:
		value_changed.emit(value)


func set_vibration_strength(strength: float) -> void:
	vibration_strength = clampf(strength, 0.0, 100.0)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_dragging = event.pressed
		if event.pressed:
			_set_from_x(event.position.x)
		accept_event()
	elif event is InputEventScreenDrag:
		if _dragging:
			_set_from_x(event.position.x)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if event.pressed:
			_set_from_x(event.position.x)
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_set_from_x(event.position.x)
		accept_event()


func _set_from_x(local_x: float) -> void:
	var next := _value_at(local_x)
	if next == value:
		return
	set_value(next, true)
	var milliseconds := Rules.vibration_ms(vibration_strength)
	if milliseconds > 0:
		Input.vibrate_handheld(milliseconds)


func _value_at(local_x: float) -> int:
	var step := division_step()
	if step <= 0.0 or max_value <= 0:
		return 0
	var origin := _origin_x()
	return clampi(roundi((local_x - origin) / step - 0.5), 0, max_value)


## Лишнюю ширину контейнера не растягиваем в деления — центрируем шкалу.
func _origin_x() -> float:
	return maxf(0.0, (size.x - rail_length()) * 0.5)


func _pocket_x(index: int, _thickness: float = 0.0) -> float:
	return _origin_x() + division_step() * (float(index) + 0.5)


func _draw() -> void:
	var thickness := float(rail_thickness)
	var step := division_step()
	var origin := _origin_x()
	var track_y := thickness * 0.5 + 4.0
	var left := origin + step * 0.5
	var right := origin + step * (float(max_value) + 0.5)
	var pocket_radius := TrackerRail.pocket_radius(thickness)
	var ball_radius := TrackerRail.ball_radius(thickness)

	var track_style := StyleBoxFlat.new()
	track_style.bg_color = TRACK_COLOR
	track_style.set_corner_radius_all(int(thickness * 0.5))
	draw_style_box(track_style, Rect2(left, track_y - thickness * 0.5,
			maxf(thickness, right - left), thickness))

	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font

	for index in max_value + 1:
		var center := Vector2(_pocket_x(index), track_y)
		if index == value:
			draw_circle(center, pocket_radius + 1.0, POCKET_ACTIVE, true, -1.0, true)
		draw_circle(center, pocket_radius, POCKET_COLOR, true, -1.0, true)
		## Подписи 1..max — внутри лунок; ноль — пустая левая лунка.
		if index > 0 and not is_zero_approx(pocket_radius):
			var label := str(index)
			var label_size := clampi(roundi(pocket_radius * 0.9), 8, 14)
			var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT,
					-1.0, label_size).x
			draw_string(font, Vector2(center.x - width * 0.5,
					center.y + label_size * 0.36), label,
					HORIZONTAL_ALIGNMENT_LEFT, -1.0, label_size, NUMBER_COLOR)

	var ball_center := Vector2(_pocket_x(value), track_y)
	draw_circle(ball_center, ball_radius, BALL_RIM, true, -1.0, true)
	draw_circle(ball_center, ball_radius - maxf(1.0, thickness * 0.06), BALL_BODY,
			true, -1.0, true)
	draw_circle(ball_center + Vector2(-ball_radius * 0.3, -ball_radius * 0.3),
			ball_radius * 0.34, BALL_SHINE, true, -1.0, true)
