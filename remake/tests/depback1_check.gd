extends Node
## WHAT THIS IS: the check that a ship the Deputy launched itself goes back to the person on their first flying control
## (scripts/ai/deputy.gd, the switch "deputy_hand"). A person plays the Admiral's seat, docks, and gives no input; the
## Deputy launches the seat's ship; then the person comes back to the keyboard.
##
## HOW IT WORKS: without --order-log and --replay every case runs in a match of its own that the check builds and steps
## by hand (no computer pilots, except for the mutiny; no jungle). A ship changes place only in a tick taken inside a real
## physics frame (_frames()): the no-key cases, "W in flight", "flight home" and the recording use those. To reach "90
## seconds with no input" at once the stopwatch's last input is moved back, and the trigger that sends the ship out is
## forced (AdmiralField.force_reason). Each case prints
## "depback1_check: REACHED <case>" when its match got as far as the case needs, and "depback1_check: PASS <case>" when
## all of its checks held; a case named "(control)" holds on the game without the rule too.
## With --order-log=<file> the check plays one scripted match (the person flies, docks with W held, goes away, is
## launched by the Deputy and takes the ship back); with --replay=<that file> it runs the same script, presses no key, and
## the recording must play equal and give the ship back on the same tick.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --seed=1 --no-jungle --test=depback1_check
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --seed=7 --no-jungle --no-pilots --order-log=<file> --test=depback1_check
##   (and the same line with --replay=<file> in place of --order-log=<file>)
##
## WHO USES IT: main.gd loads it for --test=depback1_check (it calls setup()).

## The world scene a case builds its match from.
const WORLD_SCENE := "res://scenes/world/world.tscn"
## The key of "thrust forward".
const W_KEY := "thrust_forward"
## Ticks a launched ship flies before a case recalls it from far out.
const FLOWN := 60

## True while a case builds a match with computer pilots.
var _with_pilots := false
## The launched match (set by setup()).
var world: World
## How many checks failed and how many were made.
var _fails := 0
var _checks := 0  # the checks made


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	w.set_physics_process(false)
	if Game.opt("order-log") != null or Game.opt("replay") != null:
		await _record_or_play(w)
	else:
		await _cases()
	print("depback1_check: %d failures (%d checks)" % [_fails, _checks])
	get_tree().quit()


## Every case of the check.
func _cases() -> void:
	Input.action_press(W_KEY)
	var reads := Input.get_action_strength(W_KEY) > 0.0
	Input.action_release(W_KEY)
	_check("setup: a pressed forward key reads back from Input", reads)
	_case_w()
	_case_fire()
	_case_kit()
	_case_energy()
	_case_way_home("off")
	_case_way_home("attack")
	_case_w_and_order()
	_case_order_alone("off")
	_case_order_alone("attack")
	await _case_no_key("", 3600)
	await _case_no_key("destroyer", 10800)
	_case_held_at_dock()
	_case_held_from_before()
	_case_shift_alone()
	_case_aim_kept()
	await _case_w_in_flight()
	await _case_flight_home(false)
	await _case_flight_home(true)
	_case_board_open_launched()
	_case_board_open_taken()
	_case_assist_key()
	_case_again()
	_case_gone("shot down")
	_case_gone("docks")
	_case_mutiny()
	_case_second_absence()


# --- the helpers --------------------------------------------------------------------------------------------------

