extends Node3D
class_name CrowdGroup
## En grupp åskådare längs vägen eller på bryggan (scenes/CrowdGroup.tscn).
##
##   CrowdGroup (Node3D, det här skriptet)        lokalt: X = längs vägen, -Z = mot vägen
##   ├─ Spectators (Node3D)                       åskådarna skapas här i _ready()
##   ├─ CheerZone (Area3D)                        täcker vägen framför gruppen
##   │  └─ CollisionShape3D (BoxShape3D)          storleken sätts efter length/reach
##   ├─ CheerSound (AudioStreamPlayer3D)          hejaropet hörs där publiken står
##   └─ OnScreen (VisibleOnScreenNotifier3D)      animera bara när gruppen syns
##
## När spelaren åker förbi (eller landar ett trick inom zonen) byter alla till "cheer",
## ett hejarop spelas med slumpad tonhöjd och gruppen ger en liten Crowd Hype-bonus.
## Prestanda (iOS): AnimationPlayer är bara aktiv när gruppen syns på skärmen OCH spelaren
## är närmare än active_distance – annars står åskådarna stilla och kostar ingenting.

signal cheered(points: int)

const LIB := preload("res://scripts/village_library.gd")
## Riktig inspelning av publik som jublar (ca 13 s). Varje grupp spelar ett slumpat utsnitt
## ur den starka delen, så att grupperna inte låter likadant.
const CHEER := preload("res://audio/Crowd-cheering.mp3")
const CHEER_START := Vector2(0.9, 6.8)   ## Där utsnitten får börja (s) – jublet är som starkast där.
const CHEER_GAIN_DB := 6.0                ## Inspelningen är tyst – lyft den.

@export var count := 6                   ## Antal åskådare.
@export var length := 5.0                ## Gruppens bredd längs vägen (m).
@export var depth := 0.7                 ## Hur många led bakåt (m).
@export var reach := 7.0                 ## Hur långt ut mot/över vägen hejarzonen når (m).
@export var pass_points := 50            ## Bonus när spelaren åker förbi.
@export var trick_points := 150          ## Bonus när spelaren landar ett trick framför dem.
@export var cheer_time := 2.6            ## Hur länge de jublar (s).
@export var active_distance := 45.0      ## Längre bort än så animeras ingen.
@export var seed_value := 0              ## 0 = slumpa utifrån läget.

## Markens höjd (världens y) under en världspunkt; sätts av banor med lutande mark (alpvägen),
## så att varje åskådare står på marken. Tom = alla står på gruppens plan.
var ground_height: Callable
var _spectators: Array[AnimationPlayer] = []
var _player: Node3D
var _cheer_left := 0.0
var _passed := false
var _player_inside := false
var _on_screen := false
var _check_t := 0.0
var _anim_on := false
var _trick_cool := 0.0
var _fade: Tween

@onready var _root: Node3D = $Spectators
@onready var _zone: Area3D = $CheerZone
@onready var _sound: AudioStreamPlayer3D = $CheerSound
@onready var _notifier: VisibleOnScreenNotifier3D = $OnScreen


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value if seed_value != 0 else hash(global_position.snapped(Vector3.ONE * 0.1))
	_spawn(rng)
	# Zonen: från gruppens framkant ut över vägen.
	var box := ($CheerZone/CollisionShape3D as CollisionShape3D).shape.duplicate() as BoxShape3D
	box.size = Vector3(length + 10.0, 4.0, reach)
	($CheerZone/CollisionShape3D as CollisionShape3D).shape = box
	($CheerZone/CollisionShape3D as CollisionShape3D).position = Vector3(0.0, 1.5, -reach * 0.5)
	_notifier.aabb = AABB(Vector3(-length * 0.5 - 0.5, 0.0, -0.5), Vector3(length + 1.0, 2.2, depth + 1.0))
	_zone.body_entered.connect(_on_body_entered)
	_zone.body_exited.connect(_on_body_exited)
	_notifier.screen_entered.connect(func(): _on_screen = true)
	_notifier.screen_exited.connect(func(): _on_screen = false)
	_player = get_tree().get_first_node_in_group("player") as Node3D
	if _player:
		_player.connect("trick_landed", _on_trick_landed)
	_set_animating(false)


