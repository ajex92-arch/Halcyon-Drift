extends Node
## WHAT THIS IS: the check of the damage model's second build (rule variant damage_model "on"): crew and
## air on corvettes and larger, breaches, a thin crew and glancing wear. It prints "PASS name" or
## "FAIL name: what" for each case, then "crew_air_check: N checks, K failures".
## HOW IT WORKS: it freezes the match, launches real ships and drives hits, ticks, guns and flight by
## hand. It names no crew class by type and asks ResourceLoader before loading a game script, so on a
## build without crews it prints FAIL lines and still ends. N other than EXPECTED_CHECKS is a failure.
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=crew_air_check
## WHO USES IT: main.gd loads it for --test=crew_air_check.

## Where the meter lives.
const METER_PATH := "res://scripts/data/ship_meter.gd"
## Where the crew's numbers live.
const CREW_DATA_PATH := "res://scripts/data/crew_data.gd"
## The hulls with a crew: [crew when full, seconds one breach takes to empty the air].
const CREWED := {"logistics": [10, 30], "support": [10, 30], "flak": [30, 40], "ion": [30, 40],
	"destroyer": [80, 50], "battlecruiser": [150, 60]}
## The small craft: no crew and no air.
const SMALL := ["scout", "fighter", "lance", "bomber", "bomber_light", "bomber_heavy"]
## Ticks until half the crew is gone: [one breach, the left side breached, one breach under a heavy cannon].
const HALF_TICKS := {"logistics": [4500, 3300, 344], "support": [4500, 3300, 258], "flak": [5100, 2900, 774],
	"ion": [5100, 2900, 688], "destroyer": [5700, 3100, 1892], "battlecruiser": [6300, 2700, 3268]}
## The share of full work at a tenth of the crew.
const THIN_WORK := 0.415
## One tick in seconds.
const DT := 1.0 / 60.0
## The count of cases: any other number at the end is a failure of the check itself.
const EXPECTED_CHECKS := 35

## The running match (set by setup()).
var world: World
## How many cases were run.
var checks := 0
## How many went wrong.
var failures := 0
## The ship's home spot (set by setup()).
var _home := Vector2.ZERO

## main.gd calls this once, right after the World is built. Freeze the match and start the run
## on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_home = Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
	_run.call_deferred()

## Count one case: print "PASS name" for a good one and "FAIL name: what" for a bad one.
func _case(ok: bool, case_name: String, what: String) -> void:
	checks += 1
	if ok:
		print("crew_air_check: PASS %s" % case_name)
	else:
		failures += 1
		print("crew_air_check: FAIL %s: %s" % [case_name, what])

