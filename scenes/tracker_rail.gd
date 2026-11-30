class_name TrackerRail
extends Control
## Вертикальная рельса физического трекера: прорезь с лунками 0..max,
## мелкие цифры у лунок и стальной шарик на текущем значении.
## Тап по рельсе ставит ближайшую лунку; перетаскивание ведёт шарик
## с прилипанием. Математика прилипания — чистые статические функции.

signal value_changed(value: int)

const PAD_VERTICAL := 20.0
const TRACK_WIDTH := 18.0
const POCKET_RADIUS := 8.0
const BALL_RADIUS := 13.0
const NUMBER_FONT_SIZE := 12
const NUMBER_GAP := 8.0
const WIDTH_WITH_NUMBERS := 88.0
const WIDTH_PLAIN := 44.0

const TRACK_COLOR := Color(0.796, 0.718, 0.549)
const POCKET_COLOR := Color(0.749, 0.663, 0.494)
const POCKET_ACTIVE := Color(0.612, 0.533, 0.376)
const NUMBER_COLOR := Color(0.353, 0.275, 0.196)
const BALL_RIM := Color(0.494, 0.506, 0.514)
const BALL_BODY := Color(0.769, 0.776, 0.780)
const BALL_SHINE := Color(0.973, 0.976, 0.976)

var max_value: int = 9
var value: int = 0
var show_numbers := true
## Шаг подписи лунки: 1, 10 или 100 (§4 v1.2). Значение рельсы — индекс лунки.
var step: int = 1

var _rail_height := 220.0
var _dragging := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	resized.connect(queue_redraw)
	_update_min_size()
	queue_redraw()


func setup(maximum: int, current: int, height: float = -1.0, label_step: int = 1) -> void:
	max_value = maxi(0, maximum)
	step = label_step if label_step in [1, 10, 100] else 1
	value = clampi(current, 0, max_value)
	if height > 0.0:
		_rail_height = height
	_update_min_size()
	queue_redraw()


func set_rail_height(height: float) -> void:
	_rail_height = maxf(80.0, height)
	_update_min_size()


func set_value(new_value: int, notify: bool = false) -> void:
	var clamped := clampi(new_value, 0, max_value)
	if clamped == value:
		return
	value = clamped
	queue_redraw()
	if notify:
		value_changed.emit(value)


# --- Чистая математика рельсы ----------------------------------------------

## Порядковый номер лунки → подпись с шагом (10, 20 … 90 / 100, 200 … 900).
static func pocket_label(index: int, label_step: int) -> String:
	return str(index * label_step)


## Значение, к которому прилипает шарик при координате local_y.
static func snap_value(local_y: float, height: float, maximum: int,
		top_pad: float = PAD_VERTICAL, bottom_pad: float = PAD_VERTICAL) -> int:
	if maximum <= 0:
		return 0
	var usable := height - top_pad - bottom_pad
	if usable <= 0.0:
		return 0
	var ratio := 1.0 - (local_y - top_pad) / usable
	return clampi(roundi(ratio * float(maximum)), 0, maximum)


## Координата центра лунки для значения (0 — внизу, максимум — вверху).
static func value_position(target: int, maximum: int, height: float,
		top_pad: float = PAD_VERTICAL, bottom_pad: float = PAD_VERTICAL) -> float:
	var usable := height - top_pad - bottom_pad
	if maximum <= 0 or usable <= 0.0:
		return top_pad
	var clamped := clampi(target, 0, maximum)
	return (height - bottom_pad) - usable * float(clamped) / float(maximum)


# --- Ввод -------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_dragging = event.pressed
		if event.pressed:
			_set_from_y(event.position.y)
		accept_event()
	elif event is InputEventScreenDrag:
		if _dragging:
			_set_from_y(event.position.y)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if event.pressed:
			_set_from_y(event.position.y)
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_set_from_y(event.position.y)
		accept_event()


func _set_from_y(local_y: float) -> void:
	set_value(snap_value(local_y, size.y, max_value), true)


# --- Рисование --------------------------------------------------------------

func _draw() -> void:
	var height := size.y
	var track_x := _track_center_x()
	var usable := height - PAD_VERTICAL * 2.0
	if usable <= 0.0:
		return

	var track_style := StyleBoxFlat.new()
	track_style.bg_color = TRACK_COLOR
	track_style.set_corner_radius_all(int(TRACK_WIDTH / 2.0))
	draw_style_box(track_style, Rect2(track_x - TRACK_WIDTH / 2.0,
			PAD_VERTICAL - 6.0, TRACK_WIDTH, usable + 12.0))

	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font

	for pocket in max_value + 1:
		var center := Vector2(track_x, value_position(pocket, max_value, height))
		if pocket == value:
			draw_circle(center, POCKET_RADIUS + 1.0, POCKET_ACTIVE, true, -1.0, true)
		draw_circle(center, POCKET_RADIUS, POCKET_COLOR, true, -1.0, true)
		if show_numbers:
			var text_position := Vector2(track_x + TRACK_WIDTH / 2.0 + NUMBER_GAP,
					center.y + NUMBER_FONT_SIZE * 0.36)
			draw_string(font, text_position, pocket_label(pocket, step),
					HORIZONTAL_ALIGNMENT_LEFT, -1.0, NUMBER_FONT_SIZE, NUMBER_COLOR)

	var ball_center := Vector2(track_x, value_position(value, max_value, height))
	draw_circle(ball_center, BALL_RADIUS, BALL_RIM, true, -1.0, true)
	draw_circle(ball_center, BALL_RADIUS - 1.5, BALL_BODY, true, -1.0, true)
	draw_circle(ball_center + Vector2(-4.0, -4.0), 4.5, BALL_SHINE, true, -1.0, true)


func _track_center_x() -> float:
	if show_numbers:
		return maxf(20.0, (size.x - 26.0) * 0.5)
	return size.x * 0.5


func _update_min_size() -> void:
	var width := WIDTH_WITH_NUMBERS if show_numbers else WIDTH_PLAIN
	custom_minimum_size = Vector2(width, _rail_height)
