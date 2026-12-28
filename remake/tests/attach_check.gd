extends Node
## WHAT THIS IS: the check of the attach points of both teams' drawings. Every hull of Ships.ORDER has, for each team, a list of named
## points on its drawing: one for each slot of the hull except the ancient slot, named by the slot's own id (the gun slots' ids, util1,
## util2, engine, reactor, shield, armour, active). The lists are the constants ATTACH of AurelianShapes (the amber team) and
## CinderShapes (Vhorr, the red team). Nothing draws from them yet: they are data. It prints "attach_check: FAIL <what>" for each
## difference, one "attach_check: REACHED ..." line, then "attach_check: N checks, K failures" (and, only when K is 0,
## "attach_check: 0 failures").
##
## HOW IT WORKS: it builds the normal match and freezes it, but it reads and changes no match state: it reads data tables and the
## prepared drawings (AurelianPaint, CinderPaint). The tables are read through the script's constant map, so the test runs on a game
## that has no such table yet (every check of the groups a, b, c, d, e and g is then red). EXPECTED_CHECKS is the number of checks
## the run must make: (a) 20 + (b) 20 + (c) 20 + (d) 20 + (e) 10 + (f) 10 + (g) 2 = 102. A different count is itself a failure.
## (a) each table names exactly the slot ids of the hull, the ancient slot left out; (b) each gun or ordnance slot's point is at its
## mount's own place (the mount's offset in ships.gd over the hull's length over 36); (c) the engine point is the first engine light of
## the drawing; (d) the six sockets inside the hull are present, exactly at the hull's middle (0, 0) and inside the outline; (e) the
## Aurelian drawing has a mount socket at the point of every turret or automatic gun slot; (f) a control that holds on the unchanged
## game: the slot ids of a hull are unique, the ancient slot is last, there is one gun slot for each mount and each gun slot's id is its
## mount's own id (else "m" and its place in the list); (g) each table holds the ten hulls of Ships.ORDER.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=attach_check
##
## WHO USES IT: main.gd loads it for --test=attach_check; a check list may run it. It only reads data: the match stands still.

## The two teams, in the order of the checks.
const TEAMS := ["aurelian", "vhorr"]
## The script that holds each team's table ATTACH.
const SCRIPT_PATHS := {"aurelian": "res://scripts/data/aurelian_shapes.gd", "vhorr": "res://scripts/data/cinder_shapes.gd"}
## The slots that sit inside the hull: each has a point inside the outline.
const INSIDE := ["reactor", "shield", "armour", "util1", "util2", "active"]
## How far (design units) a point may be from the place it is derived from.
const PLACE_SLACK := 0.01
## How far (design units) a drawn mount socket may be from a gun slot's point (as in the hull gallery).
const SOCKET_SLACK := 0.3
## How many checks one run must make (counted from this file: 20 + 20 + 20 + 20 + 10 + 10 + 2).
const EXPECTED_CHECKS := 102

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0
## Each team's table: team -> the constant ATTACH of its script ({} when the script has none).
var _tables := {}
## How many points were really compared, for the REACHED line.
var _reached := {"guns": 0, "sockets": 0, "engines": 0, "inside": 0}


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("attach_check: FAIL %s" % what)


