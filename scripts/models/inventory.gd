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
		if item.id == item_id:
			return item
	return null


func index_of(item_id: String) -> int:
	for index in range(items.size()):
		if items[index].id == item_id:
			return index
	return -1


func remove_item(item_id: String) -> bool:
	var index := index_of(item_id)
	if index < 0:
		return false
	items.remove_at(index)
	return true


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


func attunement_count() -> int:
	var total := 0
	for item in items:
		if item.equipped and item.attunement:
			total += 1
	return total


func equipped_count() -> int:
	var total := 0
	for item in items:
		if item.equipped:
			total += 1
	return total


func equipped_items() -> Array:
	var result: Array = []
	for item in items:
		if item.equipped:
			result.append(item)
	return result


func equip(item_id: String, attunement_limit: int) -> Dictionary:
	var item := find_item(item_id)
	if item == null:
		return {"ok": false, "message": "Предмет не найден"}
	if item.equipped:
		return {"ok": true, "message": ""}
	if item.attunement and attunement_count() >= attunement_limit:
		return {
			"ok": false,
			"message": "Лимит настроек %d уже занят. Снимите другой предмет." % attunement_limit,
		}
	item.equipped = true
	return {"ok": true, "message": ""}


func unequip(item_id: String) -> void:
	var item := find_item(item_id)
	if item != null:
		item.equipped = false


func toggle_equip(item_id: String, attunement_limit: int) -> Dictionary:
	var item := find_item(item_id)
	if item == null:
		return {"ok": false, "message": "Предмет не найден"}
	if item.equipped:
		item.equipped = false
		return {"ok": true, "message": ""}
	return equip(item_id, attunement_limit)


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
		total += item.total_weight()
	return total


func total_weight() -> float:
	return item_weight() + money_weight()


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
