extends Node
## WHAT THIS IS: the check of the small repairs of GAMEFIX3. w1 to w6: a wing's Attack order on a target the team no longer
## sees lapses after 3 seconds of match time, however many wingmen fly. d1 and d2: a press of Vent is input to the deputy's
## stopwatch (Absence), controls at rest are not. b1 and b2: the banner's small line is red for the systems failure, which
## has no title, and has its own colour otherwise. h1 to h3: a shield zone with under one percent is drawn. u1: ui_tour reads
## a scoreboard row tagged "(you, deputy)" as the human's.
## HOW IT WORKS: the match is frozen. A case builds its own scene, gives the order through the order queue while the target
## is in sight, and then runs the wing's brains tick by tick by hand; a target is hidden or shown by its "seen by" switch
## (nothing else refreshes it in a frozen world). It prints a PASS or FAIL line a case, REACHED lines with the ticks, and
## "gamefix3_check: N checks, K failures".
## WHO USES IT: main.gd with --test=gamefix3_check --auto --role=pilot --force-hud --no-pilots --no-jungle --no-admiral-ai.

## One tick in seconds.
const DT := 1.0 / 60.0
## The match second a case starts at.
const T0 := 500.0
## The cases that must run.
const EXPECTED_CHECKS := 14

## The running match (set by setup()).
var world: World
## Cases counted so far.
var checks := 0
## Cases failed so far.
var failures := 0
## The pilot profiles a case made.
var _pilots: Array = []


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	world.minion_director.next_wave = INF
	for t in 2:
		world.teams[t].income_mult = 0.0
	world.set_physics_process(false)
	_run.call_deferred()


## Count one case: print "PASS name" when `what` is "", else "FAIL name: what".
func _case(case_name: String, what: String) -> void:
	checks += 1
	if what == "":
		print("gamefix3_check: PASS %s" % case_name)
	else:
		failures += 1
		print("gamefix3_check: FAIL %s: %s" % [case_name, what])


