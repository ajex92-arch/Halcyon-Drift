extends Node
## WHAT THIS IS: the check of field repair (the damage model's third build, first half): with the rule
## variant damage_model "on" repair drones mend breaches first, then engines and guns to half, then
## armour, then the rest; a part under repair works a little slower; a ship's own repairs stop below 40
## percent crew. With it "off" nothing changes. It prints one line per case ("PASS name" or "FAIL name:
## what") and then "field_repair_check: N checks, K failures" (and, only when K is 0,
## "field_repair_check: 0 failures"). N is 30: another number is a failure of the check itself.
##
## HOW IT WORKS: it builds the normal match, freezes it and launches real ships. Drones, hits, breaches
## and ticks are driven by hand (RepairDrone._heal and _pick_target, the repair object's tick() and
## mend(), Ship._timers and _weapons). Each case is a row of the table in _run() and returns "" when it
## passes. It names no new class by type, reads the new field with get() and loads the data file only
## through ResourceLoader, so on a build without them it prints FAIL lines and still ends.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=field_repair_check
##
## WHO USES IT: main.gd loads it for --test=field_repair_check. It only hurts ships of a frozen match
## that is thrown away.

## Where the numbers of field repair live.
const DATA_PATH := "res://scripts/data/repair_data.gd"
## The supply drone's scene.
const SUPPLY_SCENE := preload("res://scenes/entities/supply_drone.tscn")
## The twelve pilot hulls.
const HULLS := ["scout", "fighter", "lance", "bomber", "bomber_light", "bomber_heavy", "logistics", "support",
	"flak", "ion", "destroyer", "battlecruiser"]
## The attacker of one's own size, by size class: a weapon id and how many of them fire.
const ATTACK := [["scout_gun", 1], ["light_turret", 1], ["flak_battery", 1], ["heavy_cannon", 2]]
## One tick in seconds.
const DT := 1.0 / 60.0

## The running match (set by setup()).
var world: World
## The ship's home spot (set by setup()).
var _home := Vector2.ZERO
## The numbers of RepairData, empty when the file is missing.
var _data: Dictionary = {}
## The ships of the case that runs now (put away after it).
var _ships: Array = []
## The drones of the case that runs now.
var _drones: Array = []


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the
## next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_home = Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
	_run.call_deferred()