## Run the cases, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	var had := Game.variants.has("damage_model")
	var was = Game.variants.get("damage_model", null)
	_case_off_none()
	_case_on_who()
	_case_full_table()
	_one("breach_opens", "battlecruiser", false, _breach_opens)
	_one("hit_inside", "battlecruiser", false, _hit_inside)
	_one("hit_elsewhere", "battlecruiser", false, _hit_elsewhere)
	_one("air_one", "battlecruiser", false, _air_one)
	_one("air_two", "battlecruiser", false, _air_two)
	_one("drain", "battlecruiser", false, _drain)
	_one("aim_60s", "battlecruiser", false, _aim_60s)
	_one("zero_dies", "battlecruiser", true, _zero_dies)
	_one("meter_half", "battlecruiser", true, _meter_half)
	_one("thin_engines", "logistics", true, _thin_engines)
	_case_thin_reload()
	_one("dock_full", "destroyer", true, _dock_full)
	_one("opener", "battlecruiser", false, _opener)
	_one("seal", "battlecruiser", false, _seal)
	_case_cost_60()
	_case_glance("glance_wears", "on")
	_case_glance("glance_off", "off")
	_one("reopen_once", "battlecruiser", false, _reopen_once)
	_one("drain_round", "logistics", true, _drain_round)
	_case_half_table()
	_one("ion_rest", "ion", true, _ion_rest)
	_one("turn_side", "logistics", true, _turn_side)
	_one("thrust_floor", "logistics", true, _thrust_floor)
	_one("replay_same", "battlecruiser", false, _replay_same)
	_one("drain_cap", "battlecruiser", false, _drain_cap)
	_one("zero_unchanged", "battlecruiser", true, _zero_unchanged)
	_one("plan_thin", "battlecruiser", true, _plan_thin)
	_case_plan_off()
	_one("ready_thin", "battlecruiser", true, _ready_thin)
	_case_ready_off()
	_one("reset_gun", "flak", true, _reset)
	_one("reset_beam", "battlecruiser", true, _reset)
	if had:
		Game.variants["damage_model"] = was
	else:
		Game.variants.erase("damage_model")
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("crew_air_check: FAIL count: %d cases ran, want %d" % [checks, EXPECTED_CHECKS])
	print("crew_air_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("crew_air_check: 0 failures")
	get_tree().quit()

## Launch a pilot ship of hull `hid` for `team` with the rule variant damage_model set to `mode`
## ("on" or "off") at the ship's making, standing at home facing east; null when none is made.
func _launch(hid: String, mode: String, team: int = 1) -> Ship:
	Game.variants["damage_model"] = mode
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	if s == null:
		return null
	s.controller = null
	s.global_position = _home
	s.rotation = 0.0
	s.velocity = Vector2.ZERO
	world.registry.rebuild_hashes()
	return s

## Put ship `s` away and make it dead so nothing looks at it again.
func _retire(s: Ship) -> void:
	if s == null:
		return
	s.global_position = Vector2(-5000.0, -5000.0)
	s.alive = false

## One case on a fresh crewed ship of hull `hid`, its parts set aside unless `keep_parts`: `body`
## takes the ship and its crew and returns "" for a pass, else what went wrong.
func _one(case_name: String, hid: String, keep_parts: bool, body: Callable) -> void:
	var s := _launch(hid, "on")
	if s == null:
		_case(false, case_name, "no ship %s" % hid)
		return
	var c = s.get("air_crew")
	if c == null:
		_case(false, case_name, "no crew on %s" % hid)
		_retire(s)
		return
	if not keep_parts:
		s.parts = null
	var what: String = body.call(s, c)
	_case(what == "", case_name, what)
	if is_instance_valid(s):
		_retire(s)

## The script at `path`, or null when this build has none.
func _script(path: String) -> Script:
	return load(path) if ResourceLoader.exists(path) else null

## A point (ship frame) whose hit lands on armour section `sec`, Vector2.INF when none is found.
func _point(s: Ship, sec: int) -> Vector2:
	var r := s.hit_r if s.hit_r > 0.0 else s.radius
	var reach := s.spine_len * 0.5 + r
	var x := -reach
	while x <= reach:
		for side: float in [-1.0, 1.0]:
			for yy: float in [0.05, 0.3, 0.6, 0.9]:
				var p := Vector2(s.spine_off + x, side * yy * r)
				var got := s.armour.section_on_spine(p, s.spine_len, s.spine_off) if s.hit_r > 0.0 else s.armour.section_at(ArmourSections.from_spine(p, s.spine_len, s.spine_off))
				if got == sec:
					return p
		x += r / 8.0
	return Vector2.INF

## Hit ship `s` on section `sec` with `dmg` damage of strength `strength`, past the shields. Returns what the hull took.
func _hit(s: Ship, sec: int, dmg: float, strength: float, uid: int = 7) -> float:
	var info := DamageInfo.new()
	info.kind = Rules.W_BOLT
	info.pierce = 1.0
	info.strength = strength
	info.source_uid = uid
	info.from_pos = s.global_position + _point(s, sec).rotated(s.rotation)
	info.impact = info.from_pos
	return s.take_hit(info, dmg)

## Make section `sec` breached by one heavy hit on its last unit of armour.
func _breach(s: Ship, sec: int) -> void:
	s.armour.a_hp[sec] = 1
	_hit(s, sec, 10.0, 1000.0)

## `n` ticks of the ship's own timers (parts, breaches).
func _ticks(s: Ship, n: int) -> void:
	for i in n:
		s._timers(DT)

## 1: with the variant off, a Battlecruiser has no crew.
func _case_off_none() -> void:
	var s := _launch("battlecruiser", "off")
	_case(s != null and s.get("air_crew") == null, "off_none", "no ship battlecruiser, or a crew with the variant off")
	_retire(s)

## 2: with the variant on, the six bigger hulls have a crew and the small craft none.
func _case_on_who() -> void:
	var what := ""
	var data := _script(CREW_DATA_PATH)
	if data == null:
		what = " no script %s;" % CREW_DATA_PATH
	else:
		var hulls: Dictionary = data.get_script_constant_map().get("HULLS", {})
		if hulls.size() != CREWED.size() or not hulls.has_all(CREWED.keys()):
			what = " the data's hulls are %s;" % str(hulls.keys())
	for hid: String in CREWED.keys() + SMALL:
		var s := _launch(hid, "on")
		if s == null:
			what += " no ship %s;" % hid
		elif (s.get("air_crew") != null) != CREWED.has(hid):
			what += " %s crew is wrong;" % hid
		_retire(s)
	_case(what == "", "on_who", what)

## 3: each hull's crew and air are full and as large as its row of the table.
func _case_full_table() -> void:
	var what := ""
	for hid: String in CREWED:
		var s := _launch(hid, "on")
		var c = null if s == null else s.get("air_crew")
		if c == null:
			what += " %s has no ship or crew;" % hid
		else:
			var crew := int(CREWED[hid][0]) * 1000
			var air := int(CREWED[hid][1]) * 60
			if int(c.alive) != crew or int(c.full) != crew or int(c.air) != air or int(c.air_full) != air:
				what += " %s crew %d of %d, air %d of %d;" % [hid, c.alive, c.full, c.air, c.air_full]
		_retire(s)
	_case(what == "", "full_table", what)

## 4: the last armour of a section going opens a breach, which takes some crew at once.
func _breach_opens(s: Ship, c) -> String:
	var want: int = int(c.full) - int(c.full) * 5 / 100
	_breach(s, 0)
	if s.armour.is_black(0) and c.is_open(0) and int(c.alive) == want:
		return ""
	return "black %s, open %s, alive %d, want %d" % [s.armour.is_black(0), c.is_open(0), c.alive, want]

## 5: a hit through an open breach kills crew by the hull damage it does.
func _hit_inside(s: Ship, c) -> String:
	var full: int = c.full
	_breach(s, 0)
	var before: int = c.alive
	var h := _hit(s, 0, 420.0, 1000.0)
	var want := full * int(h * 256.0) * 100 / (int(s.hull_max * 256.0) * 100)
	var fell: int = before - int(c.alive)
	return "" if h > 0.0 and fell == want else "hull took %f, crew fell %d, want %d" % [h, fell, want]

## 6: a hit on a whole section kills nobody.
func _hit_elsewhere(s: Ship, c) -> String:
	_hit(s, 1, 10.0, 1000.0)
	if int(c.alive) == int(c.full) and Array(c.open).is_empty():
		return ""
	return "alive %d of %d, open %s" % [c.alive, c.full, str(Array(c.open))]

## 7: one breach takes one tick of air a tick and, while air lasts, no crew.
func _air_one(s: Ship, c) -> String:
	_breach(s, 0)
	var air: int = c.air
	var alive: int = c.alive
	_ticks(s, 600)
	if air - int(c.air) == 600 and int(c.alive) == alive:
		return ""
	return "air fell %d, alive %d, was %d" % [air - int(c.air), c.alive, alive]

## 8: two breaches empty the air twice as fast.
func _air_two(s: Ship, c) -> String:
	_breach(s, 0)
	_breach(s, 1)
	var air: int = c.air
	_ticks(s, 600)
	return "" if air - int(c.air) == 1200 else "air fell %d, want 1200" % (air - int(c.air))

## 9: with the air gone, the crew drains a hundredth of the full crew a second.
func _drain(s: Ship, c) -> String:
	_breach(s, 0)
	c.air = 0
	var alive: int = c.alive
	var want: int = int(c.full) / 10
	_ticks(s, 600)
	var fell: int = alive - int(c.alive)
	return "" if fell == want else "crew fell %d, want %d" % [fell, want]

## 10: a Battlecruiser with one breach and no repair is not dead in under 60 seconds.
func _aim_60s(s: Ship, c) -> String:
	var want: int = int(c.full) * 95 / 100
	_breach(s, 0)
	_ticks(s, 3600)
	var alive_60: int = c.alive
	var air_60: int = c.air
	_ticks(s, 3600)
	if alive_60 == want and air_60 == 0 and int(c.alive) > 0:
		return ""
	return "at 60 s alive %d (want %d), air %d; at 120 s alive %d" % [alive_60, want, air_60, c.alive]

## 11: no crew reads as no function and kills the ship; the first zero is written at once.
func _zero_dies(s: Ship, c) -> String:
	var meter := _script(METER_PATH)
	if meter == null:
		return "no script %s" % METER_PATH
	var what := ""
	c.open_breach(0, -1, null)
	c.set_alive(100)
	c.air = 0
	_ticks(s, 600)
	var reading: Dictionary = meter.call("read", s)
	var function := float(reading.get("function", -1.0))
	if int(c.alive) != 0 or s.alive or s.hull != 0.0 or function != 0.0 or int(c.zero_tick) < 0:
		what = "drained: alive %d, ship alive %s, hull %f, function %f, zero tick %d;" % [c.alive, s.alive, s.hull, function, c.zero_tick]
	var t := _launch("battlecruiser", "on")
	var d = null if t == null else t.get("air_crew")
	if d == null:
		what += " no second crewed ship;"
	else:
		t.parts = null
		_breach(t, 0)
		var early: int = d.zero_tick
		d.set_alive(10)
		var h := _hit(t, 0, 100.0, 1000.0)
		if early != -1 or h <= 0.0 or int(d.alive) != 0 or int(d.zero_tick) < 0:
			what += " hit: zero tick before %d, hull took %f, alive %d, zero tick %d" % [early, h, d.alive, d.zero_tick]
	_retire(t)
	return what

## 12: half the crew, half the function reading, once.
func _meter_half(s: Ship, c) -> String:
	var meter := _script(METER_PATH)
	if meter == null:
		return "no script %s" % METER_PATH
	var whole: Dictionary = meter.call("read", s)
	var a := float(whole.get("function", -1.0))
	c.set_alive(int(c.full) / 2)
	var halved: Dictionary = meter.call("read", s)
	var b := float(halved.get("function", -1.0))
	var seen := b
	for m: Dictionary in meter.get_script_method_list():
		if String(m["name"]) == "shown":
			var shown: Dictionary = meter.call("shown", s)
			seen = float(shown.get("function", -1.0))
	if is_equal_approx(b, a * 0.5) and roundi(b * 100.0) == 50 and seen == b:
		return ""
	return "whole %f, at half crew %f, shown %f" % [a, b, seen]

## The flight numbers of ship `s` that the case below compares.
func _flight(s: Ship) -> Array:
	return [s.f_accel, s.f_reverse, s.f_strafe, s.f_turn, s.f_kick_cap, s.f_brake, s.f_max]

## 13: a thin crew slows thrust, braking and turning alike, not the top speed; the ship sees it itself.
func _thin_engines(s: Ship, c) -> String:
	var what := "" if s.f_line else "not a ship of the line;"
	s.recompute_stats()
	var whole := _flight(s)
	c.set_alive(int(c.full) / 10)
	s.sim_update(DT)
	var thin := _flight(s)
	for k in 6:
		if absf(float(thin[k]) - THIN_WORK * float(whole[k])) > 0.001 * float(whole[k]):
			what += " number %d: %f, want %f;" % [k, thin[k], THIN_WORK * float(whole[k])]
	if not is_equal_approx(float(thin[6]), float(whole[6])):
		what += " top speed %f, was %f" % [thin[6], whole[6]]
	return what

## Work the guns of ship `s` for one tick with the trigger held, every gun ready before it.
func _one_shot(s: Ship) -> void:
	for m: WeaponMount in s.mounts:
		m.cd = 0.0
	s.controls.fire = true
	s.controls.aim_point = s.global_position + Vector2(2000.0, 0.0)
	s.fill_energy()
	s._weapons(DT)
	s.controls.fire = false

## 14: a thin crew reloads a gun more slowly.
func _case_thin_reload() -> void:
	var what := "no gun of the six hulls starts a reload"
	for hid: String in CREWED:
		var s := _launch(hid, "on")
		var c = null if s == null else s.get("air_crew")
		if c == null:
			what = "no ship or crew on %s" % hid
			_retire(s)
			break
		_one_shot(s)
		var found := -1
		for i in s.mounts.size():
			if found < 0 and (s.mounts[i] as WeaponMount).cd > 0.0:
				found = i
		if found < 0:
			_retire(s)
			continue
		var gun: WeaponMount = s.mounts[found]
		var cd_full := gun.cd
		c.set_alive(int(c.full) / 10)
		_ticks(s, 1)
		_one_shot(s)
		var want := cd_full / THIN_WORK
		print("crew_air_check: INFO thin_reload used %s mount %d (%s): cd %f, thin %f" % [hid, found, gun.weapon_id, cd_full, gun.cd])
		what = "" if absf(gun.cd - want) <= 0.01 * want else "%s mount %d: cd %f, want %f" % [hid, found, gun.cd, want]
		_retire(s)
		break
	_case(what == "", "thin_reload", what)

## 15: docking and launching again gives a full crew and full air.
func _dock_full(s: Ship, c) -> String:
	c.set_alive(int(c.full) / 4)
	c.air = int(c.air_full) / 4
	var p := s.profile
	if not world.try_dock(s, true):
		return "the ship did not dock"
	var s2 := world.launch(p)
	if s2 == null:
		return "no ship destroyer"
	s2.controller = null
	var d = s2.get("air_crew")
	var what := "no crew after the launch"
	if d != null:
		what = "" if int(d.alive) == int(d.full) and int(d.air) == int(d.air_full) else "crew %d of %d, air %d of %d" % [d.alive, d.full, d.air, d.air_full]
	_retire(s2)
	return what

## 16: the pilot who opened a breach is credited with the crew lost through it.
func _opener(s: Ship, c) -> String:
	var full: int = c.full
	s.armour.a_hp[0] = 1
	_hit(s, 0, 10.0, 1000.0, 7777)
	_hit(s, 0, 420.0, 1000.0, 9999)
	c.air = 0
	_ticks(s, 600)
	if not c.opener_uid.has(0) or not c.lost_by.has(7777):
		return "no record of the opener"
	var what := ""
	var loss: int = c.lost_by[7777]
	if int(c.opener_uid[0]) != 7777 or loss != full - int(c.alive) or loss <= full * 5 / 100:
		what = "opener %d, lost by it %d, crew lost %d;" % [c.opener_uid[0], loss, full - int(c.alive)]
	c.seal(0)
	c.open_breach(0, 8888, null)
	_ticks(s, 600)
	if int(c.lost_by[7777]) != loss or int(c.lost_by.get(8888, 0)) <= 0:
		what += " after the second opening: 7777 %d (was %d), 8888 %d" % [c.lost_by[7777], loss, c.lost_by.get(8888, 0)]
	return what

## 17: a sealed breach lets no air and no crew out.
func _seal(s: Ship, c) -> String:
	_breach(s, 0)
	c.seal(0)
	var air: int = c.air
	var alive: int = c.alive
	_ticks(s, 600)
	if int(c.air) == air and int(c.alive) == alive and not c.is_open(0):
		return ""
	return "air %d (was %d), alive %d (was %d), open %s" % [c.air, air, c.alive, alive, c.is_open(0)]

## 18: sixty crewed ships: no work with no breach, one step a breach a tick in the drain.
func _case_cost_60() -> void:
	var ships: Array[Ship] = []
	var what := ""
	for i in 60:
		var s := _launch("logistics", "on")
		if s != null:
			ships.append(s)
		if s == null or s.get("air_crew") == null:
			what = "no ship or crew on logistics"
			break
	if what == "":
		var idle := 0
		for s: Ship in ships:
			_ticks(s, 1)
			idle += int(s.get("air_crew").steps)
		var busy := 0
		for s: Ship in ships:
			var c = s.get("air_crew")
			c.open_breach(0, -1, null)
			c.open_breach(1, -1, null)
			c.air = 0
			_ticks(s, 1)
			busy += int(c.steps)
		if idle != 0 or busy != 120:
			what = "steps with no breach %d, with two on each %d" % [idle, busy]
	_case(what == "", "cost_60", what)
	for s: Ship in ships:
		_retire(s)

## 19 and 20: one glancing hit on section 0 of a Battlecruiser: with the switch on it wears a quarter
## of what the curve lets through, with it off nothing.
func _case_glance(case_name: String, mode: String) -> void:
	var s := _launch("battlecruiser", mode)
	if s == null:
		_case(false, case_name, "no ship battlecruiser")
		return
	s.parts = null
	var before: int = s.armour.a_hp[0]
	_hit(s, 0, 5.5, 5.5)
	var ru := int(5.5 * 256.0)
	var wu := int(5.5 * 256.0)
	var keep := wu * 256 / (wu + s.armour.armour_value * 256)
	var want := maxi(1, ru * keep / 256 * 25 / 100) if mode == "on" else 0
	var wore: int = before - s.armour.a_hp[0]
	_case(wore == want and s.armour.last_glance, case_name, "wore %d, want %d, glanced %s" % [wore, want, s.armour.last_glance])
	_retire(s)

## 21: a sealed section shot open again takes no second loss at once.
func _reopen_once(s: Ship, c) -> String:
	var want: int = int(c.full) - int(c.full) * 5 / 100
	var what := ""
	_breach(s, 0)
	if int(c.alive) != want:
		what = "first opening: alive %d, want %d;" % [c.alive, want]
	c.seal(0)
	var air: int = c.air
	_ticks(s, 60)
	if int(c.air) != air:
		what += " air left a sealed breach;"
	_hit(s, 0, 10.0, 1000.0, 8)
	if not c.is_open(0) or int(c.alive) != want:
		what += " opened again %s, alive %d, want %d;" % [c.is_open(0), c.alive, want]
	air = c.air
	_ticks(s, 60)
	if air - int(c.air) != 60:
		what += " air fell %d, want 60;" % (air - int(c.air))
	var alive: int = c.alive
	var h := _hit(s, 0, 420.0, 1000.0)
	if h <= 0.0 or int(c.alive) >= alive:
		what += " a hit inside: hull took %f, alive %d, was %d" % [h, c.alive, alive]
	return what

## 22: the drain is shared over the breaches, the left-over thousandths in turn.
func _drain_round(s: Ship, c) -> String:
	var before: Array = []
	for k in 3:
		c.open_breach(k, k + 1, null)
	for k in 3:
		before.append(int(c.lost_by.get(k + 1, 0)))
	c.air = 0
	_ticks(s, 600)
	var gains: Array = []
	var sum := 0
	for k in 3:
		var gain := int(c.lost_by.get(k + 1, 0)) - int(before[k])
		gains.append(gain)
		sum += gain
	if sum == 1000 and int(gains.max()) - int(gains.min()) <= 1:
		return ""
	return "gains %s, sum %d" % [str(gains), sum]

## The ticks until the crew `c` is at half or less, with one heavy cannon hit through section `sec`
## every 86 ticks when `fire`; -1 past 20000 ticks.
func _half_ticks(c, sec: int, hull_max: float, fire: bool) -> int:
	for i in range(1, 20001):
		c.tick()
		if fire and i % 86 == 0:
			c.hit_inside(sec, 50.0, hull_max)
		if int(c.alive) * 2 <= int(c.full):
			return i
	return -1

## 23: how long each hull keeps half its crew. The test takes no hull: the 50-point hits outlast the small crewed hulls.
func _case_half_table() -> void:
	var what := ""
	var seen := ""
	for hid: String in CREWED:
		var got: Array = []
		for kind in 3:
			var s := _launch(hid, "on")
			var c = null if s == null else s.get("air_crew")
			if c == null:
				what += " %s has no ship or crew;" % hid
				_retire(s)
				break
			var first: int = s.armour.zone_first[Rules.ZONE_LEFT]
			var n: int = s.armour.zone_count[Rules.ZONE_LEFT] if kind == 1 else 1
			for k in n:
				c.open_breach(first + k, -1, null)
			got.append(_half_ticks(c, first, s.hull_max, kind == 2))
			_retire(s)
		if got.size() == 3:
			seen += " %s %s" % [hid, str(got)]
			if got != HALF_TICKS[hid]:
				what += " %s %s, want %s;" % [hid, str(got), str(HALF_TICKS[hid])]
	if seen != "":
		print("crew_air_check: INFO half_table ticks [one, flank, fire]:%s" % seen)
	_case(what == "", "half_table", what)

## The sum of the four shield zones of ship `s`.
func _shield_sum(s: Ship) -> float:
	var sum := 0.0
	for v in s.shields.values:
		sum += v
	return sum

## One full beam tick and one burst end of gun `m` of ship `s` on ship `t`:
## [damage to the shields, energy spent, rest].
func _ion_readings(s: Ship, m: WeaponMount, t: Ship) -> Array:
	t.shields.fill()
	s.energy.fill()
	m.beam_off = 0.0
	m.beam_on = 1.0
	var shields := _shield_sum(t)
	var energy := s.energy.value
	m.update(DT, t.global_position, true, s.fire_mult, s.dmg_mult, s.range_mult, s.energy)
	var dmg := shields - _shield_sum(t)
	var spent := energy - s.energy.value
	m.beam_on = DT * 0.5
	m.update(DT, t.global_position, true, s.fire_mult, s.dmg_mult, s.range_mult, s.energy)
	return [dmg, spent, m.beam_off]

## 24: a thin crew lengthens the ion beam's rest, never its damage or its energy.
func _ion_rest(s: Ship, c) -> String:
	var gun: WeaponMount = null
	for m: WeaponMount in s.mounts:
		if m.weapon_id == "ion_cannon":
			gun = m
	if gun == null:
		return "no ion cannon"
	var t := _launch("destroyer", "on", 0)
	if t == null:
		return "no ship destroyer"
	t.global_position = s.global_position + Vector2(700.0, 0.0)
	world.registry.rebuild_hashes()
	var whole := _ion_readings(s, gun, t)
	c.set_alive(int(c.full) / 10)
	_ticks(s, 1)
	var thin := _ion_readings(s, gun, t)
	_retire(t)
	var ok: bool = float(whole[0]) > 0.0 and float(whole[1]) > 0.0 \
		and is_equal_approx(float(thin[0]), float(whole[0])) and is_equal_approx(float(thin[1]), float(whole[1])) \
		and is_equal_approx(float(whole[2]), 4.0) and absf(float(thin[2]) - float(whole[2]) / THIN_WORK) <= 0.001
	return "" if ok else "[damage, energy, rest] whole %s, thin %s" % [str(whole), str(thin)]

## Ship `s` flown three ways, each from a still ship facing east with its engines straight:
## [turned in a second to the mouse, side speed after one strafe tick, turned in half a second of kick].
func _moves(s: Ship) -> Array:
	var out: Array = []
	for way in 3:
		for field: String in ["rotation", "ang_vel", "swivel", "toe", "brake_t", "throttle", "swivel_hold_t"]:
			s.set(field, 0.0)
		s.velocity = Vector2.ZERO
		s.engine_help = false
		s.controls.forward = 0.0
		s.controls.strafe = 0.0 if way == 0 else 1.0
		if way == 1:
			s.kick_keys = false
		elif way == 2:
			s.kick_keys = true
		if way < 2:
			s.controls.face_point = s.global_position + (Vector2(0.0, 1000.0) if way == 0 else Vector2(1000.0, 0.0))
		for i in [60, 1, 30][way]:
			ShipFlight.fly(s, DT)
		out.append(absf(s.velocity.dot(Util.starboard_of(s.rotation))) if way == 1 else absf(s.rotation))
	s.controls.strafe = 0.0
	return out

## 25: a thin crew turns, side-slips and kicks more slowly.
func _turn_side(s: Ship, c) -> String:
	s.recompute_stats()
	var whole := _moves(s)
	c.set_alive(int(c.full) / 10)
	_ticks(s, 1)
	s.recompute_stats()
	var thin := _moves(s)
	var ok := true
	for k in 3:
		ok = ok and float(whole[k]) > 0.0 and float(thin[k]) > 0.0
	ok = ok and float(thin[0]) <= 0.75 * float(whole[0]) and float(thin[2]) <= 0.75 * float(whole[2])
	ok = ok and absf(float(thin[1]) / maxf(float(whole[1]), 0.000001) - THIN_WORK) <= 0.001
	return "" if ok else "[turned, side, kicked] whole %s, thin %s" % [str(whole), str(thin)]

## 26: a thin crew and two dead pods together leave a tenth of the main thrust, under EMP less.
func _thrust_floor(s: Ship, c) -> String:
	if s.parts == null or s.parts.index_of("pod_l") < 0 or s.parts.index_of("pod_r") < 0:
		return "no two pods"
	s.recompute_stats()
	var n := s.f_accel
	for id: String in ["pod_l", "pod_r"]:
		var i := s.parts.index_of(id)
		s.parts.hp[i] = 0
		s.parts.offline[i] = 1
		s.parts.since[i] = s.parts.tick_n
	c.set_alive(1)
	s.sim_update(DT)
	var floored := s.f_accel
	s.emp_t = 10.0
	s.recompute_stats()
	var jammed := s.f_accel
	if absf(floored - 0.10 * n) <= 0.001 * n and absf(jammed - 0.035 * n) <= 0.001 * n:
		return ""
	return "whole %f, floored %f (want %f), under EMP %f (want %f)" % [n, floored, 0.10 * n, jammed, 0.035 * n]

## The crew record of `c` as one text.
func _record(c) -> String:
	return "%d:%d:%s:%s:%d" % [c.alive, c.air, str(Array(c.open)), str(c.lost_by), c.zero_tick]

## 27: two ships given the same breach, hits and ticks keep the same records.
func _replay_same(a: Ship, ca) -> String:
	var b := _launch("battlecruiser", "on")
	var cb = null if b == null else b.get("air_crew")
	if cb == null:
		_retire(b)
		return "no second crewed battlecruiser"
	b.parts = null
	_breach(a, 0)
	_breach(b, 0)
	var list_a: Array = []
	var list_b: Array = []
	for round_n in range(1, 601):
		_ticks(a, 1)
		_ticks(b, 1)
		if round_n % 90 == 0:
			_hit(a, 0, 420.0, 1000.0)
			_hit(b, 0, 420.0, 1000.0)
		if round_n == 300:
			ca.air = 0
			cb.air = 0
		if round_n % 60 == 0:
			list_a.append(_record(ca))
			list_b.append(_record(cb))
	_retire(b)
	if list_a == list_b and int(ca.alive) < int(ca.full) and int(ca.air) == 0:
		return ""
	return "first %s, second %s" % [str(list_a), str(list_b)]

## 28: the drain is capped at the crew left before it is shared (15 thousandths go 8 and 7), and then stops.
func _drain_cap(s: Ship, c) -> String:
	c.open_breach(0, 1, null)
	c.open_breach(1, 2, null)
	var was := [int(c.lost_by[1]), int(c.lost_by[2])]
	c.air = 0
	c.set_alive(15)
	_ticks(s, 1)
	var gains := [int(c.lost_by[1]) - was[0], int(c.lost_by[2]) - was[1]]
	var steps: int = c.steps
	_ticks(s, 600)
	if gains == [8, 7] and int(c.steps) == steps:
		return ""
	return "gains %s (want [8, 7]), %d drain steps with no crew" % [str(gains), int(c.steps) - steps]

## Put part `i` of ship `s` out.
func _part_out(s: Ship, i: int) -> void:
	s.parts.hp[i] = 0
	s.parts.offline[i] = 1
	s.parts.since[i] = s.parts.tick_n

## 29: a zero check that sees the crew number it saw last does nothing.
func _zero_unchanged(s: Ship, c) -> String:
	if s.parts == null:
		return "no parts"
	c.note_zero(s.parts, s.armour, 5)
	for j in s.armour.count:
		s.armour.a_hp[j] = 0
	for i in s.parts.count():
		_part_out(s, i)
	c.note_zero(s.parts, s.armour, 6)
	var same: int = c.zero_tick
	c.set_alive(int(c.alive) - 1)
	c.note_zero(s.parts, s.armour, 7)
	if same == -1 and int(c.zero_tick) == 7:
		return ""
	return "zero tick %d with the same crew (want -1), then %d (want 7)" % [same, c.zero_tick]

## "" when a computer pilot of ship `s`, moving ahead at 150, plans with the braking power `brake`
## and the turn rate `turn`, else what it planned.
func _planned(s: Ship, brake: float, turn: float) -> String:
	s.velocity = Vector2.from_angle(s.rotation) * 150.0
	var flight := PilotAI.new(world, s.profile).flight
	var got := Vector2(flight.line_stop_distance(s), flight.line_quarter_turn_s(s))
	var want := Vector2(150.0 * 150.0 / (2.0 * brake) + 150.0 * s.f_brake_lag, (PI / 2.0) / turn)
	return "" if got.distance_to(want) <= 0.01 else "stop and quarter turn %s, want %s" % [str(got), str(want)]

## 30: a computer pilot of a crewed ship plans its braking and quarter turn with the ship's real numbers.
func _plan_thin(s: Ship, c) -> String:
	for id: String in ["pod_l", "pod_r"]:
		if s.parts == null or s.parts.index_of(id) < 0:
			return "no two pods"
		_part_out(s, s.parts.index_of(id))
	c.set_alive(1)
	_ticks(s, 1)
	s.recompute_stats()
	var turn := s.f_turn * (1.0 - s.f_bleed)
	if s.f_brake >= 40.0 or turn >= 0.05:
		return "the floors are not reached: brake %f, turn %f" % [s.f_brake, turn]
	return _planned(s, s.f_brake, turn)

## 31 (control): with the switch off the plan keeps its floors of 40 and 0.05.
func _case_plan_off() -> void:
	var s := _launch("battlecruiser", "off")
	if s == null:
		_case(false, "plan_off", "no ship battlecruiser")
		return
	s.f_brake = 10.0
	s.f_turn = 0.01
	var what := _planned(s, 40.0, 0.05)
	_case(what == "", "plan_off", what)
	_retire(s)

## Knock out one starboard battery gun of `s` and put a starboard battery beam at rest: the ready
## count before and after, or [] when the side has no such pair.
func _ready_drop(s: Ship) -> Array:
	var gun := -1
	var beam: WeaponMount = null
	for i in s.mounts.size():
		var m: WeaponMount = s.mounts[i]
		if m.battery and signf(m.offset.y) == 1.0:
			if m.is_beam:
				beam = m
			else:
				gun = i
	if gun < 0 or beam == null or s.parts == null:
		return []
	var before := PilotCombat.battery_ready(s, 1.0)
	_part_out(s, s.parts.mount_part[gun])
	beam.beam_off = 3.0
	return [before, PilotCombat.battery_ready(s, 1.0)]

## 32: on a crewed ship a knocked-out gun and a resting beam do not count as ready.
func _ready_thin(s: Ship, _c) -> String:
	var got := _ready_drop(s)
	if not got.is_empty() and int(got[1]) == int(got[0]) - 2:
		return ""
	return "ready before and after %s, want two fewer" % str(got)

## 33 (control): with the switch off a knocked-out gun is not ready, and a resting beam still is.
func _case_ready_off() -> void:
	var s := _launch("battlecruiser", "off")
	var got := [] if s == null else _ready_drop(s)
	var t := _launch("battlecruiser", "off")
	var rest := []
	if t != null:
		rest.append(PilotCombat.battery_ready(t, 1.0))
		for m: WeaponMount in t.mounts:
			if m.battery and m.is_beam and signf(m.offset.y) == 1.0:
				m.beam_off = 3.0
		rest.append(PilotCombat.battery_ready(t, 1.0))
	_case(not got.is_empty() and int(got[1]) == int(got[0]) - 1 and rest.size() == 2 and rest[0] == rest[1], "ready_off", "knocked %s, beam at rest %s, want one fewer and no fewer" % [str(got), str(rest)])
	_retire(s)
	_retire(t)

## 34, 35: "No cooldowns" clears a gun's wait that a thin crew made long enough to count, and a beam's rest.
func _reset(s: Ship, c) -> String:
	c.set_alive(int(c.full) / 2)
	_ticks(s, 1)
	for m: WeaponMount in s.mounts:
		m.cd = 1.0 if m.weapon_id == "flak_battery" else m.cd
		m.beam_off = 3.0 if m.is_beam else m.beam_off
	var was := world.human
	world.human = s.profile
	PracticeActions.reset_cooldowns(world)
	world.human = was
	var left := s.mounts.filter(func(m: WeaponMount) -> bool: return m.beam_off > 0.0 or (m.weapon_id == "flak_battery" and m.cd > 0.0))
	return "" if left.is_empty() else "%d guns and beams still wait after the reset" % left.size()