## Run the cases, print the verdict and quit.
func _run() -> void:
	for _i in 30:
		await get_tree().process_frame
	_case("w1_three_wingmen_keep_the_order_three_seconds", _w1())
	_case("w2_hidden_time_counts_under_hold_fire", _w2())
	_case("w3_a_sighting_starts_the_count_anew", _w3())
	_case("w4_one_wingman_lapses_after_three_seconds", _w4())
	_case("w5_a_shot_down_lead_wingman_changes_nothing", _w5())
	_case("w6_a_new_order_starts_the_count_anew", _w6())
	_case("d1_a_vent_is_input", _d1())
	_case("d2_controls_at_rest_are_not", _d2())
	_case("b1_the_systems_failure_line_is_red", _b1())
	_case("b2_the_line_has_its_own_colour_again", _b2())
	_case("h1_empty_and_nearly_empty_differ", _h1())
	_case("h2_any_shield_is_drawn", _h2())
	_case("h3_a_returning_shield_is_drawn_again", await _h3())
	_case("u1_the_deputy_row_is_you", _u1())
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("gamefix3_check: FAIL count: %d cases ran, want %d" % [checks, EXPECTED_CHECKS])
	print("gamefix3_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("gamefix3_check: 0 failures")
	get_tree().quit()


# --- the wing's scene ----------------------------------------------------------------

## Take every ship out quietly and forget the pilots a case made, their crews, the records and the orders.
func _reset() -> void:
	for s: Ship in world.ships.duplicate():
		world.combat.kill_silently(s)
	for p: PilotProfile in world.profiles.duplicate():
		if p.is_crew or _pilots.has(p):
			world.profiles.erase(p)
	_pilots.clear()
	world.squads.clear()
	world.orders.queue.clear()
	world.time = T0
	world.registry.rebuild_hashes()


## The point `d` from team `team`'s mothership toward the other one.
func _at(team: int, d: float) -> Vector2:
	var home := world.mothership(team).global_position
	return home + (world.mothership(1 - team).global_position - home).normalized() * d


## Stand ship `s` still at `at`.
func _put(s: Ship, at: Vector2) -> void:
	s.global_position = at
	s.velocity = Vector2.ZERO
	world.registry.rebuild_hashes()


## A new pilot of `team` in seat `seat`, not yet launched.
func _profile(team: int, seat: int) -> PilotProfile:
	var p := PilotProfile.new("Check %d" % seat, team, seat, false)
	p.role = "mid"
	p.hull_id = "fighter"
	world.profiles.append(p)
	_pilots.append(p)
	return p


## An enemy Fighter with no brain, `d` from home.
func _enemy(team: int, d: float, seat: int) -> Ship:
	var s := world.launch(_profile(1 - team, seat))
	s.controller = null
	_put(s, _at(team, d))
	return s


## A leader with no brain and `n` Fighter wingmen behind them, and an enemy in sight ahead; then the Attack order on the
## enemy, given through the queue. {"lead", "leader", "ships", "brains", "foe", "team", "wing", "bit"}.
func _scene(n: int) -> Dictionary:
	_reset()
	var team := 0
	var pilot := _profile(team, 3)
	var hulls := PackedStringArray()
	for i in n:
		hulls.append("fighter")
	var recs := Squads.make_wing(world, pilot, hulls)
	var leader := world.launch(pilot)
	leader.controller = null
	_put(leader, _at(team, 3000.0))
	leader.visible_mask = 0xFF
	var ships: Array = []
	var brains: Array = []
	for i in n:
		var crew := Squads.crew_of(world, recs[i])
		var s: Ship = crew.ship
		_put(s, _at(team, 2850.0 - 60.0 * i))
		var b := WingmanAI.new(world, crew)
		b.start(s)
		s.controller = b
		ships.append(s)
		brains.append(b)
	var foe := _enemy(team, 3500.0, 8)
	var sc := {"lead": recs[0], "leader": leader, "ships": ships, "brains": brains, "foe": foe, "team": team, "wing": recs[0].wing_id, "bit": 1 << team}
	_show(sc, foe, true)
	_steps(sc, 20)
	sc["refusal"] = _attack(sc, foe)
	_steps(sc, 30)
	return sc


## Show or hide `u` for the wing's team.
func _show(sc: Dictionary, u: Ship, seen: bool) -> void:
	if seen:
		u.visible_mask |= int(sc["bit"])
	else:
		u.visible_mask &= ~int(sc["bit"])


## The Attack order on `foe`, through the queue as the pilot gives it: "" or the refusal.
func _attack(sc: Dictionary, foe: Ship) -> String:
	return world.orders.submit(Order.make(OrderKinds.ATTACK, int(sc["team"]), 3, true, {}, [int(sc["wing"])], "unit", foe.uid))


## `n` ticks: the clock, the orders that are due, and each living wingman's brain as its ship would call it.
func _steps(sc: Dictionary, n: int) -> void:
	for _i in n:
		world.tick_count += 1
		world.time += DT
		world.registry.rebuild_hashes()
		world.orders.run_due()
		for k in (sc["ships"] as Array).size():
			var s: Variant = sc["ships"][k]
			if is_instance_valid(s) and (s as Ship).alive:
				(sc["brains"][k] as WingmanAI).update(s, DT)


## Run on to tick `tick`.
func _until(sc: Dictionary, tick: int) -> void:
	_steps(sc, maxi(0, tick - world.tick_count))


## Does the wing's order still stand as an Attack on `foe`?
func _stands(sc: Dictionary, foe: Ship) -> bool:
	var o: Dictionary = (sc["lead"] as Squad).order
	return str(o.get("kind", "")) == OrderKinds.ATTACK and int(o.get("target", 0)) == foe.uid


## Hide `foe` and run to the first think that finds it hidden: that tick (T0), or -1 when no think found it in 40 ticks.
func _hide(sc: Dictionary, foe: Ship) -> int:
	_show(sc, foe, false)
	for _i in 40:
		_steps(sc, 1)
		if int((sc["lead"] as Squad).engine.get("attack_hidden", 0)) != 0:
			return world.tick_count
	return -1


## "" when the scene stands as ordered, else why not.
func _ready_text(sc: Dictionary) -> String:
	if str(sc["refusal"]) != "":
		return "the order was refused: %s" % sc["refusal"]
	if not _stands(sc, sc["foe"]):
		return "the order does not stand while the target is in sight: %s" % (sc["lead"] as Squad).order
	return ""


## Step tick by tick to T0+`limit` and say at which T0+n the order went (-1: it still stands).
func _gone_at(sc: Dictionary, foe: Ship, from: int, limit: int) -> int:
	while world.tick_count < from + limit:
		_steps(sc, 1)
		if not _stands(sc, foe):
			return world.tick_count - from
	return -1


# --- d1 and d2 ---------------------------------------------------------------------

## The stopwatch read once with controls `c`, 500 ticks after its last input: how far last_input moved on.
func _moved(c: ShipControls) -> int:
	world.view_open = false
	var away := Absence.new(world, 0)
	away.last_input = world.tick_count - 500
	var before := away.last_input
	away.note_controls(c)
	return away.last_input - before


func _d1() -> String:
	var c := ShipControls.new()
	c.vent = true
	var moved := _moved(c)
	print("gamefix3_check: REACHED d1 a press of Vent moved last_input on by %d ticks" % moved)
	return "" if moved == 500 else "a press of Vent left last_input %d ticks old, want this tick" % (500 - moved)


func _d2() -> String:
	var moved := _moved(ShipControls.new())
	print("gamefix3_check: REACHED d2 controls at rest moved last_input on by %d ticks" % moved)
	return "" if moved == 0 else "controls at rest counted as input"


# --- b1 and b2 ---------------------------------------------------------------------

## The human flying, our mothership's systems failing: {"banner", "sub"} or {"why"}.
func _warning() -> Dictionary:
	_reset()
	var hud := get_tree().root.find_child("Hud", true, false) as Hud
	var h := world.human
	if hud == null or hud.banner == null or h == null:
		return {"why": "no HUD or no human pilot"}
	# (The reset took the human's ship out, so they are put back in the hangar first.)
	h.state = "docked"
	h.respawn_t = 0.0
	world.mothership(h.team).failure_t = 0.0
	if h.hull_id == "":
		h.hull_id = "fighter"
	var ship := world.launch(h)
	if ship == null or h.state != "flying":
		return {"why": "the human's ship did not launch (state %s)" % h.state}
	ship.controller = null
	_put(ship, _at(h.team, 1500.0))
	world.mothership(h.team).failure_t = 20.0
	hud.banner.refresh()
	return {"banner": hud.banner, "sub": hud.banner.get_node("Sub") as Label}


func _b1() -> String:
	var w := _warning()
	if w.has("why"):
		return str(w["why"])
	var sub: Label = w["sub"]
	var col := sub.get_theme_color("font_color")
	print("gamefix3_check: REACHED b1 the line reads \"%s\" in %s" % [sub.text, col])
	world.mothership(world.human.team).failure_t = 0.0
	if not sub.text.begins_with("Our mothership's systems are failing"):
		return "the warning is not on the banner"
	return "" if col == Palette.DANGER else "the line's colour is %s, want %s" % [col, Palette.DANGER]


func _b2() -> String:
	var w := _warning()
	if w.has("why"):
		return str(w["why"])
	var sub: Label = w["sub"]
	var banner: HudBanner = w["banner"]
	# Its own colour is what the label has with no override.
	sub.remove_theme_color_override("font_color")
	var own := sub.get_theme_color("font_color")
	banner.refresh()
	var h := world.human
	h.state = "dead"
	h.respawn_t = 5.0
	banner.refresh()
	var col := sub.get_theme_color("font_color")
	print("gamefix3_check: REACHED b2 own colour %s, after the warning, waiting to respawn: \"%s\" in %s" % [own, sub.text, col])
	world.mothership(h.team).failure_t = 0.0
	return "" if col == own else "the line kept %s, want its own %s" % [col, own]


# --- h1 to h3 ----------------------------------------------------------------------

## A Fighter of the human's team that is not the human's own, with four shield zones and no hit glow.
func _shielded() -> Ship:
	_reset()
	var s := world.launch(_profile(0, 7))
	s.controller = null
	_put(s, _at(0, 1500.0))
	s.visible_mask = 0xFF
	s.shields.since_hit = 999.0
	return s


func _h1() -> String:
	var sh := _shielded().shields
	var caps := PackedFloat32Array()
	for zone in 4:
		caps.append(sh.cap(zone))
	if caps[0] <= 0.0:
		return "the Fighter has no front zone"
	var same := PackedStringArray()
	for z: float in [1.0, 0.25]:
		sh.values[0] = 0.0
		var empty := ShieldArcs.key(sh, caps, z)
		sh.values[0] = caps[0] * 0.005
		var low := ShieldArcs.key(sh, caps, z)
		print("gamefix3_check: REACHED h1 zoom %.2f key empty %d, at 0.5 percent %d" % [z, empty, low])
		if empty == low:
			same.append(str(z))
	return "" if same.is_empty() else "the key is the same at zoom %s" % ", ".join(same)


func _h2() -> String:
	# Asked by name: a game without the helper reads FAIL here, not a script error.
	var arcs: Script = load("res://scripts/entities/shield_arcs.gd")
	if not arcs.get_script_method_list().any(func(m: Dictionary) -> bool: return str(m["name"]) == "arc_shown"):
		return "ShieldArcs has no arc_shown"
	var low := bool(arcs.call("arc_shown", 0.005))
	var none := bool(arcs.call("arc_shown", 0.0))
	print("gamefix3_check: REACHED h2 arc_shown(0.005) %s, arc_shown(0.0) %s" % [low, none])
	return "" if low and not none else "arc_shown(0.005) %s and arc_shown(0.0) %s, want true and false" % [low, none]


func _h3() -> String:
	var s := _shielded()
	var vis := s.get_node_or_null("Visual") as ShipVisual
	if vis == null or s.shields.cap(0) <= 0.0:
		return "no picture or no front zone"
	# The picture is asked for here, not by its own frame. It notes the camera's zoom as it draws, so the camera is held at
	# the same zoom the picture is asked for.
	vis.set_process(false)
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return "no camera"
	cam.set_process(false)
	cam.set_physics_process(false)
	var bad := PackedStringArray()
	for z: float in [1.0, 0.25]:
		cam.zoom = Vector2(z, z)
		for zone in 4:
			s.shields.values[zone] = 0.0
		vis._update_shield(z)
		for _i in 10:
			await get_tree().process_frame
		# The control: the same picture asked for again is not drawn again. (Without it a late drawing of the first one
		# counted as the new one, and a game without the repair passed at the close zoom.)
		var settled := vis.small_arc_draws
		vis._update_shield(z)
		for _i in 3:
			await get_tree().process_frame
		var before := vis.small_arc_draws
		if before != settled:
			bad.append("%s (drawn again with nothing changed)" % str(z))
		s.shields.values[0] = s.shields.cap(0) * 0.005
		vis._update_shield(z)
		for _i in 3:
			await get_tree().process_frame
		var drawn := vis.small_arc_draws - before
		print("gamefix3_check: REACHED h3 zoom %.2f: %d drawings before, %d more as the zone went to 0.5 percent" % [z, before, drawn])
		if before < 1 or drawn < 1:
			bad.append(str(z))
	return "" if bad.is_empty() else "the picture was not drawn again at zoom %s" % ", ".join(bad)


# --- u1 ----------------------------------------------------------------------------

func _u1() -> String:
	# Asked by name: a tour without the helper reads FAIL here, not a script error.
	var tour: Script = load("res://tests/ui_tour.gd")
	if not tour.get_script_method_list().any(func(m: Dictionary) -> bool: return str(m["name"]) == "who_of"):
		return "ui_tour has no who_of: it knows \" (you)\" only"
	var got := [tour.call("who_of", "X (you, deputy)"), tour.call("who_of", "X (you)"), tour.call("who_of", "X")]
	print("gamefix3_check: REACHED u1 the three name cells read %s" % str(got))
	return "" if got == [["X", true], ["X", true], ["X", false]] else "the cells read %s" % str(got)


# --- w1 to w6 ----------------------------------------------------------------------

func _w1() -> String:
	var sc := _scene(3)
	var why := _ready_text(sc)
	if why != "":
		return why
	var t0 := _hide(sc, sc["foe"])
	if t0 < 0:
		return "no think found the target hidden"
	var gone := _gone_at(sc, sc["foe"], t0, 195)
	print("gamefix3_check: REACHED w1 three wingmen, T0 = tick %d, the order went at T0+%d" % [t0, gone])
	if gone < 0:
		return "the order still stands at T0+195"
	return "" if gone > 179 else "the order was gone at T0+%d, want it to stand at T0+179" % gone


func _w2() -> String:
	var sc := _scene(1)
	var why := _ready_text(sc)
	if why != "":
		return why
	var t0 := _hide(sc, sc["foe"])
	if t0 < 0:
		return "no think found the target hidden"
	_until(sc, t0 + 14)
	(sc["lead"] as Squad).fire_stance = 2
	_until(sc, t0 + 120)
	if not _stands(sc, sc["foe"]):
		return "the order was gone before fire at will"
	(sc["lead"] as Squad).fire_stance = 0
	var gone := _gone_at(sc, sc["foe"], t0, 195)
	print("gamefix3_check: REACHED w2 hold fire from T0+15 to T0+120, the order went at T0+%d" % gone)
	return "" if gone >= 0 else "the order still stands at T0+195"


func _w3() -> String:
	var sc := _scene(1)
	var why := _ready_text(sc)
	if why != "":
		return why
	var t0 := _hide(sc, sc["foe"])
	if t0 < 0:
		return "no think found the target hidden"
	_until(sc, t0 + 100)
	_show(sc, sc["foe"], true)
	_steps(sc, 20)
	var t1 := _hide(sc, sc["foe"])
	if t1 < 0:
		return "no think found the target hidden again (order: %s)" % (sc["lead"] as Squad).order
	_until(sc, t1 + 150)
	print("gamefix3_check: REACHED w3 seen again at T0+100, T1 = T0+%d, at T1+150 the order stands: %s" % [t1 - t0, _stands(sc, sc["foe"])])
	return "" if _stands(sc, sc["foe"]) else "the order was gone before T1+150"


func _w4() -> String:
	var sc := _scene(1)
	var why := _ready_text(sc)
	if why != "":
		return why
	var t0 := _hide(sc, sc["foe"])
	if t0 < 0:
		return "no think found the target hidden"
	var gone := _gone_at(sc, sc["foe"], t0, 210)
	print("gamefix3_check: REACHED w4 one wingman, the order went at T0+%d" % gone)
	return "" if gone > 150 else "the order went at T0+%d, want between T0+150 and T0+210" % gone


func _w5() -> String:
	var sc := _scene(2)
	var why := _ready_text(sc)
	if why != "":
		return why
	world.combat.kill_silently(sc["ships"][0])
	_steps(sc, 20)
	if not _stands(sc, sc["foe"]):
		return "the order was gone before the target hid"
	var t0 := _hide(sc, sc["foe"])
	if t0 < 0:
		return "no think found the target hidden"
	var gone := _gone_at(sc, sc["foe"], t0, 210)
	print("gamefix3_check: REACHED w5 lead wingman destroyed, the order went at T0+%d" % gone)
	return "" if gone > 150 else "the order went at T0+%d, want between T0+150 and T0+210" % gone


func _w6() -> String:
	var sc := _scene(1)
	var why := _ready_text(sc)
	if why != "":
		return why
	var second := _enemy(int(sc["team"]), 3600.0, 9)
	_show(sc, second, true)
	var t0 := _hide(sc, sc["foe"])
	if t0 < 0:
		return "no think found the first target hidden"
	_until(sc, t0 + 100)
	var refusal := _attack(sc, second)
	_steps(sc, 25)
	if refusal != "" or not _stands(sc, second):
		return "the second order does not stand (%s)" % refusal
	var t2 := _hide(sc, second)
	if t2 < 0:
		return "no think found the second target hidden"
	_until(sc, t2 + 150)
	print("gamefix3_check: REACHED w6 second order at T0+100, T2 = T0+%d, at T2+150 it stands: %s" % [t2 - t0, _stands(sc, second)])
	return "" if _stands(sc, second) else "the second order was gone before T2+150"