## Run the thirty cases, print the verdict and quit. A row is: name, the case, the hull it starts with
## (damage_model on; "" for a case that launches its own), the data names it needs.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	var had := Game.variants.has("damage_model")
	var was = Game.variants.get("damage_model", null)
	if ResourceLoader.exists(DATA_PATH):
		var script: Script = load(DATA_PATH)
		_data = script.get_script_constant_map()
	var cases := [
		["off_no_object", _off_no_object, "", []], ["off_kit_full_hull", _off_kit_full_hull, "", []],
		["off_drone_hull_only", _off_drone_hull_only, "", []], ["on_needs", _on_needs, "destroyer", []],
		["pick_broken_full_hull", _pick_broken_full_hull, "destroyer", []], ["pick_leak_full_hull", _pick_leak_full_hull, "destroyer", []],
		["breach_first", _breach_first, "destroyer", []], ["seal_and_patch", _seal_and_patch, "destroyer", ["PATCH_PCT", "PATCH_MIN_POINTS"]],
		["engines_before_guns", _engines_before_guns, "destroyer", []], ["half_then_next", _half_then_next, "destroyer", ["PART_S"]],
		["guns_armour_rest", _guns_armour_rest, "destroyer", []], ["offline_works_at_half", _offline_works_at_half, "destroyer", ["PART_S"]],
		["hull_alongside", _hull_alongside, "destroyer", ["HULL_PCT"]], ["aim_battlecruiser", _aim_battlecruiser, "battlecruiser", []],
		["rates_under_attack", _rates_under_attack, "", ["PART_S", "ARMOUR_S", "HULL_PCT", "KIT_RATE_PCT"]],
		["slow_engine_while_repaired", _slow_engine_while_repaired, "battlecruiser", []], ["slow_gun", _slow_gun, "destroyer", []],
		["undamaged_not_slowed", _undamaged_not_slowed, "battlecruiser", []], ["crew_stop_own", _crew_stop_own, "destroyer", []],
		["crew_stop_other", _crew_stop_other, "destroyer", []], ["climb_stops", _climb_stops, "destroyer", []],
		["kit_at_full_hull", _kit_at_full_hull, "destroyer", []], ["supply_leak_and_patient", _supply_leak_and_patient, "destroyer", []],
		["kit_rate_in_flight", _kit_rate_in_flight, "destroyer", []], ["same_twice", _same_twice, "destroyer", ["PART_S"]],
		["cost", _cost, "destroyer", []], ["one_kit_at_a_time", _one_kit_at_a_time, "destroyer", []],
		["reopen_no_second_loss", _reopen_no_second_loss, "destroyer", []], ["drone_places", _drone_places, "battlecruiser", []],
		["bolt_recharges_slower", _bolt_recharges_slower, "lance", []],
	]
	var checks := 0
	var failures := 0
	for row: Array in cases:
		var s: Ship = null
		var what := ""
		if row[2] != "":
			s = _launch(row[2])
			if s.get("repair") == null:
				what = "no repair object"
		if what == "":
			what = _missing(row[3])
		if what == "":
			what = row[1].call(s)
		checks += 1
		if what == "":
			print("field_repair_check: PASS %s" % row[0])
		else:
			failures += 1
			print("field_repair_check: FAIL %s: %s" % [row[0], what])
		_put_away()
	if checks != 30:
		failures += 1
		print("field_repair_check: FAIL count: %d cases ran, want 30" % checks)
	if had:
		Game.variants["damage_model"] = was
	else:
		Game.variants.erase("damage_model")
	print("field_repair_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("field_repair_check: 0 failures")
	get_tree().quit()


## Launch a pilot ship of hull `hid` for team 1 with damage_model set to `mode` at its making, standing
## `at` from home, facing east.
func _launch(hid: String, mode: String = "on", at: Vector2 = Vector2.ZERO) -> Ship:
	Game.variants["damage_model"] = mode
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), 1, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	s.global_position = _home + at
	s.rotation = 0.0
	s.velocity = Vector2.ZERO
	world.registry.rebuild_hashes()
	_ships.append(s)
	return s


## A drone of `owner` in mode `m`; a kit drone is locked on its owner.
func _drone(owner: Ship, m: int) -> RepairDrone:
	var d := world.spawn_repair_drone(owner, 1, owner.global_position, m)
	if m == RepairDrone.MODE_KIT:
		d.lock_target(owner)
	_drones.append(d)
	return d


## A helper drone: a Logistics ship's, beside the home spot.
func _helper(mode: String = "on") -> RepairDrone:
	return _drone(_launch("logistics", mode, Vector2(0.0, 300.0)), RepairDrone.MODE_LOGISTICS)


## Put the case's ships and drones away and make them dead, so nothing looks at them again.
func _put_away() -> void:
	for d in _drones:
		if is_instance_valid(d):
			d.alive = false
			d.target = null
	for s in _ships:
		s.global_position = Vector2(-5000.0, -5000.0)
		s.alive = false
	_drones.clear()
	_ships.clear()
	world.registry.rebuild_hashes()


## The names of `names` that the data file does not have, "" when it has them all.
func _missing(names: Array) -> String:
	var out := ""
	for n: String in names:
		if not _data.has(n):
			out += " " + n
	return "" if out == "" else "no data:" + out


## The index of the first part of class `cls` of ship `s`, or -1.
func _first_cls(s: Ship, cls: int) -> int:
	for i in s.parts.rows.size():
		if int((s.parts.rows[i] as Dictionary)["cls"]) == cls:
			return i
	return -1


