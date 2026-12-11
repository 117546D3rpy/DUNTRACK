class_name AppTheme
extends RefCounted
## Тема «дерево и пергамент» (§14): общий Theme для всех вкладок,
## процедурная текстура дерева и шрифт PT Serif с запасным SystemFont.

# Палитра §14.
const PARCHMENT := Color(0.914, 0.847, 0.690)      # #e9d8b0
const PARCHMENT_TEXT := Color(0.914, 0.847, 0.690) # текст на дереве и кнопках
const INK := Color(0.227, 0.165, 0.094)            # #3a2a18
const INK_SOFT := Color(0.478, 0.400, 0.278)
const LEATHER := Color(0.353, 0.275, 0.196)        # #5a4632
const BUTTON_BG := Color(0.478, 0.353, 0.227)      # #7a5a3a
const BUTTON_HOVER := Color(0.553, 0.420, 0.278)
const BUTTON_PRESSED := Color(0.373, 0.271, 0.173)
const BUTTON_DISABLED := Color(0.612, 0.541, 0.420)
const DANGER := Color(0.541, 0.184, 0.137)         # #8a2f23
const DANGER_HOVER := Color(0.635, 0.255, 0.200)
const DANGER_PRESSED := Color(0.427, 0.141, 0.106)
const BRASS := Color(0.541, 0.427, 0.231)          # #8a6d3b
const WOOD_DARK := Color(0.184, 0.129, 0.082)      # #2f2115

const REGULAR_PATH := "res://assets/fonts/PT_Serif-Web-Regular.ttf"
const BOLD_PATH := "res://assets/fonts/PT_Serif-Web-Bold.ttf"

static var _wood_cache: Texture2D = null