## Count one check; print a FAIL line when it did not hold.
func _check(what: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	if not ok:
		_fails += 1
		print("FAIL ", what, ("  (" + detail + ")") if detail != "" else "")


## The case got as far as it needs: print the line and return the failure count before its checks.
func _reached(case_name: String, ok: bool) -> bool:
	_check("%s: setup: the case is reached" % case_name, ok)
	if ok:
		print("depback1_check: REACHED %s" % case_name)
	return ok


## Print the PASS line when no check failed since `f0`; release every key and button.
func _done(case_name: String, f0: int, w: World) -> void:
	Input.action_release("boost")
	Input.action_release(W_KEY)
	if w != null:
		w.mouse_fire = false
		w.board_open = false
	if _fails == f0:
		print("depback1_check: PASS %s" % case_name)
	if w != null:
		remove_child(w)
		w.free()
		Game.world = world


## A new match in the seat of a human Admiral, built from the world scene and paused, with no computer pilots (unless
## `_with_pilots` is set). The random numbers start from the same seed every time.
func _new_world() -> World:
	if not _with_pilots:
		Game.options["no-pilots"] = true
	seed(7)
	var w := (load(WORLD_SCENE) as PackedScene).instantiate() as World
	add_child(w)
	w.set_physics_process(false)
	w.setup("admiral")
	Game.options.erase("no-pilots")
	Game.world = world
	return w


## Step `w` by `n` ticks: the world thinks and reads the ships' controls. No physics frame passes, so no ship changes place.
func _step(w: World, n: int) -> void:
	for i in n:
		w._physics_process(1.0 / 60.0)


## Step `w` by `n` ticks, one in each real physics frame, so that the ships fly (move_and_slide moves nothing outside one).
func _frames(w: World, n: int) -> void:
	for i in n:
		await get_tree().physics_frame
		w._physics_process(1.0 / 60.0)


## Move the stopwatch back, so that the person counts as away a few ticks from now.
func _soon_away(w: World) -> void:
	var d: Deputy = w.orders.deputy
	d.absence.last_input = w.tick_count - Absence.away_ticks() + 5


## Put a ship far from its mothership, towards the middle of the map, so that a recall does not dock it at once.
func _far_off(w: World, s: Ship) -> void:
	if not is_instance_valid(s):
		return
	var home := w.mothership(s.team).global_position
	s.global_position = home + home.direction_to(Vector2(MapLayout.W, MapLayout.H) * 0.5) * 2500.0
	s.velocity = Vector2.ZERO


## The seat's state and ship in a few words, for a failed check.
func _seat_words(prof: PilotProfile, s: Ship, brain: PilotAI) -> String:
	var live := is_instance_valid(s) and s.alive
	return "%s, ship %s, recalled %s" % [prof.state, "live" if live else "gone", brain != null and brain.recalled]


## An order of the person's Admiral seat (a drone).
func _order(w: World) -> void:
	w.orders.submit(Order.make(OrderKinds.DRONE, w.human_team, Rules.ADMIRAL_SEAT, true, {"node": ""}))


## A ship a computer (or the Deputy) has the controls of: live, with a driver that is not the person's PlayerController.
func _driven(s: Ship) -> bool:
	return is_instance_valid(s) and s.alive and s.controller != null and not (s.controller is PlayerController)


## A ship the person has the controls of.
func _mine(s: Ship) -> bool:
	return is_instance_valid(s) and s.alive and s.controller is PlayerController


## The result word of the field's trip `i`, or "none".
func _trip_end(f: AdmiralField, i: int) -> String:
	if f == null or f.trips.size() <= i:
		return "none"
	return str((f.trips[i] as Dictionary).get("ended", ""))


## A match whose Deputy has launched the seat's ship: the person is away, the seat was docked, the field's trigger is
## forced. `preset` is a Deputy preset the person chose first ("" = none: the Deputy was off), `hull` the hull the seat
## has picked ("" = the free one), `kits` how many repair kits it carries.
func _launched(preset: String = "", hull: String = "", kits: int = 0) -> Dictionary:
	var w := _new_world()
	var team := w.human_team
	var d: Deputy = w.orders.deputy
	var prof := w.admiral_profile[team] as PilotProfile
	if hull != "":
		prof.hull_id = hull
	if kits > 0:
		var row := {"id": Items.KIT["id"], "count": kits}
		if prof.inventory.is_empty():
			prof.inventory.append(row)
		else:
			prof.inventory[0] = row
	if preset != "" and preset != "off":
		w.orders.submit(Order.make(OrderKinds.DEPUTY, team, Rules.ADMIRAL_SEAT, true, {"preset": preset}))
		_step(w, 6)
	_soon_away(w)
	for i in 60:
		if d.away:
			break
		_step(w, 1)
	var ai := w.admiral_ai[team] as AdmiralAI
	var field: AdmiralField = ai.field if ai != null else null
	if field != null:
		field.force_reason = "forced"
		for i in 900:
			if prof.state == "flying" and not field.trips.is_empty():
				break
			_step(w, 1)
	var s: Ship = prof.ship if prof.state == "flying" else null
	var ok := d.away and field != null and field.trips.size() == 1 and _driven(s)
	return {"w": w, "d": d, "team": team, "prof": prof, "field": field, "ship": s, "ok": ok}


## A match whose person launched the seat's ship, gave no input, and whose Deputy took the ship over in flight.
func _taken() -> Dictionary:
	var w := _new_world()
	var team := w.human_team
	var d: Deputy = w.orders.deputy
	var prof := w.admiral_profile[team] as PilotProfile
	if prof.hull_id == "":
		prof.buy_hull(Ships.FREE_HULL, w.teams[team])
	var s := w.launch(prof)
	_step(w, 60)
	_soon_away(w)
	for i in 60:
		if _driven(s):
			break
		_step(w, 1)
	var ai := w.admiral_ai[team] as AdmiralAI
	return {"w": w, "d": d, "team": team, "prof": prof, "field": ai.field if ai != null else null, "ship": s, "ok": s != null and d.away and _driven(s)}


# --- the cases ----------------------------------------------------------------------------------------------------

## W five seconds after the Deputy's launch gives the ship back on the same tick, in flight and as it was. A computer
## Admiral of the other team launches its own ship in between: that must not take the Deputy's place.
func _case_w() -> void:
	var r := _launched()
	var w: World = r["w"]
	var f0 := _fails
	if not _reached("w", r["ok"]):
		_done("w", f0, w)
		return
	var s: Ship = r["ship"]
	var prof: PilotProfile = r["prof"]
	var field: AdmiralField = r["field"]
	_step(w, 300)
	var other := w.admiral_profile[1 - int(r["team"])] as PilotProfile
	if other != null and other.state == "docked":
		if other.hull_id == "":
			other.hull_id = Ships.FREE_HULL
		var es := w.launch(other)
		_check("w: a launch of the other team's Admiral gives no PlayerController", es == null or not (es.controller is PlayerController))
	_step(w, 10)
	_check("w: before the key the Deputy still flies", _driven(s))
	var rot := s.rotation
	s.velocity = Vector2.from_angle(rot) * 40.0
	var pos := s.global_position
	var vel := s.velocity
	var hull := s.hull_frac()
	var total := s.total_frac()
	Input.action_press(W_KEY)
	_step(w, 1)
	_check("w: the ship is the person's on the tick of the key", _mine(s))
	_check("w: the key's thrust is in the controls of that tick", _mine(s) and s.controls.forward > 0.0)
	_check("w: place goes on without a jump", s.global_position.distance_to(pos + vel / 60.0) < 3.0, "%.1f" % s.global_position.distance_to(pos + vel / 60.0))
	_check("w: speed and heading go on without a jump", absf(s.velocity.length() - vel.length()) < 20.0 and absf(angle_difference(rot, s.rotation)) < 0.1, "speed %.1f then %.1f, turn %.3f" % [vel.length(), s.velocity.length(), angle_difference(rot, s.rotation)])
	_check("w: hull and shields as before", is_equal_approx(s.hull_frac(), hull) and s.total_frac() >= total - 0.001)
	var along := s.velocity.dot(Vector2.from_angle(s.rotation))
	_step(w, 60)
	var along2 := s.velocity.dot(Vector2.from_angle(s.rotation))
	_check("w: one second later it is faster along its heading", _mine(s) and along2 > along + 5.0, "%.1f then %.1f" % [along, along2])
	_check("w: it did not dock", prof.state == "flying" and prof.ship == s)
	_check("w: the trip ended handed_back, one trip", field.trips.size() == 1 and not field.on_trip and _trip_end(field, 0) == "handed_back", "%d trips, %s" % [field.trips.size(), _trip_end(field, 0)])
	_done("w", f0, w)


## The guns: fire held after the launch gives the ship back and shoots.
func _case_fire() -> void:
	var r := _launched()
	var w: World = r["w"]
	var f0 := _fails
	if not _reached("fire", r["ok"]):
		_done("fire", f0, w)
		return
	var s: Ship = r["ship"]
	_step(w, 300)
	var shot := func() -> bool:
		for m: WeaponMount in s.mounts:
			if m.cd > 0.0 or m._bolt_cd > 0.0:
				return true
		return false
	_check("fire: no gun has fired before the button", not shot.call())
	w.mouse_fire = true
	_step(w, 1)
	_check("fire: the ship is the person's on the tick of the button", _mine(s))
	var fired := false
	for i in 60:
		_step(w, 1)
		if shot.call():
			fired = true
			break
	_check("fire: a gun fired", fired and _mine(s))
	_done("fire", f0, w)


## The repair kit.
func _case_kit() -> void:
	var r := _launched("", "", 2)
	var w: World = r["w"]
	var f0 := _fails
	if not _reached("kit", r["ok"]):
		_done("kit", f0, w)
		return
	var s: Ship = r["ship"]
	var prof: PilotProfile = r["prof"]
	_step(w, 300)
	# Something for a kit to mend: hull, and a unit of armour on a ship that lives by its parts.
	s.hull = s.hull_max * 0.8
	if s.armour != null:
		s.armour.a_hp[0] = maxi(int(s.armour.a_hp[0]) - 1, 0)
	var had := prof.kit_count()
	_check("kit: two kits aboard before the key", had == 2, str(had))
	w.speed.tap("use_kit")
	_step(w, 1)
	_check("kit: the ship is the person's on the tick of the key", _mine(s))
	_step(w, 5)
	_check("kit: one kit is used", prof.kit_count() == had - 1, "%d then %d" % [had, prof.kit_count()])
	_done("kit", f0, w)


## An energy key.
func _case_energy() -> void:
	var r := _launched()
	var w: World = r["w"]
	var f0 := _fails
	if not _reached("energy", r["ok"]):
		_done("energy", f0, w)
		return
	var s: Ship = r["ship"]
	_step(w, 300)
	s.energy.mode = Rules.ENERGY_BALANCED
	s.energy_cd = 0.0
	w.speed.tap("energy_weapons")
	_step(w, 1)
	_check("energy: the ship is the person's on the tick of the key", _mine(s))
	_step(w, 2)
	_check("energy: the energy moved to the weapons", s.energy.mode == Rules.ENERGY_WEAPONS, str(s.energy.mode))
	_done("energy", f0, w)


## W on the way home after an order: given back, the trip closed once. With `preset` "off" the order also drops the
## computer Admiral (and its field) that opened the trip.
func _case_way_home(preset: String) -> void:
	var name := "way home, preset %s" % preset
	var r := _launched(preset)
	var w: World = r["w"]
	var f0 := _fails
	if not _reached(name, r["ok"]):
		_done(name, f0, w)
		return
	var s: Ship = r["ship"]
	var prof: PilotProfile = r["prof"]
	var field: AdmiralField = r["field"]
	var brain := w.pilot_ai.get(prof) as PilotAI
	_step(w, FLOWN)
	_far_off(w, s)
	_order(w)
	for i in 10:
		_step(w, 1)
		if brain.recalled:
			break
	_check("%s: the order recalls the ship, which the computer still flies" % name, brain.recalled and _driven(s), _seat_words(prof, s, brain))
	_step(w, 5)
	_check("%s: it is still out when the key comes" % name, prof.state == "flying" and prof.ship == s and _driven(s), _seat_words(prof, s, brain))
	Input.action_press(W_KEY)
	_step(w, 1)
	_check("%s: the ship is the person's on the tick of the key" % name, _mine(s))
	Input.action_release(W_KEY)
	_step(w, 120)
	_check("%s: it stays the person's and flies" % name, _mine(s) and prof.state == "flying")
	_check("%s: the trip ended handed_back, one trip" % name, field.trips.size() == 1 and not field.on_trip and _trip_end(field, 0) == "handed_back", "%d trips, %s" % [field.trips.size(), _trip_end(field, 0)])
	_done(name, f0, w)


## W and an order applied on the same tick: the key wins.
func _case_w_and_order() -> void:
	var r := _launched()
	var w: World = r["w"]
	var f0 := _fails
	if not _reached("w and order", r["ok"]):
		_done("w and order", f0, w)
		return
	var s: Ship = r["ship"]
	_step(w, 300)
	Input.action_press(W_KEY)
	_order(w)
	_step(w, 1)
	_check("w and order: the ship is the person's on the first tick", _mine(s))
	_step(w, 10)
	_check("w and order: and stays theirs while the order runs", _mine(s))
	_done("w and order", f0, w)


## (control) An order alone: the recalled ship flies home and docks, flown by the computer all the way.
func _case_order_alone(preset: String) -> void:
	var name := "order alone, preset %s (control)" % preset
	var r := _launched(preset)
	var w: World = r["w"]
	var f0 := _fails
	if not _reached(name, r["ok"]):
		_done(name, f0, w)
		return
	var s: Ship = r["ship"]
	var prof: PilotProfile = r["prof"]
	var field: AdmiralField = r["field"]
	_step(w, 300)
	_order(w)
	var held := true
	var docked := false
	for i in 3600:
		_step(w, 1)
		if prof.state == "docked":
			docked = true
			break
		if not _driven(s):
			held = false
	_check("%s: the computer flies it on every tick until it is down" % name, held)
	_check("%s: it flies home and docks" % name, docked)
	print("depback1_check: %s: trip 0 ended '%s', on_trip %s" % [name, _trip_end(field, 0), str(field.on_trip)])
	var s2: Ship = w.launch(prof) if docked else null
	_check("%s: the person's next launch has their own controller" % name, s2 != null and s2.controller is PlayerController)
	_done(name, f0, w)


## One run of the no-key case: the places and speeds of the launched ship once a second.
func _flight(switch_off: bool, hull: String, ticks: int) -> Dictionary:
	var saved: Dictionary = Game.variants.duplicate()
	if switch_off:
		Game.variants["deputy_hand"] = "off"
	if hull != "":
		Game.variants["slipstream"] = "on"
	var r := _launched("", hull)
	var w: World = r["w"]
	var s: Ship = r["ship"]
	var rows: Array = []
	var slipped := false
	var kept := true
	var before := int(Game.usage.get("big_arrivals", 0))
	var from := s.global_position if r["ok"] else Vector2.ZERO
	var farthest := 0.0
	if r["ok"]:
		for i in ticks:
			await _frames(w, 1)
			if not _driven(s):
				kept = false
				break
			farthest = maxf(farthest, s.global_position.distance_to(from))
			if s.slip:
				slipped = true
			if i % 60 == 0:
				rows.append([s.global_position, s.velocity, s.rotation, s.hull_frac()])
	var arrivals := int(Game.usage.get("big_arrivals", 0)) - before
	var after_w := false
	if switch_off and r["ok"] and _driven(s):
		Input.action_press(W_KEY)
		_step(w, 2)
		after_w = _driven(s)
		Input.action_release(W_KEY)
	remove_child(w)
	w.free()
	Game.world = world
	Game.variants = saved
	return {"ok": r["ok"], "rows": rows, "slipped": slipped, "kept": kept, "arrivals": arrivals, "w_ignored": after_w, "flew": farthest}


## (control) No key, over real physics frames: the launched ship flies as it does with the switch off, to the last number.
## With `hull` a large ship, which takes the slipstream and whose arrival is counted. With the switch off, W does nothing
## (today's game).
func _case_no_key(hull: String, ticks: int) -> void:
	var name := "no key, %s (control)" % ("free hull" if hull == "" else hull)
	var f0 := _fails
	var on: Dictionary = await _flight(false, hull, ticks)
	var off: Dictionary = await _flight(true, hull, ticks)
	if not _reached(name, on["ok"] and off["ok"]):
		_done(name, f0, null)
		return
	var a: Array = on["rows"]
	var b: Array = off["rows"]
	var first := -1
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]:
			first = i
			break
	_check("%s: the computer keeps the ship" % name, on["kept"] and off["kept"])
	_check("%s: the ship does fly" % name, float(on["flew"]) > 1000.0, "%d from where it was launched" % roundi(float(on["flew"])))
	_check("%s: place, speed, heading and hull every second equal to the run with the switch off" % name, a.size() == b.size() and a.size() > 30 and first < 0, "rows %d and %d, first difference at second %d" % [a.size(), b.size(), first])
	_check("%s: with the switch off a key does not take the ship (today's game)" % name, off["w_ignored"])
	if hull != "":
		print("depback1_check: %s: slipstream %s/%s, arrivals %d/%d" % [name, str(on["slipped"]), str(off["slipped"]), on["arrivals"], off["arrivals"]])
		_check("%s: it was in the slipstream" % name, on["slipped"] and off["slipped"])
		_check("%s: its arrival is counted, as with the switch off" % name, on["arrivals"] >= 1 and on["arrivals"] == off["arrivals"], "%d against %d" % [on["arrivals"], off["arrivals"]])
	_done(name, f0, null)