## The full health of part `i` of ship `s`.
func _top(s: Ship, i: int) -> int:
	return int((s.parts.rows[i] as Dictionary)["hp_max"])


## Set part `i` of ship `s` to `value` units, online.
func _set_hp(s: Ship, i: int, value: int) -> void:
	s.parts.hp[i] = value
	s.parts.offline[i] = 0


## Knock part `i` of ship `s` out, from this tick.
func _knock_out(s: Ship, i: int) -> void:
	s.parts.hp[i] = 0
	s.parts.offline[i] = 1
	s.parts.since[i] = s.parts.tick_n


## Open a breach in section `sec` of ship `s`; returns the ship's crew.
func _breach(s: Ship, sec: int = 0):
	s.armour.a_hp[sec] = 0
	var c = s.get("air_crew")
	c.open_breach(sec, -1, null)
	return c


## Set the crew of ship `s` to `pct` percent.
func _crew(s: Ship, pct: int) -> void:
	var c = s.get("air_crew")
	c.set_alive(c.full * pct / 100)


## Give the pilot of `s` `n` repair kits.
func _kits(s: Ship, n: int) -> void:
	s.profile.inventory[0] = {"id": Items.KIT["id"], "count": n}


## How many repair kits the pilot of `s` has in the first slot.
func _kit_count(s: Ship) -> int:
	return int((s.profile.inventory[0] as Dictionary).get("count", 0))


## Call mend() on ship `s` at full rate `n` times.
func _mend(s: Ship, n: int) -> void:
	var r = s.get("repair")
	for _t in n:
		r.mend(s, 100)


## `n` ticks of work by drone `d` on ship `s`, each with its own tick of the repair object.
func _work(d: RepairDrone, s: Ship, n: int) -> void:
	for _t in n:
		var r = s.get("repair")
		if r != null:
			r.tick()
		d._heal(s, DT)


## 1: with the variant off a ship has no repair object.
func _off_no_object(_s: Ship) -> String:
	var s := _launch("battlecruiser", "off")
	return "" if s.get("repair") == null else "a repair object with the variant off"


## 2: with the variant off a kit is not spent at a full hull.
func _off_kit_full_hull(_s: Ship) -> String:
	var s := _launch("battlecruiser", "off")
	_set_hp(s, s.parts.index_of("pod_l"), 0)
	_kits(s, 1)
	s.use_repair_kit()
	return "" if _kit_count(s) == 1 else "kits left %d, want 1" % _kit_count(s)


## 3: with the variant off a drone mends the hull at today's rate and no part.
func _off_drone_hull_only(_s: Ship) -> String:
	var s := _launch("destroyer", "off")
	var h := _helper("off")
	var pod := s.parts.index_of("pod_l")
	_set_hp(s, pod, 0)
	s.hull = s.hull_max - 500.0
	var before := s.hull
	_work(h, s, 60)
	var want := 22.0 * s.repair_recv
	var ok := absf(s.hull - before - want) <= 0.5 and s.parts.hp[pod] == 0
	return "" if ok else "hull rose %f, want %f; pod %d" % [s.hull - before, want, s.parts.hp[pod]]


## 4: a whole ship needs nothing; one unit short on a pod is a need.
func _on_needs(s: Ship) -> String:
	var r = s.get("repair")
	var whole: bool = r.needs(s)
	var pod := s.parts.index_of("pod_l")
	_set_hp(s, pod, _top(s, pod) - 1)
	var short: bool = r.needs(s)
	return "" if not whole and short else "whole %s, one short %s" % [whole, short]


## 5: a drone picks a ship with a full hull and a broken part.
func _pick_broken_full_hull(s: Ship) -> String:
	var h := _helper()
	_set_hp(s, s.parts.index_of("pod_l"), 0)
	var got := h._pick_target()
	return "" if got == s else "picked %s" % str(got)


