extends Node
## Ljudbilden: havsbrus, musik och hjulens rullande.
## Varje ljud loopas med två spelare som tonar över i varandra, så att skarven aldrig hörs
## (mp3-filer har ofta en liten tystnad i början/slutet).
## Hjulljudet följer farten (tonhöjd + volym) och blir lite gruffigare i svängar.
## Effektljud här (syntetiserade av tools/make_sfx.py): fotbromsen (tonar bara ut när man står still –
## inget klonk i slutet), kroppen som glider
## efter en vurpa och den lösa brädan som rullar iväg. Landningar och nedslag: player_sounds.gd.

@export var player_path: NodePath
@export var music_volume := 0.5
@export var ocean_volume := 0.55
@export var wheels_volume := 0.85

const WHEELS := "res://audio/wheels.mp3"
const OCEAN := "res://audio/ocean.mp3"
const MUSIC := "res://audio/Backgroundmusic.mp3"
const MUSIC_ALPINE := "res://audio/Flying_Downhill.mp3"   ## alpvägens egen musik
const COURSE := preload("res://scripts/course.gd")
const SETTINGS_PATH := "user://kustskate.cfg"          ## samma fil som rekorden, sektion "settings"
const CROWD := "res://audio/sfx/village/crowd_ambience.wav"
@export var crowd_volume := 0.45
const SFX_DIR := "res://audio/sfx/"
const SFX_KINDS := ["stop"]
const SFX_POOL := 10


## En loopande ljudslinga med mjuk övertoning mellan två spelare.
class Loop:
	var players: Array[AudioStreamPlayer] = []
	var length := 1.0
	var xfade := 1.0
	var gain := 0.0        ## 0..1, sätts varje bildruta
	var pitch := 1.0
	var _current := 0

	func _init(host: Node, stream: AudioStream, bus: String, crossfade: float, start_at := 0.0) -> void:
		length = stream.get_length()
		xfade = minf(crossfade, length * 0.3)
		for i in 2:
			var p := AudioStreamPlayer.new()
			p.stream = stream
			p.bus = bus
			p.volume_linear = 0.0
			host.add_child(p)
			players.append(p)
		players[0].play(start_at)

	func update() -> void:
		var cur := players[_current]
		var nxt := players[1 - _current]
		if cur.playing and cur.get_playback_position() >= length - xfade and not nxt.playing:
			nxt.play(0.0)
			_current = 1 - _current
		for p in players:
			p.pitch_scale = pitch
			if not p.playing:
				continue
			var pos := p.get_playback_position()
			var env := smoothstep(0.0, xfade, pos) * (1.0 - smoothstep(length - xfade, length, pos))
			p.volume_linear = gain * env


var _player: Node
@export var grind_volume := 0.5
@export var sfx_volume := 1.0
var _sfx := {}                    # namn -> Array[AudioStream] (varianter)
var _pool: Array[AudioStreamPlayer] = []
var _pool_i := 0
var _brake: Loop
var _slide: Loop
var _board_roll: Loop
var _brake_gain := 0.0
var _slide_gain := 0.0
var _roll_gain := 0.0
var _wheels: Loop
var _ocean: Loop
var _music: Loop
var _crowd: Loop
var _crowd_gain := 0.0
var _crowd_target := 0.0
var _music_gain := 0.0
var _music_target := 1.0
var _muffle := 0.0
var _muffle_target := 0.0
var _ocean_target := 1.0
var _ocean_level := 0.0
var _wheel_gain := 0.0
var _wheel_pitch := 0.8
var _t := 0.0
var _lowpass: AudioEffectLowPassFilter
var _land_kick := 0.0
var _grind_player: AudioStreamPlayer
var _grind_pb: AudioStreamGeneratorPlayback
var _g_gain := 0.0
var _g_lp := 0.0
var _g_lp2 := 0.0
var _g_hi := 0.0
var _g_hi2 := 0.0
var _g_grain := 0.0
var _g_grain_target := 0.0
var _g_grain_n := 0
var _g_click := 0.0
var _g_res := [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]   # resonatorernas tillstånd (y1, y2)
## Räckets egentoner: (multipel av grundtonen, styrka, avklingning) – ojämna delar som en metallstång.
const RAIL_PARTIALS := [Vector3(1.0, 1.0, 0.9985), Vector3(2.76, 0.55, 0.998), Vector3(5.40, 0.28, 0.997)]
const GRIND_RATE := 22050.0