## (control) Docked with W held and let go while docked: the Deputy's ship is not handed to nobody.
func _case_held_at_dock() -> void:
	var name := "W held at the dock (control)"
	var w := _new_world()
	var team := w.human_team
	var d: Deputy = w.orders.deputy
	var prof := w.admiral_profile[team] as PilotProfile
	var f0 := _fails
	if prof.hull_id == "":
		prof.buy_hull(Ships.FREE_HULL, w.teams[team])
	var s := w.launch(prof)
	_step(w, 5)
	Input.action_press(W_KEY)
	_step(w, 10)
	var docked := s != null and w.try_dock(s, true)
	Input.action_release(W_KEY)
	_step(w, 10)
	var held: Variant = d.absence.get("_last")
	_soon_away(w)
	for i in 60:
		if d.away:
			break
		_step(w, 1)
	var ai := w.admiral_ai[team] as AdmiralAI
	if ai != null:
		ai.field.force_reason = "forced"
		for i in 900:
			if prof.state == "flying" and not ai.field.trips.is_empty():
				break
			_step(w, 1)
	var s2: Ship = prof.ship if prof.state == "flying" else null
	if not _reached(name, docked and held is Array and (held as Array).size() == 4 and float((held as Array)[0]) > 0.0 and ai != null and _driven(s2)):
		_done(name, f0, w)
		return
	var kept := true
	for i in 300:
		_step(w, 1)
		if not _driven(s2):
			kept = false
	_check("%s: with no key the computer keeps flying the launched ship" % name, kept and ai.field.on_trip)
	_done(name, f0, w)