## 6: a drone picks a leaking ship with a full hull, also before a hurt hull.
func _pick_leak_full_hull(s: Ship) -> String:
	var h := _helper()
	_breach(s)
	var alone := h._pick_target()
	var other := _launch("fighter", "on", Vector2(0.0, -300.0))
	_hurt_cockpit(other, 90)
	var beside := h._pick_target()
	return "" if alone == s and beside == s else "picked %s, then %s" % [str(alone), str(beside)]


## Leave small craft `s` with `pct` percent of its cockpit: what a drone mends on a ship that dies by function (a hull
## written by hand makes it no patient).
func _hurt_cockpit(s: Ship, pct: int) -> void:
	var i := s.parts.index_of("cockpit")
	_set_hp(s, i, _top(s, i) * pct / 100)
	s.follow_meter()


## 7: a breach comes before a broken pod.
func _breach_first(s: Ship) -> String:
	var r = s.get("repair")
	_breach(s)
	var pod := s.parts.index_of("pod_l")
	_set_hp(s, pod, 0)
	_mend(s, 60)
	var work := int(r.get("seal_work"))
	return "" if s.parts.hp[pod] == 0 and work == 6000 else "pod %d, seal work %d" % [s.parts.hp[pod], work]


## 8: a Destroyer's breach closes on the 900th call, with a patch of armour and no crew back.
func _seal_and_patch(s: Ship) -> String:
	var c = _breach(s)
	var alive: int = c.alive
	_mend(s, 899)
	var open_at_899: int = c.open.size()
	_mend(s, 1)
	var most := s.armour.a_max[0]
	var want := mini(most, maxi(most * int(_data["PATCH_PCT"]) / 100, int(_data["PATCH_MIN_POINTS"]) * 256))
	var ok: bool = open_at_899 == 1 and c.open.is_empty() and s.armour.a_hp[0] == want and c.alive == alive
	return "" if ok else "open %d then %d, armour %d want %d, crew %d then %d" % [open_at_899, c.open.size(), s.armour.a_hp[0], want, alive, c.alive]


## 9: an engine comes before a gun.
func _engines_before_guns(s: Ship) -> String:
	var pod := s.parts.index_of("pod_l")
	var gun := _first_cls(s, ShipParts.CLASS_MAIN)
	_set_hp(s, pod, 0)
	_set_hp(s, gun, 0)
	_mend(s, 60)
	return "" if s.parts.hp[pod] > 0 and s.parts.hp[gun] == 0 else "pod %d, gun %d" % [s.parts.hp[pod], s.parts.hp[gun]]


## 10: the first pod goes to half, then the second starts.
func _half_then_next(s: Ship) -> String:
	var r = s.get("repair")
	var left := s.parts.index_of("pod_l")
	var right := s.parts.index_of("pod_r")
	_set_hp(s, left, 0)
	_set_hp(s, right, 0)
	var n := 0
	while s.parts.hp[left] * 2 < _top(s, left) and n < 20000:
		r.mend(s, 100)
		n += 1
	var want := int(_data["PART_S"][3]) * 60
	var right_then := s.parts.hp[right]
	var left_then := s.parts.hp[left]
	_mend(s, 60)
	var ok := (n == want or n == want + 1) and right_then == 0 and s.parts.hp[right] > 0 and s.parts.hp[left] == left_then
	return "" if ok else "calls %d want %d, right %d then %d, left %d then %d" % [n, want, right_then, s.parts.hp[right], left_then, s.parts.hp[left]]


## 11: engine, gun, armour, then the rest, and everything ends whole.
func _guns_armour_rest(s: Ship) -> String:
	var r = s.get("repair")
	_set_hp(s, s.parts.index_of("pod_l"), 0)
	_set_hp(s, _first_cls(s, ShipParts.CLASS_MAIN), 0)
	_set_hp(s, s.parts.index_of("sensor"), 0)
	s.armour.a_hp[0] = 0
	var steps: Array = []
	var n := 0
	while n < 200000 and r.mend(s, 100):
		n += 1
		var st := int(r.get("step"))
		if steps.is_empty() or steps.back() != st:
			steps.append(st)
	var short := ""
	for i in s.parts.count():
		if s.parts.hp[i] != _top(s, i):
			short += " part %d" % i
	for i in s.armour.count:
		if s.armour.a_hp[i] != s.armour.a_max[i]:
			short += " section %d" % i
	return "" if steps == [2, 3, 4, 5] and short == "" else "steps %s, not full:%s" % [str(steps), short]


