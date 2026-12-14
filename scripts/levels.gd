extends RefCounted
## Banorna som går att välja på startskärmen. Varje bana är en egen scen vars rotnod
## (level_root.gd) ställer in course.gd innan resten av scenen skapas.

const LIST := [
	{"id": "coast", "name": "Kustvägen", "sub": "en solig kustväg, så långt du orkar", "scene": "res://Main.tscn"},
	{"id": "alpine", "name": "Alpvägen", "sub": "brant asfalt högt över dalen – på rullskridskor", "scene": "res://scenes/AlpineLevel.tscn"},
]


static func info(id: String) -> Dictionary:
	for l in LIST:
		if l["id"] == id:
			return l
	return LIST[0]
