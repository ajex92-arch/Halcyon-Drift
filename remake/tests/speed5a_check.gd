extends Node
## WHAT THIS IS: the check of three small speed repairs that change no match. A1 (cases w): the clear-space map of the rocks is
## built while the match loads, not by the first question in play. A2 (cases p): while match time stands still (Look around in
## the pause menu) the income history no longer gains an empty row at every refresh. A3 (cases f): the pictures of dockings and
## of launches from the dock that are over are dropped at the team's next launch from the dock.
##
## HOW IT WORKS: one file, two runs. When the human seat is the Admiral it runs the p cases, else the w and f cases. The w cases
## are asked in setup(), before anything has asked the rocks and before the first tick. The p cases open the pause menu, take
## Look around and call the command view's frame by hand, so that many refreshes fall on one match time; where a case needs the
## time to go on it sets world.time by hand. The f cases dock and launch a bought squadron with the dock's own functions, in a
## small match with no waves and no income; where one launch has to fall in a known tick the minimum stay is set aside by hand.
## Each case prints "speed5a_check: PASS <case>" or "speed5a_check: FAIL <case>: <what>", the lines "speed5a_check NUMBER" give
## the gains, and the last lines are "speed5a_check: <n> checks, <k> failures" and, only when k is 0, "speed5a_check: 0 failures".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --map=standard --test=speed5a_check
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=input --force-hud --seed=7 --test=speed5a_check
##
## WHO USES IT: main.gd loads it for --test=speed5a_check.

## The most ticks a launch from the dock is waited for.
const BUDGET := 2000
## How many times the frame of the command view is called by hand in case p1.
const CALLS := 1200

## The running match (set by setup()).
var world: World
## The HUD (the p cases; null until it is found).
var hud: Hud
## How many checks were made.
var checks := 0
## How many checks failed.
var fails := 0
## True once the cases have started.
var _started := false


## main.gd calls this once, right after the World is built. The w cases are asked here, FIRST: nothing has asked the rocks yet.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	if world.human_role == "admiral":
		return
	_cases_w()
	world.minion_director.next_wave = INF
	# No income: a treasury changes only by what a case does.
	for t in 2:
		world.teams[t].income_mult = 0.0


## Run the cases from the first frame on (they wait on the frames themselves).
func _physics_process(_dt: float) -> void:
	if _started or world == null:
		return
	if world.human_role == "admiral":
		hud = get_tree().root.find_child("Hud", true, false) as Hud
		if hud == null:
			return
		_started = true
		_run_p()
	else:
		_started = true
		_run_f()


# --- A1: the rock map is built at the load ------------------------------------------

## w1: the map stands before the first tick. w2: it is the map that a build from the rocks as they are now would give.
func _cases_w() -> void:
	var rocks := world.asteroids
	var built: PackedFloat32Array = rocks.queries.get("_clear")
	_check("w1", world.tick_count == 0 and not built.is_empty(), "tick %d, map of %d squares" % [world.tick_count, built.size()])
	var t0 := Time.get_ticks_usec()
	rocks.clear_at(Vector2.ZERO, 0.0)
	var us := Time.get_ticks_usec() - t0
	print("speed5a_check NUMBER A1 the first clear_at() after the load took %.3f ms" % (float(us) / 1000.0))
	var first: PackedFloat32Array = (rocks.queries.get("_clear") as PackedFloat32Array).duplicate()
	rocks.queries.reset_clear()
	rocks.clear_at(Vector2.ZERO, 0.0)
	var again: PackedFloat32Array = rocks.queries.get("_clear")
	var differ := 0
	if first.size() == again.size():
		for i in first.size():
			if first[i] != again[i]:
				differ += 1
	_check("w2", not first.is_empty() and first.size() == again.size() and differ == 0, "%d squares, then %d, %d differ" % [first.size(), again.size(), differ])


# --- A2: no empty income rows while match time stands still -------------------------

