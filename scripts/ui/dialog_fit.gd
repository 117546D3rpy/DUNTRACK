class_name DialogFit
extends RefCounted
## Единая вёрстка стандартных диалогов (v1.9.1): перенос длинного текста,
## ограничение ширины/высоты экраном и центрирование с отступами.
## Иначе AcceptDialog растягивается по самой длинной строке и уезжает за край.

const MARGIN := 24
const MIN_WIDTH := 280
const MAX_WIDTH := 640


static func configure(dialog: AcceptDialog) -> void:
	if dialog == null:
		return
	dialog.dialog_autowrap = true
	dialog.min_size = Vector2i(MIN_WIDTH, 0)


## Показать диалог по центру, не выпуская его за края вьюпорта.
static func popup(dialog: AcceptDialog, host: Control) -> void:
	if dialog == null or host == null:
		return
	configure(dialog)
	var viewport_size := host.get_viewport_rect().size
	var available_width := maxi(MIN_WIDTH, int(viewport_size.x) - MARGIN * 2)
	var width := mini(available_width, MAX_WIDTH)
	var available_height := maxi(120, int(viewport_size.y) - MARGIN * 2)
	dialog.max_size = Vector2i(available_width, available_height)
	dialog.popup_centered(Vector2i(width, 0))

	## popup_centered учитывает минимальный размер содержимого; ещё раз
	## подрезаем окно и положение, если оно всё же вышло за экран.
	var fitted := dialog.size
	fitted.x = clampi(fitted.x, MIN_WIDTH, available_width)
	fitted.y = mini(maxi(fitted.y, 1), available_height)
	if fitted != dialog.size:
		dialog.size = fitted
		## После подрезки возвращаем окно в центр экрана.
		dialog.position = Vector2i(
				maxi(0, (int(viewport_size.x) - fitted.x) / 2),
				maxi(0, (int(viewport_size.y) - fitted.y) / 2))
	var position := dialog.position
	position.x = clampi(position.x, MARGIN, maxi(MARGIN, int(viewport_size.x) - fitted.x - MARGIN))
	position.y = clampi(position.y, MARGIN, maxi(MARGIN, int(viewport_size.y) - fitted.y - MARGIN))
	dialog.position = position