## (control) With the board open W, the fire button and F are not the person's flying controls: nothing is given back
## and the ship does not dock.
func _case_board_open_launched() -> void:
	var name := "board open, launched (control)"
	var r := _launched()
	var w: World = r["w"]
	var f0 := _fails
	if not _reached(name, r["ok"]):
		_done(name, f0, w)
		return
	var s: Ship = r["ship"]
	var prof: PilotProfile = r["prof"]
	_step(w, 60)
	w.board_open = true
	Input.action_press(W_KEY)
	w.mouse_fire = true
	w.speed.tap("dock")
	_step(w, 1)
	w.speed.tap("shield_left")
	_step(w, 30)
	_check("%s: the computer keeps the ship" % name, _driven(s))
	_check("%s: F does not dock it" % name, prof.state == "flying" and prof.ship == s)
	Input.action_release(W_KEY)
	w.mouse_fire = false
	w.board_open = false
	_step(w, 30)
	_check("%s: nothing is left over when the board closes" % name, _driven(s))
	_done(name, f0, w)


## A ship taken over in flight, with the board open: the person's F, arrow key and V do not reach it.
func _case_board_open_taken() -> void:
	var name := "board open, taken over"
	var r := _taken()
	var w: World = r["w"]
	var f0 := _fails
	if not _reached(name, r["ok"]):
		_done(name, f0, w)
		return
	var s: Ship = r["ship"]
	var prof: PilotProfile = r["prof"]
	_step(w, 30)
	w.board_open = true
	s.focus_cd = 0.0
	var assist := s.assist
	var held := s.controls.assist
	w.speed.tap("shield_left")
	w.speed.tap("assist_toggle")
	_step(w, 1)
	_step(w, 5)
	_check("%s: the arrow key does not move the shields" % name, s.shields.focus != Rules.FOCUS_LEFT, str(s.shields.focus))
	_check("%s: V does not switch the ship's flight assist" % name, s.assist == assist and s.controls.assist == held, "%s %s" % [str(s.assist), str(s.controls.assist)])
	w.speed.tap("dock")
	_step(w, 1)
	_step(w, 5)
	_check("%s: F does not dock it" % name, prof.state == "flying" and prof.ship == s)
	_check("%s: the computer keeps the ship" % name, _driven(s))
	_done(name, f0, w)


