class_name AcShield
extends Control
## Щит в панели «Вывод»: замкнутый двойной контур, КД внутри,
## ромб экипированного щита и крупные кружки настроек справа.

const SHIELD_WIDTH := 110.0
const SHIELD_HEIGHT := 126.0
const ATTUNEMENT_RADIUS := 11.25
const ATTUNEMENT_GAP := 30.0
const ATTUNEMENT_PER_COLUMN := 5

var armor_class: int = 10
var attunement_used: int = 0
var attunement_limit: int = 3
var shield_equipped: bool = false


func setup(ac: int, used: int, limit: int, has_shield: bool) -> void:
	armor_class = ac
	attunement_used = maxi(0, used)
	attunement_limit = maxi(0, limit)
	shield_equipped = has_shield
	var rows := mini(maxi(attunement_limit, 1), ATTUNEMENT_PER_COLUMN)
	var circles_height := 30.0 + (rows - 1) * ATTUNEMENT_GAP \
			+ ATTUNEMENT_RADIUS * 2.0 + 4.0
	custom_minimum_size = Vector2(210.0,
			maxf(SHIELD_HEIGHT + 4.0, circles_height))
	update_minimum_size()
	queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font
	var top := 0.0
	var center_x := 8.0 + SHIELD_WIDTH * 0.5

	var outer := _shield_outline(center_x, top, SHIELD_WIDTH * 0.5,
			SHIELD_HEIGHT)
	var fill := PackedVector2Array()
	for index in range(outer.size() - 1):
		fill.append(outer[index])
	draw_colored_polygon(fill, Color(0.914, 0.847, 0.690, 0.30))
	draw_polyline(outer, AppTheme.BUTTON_BG, 2.6, true)

	var inner := _shield_outline(center_x, top + 5.0,
			SHIELD_WIDTH * 0.5 - 5.0, SHIELD_HEIGHT - 10.0)
	draw_polyline(inner, AppTheme.BUTTON_BG, 1.4, true)

	var ac_text := str(armor_class)
	var ac_size := 32
	var ac_width := font.get_string_size(ac_text, HORIZONTAL_ALIGNMENT_LEFT,
			-1.0, ac_size).x
	var center_y := top + SHIELD_HEIGHT * 0.40
	draw_string(font, Vector2(center_x - ac_width * 0.5,
			center_y + ac_size * 0.36), ac_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, ac_size, AppTheme.INK)

	## Ромб в нижней части: закрашен, когда щит надет.
	var diamond_center := Vector2(center_x, top + SHIELD_HEIGHT * 0.68)
	var half := 7.5
	var diamond := PackedVector2Array([
		diamond_center + Vector2(0.0, -half),
		diamond_center + Vector2(half, 0.0),
		diamond_center + Vector2(0.0, half),
		diamond_center + Vector2(-half, 0.0),
		diamond_center + Vector2(0.0, -half),
	])
	if shield_equipped:
		draw_colored_polygon(PackedVector2Array([
			diamond[0], diamond[1], diamond[2], diamond[3],
		]), AppTheme.BUTTON_BG)
	draw_polyline(diamond, AppTheme.BUTTON_BG, 2.0, true)

	## Настройки — крупные закрашенные кружки справа от щита.
	var column_x := 8.0 + SHIELD_WIDTH + 18.0
	draw_string(font, Vector2(column_x, 16.0), "Настройки",
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, 13, AppTheme.INK_SOFT)
	for index in attunement_limit:
		var column := index / ATTUNEMENT_PER_COLUMN
		var row := index % ATTUNEMENT_PER_COLUMN
		var center := Vector2(
				column_x + ATTUNEMENT_RADIUS + column * (ATTUNEMENT_RADIUS * 2.0 + 6.0),
				30.0 + row * ATTUNEMENT_GAP)
		if index < attunement_used:
			draw_circle(center, ATTUNEMENT_RADIUS, AppTheme.BUTTON_BG, true, -1.0, true)
		else:
			draw_arc(center, ATTUNEMENT_RADIUS, 0.0, TAU, 28,
					AppTheme.BUTTON_BG, 2.0, true)


## Замкнутый контур щита: пологая арка сверху и сужение к острию.
func _shield_outline(center_x: float, top: float, half_width: float,
		height: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	var shoulder_y := top + 8.0
	var bottom := top + height
	var left := Vector2(center_x - half_width, shoulder_y)
	var right := Vector2(center_x + half_width, shoulder_y)
	## Верхняя арка: центр чуть выше плеч.
	for index in 13:
		var t := float(index) / 12.0
		points.append(Vector2(
				lerpf(left.x, right.x, t),
				top + 8.0 * (1.0 - sin(t * PI))))
	## Правая сторона до острия.
	for index in range(1, 13):
		var t := float(index) / 12.0
		points.append(_cubic(right,
				Vector2(center_x + half_width, top + height * 0.52),
				Vector2(center_x + half_width * 0.62, top + height * 0.86),
				Vector2(center_x, bottom), t))
	## Левая сторона обратно к первому плечу.
	for index in range(1, 13):
		var t := float(index) / 12.0
		points.append(_cubic(Vector2(center_x, bottom),
				Vector2(center_x - half_width * 0.62, top + height * 0.86),
				Vector2(center_x - half_width, top + height * 0.52),
				left, t))
	if points.size() > 1 and points[0].is_equal_approx(points[points.size() - 1]):
		points.remove_at(points.size() - 1)
	## Замыкаем контур для draw_polyline.
	points.append(points[0])
	return points


func _cubic(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2,
		t: float) -> Vector2:
	var u := 1.0 - t
	return u * u * u * p0 + 3.0 * u * u * t * p1 \
			+ 3.0 * u * t * t * p2 + t * t * t * p3
