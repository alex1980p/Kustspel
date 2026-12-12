extends Node3D
class_name FinishLine
## Målgången ute på bryggan (scenes/FinishLine.tscn). Placeras av sista vägbiten vid
## Course.FINISH_S, med lokalt -Z = framåt längs bryggan och y = 0 på bryggdäcket.
##
##   FinishLine (Node3D, det här skriptet)
##   ├─ Arch (Node3D)                      målportalen: stolpar, banderoll och "MÅL"
##   ├─ LineZone (Area3D)                  mållinjen – tiden stannar här
##   ├─ WaterZone (Area3D)                 vattnet bortom rampen – plasket
##   ├─ CrowdLeft1/2, CrowdRight1/2        publik (CrowdGroup.tscn) längs bryggkanterna
##   ├─ ConfettiL / ConfettiR (GPUParticles3D)  konfettikanoner uppe på portalen
##   ├─ Splash / SplashMist (GPUParticles3D)    vattenkaskad och skum vid nedslaget
##   ├─ FinishCheer (AudioStreamPlayer)    jublet (audio/Crowd-cheering.mp3)
##   └─ SplashSound (AudioStreamPlayer3D)  plasket (audio/Water_splash.mp3)
##
## Förlopp: mållinjen -> tiden stannar exakt på linjen. Rampen kastar ut åkaren över vattnet
## (player.launched) -> slowmotion i slowmo_seconds verkliga sekunder (timern ignorerar
## time_scale), konfetti, jubel och kameran kretsar runt åkaren; man hinner ett sista trick.
## Vattnet (WaterZone) -> plask; spelaren skickar splashed och Game visar resultatmenyn.

const COURSE := preload("res://scripts/course.gd")

@export var slowmo_scale := 0.3
@export var slowmo_seconds := 2.0        ## Verklig tid.
## Water_splash.mp3 har knappt en sekunds tystnad före smällen – hoppa över den så att
## plasket hörs precis när åkaren slår i vattnet.
@export var splash_start := 0.9

var _player: Node3D
var _crossed := false
var _launched := false
var _splashed := false
var _slow := false

@onready var _line: Area3D = $LineZone
@onready var _water: Area3D = $WaterZone
@onready var _confetti: Array[GPUParticles3D] = [$ConfettiL, $ConfettiR]
@onready var _splash: GPUParticles3D = $Splash
@onready var _mist: GPUParticles3D = $SplashMist
@onready var _cheer: AudioStreamPlayer = $FinishCheer
@onready var _splash_sound: AudioStreamPlayer3D = $SplashSound


func _ready() -> void:
	# Vattnet: från rampens slut och långt ut, med översidan exakt i vattenytan.
	var end_z := -(COURSE.END_S - COURSE.FINISH_S)
	_water.position = Vector3(0.0, -COURSE.PIER_H - 2.0, end_z - 25.0)
	_line.body_entered.connect(_on_line)
	_water.body_entered.connect(_on_water)
	_player = get_tree().get_first_node_in_group("player") as Node3D
	if _player:
		_player.connect("launched", _on_launched)
		# Reserv: om vattenzonen missar kroppen plaskar det ändå när spelaren når vattnet.
		_player.connect("splashed", func(): _on_water(_player))


func _exit_tree() -> void:
	if _slow:
		Engine.time_scale = 1.0      # t.ex. omstart mitt i slowmotion


func _on_line(body: Node3D) -> void:
	if _crossed or not body.is_in_group("player"):
		return
	_crossed = true
	# Exakt tid: Area3D märker linjen först efter fysiksteget, så dra av hur långt förbi
	# linjen spelaren hann (sträcka / fart).
	var over: float = (float(body.get("distance")) - COURSE.FINISH_S) / maxf(float(body.get("forward_speed")), 0.1)
	get_tree().call_group("game", "finish_line_crossed", clampf(over, 0.0, 0.1))


func _on_launched() -> void:
	if _launched:
		return
	_launched = true
	_slow = true
	Engine.time_scale = slowmo_scale
	for c in _confetti:
		c.restart()
		c.emitting = true
	_cheer.play()
	for crowd in find_children("Crowd*", "Node3D", false, false):
		if crowd.has_method("cheer"):
			crowd.cheer(2.0)
	var cam := get_viewport().get_camera_3d()
	if cam and cam.has_method("start_orbit"):
		cam.start_orbit(_player)
	# Verkliga sekunder: process_always, ingen fysiksynk, ignore_time_scale = true.
	get_tree().create_timer(slowmo_seconds, true, false, true).timeout.connect(_end_slowmo)


func _end_slowmo() -> void:
	if not _slow:
		return
	_slow = false
	var tw := create_tween().set_ignore_time_scale(true)
	tw.tween_property(Engine, "time_scale", 1.0, 0.35).set_trans(Tween.TRANS_SINE)


func _on_water(body: Node3D) -> void:
	if _splashed or not body.is_in_group("player"):
		return
	_splashed = true
	if _slow:
		_slow = false
		Engine.time_scale = 1.0
	var p := body.global_position
	var water_y := global_position.y - COURSE.PIER_H
	for ps in [_splash, _mist]:
		ps.global_position = Vector3(p.x, water_y, p.z)
		ps.restart()
		ps.emitting = true
	_splash_sound.global_position = Vector3(p.x, water_y, p.z)
	_splash_sound.pitch_scale = randf_range(0.92, 1.06)
	_splash_sound.play(splash_start)
	if body.has_method("splash_down"):
		body.splash_down()          # spelaren skickar signalen splashed -> Game visar resultatet
