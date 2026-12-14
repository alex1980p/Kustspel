extends Node3D
## Alpvägen: lägger ut vägbitar (alpine_chunk.gd) längs road_path framför spelaren och tar
## bort dem bakom, flyttar världen tillbaka mot origo med jämna mellanrum ("floating origin")
## och sköter målgången (ingen brygga här: efter mållinjen rullar man ut uppför och stannar;
## vägen slutar strax bakom krönet efter målet, där den aldrig syns, se course.gd).
##
## Har samma gränssnitt som kustens road_generator.gd (world_point, grind_lines, player_s,
## path, origin, sea_level, chunk_count), så att spelaren, kameran, hindren och samlar-
## objekten fungerar oförändrade.

const ROAD_PATH := preload("res://scripts/road_path.gd")
const RC := preload("res://scripts/road_chunk.gd")
const CHUNK := preload("res://scripts/alpine_chunk.gd")
const COURSE := preload("res://scripts/course.gd")
const PLATFORM := preload("res://scripts/platform.gd")

@export var player_path: NodePath
@export var camera_path: NodePath
@export var chunks_ahead := 7
@export var chunks_behind := 1
@export var origin_shift_distance := 800.0
@export var valley_depth := 100.0          ## Dalbotten ligger så här långt under vägen (sea_level).
@export var rollout_time := 3.0            ## Sekunder efter målet innan resultatet visas.
## Byggtid per bildruta för vägbitar långt fram (mikrosekunder).
@export var build_budget_usec := 2500

var path = ROAD_PATH.new()
var origin := PackedFloat64Array([0.0, 0.0, 0.0])

var _origin_s := 0.0
var _chunks := {}            # index -> vägbit
var _chunk_root: Node3D
var _queue: Array = []
var _initial := false
var _rail_cache := {}
var _finish_t := -1.0        # tid sedan målet (-1 = inte i mål än)

@onready var _player: Node3D = get_node(player_path)
@onready var _camera: Node3D = get_node(camera_path)


func _ready() -> void:
	if PLATFORM.is_mobile():
		chunks_ahead = mini(chunks_ahead, 5)
		build_budget_usec = 1200
	_chunk_root = Node3D.new()
	_chunk_root.name = "Chunks"
	add_child(_chunk_root)
	_player.set("road", self)
	_initial = true
	_update_chunks()
	_initial = false


func _process(_delta: float) -> void:
	var deadline := Time.get_ticks_usec() + build_budget_usec
	while not _queue.is_empty() and Time.get_ticks_usec() < deadline:
		var c = _queue[0]
		if not is_instance_valid(c) or c.is_queued_for_deletion():
			_queue.pop_front()
		elif c.build_step(deadline):
			c.visible = true
			_queue.pop_front()


func _physics_process(delta: float) -> void:
	_maybe_shift_origin()
	_update_chunks()
	_update_finish(delta)


## Punkt på vägen: sträcka s, sidoavstånd från mitten (höger = +), höjd över vägytan.
func world_point(s: float, lateral := 0.0, height := 0.0) -> Vector3:
	return path.local(s, origin) + ROAD_PATH.right(s) * lateral + Vector3.UP * height


## Grindbara kanter vid sträckan s: vägräcket på dalsidan, där det står.
func grind_lines(s: float) -> Array:
	var out := []
	var idx := int(floor(s / RC.CHUNK_LENGTH))
	if not _rail_cache.has(idx):
		if _rail_cache.size() > 64:
			_rail_cache.clear()
		_rail_cache[idx] = CHUNK.rails_for(idx)
	for r: Vector2 in _rail_cache[idx]:
		if s >= r.x + 0.3 and s < r.y - 0.4:
			out.append({"kind": "rail", "lat": CHUNK.RAIL_LAT, "h": CHUNK.RAIL_H, "s1": r.y - 0.4})
	return out


func player_s() -> float:
	return _player.get("distance")


## Ingen havsyta här: "havsnivån" är dalbotten långt under vägen (för kod som frågar efter den).
func sea_level() -> float:
	return world_point(player_s()).y - valley_depth


func chunk_count() -> int:
	return _chunk_root.get_child_count()


func _update_chunks() -> void:
	var current := int(floor(player_s() / RC.CHUNK_LENGTH))
	var first := current - chunks_behind
	var last := mini(current + chunks_ahead, COURSE.LAST_CHUNK)
	for idx in _chunks.keys():
		if idx < first or idx > last:
			_chunks[idx].queue_free()
			_chunks.erase(idx)
	for idx in range(first, last + 1):
		if not _chunks.has(idx):
			_spawn(idx)


func _spawn(idx: int) -> void:
	var s0 := idx * RC.CHUNK_LENGTH
	var chunk := Node3D.new()
	chunk.set_script(CHUNK)
	chunk.name = "Chunk%d" % idx
	chunk.position = world_point(s0)
	_chunk_root.add_child(chunk)
	var near := idx <= int(floor(player_s() / RC.CHUNK_LENGTH)) + 1
	chunk.setup(idx, path, s0, not (_initial or near))
	if chunk.grass_pending:
		# Göms tills den är färdigbyggd, så att man aldrig ser vägen växa fram bit för bit.
		chunk.visible = false
		_queue.append(chunk)
	_chunks[idx] = chunk


## Målgången: konfetti, jubel och slowmotion när man passerat mållinjen (FinishLine.tscn
## sköter tiden), sedan rullar man ut och stannar – och resultatet visas.
func _update_finish(delta: float) -> void:
	if not _player.get("active") or _player.get("is_crashed"):
		return
	var s := player_s()
	if _finish_t < 0.0:
		if s < COURSE.FINISH_S + 4.0:
			return
		_finish_t = 0.0
		var fin := _chunk_root.find_child("FinishLine", true, false)
		if fin and fin.has_method("_on_launched"):
			fin.call("_on_launched")       # konfetti, jubel, kameran kretsar, kort slowmotion
	_finish_t += delta
	# Mjuk utrullning (bromsar lite mer än backen drar).
	_player.set("forward_speed", maxf(0.0, float(_player.get("forward_speed")) * exp(-0.9 * delta) - 1.2 * delta))
	if _finish_t >= rollout_time and _finish_t - delta < rollout_time:
		get_tree().call_group("game", "finish_run")


func _maybe_shift_origin() -> void:
	var s := player_s()
	if s - _origin_s < origin_shift_distance:
		return
	var new_origin := path.pos64(s)
	var shift := Vector3(new_origin[0] - origin[0], new_origin[1] - origin[1], new_origin[2] - origin[2])
	origin = new_origin
	_origin_s = s
	for c in _chunks.values():
		(c as Node3D).position -= shift
		(c as Node3D).reset_physics_interpolation()
	_player.set("teleported", true)
	_camera.shift_origin(shift)
	get_tree().call_group("origin_shift", "shift_origin", shift)
