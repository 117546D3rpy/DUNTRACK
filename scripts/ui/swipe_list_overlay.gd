class_name SwipeListOverlay
extends Control
## Свайп и тап поверх ItemList (v1.5.1): сам ItemList не листается пальцем.
## Оверлей прокручивает его вертикальный скроллбар и выбирает строку по тапу.

signal tapped(index: int)
signal activated(index: int)

const THRESHOLD := 12.0
const DOUBLE_TAP_MS := 400

var list: ItemList = null

var _active := false
var _accum := 0.0
var _scrolling := false
var _last_tap_index := -1
var _last_tap_time := 0


func _gui_input(event: InputEvent) -> void:
	if list == null:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_active = true
			_accum = 0.0
			_scrolling = false
		elif _active:
			_active = false
			if not _scrolling:
				_tap(event.position)
			_scrolling = false
	elif event is InputEventScreenDrag and _active:
		_accum += event.relative.y
		if not _scrolling and absf(_accum) > THRESHOLD:
			_scrolling = true
		if _scrolling:
			_scroll_by(-event.relative.y)


func _scroll_by(delta: float) -> void:
	var bar := list.get_v_scroll_bar()
	var maximum := maxf(0.0, bar.max_value - bar.page)
	bar.value = clampf(bar.value + delta, 0.0, maximum)


func _tap(position: Vector2) -> void:
	var index := list.get_item_at_position(position)
	if index < 0:
		return
	list.select(index)
	tapped.emit(index)
	var now := Time.get_ticks_msec()
	if index == _last_tap_index and now - _last_tap_time <= DOUBLE_TAP_MS:
		activated.emit(index)
		_last_tap_index = -1
	else:
		_last_tap_index = index
		_last_tap_time = now