func _ready() -> void:
	_player = get_node(player_path)
	_make_bus("Music")
	_make_bus("Ambience")
	_make_bus("Sfx")
	# Många smällar samtidigt (landning + hjul + grind) får aldrig spräcka ljudet.
	var lim := AudioEffectHardLimiter.new()
	lim.ceiling_db = -1.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Sfx"), lim)
	_lowpass = AudioEffectLowPassFilter.new()
	_lowpass.cutoff_hz = 20000.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Music"), _lowpass)
	_wheels = Loop.new(self, load(WHEELS), "Sfx", 0.6)
	_ocean = Loop.new(self, load(OCEAN), "Ambience", 3.0, randf() * 60.0)
	_music = Loop.new(self, load(MUSIC_ALPINE if COURSE.LEVEL == "alpine" else MUSIC), "Music", 1.2)
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Music"), not music_on())
	_crowd = Loop.new(self, load(CROWD), "Ambience", 1.0)
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = GRIND_RATE
	gen.buffer_length = 0.12
	_grind_player = AudioStreamPlayer.new()
	_grind_player.stream = gen
	# Webben spelar annars ljud som färdiga "samples"; en generator måste strömmas.
	_grind_player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	_grind_player.bus = "Sfx"
	add_child(_grind_player)
	_grind_player.play()
	_grind_pb = _grind_player.get_stream_playback()
	_setup_sfx()


func _exit_tree() -> void:
	for c in get_children():
		if c is AudioStreamPlayer:
			c.stop()
			c.stream = null
	_sfx.clear()
	_pool.clear()
	_brake = null
	_slide = null
	_board_roll = null
	_wheels = null
	_ocean = null
	_music = null
	# Effekten ligger på AudioServer (lever längre än scenen) – ta bort den vid omstart/avslut.
	var idx := AudioServer.get_bus_index("Music")
	for i in range(AudioServer.get_bus_effect_count(idx) - 1, -1, -1):
		AudioServer.remove_bus_effect(idx, i)


func _make_bus(bus_name: String) -> void:
	if AudioServer.get_bus_index(bus_name) != -1:
		# Bussen finns redan (t.ex. efter omstart) – ta bort gamla effekter.
		var idx := AudioServer.get_bus_index(bus_name)
		for i in range(AudioServer.get_bus_effect_count(idx) - 1, -1, -1):
			AudioServer.remove_bus_effect(idx, i)
		return
	AudioServer.add_bus()
	var i := AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, bus_name)
	AudioServer.set_bus_send(i, "Master")


## Musiken på eller av (knappen uppe i hörnet). Sparas, så valet gäller båda banorna och nästa gång.
static func music_on() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return true
	return bool(cfg.get_value("settings", "music", true))


static func set_music_on(on: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)       # behåll rekorden
	cfg.set_value("settings", "music", on)
	cfg.save(SETTINGS_PATH)
	var idx := AudioServer.get_bus_index("Music")
	if idx != -1:
		AudioServer.set_bus_mute(idx, not on)


## Startskärm: havet lite starkare, musiken svagare.
func set_menu(on: bool) -> void:
	_ocean_target = 1.15 if on else 0.8
	_music_target = 0.75 if on else 1.0


## Byn: sorl från folket längs gatorna tonar in (och ut igen när man lämnar den).
func set_village(on: bool) -> void:
	_crowd_target = 1.0 if on else 0.0


## Efter en krock: musiken blir dämpad och dov, som under vatten, hjulen tystnar av sig själva.
func set_crashed(on: bool) -> void:
	_muffle_target = 1.0 if on else 0.0
	_music_target = 0.6 if on else 1.0