## V with the board closed is a flying control: it gives back a launched ship and a taken-over one.
func _case_assist_key() -> void:
	for kind: String in ["launched", "taken over"]:
		var name := "V, %s" % kind
		var r := _launched() if kind == "launched" else _taken()
		var w: World = r["w"]
		var f0 := _fails
		if not _reached(name, r["ok"]):
			_done(name, f0, w)
			continue
		var s: Ship = r["ship"]
		_step(w, 60)
		var assist := s.assist
		w.speed.tap("assist_toggle")
		_step(w, 1)
		_check("%s: the ship is the person's on the tick of the key" % name, _mine(s))
		_check("%s: the flight assist is switched" % name, s.assist != assist)
		_step(w, 60)
		_check("%s: and it is not taken over again at once" % name, _mine(s) and s.assist != assist)
		_done(name, f0, w)


## Given back, then away again: a takeover as today, and the next key gives the ship back.
func _case_again() -> void:
	var r := _launched()
	var w: World = r["w"]
	var f0 := _fails
	if not _reached("away again", r["ok"]):
		_done("away again", f0, w)
		return
	var s: Ship = r["ship"]
	var field: AdmiralField = r["field"]
	_step(w, 120)
	Input.action_press(W_KEY)
	_step(w, 1)
	_check("away again: the first key gives the ship back", _mine(s))
	Input.action_release(W_KEY)
	_step(w, 30)
	_soon_away(w)
	for i in 60:
		if _driven(s):
			break
		_step(w, 1)
	# (The Deputy was off when the person left, so its second absence makes a new computer Admiral with a field of its own.)
	var ai := w.admiral_ai[int(r["team"])] as AdmiralAI
	var second: AdmiralField = ai.field if ai != null else null
	_check("away again: the first trip ended handed_back and the Deputy takes the ship over with a second one", _trip_end(field, 0) == "handed_back" and _driven(s) and second != null and second != field and second.on_trip and second.trips.size() == 1)
	_step(w, 60)
	Input.action_press(W_KEY)
	_step(w, 1)
	_check("away again: the next key gives it back on its tick", _mine(s))
	_check("away again: the second trip ended handed_back", _trip_end(second, 0) == "handed_back", _trip_end(second, 0))
	_done("away again", f0, w)


