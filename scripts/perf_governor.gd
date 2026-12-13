extends Node
## Mobil: håller koll på bildfrekvensen medan man åker och sänker grafiken ett steg i taget
## om telefonen inte hinner med. Steget sparas, så att nästa start redan är anpassad.
## Upplösningen ändras direkt, men skuggorna stängs av först mellan åken: att slå av dem
## tvingar telefonen att göra om alla shaders, vilket annars fryser bilden mitt i backen.
##   0  full kvalitet
##   1  lite lägre 3D-upplösning
##   2  + inga skuggor
##   3  + ännu lägre 3D-upplösning
##   4  + jämna 30 bilder/s (ett jämnt tempo känns mjukare än ett som hoppar 60 ↔ 40)

const PLATFORM := preload("res://scripts/platform.gd")
const SAVE_PATH := "user://prestanda.cfg"
const LEVELS := [
	{"scale": 1.0, "shadows": true, "fps": 0},
	{"scale": 0.85, "shadows": true, "fps": 0},
	{"scale": 0.85, "shadows": false, "fps": 0},
	{"scale": 0.7, "shadows": false, "fps": 0},
	{"scale": 0.7, "shadows": false, "fps": 30},
]
const WINDOW := 2.0          ## Sekunder per mätning.
const MIN_FPS := 50.0        ## Lägre snitt än så = för tungt.
const SLOW_FRAME := 0.025    ## En bildruta längre än så räknas som ett ryck...
const MAX_SLOW := 0.15       ## ...och är mer än så många av bildrutorna ryck är det för tungt.

var level := 0
var _time := 0.0
var _frames := 0
var _slow := 0
var _settle := 3.0           # mät inte direkt efter start eller ett byte
var _shadows_on := true      # det som faktiskt gäller just nu


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		level = clampi(int(cfg.get_value("perf", "level", 0)), 0, LEVELS.size() - 1)
	_apply.call_deferred()


func _process(delta: float) -> void:
	if get_tree().paused or get_parent().get("state") != 1:   # 1 = State.PLAYING
		if _shadows_on != LEVELS[level]["shadows"]:
			_apply()      # mellan åken (meny, vurpa, mål): nu märks frysningen inte
		_reset()
		_settle = maxf(_settle, 1.5)
		return
	if level >= LEVELS.size() - 1:
		return
	if _shadows_on != LEVELS[level]["shadows"]:
		return        # väntar på att skuggorna ska slås av mellan åken innan vi mäter vidare
	if _settle > 0.0:
		_settle -= delta
		return
	_time += delta
	_frames += 1
	if delta > SLOW_FRAME:
		_slow += 1
	if _time < WINDOW:
		return
	var fps := _frames / _time
	var slow_share := float(_slow) / _frames
	_reset()
	if fps < MIN_FPS or slow_share > MAX_SLOW:
		level += 1
		print("Prestanda: %.0f bilder/s, %.0f %% ryck – sänker till nivå %d" % [fps, slow_share * 100.0, level])
		_apply(true)
		var cfg := ConfigFile.new()
		cfg.set_value("perf", "level", level)
		cfg.save(SAVE_PATH)
		_settle = 2.0


func _reset() -> void:
	_time = 0.0
	_frames = 0
	_slow = 0


## mid_ride = true: ändra allt utom skuggorna (de väntar till nästa paus mellan åken).
func _apply(mid_ride := false) -> void:
	var l: Dictionary = LEVELS[level]
	PLATFORM.set_quality(get_tree().root, l["scale"])
	Engine.max_fps = l["fps"]
	if mid_ride and l["shadows"] != _shadows_on:
		return
	_shadows_on = l["shadows"]
	for sun in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
		(sun as DirectionalLight3D).shadow_enabled = _shadows_on