static func build() -> Theme:
	var theme := Theme.new()
	var regular := regular_font()
	var bold := bold_font()
	theme.default_font = regular
	theme.default_font_size = 20

	# Текстовые узлы.
	theme.set_color("font_color", "Label", INK)
	theme.set_color("font_color", "RichTextLabel", INK)
	theme.set_color("default_color", "RichTextLabel", INK)
	theme.set_font("font", "Label", regular)
	theme.set_font("font", "RichTextLabel", regular)

	# Заголовки — отдельный тип-вариация с жирным начертанием.
	theme.set_type_variation("HeaderLabel", "Label")
	theme.set_font("font", "HeaderLabel", bold)
	theme.set_font_size("font_size", "HeaderLabel", 26)
	theme.set_color("font_color", "HeaderLabel", INK)

	# Пергаментные панели.
	theme.set_stylebox("panel", "Panel", parchment_style())
	theme.set_stylebox("panel", "PanelContainer", parchment_style())
	theme.set_stylebox("panel", "PopupPanel", parchment_style())
	theme.set_stylebox("panel", "TooltipPanel", parchment_style())

	# Кнопки.
	theme.set_font("font", "Button", regular)
	theme.set_font_size("font_size", "Button", 22)
	theme.set_color("font_color", "Button", PARCHMENT_TEXT)
	theme.set_color("font_hover_color", "Button", Color(0.976, 0.933, 0.847))
	theme.set_color("font_pressed_color", "Button", PARCHMENT_TEXT)
	theme.set_color("font_hover_pressed_color", "Button", PARCHMENT_TEXT)
	theme.set_color("font_disabled_color", "Button", Color(0.902, 0.855, 0.749))
	theme.set_stylebox("normal", "Button", button_style(BUTTON_BG))
	theme.set_stylebox("hover", "Button", button_style(BUTTON_HOVER))
	theme.set_stylebox("pressed", "Button", button_style(BUTTON_PRESSED, BRASS))
	theme.set_stylebox("hover_pressed", "Button", button_style(BUTTON_PRESSED, BRASS))
	theme.set_stylebox("disabled", "Button", button_style(BUTTON_DISABLED))
	theme.set_stylebox("focus", "Button", focus_style())

	# Опасные действия (удаление, сброс).
	theme.set_type_variation("DangerButton", "Button")
	theme.set_font("font", "DangerButton", bold)
	theme.set_font_size("font_size", "DangerButton", 22)
	theme.set_color("font_color", "DangerButton", PARCHMENT_TEXT)
	theme.set_color("font_hover_color", "DangerButton", Color(0.976, 0.933, 0.847))
	theme.set_color("font_pressed_color", "DangerButton", PARCHMENT_TEXT)
	theme.set_stylebox("normal", "DangerButton", button_style(DANGER))
	theme.set_stylebox("hover", "DangerButton", button_style(DANGER_HOVER))
	theme.set_stylebox("pressed", "DangerButton", button_style(DANGER_PRESSED))
	theme.set_stylebox("hover_pressed", "DangerButton", button_style(DANGER_PRESSED))
	theme.set_stylebox("focus", "DangerButton", focus_style())

	# Поля ввода.
	for field_type in ["LineEdit", "TextEdit"]:
		theme.set_font("font", field_type, regular)
		theme.set_font_size("font_size", field_type, 20)
		theme.set_color("font_color", field_type, INK)
		theme.set_color("font_uneditable_color", field_type, INK_SOFT)
		theme.set_color("font_placeholder_color", field_type, INK_SOFT)
		theme.set_color("caret_color", field_type, INK)
		theme.set_color("selection_color", field_type, Color(0.353, 0.275, 0.196, 0.30))
		theme.set_stylebox("normal", field_type, field_style())
		theme.set_stylebox("focus", field_type, field_style(true))
		theme.set_stylebox("read_only", field_type, field_style())

	theme.set_stylebox("normal", "CheckButton", StyleBoxEmpty.new())
	theme.set_stylebox("pressed", "CheckButton", StyleBoxEmpty.new())
	theme.set_stylebox("hover", "CheckButton", StyleBoxEmpty.new())
	for state in ["font_color", "font_hover_color", "font_pressed_color",
			"font_hover_pressed_color", "font_focus_color"]:
		theme.set_color(state, "CheckButton", INK)
	theme.set_font("font", "CheckButton", regular)
	theme.set_font_size("font_size", "CheckButton", 20)

	# Полосы прокрутки — латунные.
	theme.set_stylebox("scroll", "VScrollBar", bar_style(Color(0.353, 0.275, 0.196, 0.25), 10))
	theme.set_stylebox("grabber", "VScrollBar", bar_style(BRASS, 10))
	theme.set_stylebox("grabber_highlight", "VScrollBar", bar_style(Color(0.647, 0.529, 0.322), 10))
	theme.set_stylebox("grabber_pressed", "VScrollBar", bar_style(LEATHER, 10))
	theme.set_stylebox("scroll", "HScrollBar", bar_style(Color(0.353, 0.275, 0.196, 0.25), 10))
	theme.set_stylebox("grabber", "HScrollBar", bar_style(BRASS, 10))
	theme.set_stylebox("grabber_highlight", "HScrollBar", bar_style(Color(0.647, 0.529, 0.322), 10))
	theme.set_stylebox("grabber_pressed", "HScrollBar", bar_style(LEATHER, 10))

	# Подсказки.
	theme.set_color("font_color", "TooltipLabel", INK)
	theme.set_font("font", "TooltipLabel", regular)

	# Диалоги (сброс, подтверждения).
	for dialog_type in ["AcceptDialog", "ConfirmationDialog", "Window"]:
		theme.set_stylebox("panel", dialog_type, parchment_style(10))
	theme.set_color("font_color", "AcceptDialog", INK)
	theme.set_color("font_color", "ConfirmationDialog", INK)

	# Выпадающий список конфигураций персонажей (единственное исключение).
	theme.set_font("font", "OptionButton", regular)
	theme.set_font_size("font_size", "OptionButton", 18)
	theme.set_color("font_color", "OptionButton", INK)
	theme.set_color("font_hover_color", "OptionButton", INK)
	theme.set_color("font_pressed_color", "OptionButton", INK)
	theme.set_color("font_hover_pressed_color", "OptionButton", INK)
	theme.set_color("font_disabled_color", "OptionButton", INK_SOFT)
	theme.set_stylebox("normal", "OptionButton", field_style())
	theme.set_stylebox("hover", "OptionButton", field_style())
	theme.set_stylebox("pressed", "OptionButton", field_style(true))
	theme.set_stylebox("hover_pressed", "OptionButton", field_style(true))
	theme.set_stylebox("disabled", "OptionButton", field_style())

	theme.set_font("font", "PopupMenu", regular)
	theme.set_font_size("font_size", "PopupMenu", 18)
	theme.set_color("font_color", "PopupMenu", INK)
	theme.set_color("font_hover_color", "PopupMenu", INK)
	theme.set_color("font_pressed_color", "PopupMenu", INK)
	theme.set_color("font_accelerator_color", "PopupMenu", INK_SOFT)
	theme.set_color("font_disabled_color", "PopupMenu", INK_SOFT)
	theme.set_stylebox("panel", "PopupMenu", parchment_style(8))
	var menu_hover := StyleBoxFlat.new()
	menu_hover.bg_color = Color(0.541, 0.427, 0.231, 0.22)
	menu_hover.set_corner_radius_all(4)
	theme.set_stylebox("hover", "PopupMenu", menu_hover)

	# Списки словаря: выбранная строка мягко подсвечена латунью.
	var list_selected := StyleBoxFlat.new()
	list_selected.bg_color = Color(0.541, 0.427, 0.231, 0.26)
	list_selected.set_corner_radius_all(6)
	theme.set_stylebox("selected", "ItemList", list_selected)
	theme.set_stylebox("selected_focus", "ItemList", list_selected)
	theme.set_color("font_color", "ItemList", INK)
	theme.set_color("font_selected_color", "ItemList", INK)

	return theme