## The launched ship is shot down (control), or comes home and docks by itself: the person's next launch has their own
## controller. (The kill is made between two ticks; the ship's own update of the next tick never runs.) The dock case is
## no control: without the rule a launch on the very tick the seat reads docked gets the computer.
func _case_gone(how: String) -> void:
	var name := "%s during the Deputy's flight%s" % [how, " (control)" if how == "shot down" else ""]
	var r := _launched()
	var w: World = r["w"]
	var f0 := _fails
	if not _reached(name, r["ok"]):
		_done(name, f0, w)
		return
	var s: Ship = r["ship"]
	var prof: PilotProfile = r["prof"]
	var field: AdmiralField = r["field"]
	_step(w, 120)
	field.force_reason = ""
	if how == "shot down":
		w.combat.kill_silently(s)
	else:
		var brain := w.pilot_ai.get(prof) as PilotAI
		brain.recalled = true
		brain.home_reason = "recall"
	var docked := false
	for i in 20000:
		_step(w, 1)
		if prof.state == "docked":
			docked = true
			break
	_check("%s: the seat is docked again" % name, docked, prof.state)
	# (The launch comes on the very tick the seat reads docked, before the field has looked at it. A death takes the hull:
	# the seat picks the free one first.)
	if docked and prof.hull_id == "":
		prof.buy_hull(Ships.FREE_HULL, w.teams[prof.team])
	var s2: Ship = w.launch(prof) if docked else null
	_check("%s: the person's next launch has their own controller" % name, s2 != null and s2.controller is PlayerController, "no ship" if s2 == null else "another driver")
	if s2 != null:
		_step(w, 2)
	_done(name, f0, w)


## The chair passes to a computer Admiral while the Deputy's ship is out: the ship is the person's.
func _case_mutiny() -> void:
	var saved: Dictionary = Game.variants.duplicate()
	Game.variants["mutiny"] = "on"
	_with_pilots = true
	var r := _launched()
	_with_pilots = false
	var w: World = r["w"]
	var f0 := _fails
	var feature: MutinyFeature = w.features.get("mutiny")
	if not _reached("mutiny", r["ok"] and feature != null):
		_done("mutiny", f0, w)
		Game.variants = saved
		return
	var s: Ship = r["ship"]
	var prof: PilotProfile = r["prof"]
	var team: int = r["team"]
	_step(w, 120)
	feature.swap(team)
	_step(w, 2)
	_check("mutiny: the chair passed and the person sits as a pilot", w.teams[team].admiral == "ai" and w.human_role == "pilot" and prof.role != "admiral", "%s, %s, %s" % [w.teams[team].admiral, w.human_role, prof.role])
	_check("mutiny: the ship is the person's", _mine(s))
	_done("mutiny", f0, w)
	Game.variants = saved


## Keys held from before the launch (the camera was panned with them): the Deputy flies on; let go and pressed again, the
## ship is given back.
func _case_held_from_before() -> void:
	var name := "W held from before the launch"
	Input.action_press(W_KEY)
	var r := _launched()
	var w: World = r["w"]
	var f0 := _fails
	if not _reached(name, r["ok"]):
		_done(name, f0, w)
		return
	var s: Ship = r["ship"]
	var prof: PilotProfile = r["prof"]
	var d: Deputy = r["d"]
	var field: AdmiralField = r["field"]
	_step(w, 300)
	var brain := w.pilot_ai.get(prof) as PilotAI
	_check("%s: the computer flies on for 5 s, its trip open, not recalled" % name, _driven(s) and d.away and field.on_trip and brain != null and not brain.recalled, _seat_words(prof, s, brain))
	Input.action_release(W_KEY)
	_step(w, 5)
	_check("%s: letting go gives nothing back" % name, _driven(s) and d.away)
	Input.action_press(W_KEY)
	_step(w, 1)
	_check("%s: pressed again, the ship is theirs on that tick" % name, _mine(s))
	_done(name, f0, w)


## Shift alone (a right click on the minimap with Shift queues an order) is no flying control of a launched ship.
func _case_shift_alone() -> void:
	var name := "Shift alone"
	var r := _launched()
	var w: World = r["w"]
	var f0 := _fails
	if not _reached(name, r["ok"]):
		_done(name, f0, w)
		return
	var s: Ship = r["ship"]
	var prof: PilotProfile = r["prof"]
	var brain := w.pilot_ai.get(prof) as PilotAI
	_step(w, FLOWN)
	_far_off(w, s)
	Input.action_press("boost")
	_step(w, 5)
	_check("%s: it leaves the ship with the computer" % name, _driven(s))
	_order(w)
	_step(w, 10)
	_check("%s: an order with Shift held sends it home, the computer flying" % name, _driven(s) and brain.recalled, _seat_words(prof, s, brain))
	Input.action_press(W_KEY)
	_step(w, 1)
	_check("%s: Shift with W gives it back" % name, _mine(s))
	Input.action_release("boost")
	_done(name, f0, w)