## 12: a gun that was offline works again at half.
func _offline_works_at_half(s: Ship) -> String:
	var r = s.get("repair")
	var gun := _first_cls(s, ShipParts.CLASS_MAIN)
	_knock_out(s, gun)
	var n := 0
	while s.parts.offline[gun] != 0 and n < 20000:
		r.mend(s, 100)
		n += 1
	var want := int(_data["PART_S"][3]) * 60
	var ok: bool = (n == want or n == want + 1) and s.parts.state(gun) == ShipSystems.WORKING
	return "" if ok else "calls %d want %d, state %d" % [n, want, s.parts.state(gun)]


## 13: a drone seals the breach and mends no hull: the hull of a ship that dies by function is the picture of what works.
func _hull_alongside(s: Ship) -> String:
	var h := _helper()
	_breach(s)
	s.hull = s.hull_max - 500.0
	var before := s.hull
	_work(h, s, 60)
	var seal := int(round(100.0 * s.repair_recv)) * 60
	var work := int(s.get("repair").get("seal_work"))
	var ok := s.hull == before and work == seal
	return "" if ok else "hull rose %f want 0, seal work %d want %d" % [s.hull - before, work, seal]


## 14: the aim: a Battlecruiser's four drones make one breach and one dead engine good in 40 to 60 s.
func _aim_battlecruiser(s: Ship) -> String:
	var r = s.get("repair")
	var pod := s.parts.index_of("pod_l")
	var c = _breach(s)
	_knock_out(s, pod)
	var n := 0
	while n < 6000:
		n += 1
		s.parts.tick()
		r.tick()
		_mend(s, 4)
		if c.open.is_empty() and s.parts.offline[pod] == 0 and s.parts.hp[pod] * 2 >= _top(s, pod):
			break
	print("field_repair_check: REACHED aim %d" % n)
	return "" if n >= 2400 and n <= 3600 else "ticks %d, want 2400 to 3600" % n


## 15: on every hull and channel one attacker of its own size wears at least a quarter faster than the
## most drones mend.
func _rates_under_attack(_s: Ship) -> String:
	var bad := ""
	for hid: String in HULLS:
		var s := _launch(hid)
		var sz := Rules.size_index(s.size_class)
		var w: Dictionary = Weapons.WEAPONS[ATTACK[sz][0]]
		var strength := float(w["dmg"])
		var raw := float(w["rate"]) * strength * float(w["pellets"]) * float(ATTACK[sz][1])
		var through := raw * strength / (strength + float(s.armour.armour_value))
		var pod := 0
		var gun := 0
		if s.parts != null:
			for row: Dictionary in s.parts.rows:
				var cls := int(row["cls"])
				if cls == ShipParts.CLASS_POD:
					pod = maxi(pod, int(row["hp_max"]))
				elif cls == ShipParts.CLASS_MAIN or cls == ShipParts.CLASS_LIGHT:
					gun = maxi(gun, int(row["hp_max"]))
		var section := 0
		for i in s.armour.count:
			section = maxi(section, s.armour.a_max[i])
		if pod == 0 or gun == 0 or section == 0:
			bad += " %s lacks a part;" % hid
			continue
		var per: int = Structures.REPAIR_DRONE["per_target"][sz]
		var n := float(per) + float(_data["KIT_RATE_PCT"]) / 100.0
		var part_s := float(_data["PART_S"][sz])
		var hull_heal := float(per) * float(Structures.REPAIR_DRONE["heal"][sz]) + float(Structures.KIT_DRONE["heal"][sz])
		var q := [through * 0.5 / (float(pod) / 256.0 * 0.5 * n / part_s), through * 0.5 / (float(gun) / 256.0 * 0.5 * n / part_s),
			through / (float(section) / 256.0 * n / float(_data["ARMOUR_S"][sz])), through / (hull_heal * float(_data["HULL_PCT"][sz]) / 100.0)]
		print("field_repair_check: rate %s %.2f %.2f %.2f %.2f" % [hid, q[0], q[1], q[2], q[3]])
		for k in 4:
			if float(q[k]) < 1.25:
				bad += " %s channel %d %.2f;" % [hid, k, q[k]]
	return "" if bad == "" else "under 1.25:%s" % bad