## Every p case, then the result.
func _run_p() -> void:
	await _frames(90)
	hud._toggle_pause_menu()
	await _frames(2)
	hud.pause_menu.look_around()
	await _frames(2)
	var view: CommandView = hud.command_view
	var strip: TopStrip = view.strip
	var ts: TeamState = world.teams[view.team]
	var earn: Array = strip.get("_earn")
	var time0 := world.time
	print("speed5a_check STATE look around: paused %s, view shows %s, command pause %s, match time %.3f" % [str(get_tree().paused), str(view.is_showing()), str(strip.paused), world.time])
	# p1: the first sample of this match time, then many more calls at the same time.
	view._process(0.25)
	var rows := earn.size()
	var beats := view.beat.beats
	for i in CALLS:
		view._process(0.25)
	var grew := earn.size() - rows
	var beat := view.beat.beats - beats
	_check("p1", get_tree().paused and view.is_showing() and not strip.paused and world.time == time0 and rows > 0 and beat >= 1000 and grew == 0, "%d beats, rows %d, grew by %d, match time moved %.3f" % [beat, rows, grew, world.time - time0])
	var t0 := Time.get_ticks_usec()
	for i in 100:
		strip._sample(ts)
	var us := float(Time.get_ticks_usec() - t0) / 100.0
	print("speed5a_check NUMBER A2 rows added by %d calls: %d; one _sample() after them: %.1f us (mean of 100)" % [CALLS, grew, us])
	# p2: a gain, then nothing gained while the time goes on past the window.
	world.time += 1.0
	ts.treasury += 100.0
	strip._sample(ts)
	var with_gain := strip.income
	for i in 62:
		world.time += 1.0
		strip._sample(ts)
	_check("p2", with_gain > 0.0 and strip.income == 0.0, "income %.1f with the gain, %.1f after 62 s with none" % [with_gain, strip.income])
	# p3: a gain at a match time that already has a row.
	rows = earn.size()
	var before := strip.income
	ts.treasury += 100.0
	strip._sample(ts)
	_check("p3", earn.size() == rows + 1 and strip.income > before, "rows %d then %d, income %.1f then %.1f" % [rows, earn.size(), before, strip.income])
	# p4: a refund at a match time that already has a row is never counted as income.
	before = strip.income
	ts.treasury += 50.0
	strip._on_rts_event({"kind": "item_cancelled", "team": view.team, "data": {"refund": 50}})
	strip._sample(ts)
	var mid := strip.income
	world.time += 1.0
	strip._sample(ts)
	_check("p4", is_equal_approx(mid, before) and is_equal_approx(strip.income, before), "income %.1f before the refund, %.1f at it, %.1f a second later" % [before, mid, strip.income])
	world.time = time0
	_end()


# --- A3: finished dock lines and slides go at the next launch -----------------------

