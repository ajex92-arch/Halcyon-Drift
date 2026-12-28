extends Node
## WHAT THIS IS: the check of the damage model's first half: with the rule variant damage_model "on"
## every pilot hull carries parts (the eight new lists), and the ship function meter (ShipMeter) reads
## them as numbers; with it "off" nothing changes. It prints one line per case ("PASS name" or
## "FAIL name: what") and then "damage_model_check: N checks, K failures" (and, only when K is 0,
## "damage_model_check: 0 failures"). N is 30: another number is a failure of the check itself.
##
## HOW IT WORKS: it builds the normal match, freezes it and launches real ships, setting the rule
## variant before each launch. Gun firing, the torpedo run and the hits are driven by hand
## (Ship._weapons, Ship._requests, Unit.take_hit). It names no new class by type and loads the meter
## only through ResourceLoader, so on a build without them it prints FAIL lines and still ends.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=damage_model_check
##
## WHO USES IT: main.gd loads it for --test=damage_model_check. It only hurts ships of a frozen match
## that is thrown away.

## Where the meter lives.
const METER_PATH := "res://scripts/data/ship_meter.gd"
## The hulls that carry parts only with the rule variant on, in the order of the cases.
const NEW_HULLS := ["scout", "fighter", "lance", "bomber", "bomber_light", "bomber_heavy", "logistics", "support"]
## The hulls that carry parts whatever the variant says.
const BIG_HULLS := ["flak", "ion", "destroyer", "battlecruiser"]
## The part ids each new hull must have, in order.
const WANT_IDS := {
	"scout": ["m0", "engine", "booster", "cockpit"],
	"fighter": ["m0", "engine", "booster", "cockpit"],
	"lance": ["m0", "engine", "booster", "cockpit"],
	"bomber_light": ["m0", "engine", "booster", "cockpit"],
	"bomber": ["m0", "m1", "engine", "cockpit"],
	"bomber_heavy": ["m0", "m1", "m2", "engine", "cockpit"],
	"logistics": ["m0", "pod_l", "pod_r", "sensor"],
	"support": ["m0", "pod_l", "pod_r", "sensor"],
}
## The names of the four readings.
const KEYS := ["mobility", "firepower", "survival", "function"]
## One tick in seconds.
const DT := 1.0 / 60.0

## The running match (set by setup()).
var world: World
## How many cases were run.
var checks := 0
## How many went wrong.
var failures := 0
## The ship's home spot (set by setup()).
var _home := Vector2.ZERO
## The ShipMeter script, or null when this build has none.
var _meter = null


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
		print("damage_model_check: PASS %s" % case_name)
	else:
		failures += 1
		print("damage_model_check: FAIL %s: %s" % [case_name, what])