## 16: a pod under repair costs a share of its own share, until it is at half.
func _slow_engine_while_repaired(s: Ship) -> String:
	var r = s.get("repair")
	var pod := s.parts.index_of("pod_l")
	s.recompute_stats()
	var whole := s.f_max
	_set_hp(s, pod, _top(s, pod) / 4)
	s.recompute_stats()
	var f0 := s.f_max
	_mend(s, 1)
	s.recompute_stats()
	var slowed := s.f_max
	var n := 0
	while s.parts.hp[pod] * 2 < _top(s, pod) and n < 20000:
		r.mend(s, 100)
		n += 1
	var part := int(r.get("part"))
	s.recompute_stats()
	var ok := is_equal_approx(slowed, f0 * 0.925) and part == -1 and is_equal_approx(s.f_max, whole)
	return "" if ok else "hurt %f, repairing %f, part %d, after %f, whole %f" % [f0, slowed, part, s.f_max, whole]


## 17: a gun under repair works at three quarters of its pace; no other gun does.
func _slow_gun(s: Ship) -> String:
	var gun := _first_cls(s, ShipParts.CLASS_MAIN)
	var at := s.parts.mount_part.find(gun)
	var other := 0 if at != 0 else 1
	_set_hp(s, gun, _top(s, gun) / 4)
	_mend(s, 1)
	s._weapons(DT)
	var mine := float(s.mounts[at].get("mend_work"))
	var theirs := float(s.mounts[other].get("mend_work"))
	var ok := is_equal_approx(mine, 0.75) and is_equal_approx(theirs, 1.0)
	return "" if ok else "mount %d work %f, mount %d work %f" % [at, mine, other, theirs]


## 18: a breach under repair slows nothing.
func _undamaged_not_slowed(s: Ship) -> String:
	_breach(s)
	s.recompute_stats()
	var f0 := s.f_max
	_mend(s, 1)
	s.recompute_stats()
	var part := int(s.get("repair").get("part"))
	return "" if is_equal_approx(s.f_max, f0) and part == -1 else "f_max %f then %f, part %d" % [f0, s.f_max, part]


## 19: below 40 percent crew a ship's own kit mends nothing and is not spent; at 40 it works.
func _crew_stop_own(s: Ship) -> String:
	var pod := s.parts.index_of("pod_l")
	_set_hp(s, pod, 0)
	s.hull = s.hull_max - 500.0
	_crew(s, 39)
	var kit := _drone(s, RepairDrone.MODE_KIT)
	var before := s.hull
	_work(kit, s, 60)
	var low_hull := s.hull - before
	var low_pod := s.parts.hp[pod]
	_kits(s, 1)
	s.use_repair_kit()
	var left := _kit_count(s)
	_crew(s, 40)
	before = s.hull
	_work(kit, s, 60)
	var ok := low_hull == 0.0 and low_pod == 0 and left == 1 and s.hull == before and s.parts.hp[pod] > 0
	return "" if ok else "at 39: hull %f, pod %d, kits %d; at 40: hull %f, pod %d" % [low_hull, low_pod, left, s.hull - before, s.parts.hp[pod]]