## Åskådarna skapas två per bildruta: en hel publik på en gång ger ett ryck på mobilen.
## (Grupperna dyker upp långt framför spelaren, så det syns inte att de fylls på.)
func _spawn(rng: RandomNumberGenerator) -> void:
	for i in count:
		if i > 0 and i % 2 == 0:
			await get_tree().process_frame
			if not is_inside_tree():
				return
		var sp := LIB.make_spectator(rng)
		var u := (i + rng.randf_range(0.2, 0.8)) / count
		sp.position = Vector3((u - 0.5) * length, 0.0, rng.randf_range(0.0, depth))
		sp.rotation.y = rng.randf_range(-0.35, 0.35)
		if ground_height.is_valid():
			var gp := _root.global_transform * sp.position
			gp.y = float(ground_height.call(gp))
			sp.position = _root.global_transform.affine_inverse() * gp
		_root.add_child(sp)
		var ap := sp.get_node("AnimationPlayer") as AnimationPlayer
		ap.speed_scale = rng.randf_range(0.85, 1.15)
		_spectators.append(ap)
		_idle(ap, rng.randf())
		ap.active = _anim_on


## Vila: de flesta tittar sig omkring, några klappar takten.
func _idle(ap: AnimationPlayer, r: float) -> void:
	var anim := "clap" if r < 0.25 else "idle"
	ap.play(anim)
	ap.seek(randf() * ap.current_animation_length, true)


func _physics_process(delta: float) -> void:
	_trick_cool -= delta
	if _cheer_left > 0.0:
		_cheer_left -= delta
		if _cheer_left <= 0.0:
			for ap in _spectators:
				_idle(ap, randf())
	# Prestanda: slå av animationerna när gruppen inte syns eller spelaren är långt bort.
	_check_t -= delta
	if _check_t <= 0.0:
		_check_t = 0.25
		var near := _player != null and _player.global_position.distance_to(global_position) < active_distance
		_set_animating(near and (_on_screen or _player_inside))


func _set_animating(on: bool) -> void:
	if on == _anim_on:
		return
	_anim_on = on
	for ap in _spectators:
		ap.active = on


func _on_body_entered(body: Node3D) -> void:
	if not body.is_in_group("player"):
		return
	_player_inside = true
	if not _passed:
		_passed = true
		cheer(1.0, pass_points)


func _on_body_exited(body: Node3D) -> void:
	if body.is_in_group("player"):
		_player_inside = false


func _on_trick_landed(_trick_name: String) -> void:
	if _player_inside and _trick_cool <= 0.0:
		_trick_cool = 1.0
		cheer(1.25, trick_points)


## Publiken jublar: alla byter till "cheer" (lite förskjutet, så det inte blir robotlikt),
## hejaropet spelas med slumpad tonhöjd och Crowd Hype-bonusen delas ut.
func cheer(intensity := 1.0, points := 0) -> void:
	_cheer_left = cheer_time * intensity
	_set_animating(true)
	for ap in _spectators:
		var delay := randf_range(0.0, 0.25)
		if delay < 0.05:
			ap.play("cheer", 0.15)
		else:
			get_tree().create_timer(delay, false, true).timeout.connect(func():
				if is_instance_valid(ap) and _cheer_left > 0.0:
					ap.play("cheer", 0.15))
	_sound.stream = CHEER
	_sound.pitch_scale = randf_range(0.93, 1.08)
	_sound.volume_db = CHEER_GAIN_DB + linear_to_db(clampf(0.55 + 0.3 * intensity, 0.0, 1.0)) + randf_range(-2.0, 0.0)
	_sound.play(randf_range(CHEER_START.x, CHEER_START.y))
	# Tona ut utsnittet när publiken slutar jubla.
	if _fade:
		_fade.kill()
	_fade = create_tween()
	_fade.tween_interval(maxf(_cheer_left - 0.4, 0.3))
	_fade.tween_property(_sound, "volume_db", -40.0, 0.9).set_trans(Tween.TRANS_SINE)
	_fade.tween_callback(_sound.stop)
	if points > 0:
		cheered.emit(points)
		get_tree().call_group("game", "add_hype", points, global_position)
