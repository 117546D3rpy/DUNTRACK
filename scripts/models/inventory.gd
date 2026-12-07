class_name InventoryState
extends RefCounted
## Инвентарь: предметы, экипировка, деньги. Лимит настроек передаётся снаружи,
## чтобы модель не зависела от персонажа.

const CURRENCY_KEYS := ["pp", "gp", "ep", "sp", "cp"]
const COINS_PER_POUND := 50.0

var money: Dictionary = {"pp": 0, "gp": 0, "ep": 0, "sp": 0, "cp": 0}
var items: Array = []


func add_item(item: ItemInstance) -> void:
	items.append(item)


func find_item(item_id: String) -> ItemInstance:
	for item in items:
		if not (item is ItemInstance):
			continue
		if item.id == item_id:
			return item
		var nested := _find_in_contents(item, item_id)
		if nested != null:
			return nested
	return null


func _find_in_contents(parent: ItemInstance, item_id: String) -> ItemInstance:
	for child in parent.contents:
		if not (child is ItemInstance):
			continue
		if child.id == item_id:
			return child
		var nested := _find_in_contents(child, item_id)
		if nested != null:
			return nested
	return null


func index_of(item_id: String) -> int:
	for index in range(items.size()):
		if items[index].id == item_id:
			return index
	return -1


func remove_item(item_id: String) -> bool:
	var index := index_of(item_id)
	if index >= 0:
		items.remove_at(index)
		return true
	for item in items:
		if item is ItemInstance and _remove_from_contents(item, item_id):
			return true
	return false


func _remove_from_contents(parent: ItemInstance, item_id: String) -> bool:
	for index in range(parent.contents.size()):
		var child: Variant = parent.contents[index]
		if not (child is ItemInstance):
			continue
		if (child as ItemInstance).id == item_id:
			parent.contents.remove_at(index)
			return true
		if _remove_from_contents(child as ItemInstance, item_id):
			return true
	return false


func move_item(item_id: String, to_index: int) -> bool:
	var from := index_of(item_id)
	if from < 0 or items.is_empty():
		return false
	var target := clampi(to_index, 0, items.size() - 1)
	if target == from:
		return false
	var item: ItemInstance = items[from]
	items.remove_at(from)
	items.insert(target, item)
	return true


## Контейнер, в котором лежит предмет; null — предмет верхнего уровня.
func parent_of(item_id: String) -> ItemInstance:
	for item in items:
		if not (item is ItemInstance):
			continue
		if item.id == item_id:
			return null
		var parent := _parent_in(item, item_id)
		if parent != null:
			return parent
	return null


func _parent_in(container: ItemInstance, item_id: String) -> ItemInstance:
	for child in container.contents:
		if not (child is ItemInstance):
			continue
		if child.id == item_id:
			return container
		var parent := _parent_in(child, item_id)
		if parent != null:
			return parent
	return null


## Переложить предмет в контейнер (или вложенный контейнер).
func move_item_to_container(item_id: String, container_id: String) -> bool:
	if item_id == container_id:
		return false
	var item := find_item(item_id)
	var container := find_item(container_id)
	if item == null or container == null or not container.container:
		return false
	if _contains_item(item, container_id):
		return false
	if not remove_item(item_id):
		return false
	container.contents.append(item)
	return true


## Вернуть вложенный предмет на верхний уровень списка.
func move_item_to_top(item_id: String, to_index: int) -> bool:
	if index_of(item_id) >= 0:
		return false
	var item := find_item(item_id)
	if item == null or not remove_item(item_id):
		return false
	items.insert(clampi(to_index, 0, items.size()), item)
	return true


## Полностью опустошить контейнер: содержимое становится обычными предметами.
func empty_container_into_items(container_id: String) -> int:
	var container := find_item(container_id)
	if container == null or container.contents.is_empty():
		return 0
	var moved: Array = container.contents.duplicate()
	container.contents.clear()
	var index := index_of(container_id)
	var insert_at := index + 1 if index >= 0 else items.size()
	for child in moved:
		if child is ItemInstance:
			items.insert(insert_at, child)
			insert_at += 1
	return moved.size()


func _contains_item(container: ItemInstance, item_id: String) -> bool:
	for child in container.contents:
		if not (child is ItemInstance):
			continue
		if child.id == item_id or _contains_item(child, item_id):
			return true
	return false


func attunement_count() -> int:
	var total := 0
	for item in items:
		if item is ItemInstance and item.attuned:
			total += 1
	return total


func equip(item_id: String) -> Dictionary:
	var item := find_item(item_id)
	if item == null:
		return {"ok": false, "message": "Предмет не найден"}
	## Предметы в контейнере не экипируются, пока их не достанут.
	if parent_of(item_id) != null:
		return {
			"ok": false,
			"message": "Предмет лежит в контейнере. Сначала достаньте его.",
		}
	if item.equipped:
		return {"ok": true, "message": ""}
	item.equipped = true
	return {"ok": true, "message": ""}


## Настройка отдельно от экипировки: занимает слот и не зависит от надевания.
func attune(item_id: String, attunement_limit: int) -> Dictionary:
	var item := find_item(item_id)
	if item == null:
		return {"ok": false, "message": "Предмет не найден"}
	if parent_of(item_id) != null:
		return {
			"ok": false,
			"message": "Предмет лежит в контейнере. Сначала достаньте его.",
		}
	if not item.attunement:
		return {"ok": false, "message": "Предмет не требует настройки"}
	if item.attuned:
		return {"ok": true, "message": ""}
	if attunement_count() >= attunement_limit:
		return {
			"ok": false,
			"message": "Лимит настроек %d уже занят. Снимите другой предмет." % attunement_limit,
		}
	item.attuned = true
	return {"ok": true, "message": ""}


func unattune(item_id: String) -> void:
	var item := find_item(item_id)
	if item != null:
		item.attuned = false


func unequip(item_id: String) -> void:
	var item := find_item(item_id)
	if item != null:
		item.equipped = false


func add_money(currency: String, delta: int) -> void:
	if not money.has(currency):
		return
	money[currency] = maxi(0, int(money[currency]) + delta)


## Точный ввод суммы долгим нажатием (§5): кламп 0..999999.
func set_money(currency: String, value: int) -> void:
	if not money.has(currency):
		return
	money[currency] = clampi(value, 0, 999999)


func total_coins() -> int:
	var total := 0
	for key in CURRENCY_KEYS:
		total += int(money.get(key, 0))
	return total


func money_weight() -> float:
	return float(total_coins()) / COINS_PER_POUND


func item_weight() -> float:
	var total := 0.0
	for item in items:
		if item is ItemInstance:
			total += (item as ItemInstance).inventory_weight()
	return total


func total_weight(include_money: bool = true) -> float:
	return item_weight() + (money_weight() if include_money else 0.0)


func adjust_charge(item_id: String, delta: int) -> void:
	var item := find_item(item_id)
	if item != null:
		item.adjust_charge(delta)


func to_dict() -> Dictionary:
	var serialized: Array = []
	for item in items:
		serialized.append(item.to_dict())
	return {
		"money": money.duplicate(),
		"items": serialized,
	}


static func from_dict(data: Dictionary) -> InventoryState:
	var inventory := InventoryState.new()
	var raw_money: Variant = data.get("money")
	if raw_money is Dictionary:
		for key in CURRENCY_KEYS:
			inventory.money[key] = maxi(0, int(raw_money.get(key, 0)))
	var raw_items: Variant = data.get("items")
	if raw_items is Array:
		for raw in raw_items:
			if raw is Dictionary:
				inventory.items.append(ItemInstance.from_dict(raw))
	return inventory