## The pointer rested on a HUD control while the computer flew: on the person's first tick the ship keeps the aim it had
## then, not one held from minutes before.
func _case_aim_kept() -> void:
	var name := "aim at the give-back"
	var r := _launched()
	var w: World = r["w"]
	var f0 := _fails
	if not _reached(name, r["ok"]):
		_done(name, f0, w)
		return
	var s: Ship = r["ship"]
	w.ui_hold = true
	_step(w, 30)
	var want := s.global_position + Vector2(-700.0, 300.0)
	s.controls.aim_point = want
	s.controls.face_point = want
	Input.action_press(W_KEY)
	_step(w, 1)
	_check("%s: the ship is the person's" % name, _mine(s))
	_check("%s: aim and face point are the ones the ship had" % name, s.controls.aim_point.distance_to(want) < 1.0 and s.controls.face_point.distance_to(want) < 1.0, "%s against %s" % [s.controls.aim_point.round(), want.round()])
	w.ui_hold = false
	_done(name, f0, w)


## W five seconds after the launch, over real physics frames: the ship does not jump, goes on and flies under the key.
func _case_w_in_flight() -> void:
	var name := "W in flight, real frames"
	var r := _launched()
	var w: World = r["w"]
	var f0 := _fails
	if not _reached(name, r["ok"]):
		_done(name, f0, w)
		return
	var s: Ship = r["ship"]
	await _frames(w, 300)
	var at := s.global_position
	var v0 := s.velocity.length()
	_check("%s: it is flying when the key comes" % name, _driven(s) and v0 > 10.0, "%d" % roundi(v0))
	Input.action_press(W_KEY)
	await _frames(w, 1)
	var jump := s.global_position.distance_to(at)
	_check("%s: the ship is the person's on the tick of the key" % name, _mine(s))
	_check("%s: no jump in place" % name, jump <= v0 / 60.0 * 2.0 + 5.0, "%.1f at %d a second" % [jump, roundi(v0)])
	await _frames(w, 60)
	var v1 := s.velocity.length()
	print("depback1_check: %s: speed %d at the key, %d a second later" % [name, roundi(v0), roundi(v1)])
	_check("%s: a second later it is faster" % name, _mine(s) and v1 > v0, "%d then %d" % [roundi(v0), roundi(v1)])
	_done(name, f0, w)


## The flight home, over real physics frames: after an order the computer flies the launched ship all the way and docks
## it; on a second match W half way gives it back and it flies on.
func _case_flight_home(key: bool) -> void:
	var name := "flight home, %s" % ("W half way" if key else "to the dock (control)")
	var r := _launched()
	var w: World = r["w"]
	var f0 := _fails
	if not _reached(name, r["ok"]):
		_done(name, f0, w)
		return
	var s: Ship = r["ship"]
	var prof: PilotProfile = r["prof"]
	await _frames(w, 1200)
	var home := w.mothership(s.team).global_position
	var out := s.global_position.distance_to(home)
	_check("%s: it has flown away from the mothership" % name, _driven(s) and out > 1000.0, "%d" % roundi(out))
	_order(w)
	await _frames(w, 30)
	var brain := w.pilot_ai.get(prof) as PilotAI
	_check("%s: the order recalls it" % name, brain != null and brain.recalled and _driven(s), _seat_words(prof, s, brain))
	var down := -1
	var kept := true
	for i in 7200:
		await _frames(w, 1)
		if prof.state == "docked":
			down = i
			break
		if not _driven(s):
			kept = false
			break
		if key and s.global_position.distance_to(home) < out * 0.5:
			break
	_check("%s: the computer flies it all the way" % name, kept)
	if not key:
		print("depback1_check: %s: %d from the mothership at the order, docked after %d more ticks" % [name, roundi(out), down])
		_check("%s: it flies home and docks" % name, down >= 0, prof.state)
	else:
		var half := s.global_position.distance_to(home) if is_instance_valid(s) else 0.0
		_check("%s: it is still out, half way home" % name, down < 0 and _driven(s) and half < out * 0.5, "%d of %d" % [roundi(half), roundi(out)])
		Input.action_press(W_KEY)
		await _frames(w, 1)
		_check("%s: the ship is the person's on the tick of the key" % name, _mine(s))
		var from := s.global_position if is_instance_valid(s) else Vector2.ZERO
		await _frames(w, 180)
		var moved := s.global_position.distance_to(from) if is_instance_valid(s) else 0.0
		_check("%s: it flies on under the key" % name, _mine(s) and prof.state == "flying" and moved > 100.0, "%d" % roundi(moved))
	_done(name, f0, w)


