extends Node3D
## Lägger ut kurviga vägbitar längs road_path framför spelaren och tar bort dem bakom.
## Håller också havet ~sea_depth under spelaren, låter kustbyn följa med långt fram,
## placerar klippor i vattenbrynet nedanför stupet och flyttar världen tillbaka mot origo
## med jämna mellanrum ("floating origin").

const ROAD_PATH := preload("res://scripts/road_path.gd")
const RC := preload("res://scripts/road_chunk.gd")
const CHUNK_SCENE := preload("res://scenes/RoadChunk.tscn")
const ROCK := preload("res://scenes/props/SeaRock.tscn")
const COURSE := preload("res://scripts/course.gd")

@export var player_path: NodePath
@export var camera_path: NodePath
@export var sea_path: NodePath
@export var bay_path: NodePath
@export var chunks_ahead := 7
@export var chunks_behind := 1
@export var sea_depth := 150.0              ## Havsytan ligger så här långt under vägen där spelaren är.
@export var bay_distance := 560.0           ## Kustbyn ligger så här långt framför spelaren.
## Tid per bildruta (mikrosekunder) för att bygga gräs på nya vägbitar. Litet nog att aldrig
## ge ett hack, men räcker för att en vägbit ska vara klar långt innan spelaren når den.
@export var grass_budget_usec := 2500
@export var origin_shift_distance := 800.0  ## Flytta tillbaka världen mot origo var 800:e meter.

var path = ROAD_PATH.new()
var origin := PackedFloat64Array([0.0, 0.0, 0.0])

var _origin_s := 0.0
var _chunks := {}   # index -> {"node": Node3D, "rocks": Array}
var _chunk_root: Node3D
var _rock_root: Node3D

@onready var _player: Node3D = get_node(player_path)
@onready var _camera: Node3D = get_node(camera_path)
@onready var _sea: Node3D = get_node(sea_path)
@onready var _bay: Node3D = get_node_or_null(bay_path)


func _ready() -> void:
	if preload("res://scripts/platform.gd").is_mobile():
		chunks_ahead = mini(chunks_ahead, 5)
		grass_budget_usec = 1200    # långsammare processor: mindre bygge per bildruta
	_chunk_root = Node3D.new()
	_chunk_root.name = "Chunks"
	add_child(_chunk_root)
	_rock_root = Node3D.new()
	_rock_root.name = "SeaRocks"
	add_child(_rock_root)
	_player.set("road", self)
	# Första gången mållinjen skapas byggs partikelmaterialen (~10 ms) – gör det här under
	# laddningen i stället för mitt i åket när bryggan dyker upp.
	preload("res://scenes/FinishLine.tscn").instantiate().free()
	_initial = true          # vid start får allt byggas direkt (det syns bakom laddningen)
	_update_chunks()
	_initial = false
	_follow()


var _initial := false
var _grass_queue := []


func _process(_delta: float) -> void:
	var deadline := Time.get_ticks_usec() + grass_budget_usec
	while not _grass_queue.is_empty():
		var c = _grass_queue[0]
		if not is_instance_valid(c) or c.is_queued_for_deletion():
			_grass_queue.pop_front()
			continue
		if not c.build_step(deadline):
			return
		_grass_queue.pop_front()


func _physics_process(_delta: float) -> void:
	_maybe_shift_origin()
	_update_chunks()
	_follow()


## Punkt på vägen: sträcka s, sidoavstånd från mitten (höger = +), höjd över vägytan.
func world_point(s: float, lateral := 0.0, height := 0.0) -> Vector3:
	return path.local(s, origin) + ROAD_PATH.right(s) * lateral + Vector3.UP * height


var _rail_cache := {}


## Grindbara kanter vid sträckan s: trottoarkanten och murkrönet hela vägen, plus räcken
## där de står. Varje kant: {kind, lat (sidoläge), h (höjd över vägen), s1 (där den tar slut)}.
func grind_lines(s: float) -> Array:
	# Trottoarkanten och muren tar slut där bryggan börjar.
	var edge_end := COURSE.PIER_S - 1.0
	if s >= edge_end:
		return []
	var out := [
		{"kind": "curb", "lat": RC.ROAD_HALF, "h": RC.SIDEWALK_H, "s1": edge_end},
		{"kind": "ledge", "lat": RC.LEDGE_LAT, "h": RC.WALL_H, "s1": edge_end},
	]
	var idx := int(floor(s / RC.CHUNK_LENGTH))
	if not _rail_cache.has(idx):
		if _rail_cache.size() > 64:
			_rail_cache.clear()
		_rail_cache[idx] = RC.rails_for(idx)
	for r: Vector2 in _rail_cache[idx]:
		if s >= r.x + 0.3 and s < r.y - 0.4:
			out.append({"kind": "rail", "lat": RC.RAIL_LAT, "h": RC.RAIL_H, "s1": r.y - 0.4})
	return out


func player_s() -> float:
	return _player.get("distance")


