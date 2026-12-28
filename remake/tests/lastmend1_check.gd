extends Node
## WHAT THIS IS: the check of four mends (LASTMEND1): a queue arrow pressed just after another arrow, the lane of an unseen
## enemy on the scoreboard, a first order on a ship the Deputy holds, and how often the green plus walks the repair drones.
## The cases keep the mends' numbers (there is no 4).
##
## HOW IT WORKS: the screen cases run on the match main.gd built (a person in the Admiral's seat, with the screens); the
## Deputy's cases build matches of their own and step them. A case named with a "g" guards what has to stay. Every case
## prints a REACHED line with what the match did to get there. The drone walks are counted by a counter written into the
## mark's script for this run only (no file is written). The last line, a NOTE, is read and not judged: how long a person's
## Attack goes on without sight, with and without a ship merged into the squadron meanwhile.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --seed=7 --no-pilots --no-jungle --force-hud
##   --test=lastmend1_check
## It prints "lastmend1_check: <n> checks, <k> failures".
##
## WHO USES IT: main.gd loads it for --test=lastmend1_check (it calls setup()).

## The scene a match is built from.
const WORLD_SCENE := "res://scenes/world/world.tscn"
## The scene of the table of pilots.
const BOARD_SCENE := "res://scenes/ui/scoreboard.tscn"
## The window the screen cases run at.
const WINDOW := Vector2i(1920, 1080)
## 70 seconds, in ticks: longer than the Deputy measures the income over.
const PAST_INCOME := 4200
## A little coming in: the funds climb by this much a tick and start over after this many ticks, so they stay under 60.
const TRICKLE := 0.1
const TRICKLE_TICKS := 600
## Where the ships of the mend case stand.
const MEND_AT := Vector2(9000.0, 9000.0)

## The match main.gd built.
var world: World
## The Admiral's command view.
var view: CommandView
## Our team.
var team := 0
## The other team.
var foe := 1
## How many checks ran.
var checks := 0
## How many of them failed.
var fails := 0
## The mark's script with its counters.
var _mark_script: GDScript


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	world.minion_director.next_wave = INF
	_run.call_deferred()


## All cases, then the closing line.
func _run() -> void:
	var fog := Game.fog_off
	var hold: Variant = Game.variants.get("order_hold", "")
	Game.fog_off = false
	Game.variants["order_hold"] = "on"
	# Before the first ship is made, so that every mark runs the counted script.
	_count_walks()
	if await _find_view():
		await _arrow_cases()
		_lane_cases()
		await _mend_case()
	else:
		_check("0 the command view is there", false, "(run with --role=admiral --force-hud)")
	world.set_physics_process(false)
	_first_order_cases()
	_chase_note()
	Game.fog_off = fog
	Game.variants["order_hold"] = hold
	Game.world = world
	print("lastmend1_check: %d checks, %d failures" % [checks, fails])
	get_tree().quit()


