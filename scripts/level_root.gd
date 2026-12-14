extends Node3D
## Rotnoden i en banscen. Väljer banans upplägg (course.gd) redan i _init(), alltså innan
## vägen, spelaren och kameran skapas – de läser värdena när de byggs.
## level_id sätts av underklasserna (coast_level.gd, alpine_level.gd): exporterade värden
## finns inte ännu i _init().

const COURSE := preload("res://scripts/course.gd")


func _level_id() -> String:
	return "coast"


func _init() -> void:
	COURSE.configure(_level_id())