func _process(delta: float) -> void:
	_t += delta
	var k := 1.0 - exp(-1.2 * delta)

	# Musiken tonar in mjukt när spelet startar.
	_music_gain = lerpf(_music_gain, _music_target, 1.0 - exp(-0.6 * delta))
	_music.gain = _music_gain * music_volume
	_muffle = lerpf(_muffle, _muffle_target, k)
	_lowpass.cutoff_hz = lerpf(20000.0, 700.0, pow(_muffle, 0.5))

	# Havet andas: långsamma dyningar i volymen.
	var swell := 0.85 + 0.15 * sin(_t * 0.7) * sin(_t * 0.23 + 1.0)
	_ocean_level = lerpf(_ocean_level, _ocean_target, k)
	_ocean.gain = _ocean_level * ocean_volume * swell

	# Hjulen: tonhöjd och volym efter fart, lite mer och ljusare i svängar.
	var speed: float = _player.get("forward_speed")
	var max_speed: float = _player.get("max_speed")
	var turn: float = absf(_player.get("turn_amount"))
	var sn := clampf(speed / maxf(max_speed, 0.1), 0.0, 1.0)
	var target_gain := smoothstep(0.0, 0.35, sn) * (0.7 + 0.3 * sn) * (1.0 + 0.3 * turn)
	var target_pitch := 0.78 + 0.32 * sn + 0.08 * turn
	var grinding: bool = _player.get("grind") != ""
	var in_air: bool = _player.get("airborne") or _player.get("air_height") > 0.0
	if in_air:
		target_gain = 0.0            # i luften (och uppe på kanten) rullar inga hjul mot marken
	if _player.get("braking"):
		target_pitch *= 0.85         # hjulen saktar in (själva skrapet är ett eget ljud)
	# Landningen: hjulen tar i och rullljudet stiger till (själva smällen är ett eget ljud).
	target_gain += _land_kick * 0.4
	target_pitch -= _land_kick * 0.12
	_land_kick = maxf(_land_kick - delta * 5.0, 0.0)
	# Små ojämnheter i asfalten.
	target_pitch += 0.015 * sin(_t * 5.3) * sin(_t * 2.1)
	_wheel_gain = lerpf(_wheel_gain, target_gain, 1.0 - exp(-(20.0 if in_air else 6.0) * delta))
	_wheel_pitch = lerpf(_wheel_pitch, target_pitch, 1.0 - exp(-4.0 * delta))
	_wheels.gain = _wheel_gain * wheels_volume
	_wheels.pitch = maxf(_wheel_pitch, 0.05)

	_fill_grind(grinding, _player.get("grind_surface") == "rail", sn)
	_update_sfx_loops(delta, speed, sn)
	_wheels.update()
	_crowd_gain = lerpf(_crowd_gain, _crowd_target, 1.0 - exp(-0.8 * delta))
	_crowd.gain = _crowd_gain * crowd_volume
	_ocean.update()
	_music.update()
	_crowd.update()


## Grindljud. Betong/sten (trottoarkant, mur): ett lågt skrapmuller vars styrka hackar efter
## ytans ojämnheter, gruskorns-skrap i mellanregistret och små knaster – inte jämnt brus.
## Metall (räcken): skrapet sätter räckets egentoner i svängning (resonatorer), så det ringer
## och sjunger i stället för att brusa; tonen följer farten och svajar lite.
func _fill_grind(on: bool, metal: bool, sn: float) -> void:
	if _grind_pb == null:
		return
	var n := _grind_pb.get_frames_available()
	var target := (0.5 + 0.35 * sn) * grind_volume if on else 0.0
	if not metal:
		target *= 0.65
	# Resonatorernas koefficienter för den här bufferten (lätt vibrato över tid).
	var vib := 1.0 + 0.004 * sin(_t * TAU * 2.3) + 0.003 * sin(_t * TAU * 0.7)
	var base := 780.0 * (0.92 + 0.16 * sn) * vib
	var coef: Array[float] = []
	for pp in RAIL_PARTIALS:
		coef.append(2.0 * pp.z * cos(TAU * base * pp.x / GRIND_RATE))
	var bumps := 22.0 + 60.0 * sn                    # ojämnheter per sekund
	var click_p := 0.0003 + 0.001 * sn
	for i in n:
		_g_gain += (target - _g_gain) * 0.0015
		var w := randf() * 2.0 - 1.0
		var v := 0.0
		if metal:
			_g_grain_n -= 1
			if _g_grain_n <= 0:
				_g_grain_n = int(GRIND_RATE / (18.0 + 50.0 * sn) * randf_range(0.6, 1.4))
				var r := randf()
				_g_grain_target = 0.25 + 0.75 * r * r
			_g_grain += (_g_grain_target - _g_grain) * 0.004
			_g_hi += (w - _g_hi) * 0.6
			_g_hi2 += (_g_hi - _g_hi2) * 0.15
			var exc := (_g_hi - _g_hi2) * _g_grain
			if randf() < 0.0002 + 0.0006 * sn:
				_g_click = randf_range(0.5, 1.0)          # små hack i räcket
			exc += _g_click
			_g_click *= 0.6
			for k in 3:
				var pp: Vector3 = RAIL_PARTIALS[k]
				var st: Vector2 = _g_res[k]
				var y := coef[k] * st.x - pp.z * pp.z * st.y + exc * (1.0 - pp.z) * 4.0
				_g_res[k] = Vector2(y, st.x)
				v += y * pp.y
			_g_lp += (w - _g_lp) * 0.05
			v = (v + _g_lp * 0.7 * _g_grain) * 2.2         # plus ett dovt skrapmuller
		else:
			# Ytans ojämnheter: ny "korn"-nivå några tiotal gånger i sekunden, mjukt utjämnad.
			_g_grain_n -= 1
			if _g_grain_n <= 0:
				_g_grain_n = int(GRIND_RATE / bumps * randf_range(0.6, 1.4))
				_g_grain_target = randf() * randf()
			_g_grain += (_g_grain_target - _g_grain) * 0.006
			_g_lp += (w - _g_lp) * 0.06                    # lågt muller
			_g_lp2 += (_g_lp - _g_lp2) * 0.06
			_g_hi += (w - _g_hi) * 0.5                     # gruskorn i mellanregistret
			_g_hi2 += (_g_hi - _g_hi2) * 0.25
			if randf() < click_p:
				_g_click = randf_range(0.4, 1.0) * (1.0 if randf() < 0.5 else -1.0)
			_g_click *= -0.82                              # kort, dämpat knaster
			v = _g_lp2 * 5.0 * (0.45 + 0.55 * _g_grain) + (_g_hi - _g_hi2) * (0.08 + 0.32 * _g_grain) \
					+ _g_click * 0.35
		v *= _g_gain
		_grind_pb.push_frame(Vector2(v, v))