## Every f case, then the result.
func _run_f() -> void:
	await _frames(2)
	var prod: Production = world.teams[0].production
	var other: Production = world.teams[1].production
	var sq := _squad(3)
	# f1: five rounds through the real path (the world's own tick launches when the minimum stay is over).
	var rounds := 0
	for r in 5:
		for s: Ship in _ships(sq):
			DockRefit.dock_ship(world, sq, s)
		var waited := 0
		while sq.member_uids.size() < 3 and waited < BUDGET:
			await get_tree().physics_frame
			waited += 1
		if sq.member_uids.size() == 3:
			rounds += 1
	var dead := 0
	var lines := 0
	for e: Dictionary in prod.fx:
		if not _over_and_blank(e):
			continue
		dead += 1
		if str(e["kind"]) == "dock" and (world.effects._seen(Vector2(e["from"])) or world.effects._seen(Vector2(e["to"]))):
			lines += 1
	_check("f1", rounds == 5 and dead == 0, "%d of 5 launches, %d rows left that are over and draw nothing" % [rounds, dead])
	print("speed5a_check NUMBER A3 after %d rounds: %d rows, %d of them over and drawing nothing, %d see-through lines a picture would draw" % [rounds, prod.fx.size(), dead, lines])
	# f2 to f6: one launch in a known tick, with rows put in by hand before it.
	var two := _squad(2)
	prod.fx.clear()
	other.fx.clear()
	var now := world.tick_count
	var living := _ships(two)[1]
	prod.fx.append(_row("warp", now - 3, 0, 0, "k1"))
	prod.fx.append(_row("dock", now - 10, 0, 0, "d1"))
	prod.fx.append(_row("slide", now - 3, living.uid, 0, "k2"))
	prod.fx.append(_row("slide", now - 10, 999999, 0, "d2"))
	prod.fx.append(_row("warp_land", now - 3, living.uid, 0, "k3"))
	other.fx.append(_row("dock", now - 10, 0, 1, "other"))
	DockRefit.dock_ship(world, two, _ships(two)[0])
	(prod.fx[prod.fx.size() - 1] as Dictionary)["item"] = "k4"
	for s: Ship in _ships(sq):
		DockRefit.dock_ship(world, sq, s)
	DockRefit.complete_dock(world, sq)
	sq.engine["docked_at"] = world.tick_count - RtsHulls.DOCK_TURNAROUND_TICKS
	var out := DockRefit.relaunch(world, sq, prod)
	var marks: Array[String] = []
	var slides := 0
	for e: Dictionary in prod.fx:
		var mark := str(e["item"])
		if mark.begins_with("k"):
			marks.append(mark)
		if str(e["kind"]) == "slide" and int(e["t0"]) == world.tick_count and sq.member_uids.has(int(e["uid"])):
			slides += 1
	var launched := out and world.tick_count == now and sq.member_uids.size() == 3
	_check("f2", launched and marks.has("k1"), "launched %s, a warp streak past its time, rows kept %s" % [str(launched), str(marks)])
	_check("f3", launched and marks.has("k4") and slides == 3, "launched %s, another squadron's dock line of this tick kept %s, new slides %d of 3" % [str(launched), str(marks.has("k4")), slides])
	_check("f4", launched and marks.has("k2"), "launched %s, a finished slide of a living ship, rows kept %s" % [str(launched), str(marks)])
	_check("f5", launched and marks == ["k1", "k2", "k3", "k4"], "launched %s, the order of the rows kept is %s" % [str(launched), str(marks)])
	_check("f6", launched and other.fx.size() == 1 and str((other.fx[0] as Dictionary)["item"]) == "other", "launched %s, the other team's list has %d rows" % [str(launched), other.fx.size()])
	_end()


# --- helpers ------------------------------------------------------------------------

## A bought squadron of `count` fighters of team 0, launched now.
func _squad(count: int) -> Squad:
	var it: Dictionary = world.teams[0].production.spawn_now("fighter", count)
	return world.squads.get(int(it["squad"])) as Squad


## The living ships of record `sq`, in member order.
func _ships(sq: Squad) -> Array[Ship]:
	return SquadronThink.live_ships(world, sq)


## A picture row as Production.fx holds them, over at tick `t1`; `mark` is kept in "item" so a case can find it again.
func _row(kind: String, t1: int, uid: int, team: int, mark: String) -> Dictionary:
	return {"kind": kind, "from": Vector2.ZERO, "to": Vector2(100.0, 0.0), "t0": t1 - 90, "t1": t1, "uid": uid, "hull": "fighter", "team": team, "item": mark}


## Is row `e` over (two ticks of grace) and does it draw nothing: a dock line, or a slide whose ship is gone?
func _over_and_blank(e: Dictionary) -> bool:
	if int(e["t1"]) > world.tick_count - 2:
		return false
	if str(e["kind"]) == "dock":
		return true
	if str(e["kind"]) != "slide":
		return false
	var u: Variant = world.by_uid.get(int(e["uid"]))
	return u == null or not is_instance_valid(u) or not (u as Unit).alive or not u is Ship


## Let `n` physics frames pass (they pass in a pause too).
func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Print one PASS or FAIL line for the case `key`.
func _check(key: String, ok: bool, detail: String) -> void:
	checks += 1
	if ok:
		print("speed5a_check: PASS %s" % key)
	else:
		fails += 1
		print("speed5a_check: FAIL %s: %s" % [key, detail])


## The result lines; then the game is let run again and closed.
func _end() -> void:
	print("speed5a_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("speed5a_check: 0 failures")
	get_tree().paused = false
	get_tree().quit()