## Havsytan: uppe på berget hänger den sea_depth under spelaren (så kusten alltid syns),
## längre ner ligger den på sin riktiga, fasta nivå (path.sea_y) – där vägen når ner till kajen.
func sea_level() -> float:
	var s := player_s()
	return world_point(s).y - minf(sea_depth, path.sea_depth(s))


func chunk_count() -> int:
	return _chunk_root.get_child_count()


func _update_chunks() -> void:
	var current := int(floor(player_s() / RC.CHUNK_LENGTH))
	var first := current - chunks_behind
	var last := mini(current + chunks_ahead, COURSE.LAST_CHUNK)   # banan slutar vid bryggan
	for idx in _chunks.keys():
		if idx < first or idx > last:
			var rec: Dictionary = _chunks[idx]
			rec["node"].queue_free()
			for r in rec["rocks"]:
				r["node"].queue_free()
			_chunks.erase(idx)
	for idx in range(first, last + 1):
		if not _chunks.has(idx):
			_spawn(idx)


func _spawn(idx: int) -> void:
	var s0 := idx * RC.CHUNK_LENGTH
	var chunk: Node3D = CHUNK_SCENE.instantiate()
	chunk.name = "Chunk%d" % idx
	chunk.position = world_point(s0)
	_chunk_root.add_child(chunk)
	# Vägbitar långt fram byggs klart över några bildrutor; den spelaren står på byggs direkt.
	var near := idx <= int(floor(player_s() / RC.CHUNK_LENGTH)) + 1
	chunk.setup(idx, path, s0, not (_initial or near))
	if chunk.grass_pending:
		_grass_queue.append(chunk)

	# Klippor i vattnet nedanför stupet (y sätts varje bild efter havsytan).
	var rocks := []
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(idx * 104729 + 3)
	for i in (0 if idx >= 19 else rng.randi_range(2, 4)):   # i byn ligger båtar i stället
		var rock: Node3D = ROCK.instantiate()
		var sc := rng.randf_range(1.4, 3.6)
		rock.scale = Vector3(sc, sc * rng.randf_range(0.5, 0.9), sc)
		rock.rotation.y = rng.randf_range(0, TAU)
		_rock_root.add_child(rock)
		rocks.append({"node": rock, "s": s0 + rng.randf_range(0.0, RC.CHUNK_LENGTH), "off": rng.randf_range(1.0, 28.0), "sink": rng.randf_range(0.5, 2.5) * sc})
	_chunks[idx] = {"node": chunk, "rocks": rocks}


## Hur långt ut från vägens mitt stupet når en viss nivå (meter under vägytan).
static func cliff_lateral_at_depth(depth: float) -> float:
	var e := RC.edge_x()
	var pts := [Vector2(0.0, e), Vector2(10.0, e + 4.0), Vector2(70.0, e + 16.0), Vector2(200.0, e + 70.0), Vector2(RC.CLIFF_DROP, e + RC.CLIFF_RUN)]
	for i in pts.size() - 1:
		if depth <= pts[i + 1].x:
			return lerpf(pts[i].y, pts[i + 1].y, inverse_lerp(pts[i].x, pts[i + 1].x, maxf(depth, 0.0)))
	return pts[-1].y


func _follow() -> void:
	var sea_y := sea_level()
	var p := _player.global_position
	_sea.global_position = Vector3(p.x, sea_y, p.z)
	if _bay:
		# Nere i byn är kameran nära vattnet: skjut kustbyn längre bort, så att den blir en
		# låg landremsa vid horisonten i stället för en brant sluttning rakt framför bryggan.
		var far := bay_distance + maxf(0.0, player_s() - 1250.0) * 2.5
		# Mot slutet glider kustremsan bort och sjunker undan: där tar de målade bergen
		# (HorizonBackdrop) över, och annars blev den ett tunt streck vid bergens fot.
		var sink := maxf(0.0, player_s() - 1250.0) * 0.3
		_bay.global_position = Vector3(p.x, sea_y - sink, p.z - far)
		_bay.visible = sink < 60.0
	for rec in _chunks.values():
		for r in rec["rocks"]:
			var road_y: float = world_point(r["s"]).y
			var lat: float = cliff_lateral_at_depth(road_y - sea_y) + r["off"]
			var pos := world_point(r["s"], -lat)
			pos.y = sea_y - r["sink"] * 0.3
			(r["node"] as Node3D).global_position = pos


func _maybe_shift_origin() -> void:
	var s := player_s()
	if s - _origin_s < origin_shift_distance:
		return
	var new_origin := path.pos64(s)
	var shift := Vector3(new_origin[0] - origin[0], new_origin[1] - origin[1], new_origin[2] - origin[2])
	origin = new_origin
	_origin_s = s
	for rec in _chunks.values():
		var n: Node3D = rec["node"]
		n.position -= shift
		n.reset_physics_interpolation()
	_player.set("teleported", true)
	_camera.shift_origin(shift)
	get_tree().call_group("origin_shift", "shift_origin", shift)   # t.ex. djuren (wildlife.gd)
