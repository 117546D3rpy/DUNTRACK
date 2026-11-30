class_name ScrollSwipe
extends VBoxContainer
## Свайп-прокрутка содержимого (v1.5.1). Godot ScrollContainer сам не
## прокручивается пальцем, а панели поглощают touch. Touch-события
## всплывают от панелей к этому VBox; рельсы и кнопки их поглощают
## (accept_event), поэтому драг по ним не листает страницу.

const THRESHOLD := 12.0

## Контейнер, который нужно прокручивать.
var scroll: ScrollContainer = null

var _active := false
var _accum := 0.0
var _scrolling := false


func _ready() -> void:
	## Панели по умолчанию поглощают touch (MOUSE_FILTER_STOP). Пропускаем
	## события от них к этому VBox; кнопки, поля и рельсы оставляем как есть.
	child_order_changed.connect(_on_child_order_changed)
	call_deferred("_relax_tree")


func _on_child_order_changed() -> void:
	call_deferred("_relax_tree")


func _relax_tree() -> void:
	_relax_children(self)


func _relax_children(node: Node) -> void:
	for child in node.get_children():
		if child is Control:
			_relax_control(child as Control)
		_relax_children(child)


func _relax_control(control: Control) -> void:
	if control is BaseButton or control is LineEdit or control is TextEdit \
			or control is ItemList or control is ScrollBar or control is Range \
			or control is TrackerRail:
		return
	if control.has_meta("keep_mouse_filter"):
		return
	if control.mouse_filter == Control.MOUSE_FILTER_STOP:
		control.mouse_filter = Control.MOUSE_FILTER_PASS


func _gui_input(event: InputEvent) -> void:
	if scroll == null or not scroll.is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_active = true
			_accum = 0.0
			_scrolling = false
		elif _active:
			_active = false
			_scrolling = false
	elif event is InputEventScreenDrag and _active:
		_accum += event.relative.y
		if not _scrolling and absf(_accum) > THRESHOLD:
			_scrolling = true
		if not _scrolling:
			return
		var bar := scroll.get_v_scroll_bar()
		var maximum := maxf(0.0, bar.max_value - bar.page)
		var next := clampf(float(scroll.scroll_vertical) - event.relative.y, 0.0, maximum)
		scroll.scroll_vertical = int(round(next))
