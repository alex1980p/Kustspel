extends SceneTree
## Ramper i gränden: över dem (+ trick) eller förbi på den fria sidan. Läge: ramps|free
const ALLEY := preload("res://scripts/alley.gd")
var main: Node
var p: Node
var hz: Node
var mode := ""
var t := 0.0
var placed := false
var idx := -1
var flights := 0
var tricks: Array = []
var bails := 0
var crashed := false
var entered := false
var max_air := 0.0
var trick_done := false
var failures := 0
var on_ramp := {}

func _initialize() -> void:
	mode = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "ramps"
	main = load("res://Main.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	p = main.get_node("Player")
	hz = main.get_node("Hazards")
	p.connect("crashed", func(_s: float): crashed = true)
	p.connect("took_off", func(): flights += 1)
	p.connect("trick_landed", func(n: String): tricks.append(n))
	p.connect("trick_bailed", func(): bails += 1)

func check(c: bool, m: String) -> void:
	print(("PASS " if c else "FAIL ") + m)
	if not c: failures += 1

func _ramps() -> Array:
	var out := []
	for r in hz.get("_ramps"):
		if r["alley"] == idx: out.append(r)
	return out

func _physics_process(delta: float) -> bool:
	t += delta
	if t > 40.0:
		check(false, "timeout"); _finish(); return true
	if not bool(p.get("active")): return false
	if not placed:
		if t < 0.5: return false
		placed = true
		idx = ALLEY.indices()[0]
		p.set("distance", ALLEY.start_s(idx) - 30.0)
		p.set("lateral", 1.3)
		p.set("forward_speed", 16.0)
		p.set("teleported", true)
		return false
	var d: float = p.get("distance")
	var ai: int = p.get("alley_idx")
	if ai < 0 and not entered:
		p.set("lateral", 1.3)
		return false
	if ai >= 0:
		if not entered:
			entered = true
			var rs := _ramps()
			check(rs.size() == 2, "två ramper i gränden (%d)" % rs.size())
			for r in rs: print("ramp %s at a=%.1f..%.1f off=%.2f" % [r["kind"], r["s"] - idx * 60.0, r["s"] + r["len"] - idx * 60.0, r["lat"]])
		# Sikta på nästa ramp (eller den fria sidan).
		var next: Dictionary = {}
		for r in _ramps():
			if r["s"] + r["len"] > d - 1.0 and next.is_empty():
				next = r
		if not next.is_empty():
			p.set("alley_off", next["lat"] if mode == "ramps" else -signf(next["lat"]) * 1.2)
		var air: float = float(p.get("air_height")) - float(p.get("ground_height"))
		max_air = maxf(max_air, air)
		on_ramp["h"] = maxf(on_ramp.get("h", 0.0), float(hz.call("ground_at", d, float(p.get("lateral")), ai)))
		if mode == "ramps" and not trick_done and bool(p.get("airborne")) and air > 0.4 and d > idx * 60.0 + 84.0:
			trick_done = true
			p.call("do_trick", "shoveit")
	if entered and ai < 0:
		_finish(); return true
	return false

func _finish() -> void:
	print("mode=%s flights=%d tricks=%s bails=%d max_air=%.2f crashed=%s" % [mode, flights, tricks, bails, max_air, crashed])
	if mode == "ramps":
		check(flights >= 3, "flyger från lådan, kullen och rampen (%d)" % flights)
		check(tricks.has("Pop shove-it"), "trick från grändrampen")
	else:
		check(on_ramp.get("h", 0.0) == 0.0, "fria sidan: aldrig uppe på en ramp (%.2f)" % on_ramp.get("h", 0.0))
	check(not crashed, "ingen vurpa")
	check(entered, "åkte genom gränden")
	print("RESULT failures=%d" % failures)
	quit()