static func parchment_style(radius: int = 6, border: int = 2) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = PARCHMENT
	style.border_color = LEATHER
	style.set_border_width_all(border)
	style.set_corner_radius_all(radius)
	return style


static func regular_font() -> Font:
	var font: Font = _load_font(REGULAR_PATH)
	if font != null:
		return font
	var system := SystemFont.new()
	system.font_names = PackedStringArray(["Georgia", "Times New Roman"])
	return system


static func bold_font() -> Font:
	var font: Font = _load_font(BOLD_PATH)
	if font != null:
		return font
	var system := SystemFont.new()
	system.font_names = PackedStringArray(["Georgia", "Times New Roman"])
	system.font_weight = 700
	return system


static func _load_font(path: String) -> Font:
	if not ResourceLoader.exists(path):
		return null
	var resource: Resource = load(path)
	if resource is Font:
		return resource
	return null


## Процедурное дерево: вытянутый по горизонтали низкоконтрастный шум.
## Кэшируется: текстура создаётся один раз на процесс.
static func wood_texture() -> Texture2D:
	if _wood_cache != null:
		return _wood_cache
	var noise := FastNoiseLite.new()
	noise.seed = 11
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 1.0
	noise.fractal_octaves = 3
	var dark := Color(0.173, 0.110, 0.067)
	var light := Color(0.353, 0.239, 0.149)
	var size := 256
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGB8)
	for y in size:
		for x in size:
			# x почти не меняется, y меняется чаще — волокна идут по горизонтали.
			var value := noise.get_noise_2d(float(x) * 0.12, float(y) * 0.55)
			var t := clampf(0.5 + value * 0.32, 0.0, 1.0)
			image.set_pixel(x, y, dark.lerp(light, t))
	_wood_cache = ImageTexture.create_from_image(image)
	return _wood_cache


static func button_style(color: Color, border_color: Color = LEATHER) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border_color
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	return style


static func field_style(focused: bool = false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.957, 0.910, 0.796)
	style.border_color = BRASS if focused else LEATHER
	style.set_border_width_all(3 if focused else 2)
	style.set_corner_radius_all(6)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	return style


static func focus_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_color = BRASS
	style.set_border_width_all(3)
	style.set_corner_radius_all(8)
	return style


static func bar_style(color: Color, width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(width / 2)
	style.content_margin_left = width
	style.content_margin_right = width
	return style