## A second absence on the way home: the ship docks as today, the Deputy may launch again, and that ship is the person's
## on their first key.
func _case_second_absence() -> void:
	var name := "second absence"
	var r := _launched()
	var w: World = r["w"]
	var f0 := _fails
	if not _reached(name, r["ok"]):
		_done(name, f0, w)
		return
	var s: Ship = r["ship"]
	var prof: PilotProfile = r["prof"]
	var d: Deputy = r["d"]
	_step(w, FLOWN)
	_far_off(w, s)
	_order(w)
	_step(w, 10)
	var far := s.global_position
	_soon_away(w)
	var held := true
	for i in 120:
		s.global_position = far
		_step(w, 1)
		if not _driven(s):
			held = false
	_check("%s: away again on the way home, the computer still flies it" % name, d.away and held and prof.state == "flying", "away %s, %s" % [d.away, _seat_words(prof, s, w.pilot_ai.get(prof) as PilotAI)])
	var docked := false
	var ai := w.admiral_ai[int(r["team"])] as AdmiralAI
	if ai != null:
		ai.field.force_reason = ""
	# Home it comes: it is put beside the hull, since no ship changes place under _step.
	var ms := w.mothership(s.team)
	s.global_position = ms.global_position + Vector2.from_angle(ms.rotation) * (ms.half_len + 100.0)
	s.velocity = Vector2.ZERO
	for i in 3600:
		_step(w, 1)
		if prof.state == "docked":
			docked = true
			break
	_check("%s: it docks" % name, docked, prof.state)
	ai = w.admiral_ai[int(r["team"])] as AdmiralAI
	if ai != null:
		ai.field.force_reason = "forced"
	var again := false
	for i in 7200:
		_step(w, 1)
		if prof.state == "flying" and _driven(prof.ship):
			again = true
			break
	_check("%s: the Deputy launches again" % name, again)
	if again:
		var s2: Ship = prof.ship
		_step(w, 60)
		Input.action_press(W_KEY)
		_step(w, 1)
		_check("%s: that ship is the person's on their first key" % name, _mine(s2))
	_done(name, f0, w)


# --- the recording ------------------------------------------------------------------------------------------------

## One scripted match on the launched world, over real physics frames: the person flies, docks with W held, goes away,
## the Deputy launches the seat's ship, and the person presses W. With --order-log the keys are pressed; with --replay
## none is, the recording flies the person's ship, and the ship must come back on the tick of the recording's first
## forward line (a recording made without the rule is played with it off and gives no ship back).
func _record_or_play(w: World) -> void:
	var playing := Game.opt("replay") != null
	var on := Game.variant("deputy_hand") != "off"
	var team := w.human_team
	var d: Deputy = w.orders.deputy
	var prof := w.admiral_profile[team] as PilotProfile
	print("depback1_check: %s, deputy_hand '%s'" % ["playback" if playing else "recording", Game.variant("deputy_hand")])
	await _frames(w, 2)
	if prof.state != "flying":
		if prof.hull_id == "":
			prof.buy_hull(Ships.FREE_HULL, w.teams[team])
		w.launch(prof)
	await _frames(w, 60)
	if not playing:
		Input.action_press(W_KEY)
	await _frames(w, 60)
	var docked: bool = prof.state == "flying" and w.try_dock(prof.ship, true)
	Input.action_release(W_KEY)
	await _frames(w, 10)
	_check("recording: the person flew and docked with the key held", docked)
	_soon_away(w)
	for i in 60:
		if d.away:
			break
		await _frames(w, 1)
	var ai := w.admiral_ai[team] as AdmiralAI
	if ai != null:
		ai.field.force_reason = "forced"
		for i in 900:
			if prof.state == "flying" and not ai.field.trips.is_empty():
				break
			await _frames(w, 1)
	var s: Ship = prof.ship if prof.state == "flying" else null
	_check("recording: the Deputy launched the seat's ship", _driven(s))
	if not _driven(s):
		return
	var launch_tick := w.tick_count
	var kept := true
	for i in 300:
		await _frames(w, 1)
		if not _driven(s):
			kept = false
	_check("recording: the computer keeps the ship until the key", kept)
	var press_tick := w.tick_count + 1
	if not playing:
		Input.action_press(W_KEY)
	var back_at := -1
	for i in 120:
		await _frames(w, 1)
		if back_at < 0 and _mine(s):
			back_at = w.tick_count
	Input.action_release(W_KEY)
	await _frames(w, 600)
	# (A playback quits at the recording's last fingerprint, every 300 ticks: the recording goes on past this point.)
	if not playing:
		await _frames(w, 600)
	print("depback1_check: handback tick=%d (launch %d)" % [back_at, launch_tick])
	if playing:
		var rep: ReplayPlayer = w.orders.replay
		var want := -1
		if rep != null:
			# (The file's own lines: controls_at() only walks forward, and the match has passed the key by now.)
			for row: Array in rep.data["controls"]:
				if int(row[0]) <= launch_tick or int(row[1]) != prof.slot:
					continue
				var vec := HumanLines.parse_controls(str(row[2]))
				if not vec.is_empty() and float(vec["forward"]) > 0.0:
					want = int(row[0])
					break
		if on:
			_check("playback: the recording holds the person's key after the launch", want > 0)
			_check("playback: the ship comes back on the tick of the recording's key", back_at == want, "%d against %d" % [back_at, want])
		else:
			_check("playback: a recording made without the rule is played with it off, and no ship is given back", back_at < 0, str(back_at))
		_check("playback: the header agreed", rep != null and rep.header_ok)
		_check("playback: the recording plays equal", rep != null and rep.compared > 0 and rep.mismatches == 0, "%d compared, %d differ" % [rep.compared if rep != null else 0, rep.mismatches if rep != null else -1])
	else:
		_check("recording: the key gives the ship back on its tick", back_at == press_tick, "%d against %d" % [back_at, press_tick])
