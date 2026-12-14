extends Node
## Touchstyrning:
##  - Håll fingret på vänster/höger halva av skärmen för att svänga åt det hållet.
##  - Dra fingret åt sidan för steglös, mjuk styrning (längre drag = skarpare sväng).
##  - Snabbt tryck (tap): sparka fart.
##  - Svep uppåt: ollie. Snett upp åt höger: kickflip, snett upp åt vänster: pop shove-it.
##  - Svep nedåt och håll kvar: fotbroms.
##  - Två fingrar på skärmen: tuck (hukning för högre fart, trögare styrning).
## Med "emulate_touch_from_mouse" i projektinställningarna går det också att testa med musen.

@export var player_path: NodePath
@export var hold_steer := 0.8           ## Styrutslag när man bara håller på ena halvan.
@export var drag_full_steer := 0.085    ## Andel av skärmbredden för fullt styrutslag vid drag.
@export var drag_threshold := 16.0      ## Pixlar innan en tryckning räknas som drag.
@export var tap_time := 0.22            ## Kortare tryck än så här (utan drag) = spark.
@export var swipe_distance := 0.09      ## Andel av skärmhöjden för ett svep upp/ner.
@export var swipe_time := 0.35          ## Svepet måste gå så här fort (s).

var _player: Node
var _touch_index := -1
var _anchor_x := 0.0
var _start := Vector2.ZERO
var _start_time := 0.0
var _dragging := false
var _gesture_done := false
var _steer := 0.0
var _brake := false
var _down := {}          # alla fingrar som ligger på skärmen
var _skip := {}          # fingrar som trycker på en synlig knapp (TouchButtons tar hand om dem)


func _ready() -> void:
	_player = get_node(player_path)


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed and _on_button(touch.position):
			_skip[touch.index] = true
			return
		if _skip.has(touch.index):
			if not touch.pressed:
				_skip.erase(touch.index)
			return
		if touch.pressed:
			_down[touch.index] = true
		else:
			_down.erase(touch.index)
		if touch.pressed and _touch_index == -1:
			_touch_index = touch.index
			_anchor_x = touch.position.x
			_start = touch.position
			_start_time = _now()
			_dragging = false
			_gesture_done = false
			_steer = hold_steer * (-1.0 if touch.position.x < _screen().x * 0.5 else 1.0)
		elif not touch.pressed and touch.index == _touch_index:
			var quick := _now() - _start_time < tap_time
			if quick and not _dragging and not _gesture_done and _down.is_empty() and _player.get("active"):
				_player.push()
			_touch_index = -1
			_steer = 0.0
			_brake = false
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if _skip.has(drag.index) or drag.index != _touch_index:
			return
		var d := drag.position - _start
		# Snabbt svep upp/ner (mer lodrätt än vågrätt) = trick / broms.
		if not _gesture_done and _now() - _start_time < swipe_time and absf(d.y) > _screen().y * swipe_distance \
				and absf(d.y) > absf(d.x) * 0.8:
			_gesture_done = true
			_dragging = true
			_steer = 0.0
			if d.y < 0.0:
				var slant := d.x / absf(d.y)
				var trick_name := "ollie"
				if slant > 0.45:
					trick_name = "kickflip"
				elif slant < -0.45:
					trick_name = "shoveit"
				var tricks: Node = _player.get("alpine_tricks")
				if tricks:
					tricks.request_jump()      # alpvägen: svep upp = hopp
				else:
					_player.do_trick(trick_name)
			else:
				_brake = true
		if not _gesture_done:
			var full := _screen().x * drag_full_steer
			var dx := drag.position.x - _anchor_x
			if not _dragging and absf(dx) > drag_threshold:
				_dragging = true
			if _dragging:
				# Dra med ankaret när man drar förbi fullt utslag, så att en vändning svarar direkt.
				if absf(dx) > full:
					_anchor_x = drag.position.x - signf(dx) * full
					dx = signf(dx) * full
				_steer = clampf(dx / full, -1.0, 1.0)
	else:
		return
	if _down.size() >= 2 and not _dragging:
		_steer = 0.0         # tuck med två fingrar: att bara hålla styr inte, dra för att styra
	_player.set("touch_steer", _steer)
	_player.set("touch_brake", _brake)
	_player.set("touch_tuck", _down.size() >= 2)


func _on_button(pos: Vector2) -> bool:
	for b in get_tree().get_nodes_in_group("touch_buttons"):
		if b.claims(pos):
			return true
	return false


func _screen() -> Vector2:
	return get_viewport().get_visible_rect().size
