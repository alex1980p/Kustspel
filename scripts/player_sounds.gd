extends Node
## Spelarens ljud för landningar och vurpor, med riktiga inspelningar (audio/sfx/real,
## utklippta ur audio/source/*.mp3). Ligger som barn till Player.
##
## Landning: ett dovt "thud"-lager och ett skallrande "clack"-lager ur samma riktiga landning
## spelas tillsammans. Lagren slumpas var för sig (7 × 7 kombinationer), får egen tonhöjd
## (pitch_range) och volymen följer hur fort brädan föll precis före nedslaget.
## Spelaren använder inte move_and_slide(), så is_on_floor()/velocity.y säger inget här:
## höjden över marken är player.air_height och nedslaget kommer som signalen `landed`.
##
## Vurpa: brädan smäller i kanten, sedan slår kroppen i asfalten (crash_impact), och en kort
## stund efter studsar brädan iväg. Därefter får varje studs av kroppen och brädan sitt eget ljud.
## (Rull-loopen – fart, tonhöjd, tyst i luften – sköts av audio.gd.)

const DIR := "res://audio/sfx/real/"

@export var pitch_range := Vector2(0.9, 1.15)
@export var volume_db := 0.0                    ## Allt i det här skriptet.
@export var thud_boost_db := 9.0                ## Thud-lagret är svagt i inspelningen.
@export var fall_speed_range := Vector2(1.0, 4.5)   ## Fallfart (m/s) som ger svagast..fullt ljud.
@export var soft_landing_db := -10.0            ## Volym vid den lägsta fallfarten.
@export var board_bounce_delay := Vector2(0.07, 0.16)   ## Från kroppens nedslag till brädans studs.

var _thuds: Array[AudioStream] = []
var _clacks: Array[AudioStream] = []
var _impacts: Array[AudioStream] = []
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _last_index := {}
var _last_pitch := {}
var _prev_height := 0.0
var _fall_speed := 0.0
var _body_down := false
var _board_cool := 0.0

@onready var _player: Node = get_parent()


func _ready() -> void:
	_thuds = _load_set("landing_thud")
	_clacks = _load_set("landing_clack")
	_impacts = _load_set("crash_impact")
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.bus = "Sfx" if AudioServer.get_bus_index("Sfx") != -1 else "Master"
		add_child(p)
		_players.append(p)
	_player.connect("landed", _on_landed)
	_player.connect("grind_started", _on_grind_started)
	_player.connect("crashed", _on_crashed)
	_player.connect("body_hit", _on_body_hit)
	_player.connect("board_hit", _on_board_hit)


func _exit_tree() -> void:
	for p in _players:
		p.stop()
		p.stream = null
	_thuds.clear()
	_clacks.clear()
	_impacts.clear()


func _load_set(prefix: String) -> Array[AudioStream]:
	var list: Array[AudioStream] = []
	var i := 0
	while ResourceLoader.exists(DIR + "%s_%d.wav" % [prefix, i]):
		list.append(load(DIR + "%s_%d.wav" % [prefix, i]))
		i += 1
	if list.is_empty():
		push_warning("player_sounds: hittar inga %s_*.wav i %s" % [prefix, DIR])
	return list


func _physics_process(delta: float) -> void:
	# Fallfarten precis före nedslaget. Player ligger före oss i trädet, så när `landed`
	# skickas i dess _physics_process har vi kvar förra bildrutans fallfart.
	var h: float = _player.get("air_height")
	var vy := (h - _prev_height) / maxf(delta, 0.0001)
	_prev_height = h
	if vy < -0.05:
		_fall_speed = -vy
	_board_cool -= delta


# ---------------------------------------------------------------- uppspelning

## Ett slumpat klipp, aldrig samma som förra gången för samma sort.
func _pick(list: Array[AudioStream], key: String) -> AudioStream:
	if list.is_empty():
		return null
	var i := randi() % list.size()
	if list.size() > 1 and i == _last_index.get(key, -1):
		i = (i + 1 + randi() % (list.size() - 1)) % list.size()
	_last_index[key] = i
	return list[i]