## Run every group, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	for team: String in TEAMS:
		var path: String = SCRIPT_PATHS[team]
		var consts: Dictionary = (load(path) as Script).get_script_constant_map()
		_tables[team] = consts.get("ATTACH", {})
	_group_names()
	_group_guns()
	_group_engine()
	_group_inside()
	_group_sockets()
	_group_slots()
	_group_tables()
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("attach_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("attach_check: REACHED gun points %d, drawn sockets %d, engine points %d, internal points %d" % [_reached["guns"], _reached["sockets"], _reached["engines"], _reached["inside"]])
	print("attach_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("attach_check: 0 failures")
	get_tree().quit()


## The attach points of hull `hid` on `team`: slot id -> Vector2 ({} when there are none).
func _att(team: String, hid: String) -> Dictionary:
	var tab: Dictionary = _tables[team]
	var att: Dictionary = tab.get(hid, {})
	return att


## The slot ids of hull `hid`, in order, without the ancient slot.
func _slot_ids(hid: String) -> Array:
	var out: Array = []
	var slots: Array = Ships.HULLS[hid]["slots"]
	for s: Dictionary in slots:
		if String(s["kind"]) != "ancient":
			out.append(String(s["id"]))
	return out


## Group (a): 20 checks. Each team's table names, for each hull, exactly the slot ids of the hull but the ancient one.
func _group_names() -> void:
	for team: String in TEAMS:
		for hid: String in Ships.ORDER:
			var have: Array = _att(team, hid).keys()
			var want: Array = _slot_ids(hid)
			have.sort()
			want.sort()
			_expect(not have.is_empty() and have == want, "(a) %s %s names %s, wanted the slot ids %s" % [team, hid, str(have), str(want)])


## Group (b): 20 checks. Each gun or ordnance slot's point is at its mount's own place: the mount's offset over (length / 36).
func _group_guns() -> void:
	for team: String in TEAMS:
		for hid: String in Ships.ORDER:
			var att := _att(team, hid)
			var def: Dictionary = Ships.HULLS[hid]
			var u := float(def["length"]) / 36.0
			var mounts: Array = def["mounts"]
			var slots: Array = def["slots"]
			var bad: Array[String] = []
			var gi := 0
			for s: Dictionary in slots:
				var kind := String(s["kind"])
				if kind != "gun" and kind != "ordnance":
					continue
				var m: Dictionary = mounts[gi]
				gi += 1
				var at: Vector2 = (m["off"] as Vector2) / u
				var got: Variant = att.get(String(s["id"]), null)
				if got is Vector2 and (got as Vector2).distance_to(at) <= PLACE_SLACK:
					_reached["guns"] += 1
				else:
					bad.append(String(s["id"]))
			_expect(not att.is_empty() and bad.is_empty(), "(b) %s %s: gun slots not at their mount's own place: %s (%d points in the table)" % [team, hid, str(bad), att.size()])


## Group (c): 20 checks. The engine point is the first engine light of the team's drawing.
func _group_engine() -> void:
	for team: String in TEAMS:
		for hid: String in Ships.ORDER:
			var att := _att(team, hid)
			var light := Vector3.ZERO
			if team == "aurelian":
				var nozzles: Array = AurelianPaint.nozzles(hid)
				light = nozzles[0]
			else:
				var lights: Array = CinderPaint.hull(hid)["glow"]
				light = lights[0]
			var got: Variant = att.get("engine", null)
			var ok: bool = got is Vector2 and (got as Vector2).distance_to(Vector2(light.x, light.y)) <= PLACE_SLACK
			if ok:
				_reached["engines"] += 1
			_expect(ok, "(c) %s %s: the engine point is %s, wanted the first engine light (%.3f, %.3f)" % [team, hid, str(got), light.x, light.y])


## Group (d): 20 checks. The six sockets inside the hull are present, exactly at the hull's middle (0, 0) (the launch gate field INSIDE
## SOCKETS = ORIGIN) and inside the team's outline.
func _group_inside() -> void:
	for team: String in TEAMS:
		for hid: String in Ships.ORDER:
			var att := _att(team, hid)
			var outline := PackedVector2Array()
			if team == "aurelian":
				outline = PackedVector2Array(AurelianPaint.outline(hid))
			else:
				outline = CinderPaint.hull(hid)["sil"]
			var bad: Array[String] = []
			for id: String in INSIDE:
				var got: Variant = att.get(id, null)
				if got is Vector2 and (got as Vector2) == Vector2.ZERO and Geometry2D.is_point_in_polygon(got as Vector2, outline):
					_reached["inside"] += 1
				else:
					bad.append(id)
			_expect(not att.is_empty() and bad.is_empty(), "(d) %s %s: inside sockets missing, off the middle (0, 0) or outside the outline: %s" % [team, hid, str(bad)])


## Group (e): 10 checks. The Aurelian drawing has a mount socket within SOCKET_SLACK of the point of every turret or automatic gun slot.
func _group_sockets() -> void:
	for hid: String in Ships.ORDER:
		var att := _att("aurelian", hid)
		var def: Dictionary = Ships.HULLS[hid]
		var mounts: Array = def["mounts"]
		var slots: Array = def["slots"]
		var sockets: Array = AurelianPaint.mount_sockets(hid)
		var bad: Array[String] = []
		var gi := 0
		for s: Dictionary in slots:
			var kind := String(s["kind"])
			if kind != "gun" and kind != "ordnance":
				continue
			var m: Dictionary = mounts[gi]
			gi += 1
			if String(m["type"]) == "fixed":
				continue
			var got: Variant = att.get(String(s["id"]), null)
			var near := false
			if got is Vector2:
				for sk: Dictionary in sockets:
					if (sk["at"] as Vector2).distance_to(got as Vector2) <= SOCKET_SLACK:
						near = true
			if near:
				_reached["sockets"] += 1
			else:
				bad.append(String(s["id"]))
		_expect(not att.is_empty() and bad.is_empty(), "(e) aurelian %s: turret or automatic slots with no drawn socket at their point: %s" % [hid, str(bad)])


## Group (f): 10 checks, a control that holds on the unchanged game. The slot ids of a hull are unique, the ancient slot is last, the
## gun and ordnance slots are as many as the mounts and the i-th gun slot's id is the i-th mount's own id, else "m" and its place
## (the premise of group (b): the i-th gun slot is the i-th mount; the rule is the one of the slot comment in ships.gd).
func _group_slots() -> void:
	for hid: String in Ships.ORDER:
		var def: Dictionary = Ships.HULLS[hid]
		var slots: Array = def["slots"]
		var mounts: Array = def["mounts"]
		var seen := {}
		var guns := 0
		var ids_ok := true
		for s: Dictionary in slots:
			seen[String(s["id"])] = true
			var kind := String(s["kind"])
			if kind == "gun" or kind == "ordnance":
				if guns < mounts.size():
					var m: Dictionary = mounts[guns]
					if String(s["id"]) != String(m.get("id", "m%d" % (guns + 1))):
						ids_ok = false
				guns += 1
		var last: Dictionary = slots[slots.size() - 1]
		_expect(seen.size() == slots.size() and String(last["kind"]) == "ancient" and guns == mounts.size() and ids_ok, "(f) control: %s has unique slot ids, the ancient slot last, one gun slot for each mount and each gun slot's id as its mount's own id (%d gun slots, %d mounts, ids in mount order: %s)" % [hid, guns, mounts.size(), str(ids_ok)])


## Group (g): 2 checks. Each team's table holds exactly the ten hulls of Ships.ORDER.
func _group_tables() -> void:
	for team: String in TEAMS:
		var tab: Dictionary = _tables[team]
		var have: Array = tab.keys()
		var want: Array = Ships.ORDER.duplicate()
		have.sort()
		want.sort()
		_expect(have == want, "(g) %s table holds the hulls %s, wanted the ten of Ships.ORDER" % [team, str(have)])