## Run the thirty cases, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	var had := Game.variants.has("damage_model")
	var was = Game.variants.get("damage_model", null)
	if ResourceLoader.exists(METER_PATH):
		_meter = load(METER_PATH)
	_case_off_new_none()
	_case_off_big_lists()
	for hid: String in NEW_HULLS:
		_case_parts(hid)
	_case_on_big_unchanged()
	_case_parts_switch_off()
	_case_engine_states()
	_case_booster_states()
	_case_gun_states()
	_case_torpedo_gun_out()
	_case_cockpit_only_meter()
	_case_corvette_captain()
	_case_no_aim_no_rings()
	_case_hit_same_hull()
	_case_meter_loads()
	_case_meter_whole_one()
	_case_meter_nothing_zero()
	_case_meter_fighter_hand()
	_case_meter_logistics_hand()
	_case_meter_never_rises()
	_case_meter_crew_share()
	_case_meter_reads_only()
	_case_meter_no_parts_empty()
	_case_meter_tail_gun()
	if had:
		Game.variants["damage_model"] = was
	else:
		Game.variants.erase("damage_model")
	print("damage_model_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("damage_model_check: 0 failures")
	get_tree().quit()


## Launch a pilot ship of hull `hid` for `team` with the rule variant damage_model set to `mode`
## ("on" or "off") at the ship's making, standing at home facing east.
func _launch(hid: String, mode: String, team: int = 1) -> Ship:
	Game.variants["damage_model"] = mode
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	s.global_position = _home
	s.rotation = 0.0
	s.velocity = Vector2.ZERO
	world.registry.rebuild_hashes()
	return s


## Put ship `s` away and make it dead so nothing looks at it again.
func _retire(s: Ship) -> void:
	s.global_position = Vector2(-5000.0, -5000.0)
	s.alive = false


## The ids of the parts `p`, in row order.
func _ids(p) -> Array:
	var out: Array = []
	for i in int(p.count()):
		out.append(String((p.rows[i] as Dictionary)["id"]))
	return out


## The full health of part `i` of the parts `p`.
func _full(p, i: int) -> int:
	return int((p.rows[i] as Dictionary)["hp_max"])


## Set part `i` of the parts `p` to state `st` (0 whole, 1 hurt, 2 out).
func _put(p, i: int, st: int) -> void:
	if st == 0:
		p.hp[i] = _full(p, i)
		p.offline[i] = 0
	elif st == 1:
		p.hp[i] = _full(p, i) / 4
		p.offline[i] = 0
	else:
		p.hp[i] = 0
		p.offline[i] = 1
		p.since[i] = int(p.tick_n)


## Set the part with id `id` of ship `s` to state `st`; false when the ship has no such part.
func _put_id(s: Ship, id: String, st: int) -> bool:
	var p = s.get("parts")
	if p == null:
		return false
	var i := int(p.index_of(id))
	if i < 0:
		return false
	_put(p, i, st)
	return true


## Empty every shield zone of ship `s`.
func _no_shields(s: Ship) -> void:
	for z in 4:
		s.shields.values[z] = 0.0


## 1: with the variant off, none of the eight hulls has parts.
func _case_off_new_none() -> void:
	var bad := ""
	for hid: String in NEW_HULLS:
		var s := _launch(hid, "off")
		if s.get("parts") != null:
			bad += " " + hid
		_retire(s)
	_case(bad == "", "off-new-none", "parts with the variant off on:%s" % bad)


## 2: with the variant off, the four big hulls carry the lists ShipParts.build() makes.
func _case_off_big_lists() -> void:
	var bad := ""
	for hid: String in BIG_HULLS:
		var s := _launch(hid, "off")
		var p = s.get("parts")
		var rows: Array = ShipParts.build(hid, s.armour)
		var want: Array = []
		for row: Dictionary in rows:
			want.append(String(row["id"]))
		if p == null or int(p.count()) != rows.size() or _ids(p) != want:
			bad += " " + hid
		_retire(s)
	_case(bad == "", "off-big-lists", "the list differs on:%s" % bad)


## 3 to 10: with the variant on, hull `hid` has exactly its list of parts.
func _case_parts(hid: String) -> void:
	var s := _launch(hid, "on")
	var p = s.get("parts")
	var what := ""
	if p == null:
		what = "no parts"
	else:
		var got := _ids(p)
		if got != WANT_IDS[hid]:
			what = "ids %s" % str(got)
		for i in int(p.count()):
			var row: Dictionary = p.rows[i]
			if int(row["sec"]) < 0 or int(row["cls"]) == 0 or int(p.hp[i]) != _full(p, i):
				what += " bad row %s" % String(row["id"])
		var big = p.get("big")
		if typeof(big) != TYPE_BOOL or big:
			what += " big is %s" % str(big)
	_case(what == "", "parts-%s" % hid, what)
	_retire(s)


## 11: the four big hulls have the same ids and health with the variant on as with it off.
func _case_on_big_unchanged() -> void:
	var bad := ""
	for hid: String in BIG_HULLS:
		var off := _launch(hid, "off")
		var on := _launch(hid, "on")
		var a = off.get("parts")
		var b = on.get("parts")
		if a == null or b == null or _ids(a) != _ids(b):
			bad += " " + hid
		else:
			for i in int(a.count()):
				if _full(a, i) != _full(b, i):
					bad += " %s:%d" % [hid, i]
		_retire(off)
		_retire(on)
	_case(bad == "", "on-big-unchanged", "differs on:%s" % bad)


## 12: the parts switch off wins over the variant.
func _case_parts_switch_off() -> void:
	var had := Game.options.has("parts")
	var was = Game.options.get("parts", null)
	Game.options["parts"] = "off"
	var f := _launch("fighter", "on")
	var bc := _launch("battlecruiser", "on")
	var fighter_none: bool = f.get("parts") == null
	var big_none: bool = bc.get("parts") == null
	_retire(f)
	_retire(bc)
	if had:
		Game.options["parts"] = was
	else:
		Game.options.erase("parts")
	_case(fighter_none and big_none, "parts-switch-off-wins", "fighter none %s, battlecruiser none %s" % [fighter_none, big_none])


## 13: a Fighter's one engine costs thrust, speed and turning by its state.
func _case_engine_states() -> void:
	var s := _launch("fighter", "on")
	var what := ""
	var p = s.get("parts")
	if p == null or int(p.index_of("engine")) < 0:
		what = "no engine part"
	else:
		s.recompute_stats()
		var whole := [s.f_accel, s.f_max, s.f_turn, s.f_reverse, s.f_strafe]
		var factors := {1: [0.7, 0.85, 0.85], 2: [0.2, 0.6, 0.6]}
		for st: int in factors:
			_put_id(s, "engine", st)
			s.recompute_stats()
			var f: Array = factors[st]
			var got := [s.f_accel, s.f_max, s.f_turn, s.f_reverse, s.f_strafe]
			var want := [whole[0] * f[0], whole[1] * f[1], whole[2] * f[2], whole[3], whole[4]]
			for k in 5:
				if not is_equal_approx(got[k], want[k]):
					what += " state %d number %d: %f, want %f" % [st, k, got[k], want[k]]
	_case(what == "", "engine-states", what)
	_retire(s)


## 14: a Scout's booster: boost while it works or is hurt, none while it is out.
func _case_booster_states() -> void:
	var s := _launch("scout", "on")
	var what := ""
	var p = s.get("parts")
	if p == null or int(p.index_of("booster")) < 0:
		what = "no booster part"
	else:
		s.recompute_stats()
		var top := s.f_max
		for st in 3:
			_put_id(s, "booster", st)
			s.recompute_stats()
			if s.can_boost != (st != 2):
				what += " state %d can_boost %s" % [st, s.can_boost]
			if not is_equal_approx(s.f_max, top):
				what += " state %d f_max changed" % st
	_case(what == "", "booster-states", what)
	_retire(s)


## Hold the trigger of ship `s` for 60 ticks; returns how many rounds appeared.
func _fire(s: Ship) -> int:
	var before := world.projectiles.count()
	s.controls.fire = true
	s.controls.aim_point = s.global_position + Vector2(3000.0, 0.0)
	for _t in 60:
		s.energy.value = s.energy.max_value
		s._weapons(DT)
	s.controls.fire = false
	return world.projectiles.count() - before


## 15: a Fighter's gun fires whole, reads hurt and fires nothing when out.
func _case_gun_states() -> void:
	var s := _launch("fighter", "on")
	var what := ""
	var p = s.get("parts")
	if p == null or int(p.index_of("m0")) < 0:
		what = "no gun part"
	else:
		var whole_state := int(p.mount_state(0))
		var whole_shots := _fire(s)
		_put_id(s, "m0", 1)
		var hurt_state := int(p.mount_state(0))
		_put_id(s, "m0", 2)
		var out_state := int(p.mount_state(0))
		var out_shots := _fire(s)
		if whole_state != 0 or whole_shots <= 0 or hurt_state != 1 or out_state != 2 or out_shots != 0:
			what = "states %d %d %d, rounds whole %d, out %d" % [whole_state, hurt_state, out_state, whole_shots, out_shots]
	_case(what == "", "gun-states", what)
	_retire(s)


## Press the buttons of ship `s` for `n` ticks with the trigger held or not.
func _press(s: Ship, fire: bool, n: int) -> void:
	s.controls.fire = fire
	for _t in n:
		s._requests()


## 16: a torpedo gun that is out starts no run, ends a going one and needs a new press after.
func _case_torpedo_gun_out() -> void:
	var whole := _launch("bomber", "on")
	var broken := _launch("bomber", "on")
	var what := ""
	var p = broken.get("parts")
	if p == null or int(p.index_of("m0")) < 0 or broken.run_mount == null:
		what = "no torpedo gun part"
	else:
		_press(whole, true, 1)
		if not whole.run_mount.run.on:
			what += " a whole gun starts no run;"
		_put_id(broken, "m0", 2)
		_press(broken, true, 3)
		if broken.run_mount.run.on or broken.run_locked():
			what += " a broken gun starts a run;"
		_put_id(broken, "m0", 0)
		_press(broken, false, 1)
		_press(broken, true, 1)
		if not broken.run_mount.run.on:
			what += " a repaired gun starts no run on a new press;"
		_put_id(broken, "m0", 2)
		_press(broken, true, 3)
		if broken.run_mount.run.on or broken.run_locked():
			what += " a run goes on with the gun out;"
		_put_id(broken, "m0", 0)
		_press(broken, true, 3)
		if broken.run_mount.run.on:
			what += " a run starts by itself after the repair;"
		_press(broken, false, 1)
		_press(broken, true, 1)
		if not broken.run_mount.run.on:
			what += " no run on a new press after the repair;"
		whole.controls.fire = false
		broken.controls.fire = false
	_case(what == "", "torpedo-gun-out", what)
	_retire(whole)
	_retire(broken)


## 17: a Fighter's cockpit does nothing to how it flies or fires.
func _case_cockpit_only_meter() -> void:
	var s := _launch("fighter", "on")
	var what := ""
	var p = s.get("parts")
	if p == null or int(p.index_of("cockpit")) < 0:
		what = "no cockpit part"
	else:
		s.recompute_stats()
		var whole := [s.f_accel, s.f_max, s.f_turn, s.can_boost]
		_put_id(s, "cockpit", 2)
		s.recompute_stats()
		var got := [s.f_accel, s.f_max, s.f_turn, s.can_boost]
		if got != whole or int(p.mount_state(0)) != 0:
			what = "numbers %s, whole %s, gun state %d" % [str(got), str(whole), int(p.mount_state(0))]
	_case(what == "", "cockpit-only-meter", what)
	_retire(s)


## 18: no captain hold for a corvette's pod; the hold of a Battlecruiser stays.
func _case_corvette_captain() -> void:
	var small := _launch("logistics", "on")
	var big := _launch("battlecruiser", "on")
	var what := ""
	if not _put_id(small, "pod_l", 2) or not _put_id(big, "pod_l", 2):
		what = "no left pod"
	else:
		var a = small.get("parts")
		var b = big.get("parts")
		if a.captain_holds() or not b.captain_holds():
			what = "corvette holds %s, battlecruiser holds %s" % [a.captain_holds(), b.captain_holds()]
	_case(what == "", "corvette-captain", what)
	_retire(small)
	_retire(big)


## 19: a computer Fighter aims at no part of a small target and the player sees no rings on it.
func _case_no_aim_no_rings() -> void:
	var fighter := _launch("fighter", "on", 1)
	var corvette := _launch("logistics", "on", 1)
	var bc := _launch("battlecruiser", "on", 1)
	var attacker := _launch("fighter", "on", 0)
	fighter.global_position = _home + Vector2(0.0, 600.0)
	corvette.global_position = _home + Vector2(0.0, -600.0)
	attacker.global_position = _home + Vector2(-1500.0, 0.0)
	var targets := [fighter, corvette, bc]
	for t: Ship in targets:
		_no_shields(t)
	var what := ""
	for t: Ship in [fighter, corvette]:
		if t.get("parts") == null:
			what += " %s has no parts;" % t.hull_id
	if what == "":
		for t: Ship in targets:
			var delta: Vector2 = PilotAI.new(world, attacker.profile).targeting.part_delta(attacker, t)
			var rings: Array = PartRings.rings(t, t.team)
			if t == bc:
				if delta == Vector2.ZERO or rings.is_empty():
					what += " battlecruiser delta %s, rings %d;" % [str(delta), rings.size()]
			elif delta != Vector2.ZERO or PartRings.visible_to(t.team, t) or not rings.is_empty():
				what += " %s delta %s, rings %d;" % [t.hull_id, str(delta), rings.size()]
	_case(what == "", "no-aim-no-rings", what)
	for t: Ship in targets:
		_retire(t)
	_retire(attacker)


## A cannon hit of 5.5 on the nose of ship `s`.
func _nose_hit(s: Ship) -> float:
	var d := DamageInfo.new()
	d.amount = 5.5
	d.strength = 5.5
	d.kind = Rules.W_BOLT
	var at := s.global_position + Vector2(s.radius, 0.0).rotated(s.rotation)
	d.from_pos = at
	d.impact = at
	d.pierce = 1.0
	return s.take_hit(d, 5.5)


## 20: parts on a Fighter take nothing away from what its armour takes and the hit answers. (Its hull is the picture of
## what works since the death by function, so it is not the switch-off hull.)
func _case_hit_same_hull() -> void:
	var off := _launch("fighter", "off")
	var on := _launch("fighter", "on")
	_no_shields(off)
	_no_shields(on)
	var what := ""
	var p = on.get("parts")
	if off.get("parts") != null:
		what = "a switch-off Fighter has parts"
	elif p == null or int(p.index_of("cockpit")) < 0:
		what = "no cockpit part"
	else:
		for i in 12:
			var a := _nose_hit(off)
			var b := _nose_hit(on)
			if a != b or off.armour.a_hp != on.armour.a_hp:
				what += " hit %d differs;" % (i + 1)
		var c := int(p.index_of("cockpit"))
		if int(p.hp[c]) >= _full(p, c):
			what += " the cockpit lost no health;"
	_case(what == "", "hit-same-hull", what)
	_retire(off)
	_retire(on)


## True when the meter is in this build.
func _has_meter() -> bool:
	if _meter == null:
		return false
	for m: Dictionary in _meter.get_script_method_list():
		if String(m["name"]) == "read":
			return true
	return false


## The readings of ship `s`, all four -1 when the meter gives none.
func _read(s: Ship, share: float = 1.0) -> Dictionary:
	var r: Dictionary = _meter.read(s, share)
	if r.is_empty():
		return {"mobility": -1.0, "firepower": -1.0, "survival": -1.0, "function": -1.0}
	return r


## Say how the readings `r` differ from the four numbers `want`, "" when they match.
func _differs(r: Dictionary, want: Array) -> String:
	for k in 4:
		if not is_equal_approx(float(r[KEYS[k]]), float(want[k])):
			return "read %s, want %s" % [str(r), str(want)]
	return ""


## 21: the meter script loads and has read().
func _case_meter_loads() -> void:
	_case(_has_meter(), "meter-loads", "no ship_meter.gd with read()")


## 22: a whole ship reads 1 on all four.
func _case_meter_whole_one() -> void:
	var what := "" if _has_meter() else "no meter"
	if what == "":
		for hid: String in NEW_HULLS + BIG_HULLS:
			var s := _launch(hid, "on")
			var r := _read(s)
			for key: String in KEYS:
				if float(r[key]) != 1.0:
					what += " %s %s %f;" % [hid, key, float(r[key])]
			_retire(s)
	_case(what == "", "meter-whole-one", what)


## 23: a ship with every part out and no armour reads 0 on all four.
func _case_meter_nothing_zero() -> void:
	var what := "" if _has_meter() else "no meter"
	if what == "":
		for hid: String in NEW_HULLS + BIG_HULLS:
			var s := _launch(hid, "on")
			var p = s.get("parts")
			if p == null:
				what += " %s no parts;" % hid
			else:
				for i in int(p.count()):
					_put(p, i, 2)
				for j in s.armour.count:
					s.armour.a_hp[j] = 0
				var r := _read(s)
				for key: String in KEYS:
					if float(r[key]) != 0.0:
						what += " %s %s %f;" % [hid, key, float(r[key])]
			_retire(s)
	_case(what == "", "meter-nothing-zero", what)


## 24: a Fighter worked by hand: engine hurt, cockpit out, one section black.
func _case_meter_fighter_hand() -> void:
	var what := "" if _has_meter() else "no meter"
	if what == "":
		var s := _launch("fighter", "on")
		if not _put_id(s, "engine", 1) or not _put_id(s, "cockpit", 2):
			what = "no parts"
		else:
			s.armour.a_hp[0] = 0
			what = _differs(_read(s), [0.6, 1.0, 0.375, 0.0])
		_retire(s)
	_case(what == "", "meter-fighter-hand", what)


## A logistics corvette with the left pod out, the sensor hurt and two sections black, or null.
func _hurt_logistics() -> Ship:
	var s := _launch("logistics", "on")
	if not _put_id(s, "pod_l", 2) or not _put_id(s, "sensor", 1):
		_retire(s)
		return null
	s.armour.a_hp[0] = 0
	s.armour.a_hp[1] = 0
	return s


## 25: a logistics corvette worked by hand.
func _case_meter_logistics_hand() -> void:
	var what := "" if _has_meter() else "no meter"
	if what == "":
		var s := _hurt_logistics()
		if s == null:
			what = "no parts"
		else:
			what = _differs(_read(s), [0.5, 0.9, 2.0 / 3.0, 0.6516667])
			_retire(s)
	_case(what == "", "meter-logistics-hand", what)


## True when some reading of `after` is above the same one of `before`.
func _rose(before: Dictionary, after: Dictionary) -> bool:
	for key: String in KEYS:
		if float(after[key]) > float(before[key]) + 0.000001:
			return true
	return false


## 26: no part that gets worse and no section that turns black raises any reading.
func _case_meter_never_rises() -> void:
	var what := "" if _has_meter() else "no meter"
	if what == "":
		for hid: String in NEW_HULLS + BIG_HULLS:
			var s := _launch(hid, "on")
			var p = s.get("parts")
			if p == null:
				what += " %s no parts;" % hid
				_retire(s)
				continue
			var whole := _read(s)
			for i in int(p.count()):
				_put(p, i, 1)
				var hurt := _read(s)
				_put(p, i, 2)
				var out := _read(s)
				_put(p, i, 0)
				if _rose(whole, hurt) or _rose(hurt, out):
					what += " %s part %d;" % [hid, i]
			for j in s.armour.count:
				var full: int = s.armour.a_hp[j]
				s.armour.a_hp[j] = 0
				if _rose(whole, _read(s)):
					what += " %s section %d;" % [hid, j]
				s.armour.a_hp[j] = full
			_retire(s)
	_case(what == "", "meter-never-rises", what)


## 27: the crew share scales "function" only.
func _case_meter_crew_share() -> void:
	var what := "" if _has_meter() else "no meter"
	if what == "":
		var s := _hurt_logistics()
		if s == null:
			what = "no parts"
		else:
			var all := _read(s)
			var half := _read(s, 0.5)
			if float(all["function"]) <= 0.0 or not is_equal_approx(float(half["function"]), float(all["function"]) * 0.5):
				what = "function %f, at half crew %f" % [float(all["function"]), float(half["function"])]
			for k in 3:
				if float(half[KEYS[k]]) != float(all[KEYS[k]]):
					what += " %s changed" % KEYS[k]
			_retire(s)
	_case(what == "", "meter-crew-share", what)


## 28: reading writes nothing to the ship.
func _case_meter_reads_only() -> void:
	var what := "" if _has_meter() else "no meter"
	if what == "":
		var s := _hurt_logistics()
		if s == null:
			what = "no parts"
		else:
			var p = s.get("parts")
			var before := [p.hp.duplicate(), p.offline.duplicate(), s.armour.a_hp.duplicate(), s.hull, s.alive]
			_read(s)
			var after := [p.hp.duplicate(), p.offline.duplicate(), s.armour.a_hp.duplicate(), s.hull, s.alive]
			if before != after:
				what = "the ship changed"
			_retire(s)
	_case(what == "", "meter-reads-only", what)


## 29: with the variant off a Fighter has no readings.
func _case_meter_no_parts_empty() -> void:
	var what := "" if _has_meter() else "no meter"
	if what == "":
		var s := _launch("fighter", "off")
		var r: Dictionary = _meter.read(s)
		if not r.is_empty():
			what = "read %s" % str(r)
		_retire(s)
	_case(what == "", "meter-no-parts-empty", what)


## 30: a bomber without its big gun keeps only the small weight of its tail guns.
func _case_meter_tail_gun() -> void:
	var what := "" if _has_meter() else "no meter"
	if what == "":
		var s := _launch("bomber", "on")
		var h := _launch("bomber_heavy", "on")
		if not _put_id(s, "m0", 2) or not _put_id(h, "m0", 2):
			what = "no parts"
		else:
			what = _differs(_read(s), [1.0, 0.2, 1.0, 0.6])
			var heavy := float(_read(h)["firepower"])
			if not is_equal_approx(heavy, 4.0 / 12.0):
				what += " heavy bomber firepower %f" % heavy
		_retire(s)
		_retire(h)
	_case(what == "", "meter-tail-gun", what)