## Slumpad tonhöjd inom range, minst 0,03 från förra gången (så två i rad aldrig låter lika).
func _pitch(key: String, range_: Vector2) -> float:
	var p := randf_range(range_.x, range_.y)
	var last: float = _last_pitch.get(key, -1.0)
	if absf(p - last) < 0.03:
		p = clampf(p + (0.04 if p < (range_.x + range_.y) * 0.5 else -0.04), range_.x, range_.y)
	_last_pitch[key] = p
	return p


func _play(stream: AudioStream, db: float, pitch: float, delay := 0.0) -> void:
	if stream == null:
		return
	if delay > 0.0:
		get_tree().create_timer(delay, false, true).timeout.connect(_play.bind(stream, db, pitch))
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = stream
	p.volume_db = db + volume_db
	p.pitch_scale = pitch
	p.play()


## Thud + clack ur riktiga landningar. weight 0..1: hur hårt (fallfart), pitch_mul: material.
func _land(weight: float, pitch_mul := 1.0) -> void:
	var db := lerpf(soft_landing_db, 0.0, weight)
	# Tyngre landning: lite lägre och mer thud. Clacket kommer 0–6 ms efter (truckarna tar
	# i marken med en hårsmån mellanrum) – små skillnader som gör att det aldrig blir identiskt.
	var heavy := lerpf(1.03, 0.95, weight)
	_play(_pick(_thuds, "thud"), db + thud_boost_db * (0.6 + 0.4 * weight) + randf_range(-1.5, 0.5),
			_pitch("thud", pitch_range) * heavy * pitch_mul)
	_play(_pick(_clacks, "clack"), db + randf_range(-1.5, 0.0),
			_pitch("clack", pitch_range) * heavy * pitch_mul, randf_range(0.0, 0.006))


# ---------------------------------------------------------------- händelser

func _on_landed(impact: float) -> void:
	var k := inverse_lerp(fall_speed_range.x, fall_speed_range.y, _fall_speed)
	_land(clampf(k, 0.0, 1.0) * clampf(impact, 0.0, 1.0))
	_fall_speed = 0.0


func _on_grind_started(_grind_name: String, surface: String) -> void:
	# Brädan smäller ner på kanten/räcket – lite ljusare på metall.
	_land(0.45, 1.08 if surface == "rail" else 1.0)
	_fall_speed = 0.0


func _on_crashed(_side: float) -> void:
	# Brädan tar i trottoarkanten/muren i full fart.
	_body_down = false
	_land(1.0, 0.95)


func _on_body_hit(strength: float) -> void:
	if not _body_down:
		# Första nedslaget: den stora smällen, och strax efter studsar brädan iväg.
		_body_down = true
		_play(_impacts[0] if not _impacts.is_empty() else null, lerpf(-9.0, -3.0, strength),
				_pitch("impact", Vector2(0.94, 1.06)))
		_board_cool = 0.25
		_play(_pick(_clacks, "bounce"), -5.0 + randf_range(-1.5, 0.0), _pitch("bounce", Vector2(1.05, 1.2)),
				randf_range(board_bounce_delay.x, board_bounce_delay.y))
		return
	# Senare studsar och rullningar: kortare duns ur jump-landing-inspelningen.
	if _impacts.size() > 1:
		var small: Array[AudioStream] = _impacts.slice(1)
		_play(_pick(small, "small"), lerpf(-14.0, -3.0, strength), _pitch("small", Vector2(0.9, 1.1)))


func _on_board_hit(at: Vector3, strength: float) -> void:
	if _board_cool > 0.0:
		return
	_board_cool = 0.06
	# Brädan ensam (ingen åkare på) låter lättare: bara clacket, ljusare, svagare på avstånd.
	var cam := get_viewport().get_camera_3d()
	var dist_db := 0.0
	if cam:
		dist_db = clampf(20.0 * log(4.0 / maxf(cam.global_position.distance_to(at), 0.5)) / log(10.0), -18.0, 0.0)
	_play(_pick(_clacks, "board"), lerpf(-16.0, -4.0, strength) + dist_db,
			_pitch("board", Vector2(1.05, 1.25)))
