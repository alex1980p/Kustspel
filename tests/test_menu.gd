extends SceneTree
## Hörnknapparna och pausmenyn: musik på/av (sparas), paus/fortsätt, Börja om och Byt bana.
## Kör: --headless --fixed-fps 60 --path . --script tests/test_menu.gd -- [alpine|coast]
var main: Node
var f := 0
var step := 0
var failures := 0
var mark := 0
var dist0 := 0.0
var level := "alpine"

func ok(c: bool, msg: String) -> void:
	print(("PASS " if c else "FAIL ") + msg)
	if not c:
		failures += 1

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() > 0:
		level = a[0]
	var sc := "res://scenes/AlpineLevel.tscn" if level == "alpine" else "res://Main.tscn"
	main = load(sc).instantiate()
	root.add_child(main)
	current_scene = main         # så att reload_current_scene() fungerar

func _game() -> Node:
	return current_scene.get_node("Game") if current_scene and current_scene.has_node("Game") else main.get_node("Game")

func _process(_d: float) -> bool:
	f += 1
	if current_scene == null or not current_scene.has_node("Game"):
		return f > 3000          # scenen byts just nu
	var game := _game()
	var corner: Node = game.get("_corner")
	var mus := AudioServer.get_bus_index("Music")
	match step:
		0:
			if f > 30:
				ok(corner != null, "hörnknapparna finns")
				ok(not corner.get("_menu").visible, "menyknappen dold på startskärmen")
				ok(corner.get("_music").visible, "musikknappen syns på startskärmen")
				var playing := false
				for c in main.get_node("Audio").get_children():
					if c is AudioStreamPlayer and c.bus == "Music" and c.playing:
						playing = String(c.stream.resource_path).get_file() == ("Flying_Downhill.mp3" if level == "alpine" else "Backgroundmusic.mp3")
				ok(playing, "rätt musik spelas (%s)" % level)
				corner.call("_toggle_music")
				ok(AudioServer.is_bus_mute(mus), "musiken av")
				ok(not preload("res://scripts/audio.gd").music_on(), "valet sparat")
				game.call("start")
				step = 1; mark = f
		1:
			if f - mark > 240:
				ok(int(game.get("state")) == 1, "åker")
				corner.call("open")
				ok(paused and bool(corner.get("is_open")), "menyn pausar spelet")
				dist0 = float(main.get_node("Player").get("distance"))
				step = 2; mark = f
		2:
			if f - mark > 60:
				ok(absf(float(main.get_node("Player").get("distance")) - dist0) < 0.01, "står still i pausen")
				corner.call("close")
				ok(not paused, "Fortsätt släpper pausen")
				step = 3; mark = f
		3:
			if f - mark > 60:
				ok(float(main.get_node("Player").get("distance")) > dist0 + 1.0, "åker vidare efter pausen")
				corner.call("open")
				corner.call("_leave", false)       # Börja om
				step = 4; mark = f
		4:
			if f - mark > 90:
				game = _game()
				ok(current_scene != main and int(game.get("state")) == 1, "Börja om: ny bana, åker direkt")
				ok(AudioServer.is_bus_mute(mus), "musiken fortfarande av efter omladdning")
				main = current_scene
				game.get("_corner").call("open")
				game.get("_corner").call("_leave", true)   # Byt bana
				step = 5; mark = f
		5:
			if f - mark > 90:
				game = _game()
				ok(current_scene != main and int(game.get("state")) == 0 and game.get("_menu").visible, "Byt bana: startskärmen med banvalet")
				ok(not paused, "inte pausat på startskärmen")
				game.get("_corner").call("_toggle_music")
				ok(not AudioServer.is_bus_mute(mus), "musiken på igen")
				print("failures=", failures)
				return true
	return f > 3000