## 20: another ship's drone does not stop for the crew.
func _crew_stop_other(s: Ship) -> String:
	var h := _helper()
	var pod := s.parts.index_of("pod_l")
	_set_hp(s, pod, 0)
	s.hull = s.hull_max - 500.0
	_crew(s, 39)
	var before := s.hull
	_work(h, s, 60)
	return "" if s.hull == before and s.parts.hp[pod] > 0 else "hull %f, pod %d" % [s.hull - before, s.parts.hp[pod]]


## 21: an offline part's own climb stands still below 40 percent crew and goes on at 40.
func _climb_stops(s: Ship) -> String:
	var pod := s.parts.index_of("pod_l")
	_knock_out(s, pod)
	_crew(s, 39)
	for _t in 900:
		s._timers(DT)
	var low_hp := s.parts.hp[pod]
	var low_off := s.parts.offline[pod]
	_crew(s, 40)
	for _t in 900:
		s._timers(DT)
	var want := _top(s, pod) * 15 * 300 / (100 * int((s.parts.rows[pod] as Dictionary)["climb"]))
	var ok := low_hp == 0 and low_off == 1 and s.parts.hp[pod] == want
	return "" if ok else "at 39: hp %d offline %d; at 40: hp %d want %d" % [low_hp, low_off, s.parts.hp[pod], want]


## 22: a kit is spent at a full hull when a part is broken.
func _kit_at_full_hull(s: Ship) -> String:
	_set_hp(s, s.parts.index_of("pod_l"), 0)
	_kits(s, 1)
	s.use_repair_kit()
	_drones.append_array(s.kit_drones)
	var ok := _kit_count(s) == 0 and s.kit_drones.size() == 1
	return "" if ok else "kits %d, drones %d" % [_kit_count(s), s.kit_drones.size()]


## 23: a supply drone picks a leaking ship with a full hull and keeps it.
func _supply_leak_and_patient(s: Ship) -> String:
	var d: SupplyDrone = SUPPLY_SCENE.instantiate()
	world.registry.attach(d)
	d.setup_supply(world, world.mothership(1), 1, s.global_position, s.global_position)
	world.registry.index(d)
	_drones.append(d)
	d.arrived = true
	_breach(s)
	var got := d._pick_supply_target()
	d.target = s
	var other := _launch("fighter", "on", Vector2(0.0, -300.0))
	_hurt_cockpit(other, 10)
	d.retarget_t = 0.0
	d.sim_update(DT)
	return "" if got == s and d.target == s else "picked %s, then target %s" % [str(got), str(d.target)]


## 24: kit drones in flight close a Destroyer's breach in 1500 ticks of work, one kit after another.
func _kit_rate_in_flight(s: Ship) -> String:
	var r = s.get("repair")
	var c = _breach(s)
	var d: RepairDrone = null
	var spawned := 0
	var n := 0
	while n < 3000 and not c.open.is_empty():
		if d == null or not is_instance_valid(d) or not d.alive:
			if spawned >= 3:
				break
			d = _drone(s, RepairDrone.MODE_KIT)
			spawned += 1
		n += 1
		r.tick()
		d.sim_update(DT)
	var ok: bool = c.open.is_empty() and n >= 1495 and n <= 1505
	return "" if ok else "ticks %d want 1495 to 1505, drones %d, open %d" % [n, spawned, c.open.size()]


## 25: the same work on two ships gives the same numbers, at the rate of the table.
func _same_twice(a: Ship) -> String:
	var b := _launch("destroyer", "on", Vector2(0.0, 300.0))
	var half_calls := int(_data["PART_S"][3]) * 60
	var pod := a.parts.index_of("pod_l")
	var gun := _first_cls(a, ShipParts.CLASS_MAIN)
	var what := ""
	for s: Ship in [a, b]:
		_set_hp(s, pod, 0)
		_set_hp(s, gun, 0)
		_mend(s, half_calls)
		if absi(s.parts.hp[pod] - _top(s, pod) / 2) > 1 or s.parts.hp[gun] != 0:
			what += " at half: pod %d gun %d;" % [s.parts.hp[pod], s.parts.hp[gun]]
		_mend(s, half_calls / 2)
		if absi(s.parts.hp[gun] - _top(s, gun) / 4) > 1:
			what += " at a quarter: gun %d of %d;" % [s.parts.hp[gun], _top(s, gun)]
	var same: bool = a.parts.hp == b.parts.hp and a.parts.offline == b.parts.offline and a.armour.a_hp == b.armour.a_hp
	if not same or a.get("repair").get("step") != b.get("repair").get("step"):
		what += " the two ships differ"
	return what


