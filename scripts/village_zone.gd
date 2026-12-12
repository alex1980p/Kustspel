extends Area3D
## Infarten till byn (scenes/VillageZone.tscn): när spelaren åker in startar sorlet och
## "Byn – Sista spurten!" visas kort (game.gd / audio.gd via gruppen "game").
##
##   VillageZone (Area3D, det här skriptet)
##   ├─ CollisionShape3D       tvärs över vägen
##   └─ Sign (Node3D)          välkomstskylten på trottoaren

var _done := false


func _ready() -> void:
	body_entered.connect(func(body: Node3D):
		if not _done and body.is_in_group("player"):
			_done = true
			get_tree().call_group("game", "enter_village"))