# ---------------------------------------------------------------- effektljud

func _setup_sfx() -> void:
	for kind in SFX_KINDS:
		var list: Array[AudioStream] = []
		var i := 0
		while ResourceLoader.exists(SFX_DIR + "%s_%d.wav" % [kind, i]):
			list.append(load(SFX_DIR + "%s_%d.wav" % [kind, i]))
			i += 1
		_sfx[kind] = list
	for i in SFX_POOL:
		var p := AudioStreamPlayer.new()
		p.bus = "Sfx"
		add_child(p)
		_pool.append(p)
	_brake = Loop.new(self, load(SFX_DIR + "brake_loop.wav"), "Sfx", 0.4)
	_slide = Loop.new(self, load(SFX_DIR + "slide_loop.wav"), "Sfx", 0.4)
	_board_roll = Loop.new(self, load(WHEELS), "Sfx", 0.6)
	# Landningar och vurpor har riktiga inspelningar i player_sounds.gd (barn till Player);
	# här lyfter landningen bara rull-loopen när hjulen tar i marken igen.
	if _player.has_signal("landed"):
		_player.connect("landed", func(_i: float): _land_kick = 1.0)


## Spela en variant av ett ljud, med lite slumpad tonhöjd så att det aldrig låter likadant två gånger.
func play_sfx(kind: String, gain := 1.0, pitch := 1.0, spread := 0.06) -> void:
	var list: Array = _sfx.get(kind, [])
	if list.is_empty() or gain <= 0.001 or _pool.is_empty():
		return
	var p: AudioStreamPlayer = null
	for q in _pool:
		if not q.playing:
			p = q
			break
	if p == null:
		p = _pool[_pool_i]
		_pool_i = (_pool_i + 1) % _pool.size()
	p.stream = list[randi() % list.size()]
	p.volume_linear = gain * sfx_volume * randf_range(0.9, 1.0)
	p.pitch_scale = pitch * randf_range(1.0 - spread, 1.0 + spread)
	p.play()


## Avståndsdämpning för ljud som händer en bit bort (den lösa brädan).
func _distance_gain(at: Vector3, near := 4.0) -> float:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return 1.0
	return clampf(near / maxf(cam.global_position.distance_to(at), 0.01), 0.12, 1.0)


func _update_sfx_loops(delta: float, speed: float, sn: float) -> void:
	if _brake == null:
		return
	var braking: bool = _player.get("braking")
	# Fotbromsen: skrapet följer farten; när hon står still sätts foten upp på brädan.
	var bt := (0.15 + 0.5 * smoothstep(0.0, 6.0, speed)) if braking else 0.0
	_brake_gain = lerpf(_brake_gain, bt, 1.0 - exp(-(14.0 if braking else 9.0) * delta))
	_brake.gain = _brake_gain * sfx_volume
	_brake.pitch = 0.82 + 0.3 * sn
	# Kroppen glider på asfalten efter vurpan.
	var slide: float = _player.get("rag_slide")
	_slide_gain = lerpf(_slide_gain, smoothstep(0.3, 6.0, slide) * 0.75, 1.0 - exp(-10.0 * delta))
	_slide.gain = _slide_gain * sfx_volume
	_slide.pitch = 0.8 + 0.035 * minf(slide, 10.0)
	# Den lösa brädan rullar vidare nerför backen.
	var roll: float = _player.get("board_roll")
	var rg := smoothstep(0.3, 5.0, roll) * 0.55
	if rg > 0.0:
		rg *= _distance_gain(_player.get("board_position"), 5.0)
	_roll_gain = lerpf(_roll_gain, rg, 1.0 - exp(-6.0 * delta))
	_board_roll.gain = _roll_gain * wheels_volume
	_board_roll.pitch = 0.7 + 0.035 * minf(roll, 12.0)
	_brake.update()
	_slide.update()
	_board_roll.update()