## Count one check and print its line.
func _check(what: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("lastmend1_check: %s %s %s" % ["PASS" if ok else "FAIL", what, detail])


## What the match did to reach a case.
func _reached(case_name: String, what: String) -> void:
	print("REACHED %s: %s" % [case_name, what])


## Wait `n` ticks of the running match, then let a frame be drawn.
func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
	await get_tree().process_frame


## Wait for the command view to show.
func _find_view() -> bool:
	for i in 1200:
		var hud := get_tree().root.find_child("Hud", true, false) as Hud
		if hud != null and hud.command_view != null and hud.command_view.is_showing():
			view = hud.command_view
			team = world.human_team
			foe = Rules.enemy_of(team)
			get_tree().root.size = WINDOW
			await _ticks(5)
			return true
		await get_tree().process_frame
	return false


# --- 1. the queue's arrows --------------------------------------------------------------------------

## The list as letters, by the names given in `names` (item id to letter).
func _order_of(names: Dictionary) -> String:
	var out := ""
	for it: Dictionary in world.teams[team].production.items:
		out += str(names.get(str(it["id"]), "?"))
	return out


## Three waiting squadrons A, B and C, and nothing to pay them with. Returns the names by item id.
func _three_waiting() -> Dictionary:
	var prod: Production = world.teams[team].production
	prod.items.clear()
	world.teams[team].treasury = 0.0
	var names := {}
	for n in 3:
		names[str(prod.add_ship("fighter", n + 1)["id"])] = "ABC"[n]
	view.prod.set_folded(false)
	view.prod._set_filter("all")
	return names


## Press the Up or Down arrow of the panel's row `i`, and let the order be carried out.
func _press_arrow(i: int, up: bool) -> void:
	var row: ProductionRow = view.prod._rows[i]
	(row._up if up else row._down).pressed.emit()
	world.teams[team].treasury = 0.0
	await _ticks(3)
	view.prod.refresh()


## Point 1: after Down on one row, Up on another row's arrow; and the same arrow twice.
func _arrow_cases() -> void:
	var names := _three_waiting()
	var before := _order_of(names)
	var pressed := Time.get_ticks_msec()
	await _press_arrow(1, false)
	var first := _order_of(names)
	OS.delay_msec(500)
	await _press_arrow(1, true)
	var gap := Time.get_ticks_msec() - pressed  # real time: past a second the panel forgets the first arrow by itself
	var after := _order_of(names)
	_reached("1", "the list %s, Down on B made %s, %d ms later Up on the row below the top made %s" % [before, first, gap, after])
	_check("1 the other row's arrow moves its own ship", gap < 1000 and before == "ABC" and first == "ACB" and after == "CAB", "(%s, wanted CAB, %d ms)" % [after, gap])
	names = _three_waiting()
	await _press_arrow(2, true)
	first = _order_of(names)
	OS.delay_msec(500)
	await _press_arrow(2, true)
	after = _order_of(names)
	_reached("1g", "Up on C made %s, the same arrow again made %s" % [first, after])
	_check("1g the same arrow pressed again moves the same ship", first == "ACB" and after == "CAB", "(%s, wanted CAB)" % after)
	world.teams[team].production.items.clear()


# --- 2. the scoreboard ------------------------------------------------------------------------------

## The lane and status cells of pilot `p` on the board `board`.
func _cells(board: Scoreboard, p: PilotProfile) -> Array:
	board._refresh()
	var g: GridContainer = board._grids[p.team]
	for r in range(1, g.get_child_count() / g.columns):
		if (g.get_child(r * g.columns) as Label).text.begins_with(p.callsign):
			return [(g.get_child(r * g.columns + 1) as Label).text, (g.get_child(r * g.columns + 7) as Label).text]
	return ["", ""]


## A pilot of team `t` whose lane is the top one, added to the match.
func _pilot(callsign: String, t: int) -> PilotProfile:
	var p := PilotProfile.new(callsign, t, 40 + world.profiles.size(), false)
	p.role = "top"
	p.hull_id = "fighter"
	p.respawn_t = 999.0
	world.profiles.append(p)
	return p


## Point 2: the lane and status cells of an unseen enemy in each state, and of an own and a seen pilot.
func _lane_cases() -> void:
	var board := (load(BOARD_SCENE) as PackedScene).instantiate() as Scoreboard
	add_child(board)
	board.setup(world)
	var enemy := _pilot("Foelane", foe)
	var own := _pilot("Ownlane", team)
	for state: String in ["docked", "dead", "spooling"]:
		enemy.state = state
		var got := _cells(board, enemy)
		_reached("2 " + state, "team %d looks, an enemy of the top lane, %s: lane '%s', status '%s'" % [world.viewer_team, state, got[0], got[1]])
		_check("2 an unseen enemy's lane is ? while %s" % state, world.viewer_team == team and got[0] == "?" and got[1] != "", "(lane '%s')" % got[0])
	own.state = "docked"
	var mine := _cells(board, own)
	_check("2g an own pilot's lane shows while docked", mine[0] == "Top", "(lane '%s')" % mine[0])
	enemy.state = "docked"
	var ship := world.launch(enemy)
	ship.controller = null
	ship.visible_mask &= ~(1 << team)
	var hidden := _cells(board, enemy)
	ship.visible_mask |= 1 << team
	var seen := _cells(board, enemy)
	_reached("2g flying", "the enemy flies, unseen: lane '%s' status '%s'; seen: lane '%s' status '%s'" % [hidden[0], hidden[1], seen[0], seen[1]])
	_check("2g a flying enemy's lane shows only while seen", hidden[0] == "?" and seen[0] == "Top", "('%s' and '%s')" % [hidden[0], seen[0]])
	world.combat.kill_silently(ship)
	world.profiles.erase(enemy)
	world.profiles.erase(own)
	board.queue_free()


# --- 5. the green plus ------------------------------------------------------------------------------

## Put two counters into the mark's script, in this run only: the calls of mending() and the drones it walks past.
func _count_walks() -> void:
	var script: GDScript = load("res://scripts/entities/mend_mark.gd")
	var loop := RegEx.create_from_string("(?m)^(\\t+)(for [^\\r\\n]*repair_drones:)")
	var code := loop.sub(script.source_code, "$1$2\n$1\twalked += 1", true)
	var head := "static func mending(ship: Ship) -> bool:"
	script.source_code = code.replace(head, "static var asked := 0\nstatic var walked := 0\n\n\n%s\n\tasked += 1" % head)
	if script.reload(true) == OK:
		_mark_script = script


## The counter `key`, or -1 when it cannot be counted.
func _count(key: String) -> int:
	var n: Variant = _mark_script.get(key) if _mark_script != null else null
	return int(n) if n != null else -1


## Point 5: eight ships with bars at a bay with three drones: how many drones the marks walk past in 30 pictures.
func _mend_case() -> void:
	world.camera.free = true
	world.camera.set_process(false)
	var bay := world.spawn_bay(team, MEND_AT)
	bay.state = "anchored"
	bay.global_position = MEND_AT
	for i in 3:
		bay.drones.append(world.spawn_repair_drone(bay, team, MEND_AT, RepairDrone.MODE_BAY))
	var ships: Array[Ship] = []
	for i in 8:
		var p := PilotProfile.new("Mend%d" % i, team, 60 + i, false)
		p.hull_id = "fighter"
		world.profiles.append(p)
		var s := world.launch(p)
		s.controller = null
		s.global_position = MEND_AT + Vector2(float(i % 4) * 160.0 - 240.0, 200.0 + float(i / 4) * 160.0)
		s.velocity = Vector2.ZERO
		ships.append(s)
	ships[0].hull = ships[0].hull_max * 0.3
	if ships[0].armour != null:
		for j in ships[0].armour.count:
			ships[0].armour.a_hp[j] = 0
		ships[0].parts.dirty = true
		ships[0].follow_meter()
	world.registry.rebuild_hashes()
	world.camera.global_position = MEND_AT + Vector2(0.0, 250.0)
	world.camera.zoom = Vector2(1.0, 1.0)
	await _ticks(60)
	var drones := world.repair_drones.size()
	var asked := _count("asked")
	var walked := _count("walked")
	var frames := Engine.get_process_frames()
	for i in 30:
		await get_tree().process_frame
	frames = Engine.get_process_frames() - frames
	asked = _count("asked") - asked
	walked = _count("walked") - walked
	var marked := 0
	for s: Ship in ships:
		for c in s.get_children():
			if c is ShipVisual and (c.get_node("MendMark") as Node2D).visible:
				marked += 1
	_reached("5", "%d ships with bars, %d repair drones, %d frames: the marks asked %d times, drones walked past %d, marks shown %d" % [ships.size(), drones, frames, asked, walked, marked])
	_check("5 the drones are walked once a picture, not once a bar", asked >= ships.size() * (frames - 1) and walked > 0 and walked <= drones * (frames + 1), "(%d walked, at most %d)" % [walked, drones * (frames + 1)])
	_check("5g the mark shows on the mended ship alone", marked == 1 and (ships[0].get_children().any(func(c: Node) -> bool: return c is ShipVisual and (c.get_node("MendMark") as Node2D).visible)), "(%d shown)" % marked)


# --- 3. a first order on a ship the Deputy holds ----------------------------------------------------

## A new match in the seat of a person as Admiral with no computer pilots, stepped by the check.
func _new_world() -> World:
	var had: Variant = Game.options.get("no-pilots")
	Game.options["no-pilots"] = true
	seed(7)
	var w := (load(WORLD_SCENE) as PackedScene).instantiate() as World
	add_child(w)
	w.set_physics_process(false)
	Game.world = w
	w.setup("admiral")
	if had == null:
		Game.options.erase("no-pilots")
	return w


## Free a match the check built.
func _drop(w: World) -> void:
	remove_child(w)
	w.free()
	Game.world = world


## `n` ticks of `w`: with `money` 0 or more the funds are set to it before every tick, with -1 a little comes in.
func _steps(w: World, n: int, money: float = 0.0) -> void:
	for i in n:
		w.teams[w.human_team].treasury = money if money >= 0.0 else float(i % TRICKLE_TICKS) * TRICKLE
		Game.world = w
		w._physics_process(1.0 / 60.0)


## An order of the person in the Admiral's seat; returns the queue's answer.
func _person(w: World, kind: String, settings: Dictionary, target_kind: String = "none", target = null, subjects: Array = []) -> String:
	return w.orders.submit(Order.make(kind, w.human_team, Rules.ADMIRAL_SEAT, true, settings, subjects, target_kind, target))


## A match with the Deputy on: the person bought three Fighters, then two drones, and the Deputy holds the Fighters.
## Returns [the match, the Fighters' item id, the answers].
func _held_by_deputy() -> Array:
	var w := _new_world()
	var prod: Production = w.teams[w.human_team].production
	var said := _person(w, OrderKinds.DEPUTY, {"preset": "balanced"})
	_steps(w, 2)
	said += _person(w, OrderKinds.PRODUCE, {"hull": Ships.DEFAULT_HULL, "count": 3, "rally": "lane"})
	_steps(w, 2)
	var id := "" if prod.items.is_empty() else str(prod.items[0]["id"])
	_steps(w, PAST_INCOME)
	said += _person(w, OrderKinds.DRONE, {"node": ""})
	said += _person(w, OrderKinds.DRONE, {"node": ""})
	_steps(w, 180)
	return [w, id, said]


## Give item `id` a first order to move below the mothership.
func _give_first(w: World, id: String) -> String:
	var at := w.mothership(w.human_team).global_position + Vector2(0.0, 2000.0)
	return _person(w, OrderKinds.FIRST_ORDER, {"order": OrderKinds.MOVE, "at": "point", "x": int(at.x), "y": int(at.y)}, "item", id)


## Is item `id` held, and by whom: "deputy", "person" or "" (not held, or gone).
func _holder(w: World, id: String) -> String:
	var it := w.teams[w.human_team].production.find(id)
	if it.is_empty() or not bool(it["held"]):
		return ""
	return "person" if it.has("person") else "deputy"


## Point 3: a first order on a squadron the Deputy holds, with money coming in, with none, and on the person's own hold.
func _first_order_cases() -> void:
	# 3: a little comes in; the order is given to the held squadron.
	var s := _held_by_deputy()
	var w: World = s[0]
	var id: String = s[1]
	var start := _holder(w, id)
	_steps(w, 1200, -1.0)
	var before := _holder(w, id)
	var said := str(s[2]) + _give_first(w, id)
	_steps(w, 600, -1.0)
	var after := _holder(w, id)
	var listed := w.teams[w.human_team].production.find(id)
	_reached("3", "the Deputy holds %s ('%s'), with a little coming in still '%s', after the first order '%s', %d items listed" % [id, start, before, after, w.teams[w.human_team].production.items.size()])
	_check("3 a first order with money coming in frees the Deputy's hold", start == "deputy" and before == "deputy" and said == "" and listed.has("first") and not bool(listed.get("held", true)), "(answers '%s', held by '%s')" % [said, after])
	_drop(w)
	# 3g: nothing comes in: the hold stays.
	s = _held_by_deputy()
	w = s[0]
	id = s[1]
	said = str(s[2]) + _give_first(w, id)
	_steps(w, 600)
	after = _holder(w, id)
	_reached("3g dry", "70 seconds with nothing coming in, then the first order: held by '%s'" % after)
	_check("3g with nothing coming in the hold stays", said == "" and after == "deputy", "(answers '%s', held by '%s')" % [said, after])
	_drop(w)
	# 3g: the person's own hold stays.
	s = _held_by_deputy()
	w = s[0]
	id = s[1]
	said = str(s[2]) + _person(w, OrderKinds.HOLD_ITEM, {"hold": 0}, "item", id)
	_steps(w, 2)
	said += _person(w, OrderKinds.HOLD_ITEM, {"hold": 1}, "item", id)
	_steps(w, 1200, -1.0)
	said += _give_first(w, id)
	_steps(w, 600, -1.0)
	after = _holder(w, id)
	_reached("3g person", "the person held it, a little comes in, then the first order: held by '%s'" % after)
	_check("3g the person's own hold stays", said == "" and after == "person", "(answers '%s', held by '%s')" % [said, after])
	_drop(w)


# --- only looked at: a chase without sight ----------------------------------------------------------

## The ships of squadron `sq` in `w`.
func _ships_of(w: World, sq: Squad) -> Array:
	return sq.member_uids.map(func(u: int) -> Variant: return w.by_uid.get(u))


## Ticks a person's Attack on a ship nobody sees goes on; with `merge_at` 0 or more a ship is merged in at that tick.
## -1 when the case could not be set up, `limit` when it did not end.
func _chase(merge_at: int, limit: int) -> int:
	var w := _new_world()
	var t := w.human_team
	var home := w.mothership(t).global_position
	var away := w.mothership(Rules.enemy_of(t)).global_position
	var squads: Array[Squad] = []
	for row: Array in [[t, 2, home + Vector2(0.0, 900.0)], [t, 1, home + Vector2(300.0, 900.0)], [Rules.enemy_of(t), 1, away]]:
		var it: Dictionary = w.teams[int(row[0])].production.spawn_now("fighter", int(row[1]))
		if it.is_empty():
			_drop(w)
			return -1
		var sq: Squad = w.squads.get(int(it["squad"])) as Squad
		for s: Variant in _ships_of(w, sq):
			(s as Ship).global_position = row[2]
		squads.append(sq)
	var mark := _ships_of(w, squads[2])[0] as Ship
	mark.controller = null
	_steps(w, 30)
	mark.visible_mask |= 1 << t
	var said := _person(w, OrderKinds.ATTACK, {}, "unit", mark.uid, [squads[0].id])
	var out := -1
	if said == "":
		out = limit
		for i in limit:
			if i == merge_at:
				_person(w, OrderKinds.MERGE, {}, "squadron", squads[0].id, [squads[1].id])
			_steps(w, 1)
			if i > 5 and str(squads[0].order.get("kind", "")) != OrderKinds.ATTACK:
				out = i
				break
	_drop(w)
	return out


## Print the two chase lengths (read, not judged).
func _chase_note() -> void:
	var plain := _chase(-1, 1200)
	var merged := _chase(240, 1200)
	print("lastmend1_check: NOTE a person's Attack on a ship out of sight ends after %d ticks; with a ship merged in at tick 240, after %d ticks" % [plain, merged])
