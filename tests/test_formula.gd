extends "res://tests/test_case.gd"
## Парсер строковых формул §8.12: то, что распознано — в эффекты,
## остальное остаётся текстом.


func test_damage_dice() -> bool:
	assert_eq(Rules.parse_formula("1к8 (рубящий)").get("damage_dice"), "1к8", "1к8")
	assert_eq(Rules.parse_formula("2к6+3 огнём").get("damage_dice"), "2к6", "2к6")
	assert_eq(Rules.parse_formula("1к 12").get("damage_dice"), "1к12", "пробел между к и числом")
	var plain := Rules.parse_formula("Просто описание")
	assert_is_null(plain.get("damage_dice"), "нераспознанное — null")
	return true


func test_bonuses() -> bool:
	assert_eq(Rules.parse_formula("+2 к атаке и урону").get("attack_bonus"), 2, "бонус атаки")
	assert_eq(Rules.parse_formula("+1 к КД").get("ac_bonus"), 1, "бонус КД")
	assert_eq(Rules.parse_formula("+3 к УЗ").get("ac_bonus"), 3, "бонус УЗ")
	assert_eq(Rules.parse_formula("КД 15").get("ac_base"), 15, "база КД")
	assert_eq(Rules.parse_formula("КД 12 + Лов (макс. 2)").get("dex_cap"), 2, "предел Ловкости")
	assert_is_null(Rules.parse_formula("макс. 2").get("ac_base"), "предел без базы")
	return true


func test_combined_formula() -> bool:
	var parsed := Rules.parse_formula("1к10 (рубящий), +1 к атаке, КД 16, макс. 2")
	assert_eq(parsed.get("damage_dice"), "1к10", "кость")
	assert_eq(parsed.get("attack_bonus"), 1, "атака")
	assert_eq(parsed.get("ac_base"), 16, "КД")
	assert_eq(parsed.get("dex_cap"), 2, "предел")
	assert_is_null(parsed.get("ac_bonus"), "бонуса КД нет")
	return true
