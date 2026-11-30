class_name KeyboardRiser
extends RefCounted
## Подъём поля ввода над виртуальной клавиатурой (§5, v1.3).
## Смещение — высота клавиатуры; на десктопе она 0, тогда поле просто
## прокручивается в видимую зону. Все функции без состояния.

const MARGIN := 16.0


## Прокручивает ScrollContainer так, чтобы поле из нижней половины оказалось
## над клавиатурой. Позиции — через get_global_rect(), без рекурсии сигналов.
static func reveal(scroll: ScrollContainer, field: Control, keyboard_height: float) -> void:
	if scroll == null or field == null:
		return
	if not scroll.is_inside_tree() or not field.is_inside_tree():
		return
	var field_rect := field.get_global_rect()
	var viewport_rect := scroll.get_global_rect()
	var local_top := field_rect.position.y - viewport_rect.position.y
	var local_bottom := local_top + field_rect.size.y
	## Поле в верхней половине экрана — не трогаем страницу.
	if local_top < viewport_rect.size.y * 0.5:
		return
	var limit := viewport_rect.size.y - maxf(0.0, keyboard_height) - MARGIN
	if local_bottom <= limit and local_top >= 0.0:
		return
	var shift := local_bottom - limit
	if shift <= 0.0:
		return
	scroll.scroll_vertical = clampi(scroll.scroll_vertical + int(ceil(shift)),
			0, int(maxf(0.0, scroll_range(scroll))))


## Полный диапазон вертикальной прокрутки контейнера.
static func scroll_range(scroll: ScrollContainer) -> float:
	if scroll == null:
		return 0.0
	var bar := scroll.get_v_scroll_bar()
	var range := bar.max_value - bar.page
	if range > 0.0:
		return range
	var first := scroll.get_child(0) as Control
	if first == null:
		return 0.0
	return maxf(0.0, first.get_combined_minimum_size().y - scroll.size.y)