## 26: the cost of the work, printed; no time limit.
func _cost(s: Ship) -> String:
	var r = s.get("repair")
	var pod := s.parts.index_of("pod_l")
	var idle := 0
	var from := Time.get_ticks_usec()
	for _t in 36000:
		s.parts.hp[pod] = 0
		r.tick()
		if not r.mend(s, 100):
			idle += 1
	var used := Time.get_ticks_usec() - from
	print("field_repair_check: cost %.1f" % (float(used) * 60.0 / 36000.0))
	return "" if idle == 0 else "%d calls found nothing to do" % idle


## 27: one kit works on a ship at a time; the second is not spent.
func _one_kit_at_a_time(s: Ship) -> String:
	_set_hp(s, s.parts.index_of("pod_l"), 0)
	_kits(s, 2)
	s.use_repair_kit()
	s.use_repair_kit()
	_drones.append_array(s.kit_drones)
	var ok := _kit_count(s) == 1 and s.kit_drones.size() == 1
	return "" if ok else "kits %d, drones %d" % [_kit_count(s), s.kit_drones.size()]


## 28: a sealed section that opens again takes no crew a second time.
func _reopen_no_second_loss(s: Ship) -> String:
	var r = s.get("repair")
	var c = _breach(s)
	var n := 0
	while not c.open.is_empty() and n < 3000:
		r.mend(s, 100)
		n += 1
	var sealed: bool = c.open.is_empty()
	var alive: int = c.alive
	c.open_breach(0, -1, null)
	var ok: bool = sealed and c.open.size() == 1 and c.alive == alive
	return "" if ok else "sealed %s, open %d, crew %d then %d" % [sealed, c.open.size(), alive, c.alive]


## 29: a ship takes its size's drones and one kit a tick; a kit that stands still fills no place.
func _drone_places(s: Ship) -> String:
	var r = s.get("repair")
	r.tick()
	var got: Array = []
	for _k in 5:
		got.append(r.take(s, false))
	for _k in 2:
		got.append(r.take(s, true))
	r.tick()
	got.append(r.take(s, false))
	got.append(r.take(s, true))
	_crew(s, 39)
	_drone(s, RepairDrone.MODE_KIT)
	var counted := _helper()._drones_on(s)
	var ok := got == [true, true, true, true, false, true, false, true, true] and counted == 0
	return "" if ok else "places %s, drones counted %d" % [str(got), counted]


## 30: a bolt gun under repair recharges more slowly (hurt halves its pace, the repair takes a quarter).
func _bolt_recharges_slower(s: Ship) -> String:
	var gun := s.parts.index_of("m0")
	var at := s.parts.mount_part.find(gun)
	_set_hp(s, gun, _top(s, gun) / 4)
	_mend(s, 1)
	s._weapons(DT)
	var m: WeaponMount = s.mounts[at]
	s.controls.aim_point = s.global_position + Vector2(3000.0, 0.0)
	s.controls.fire = true
	for _t in 60:
		s.energy.value = s.energy.max_value
		s._weapons(DT)
		if m._bolt_cd_full > 0.0:
			break
	s.controls.fire = false
	var want := float(m.def["recharge"]) / (s.fire_mult * 0.375)
	return "" if is_equal_approx(m._bolt_cd_full, want) else "recharge %f, want %f" % [m._bolt_cd_full, want]
