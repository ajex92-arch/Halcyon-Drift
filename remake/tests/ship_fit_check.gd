extends Node
## WHAT THIS IS: the check that real ships, built through Fit, are the ships the old code built.
## Ship.setup() now works the hull's guns out with Fit.apply, ShipStats adds the modules' stats
## through Fit.add_stats and reads the boost flag through Fit.grants_boost, and the ship's and
## the profile's worth come from Fit.value. This check launches a set of ships (every hull
## bare, with its preferred modules, with the PD Module where it fits, with the Boost Cell, and
## the Lance with its two modules in both orders) and compares each with an answer written out
## from the old code, which calls no Fit: the guns, the base gun count, the stat totals, the
## two worths and the boost flag. It also checks the gun swap of a refit (Ship.rebuild_module_mounts),
## that the repair-bay swap is gone, the test switch that leaves the Bomber's rear gun off,
## and that the module count and the utility slots agree.
##
## HOW IT WORKS: it builds the normal match and freezes it (no physics), then launches the ships
## the way WorldHangar.launch() makes them, up to the call that spawns the ship; it sets no driver
## and no pilot state. Each ship is moved away and made dead when its checks are done. It reads
## and changes no other match state, and it uses no randomness and no timing. EXPECTED_CHECKS
## is the number of checks the run must make: 38 ships x 6 (guns, base guns, stats, ship worth,
## profile worth, boost flag) + 6 (the refit swap, 3 hulls x 2) + 2 (the Bomber's rear gun
## switch) + 9 (the switch on every other hull) + 11 (module count, then the utility slots of
## the 10 hulls) + 2 (the repair-bay swap is gone) = 258. A different count is itself a failure,
## so a check that quietly stops running cannot pass.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=ship_fit_check
##
## HOW TO READ THE OUTPUT: a "ship_fit_check: FAIL <what>" line for each difference, then
## "ship_fit_check: N checks, K failures" (and, only when K is 0, "ship_fit_check: 0 failures").
##
## WHO USES IT: main.gd loads it for --test=ship_fit_check; a check list may run it. It launches
## extra ships into the match it builds, so it is only for this check.

## How many checks one run must make (counted from this file: 38 x 6 + 6 + 2 + 9 + 11 + 2).
const EXPECTED_CHECKS := 258
## The eight keys of a gun record.
const MOUNT_KEYS := ["w", "type", "off", "arc", "face", "id", "battery", "idle_boost"]
## The test switch that leaves the Bomber's rear gun off (Game.options).
const TAIL_SWITCH := "no-tail-gun"

## The running match (set by setup()).
var world: World
## Where the ships stand (set by setup()).
var _home := Vector2.ZERO
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0


## main.gd calls this once, right after the World is built. Freeze the match and start the run
## on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_home = Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
	_run.call_deferred()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("ship_fit_check: FAIL %s" % what)


## Run every group, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_group_ships()
	_group_swap()
	_group_tail_switch()
	_group_invariants()
	_group_bay_swap_gone()
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("ship_fit_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("ship_fit_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("ship_fit_check: 0 failures")
	get_tree().quit()


# --- the ships --------------------------------------------------------------------------

## The ships of the set, each as [hull id, module list]: for every hull in order, the bare ship,
## its preferred modules, the PD Module alone where the hull may carry it, the Boost Cell alone,
## and for the Lance both orders of plating and engines.
func _ship_set() -> Array:
	var out: Array = []
	for hull: String in Ships.ORDER:
		out.append([hull, []])
		var pref: Array = Ships.MOD_PREF[hull]
		out.append([hull, pref.duplicate()])
		if Parts.fit_blocker("pd_module", hull) == "":
			out.append([hull, ["pd_module"]])
		out.append([hull, ["boost_cell"]])
		if hull == "lance":
			out.append([hull, ["plating", "engines"]])
			out.append([hull, ["engines", "plating"]])
	return out


## 38 ships x 6 checks, each against the old code's answer.
func _group_ships() -> void:
	for entry: Array in _ship_set():
		var hull: String = entry[0]
		var mods: Array = entry[1]
		var joined := "none" if mods.is_empty() else "+".join(PackedStringArray(mods))
		var tag := "%s %s" % [hull, joined]
		var s := _ship(hull, mods)
		var p := s.profile
		_expect(_snap_equal(_snap(s), _oracle_mounts(hull, mods)), "mounts %s" % tag)
		var own: Array = Ships.HULLS[hull]["mounts"]
		_expect(s.base_mounts == own.size(), "base_mounts %s" % tag)
		_expect(_stats_equal(s.stats, _oracle_stats(p.gear_stats().v, mods)), "stats %s" % tag)
		var worth := _oracle_worth(hull, mods)
		_expect(s.bounty_value() == worth, "bounty %s" % tag)
		_expect(p.hull_value() == worth, "hull_value %s" % tag)
		var want_boost: bool = (bool(Handling.row(hull)["has_boost"]) or mods.has("boost_cell")) and s.emp_t <= 0.0
		_expect(s.can_boost == want_boost, "can_boost %s" % tag)
		_retire(s)


## 6 checks: on three hulls a bare ship that is given the PD Module and refitted holds the guns
## of a ship launched with it, and refitted back holds its own guns again with none extra.
func _group_swap() -> void:
	for hull in ["flak", "destroyer", "support"]:
		var s := _ship(hull, [])
		var stock := _snap(s)
		var fresh := _ship(hull, ["pd_module"])
		var with_pd := _snap(fresh)
		s.modules.assign(["pd_module"])
		s.rebuild_module_mounts()
		_expect(_snap_equal(_snap(s), with_pd), "swap add %s" % hull)
		s.modules.assign([])
		s.rebuild_module_mounts()
		_expect(_snap_equal(_snap(s), stock) and s.mounts.size() == s.base_mounts, "swap remove %s" % hull)
		_retire(s)
		_retire(fresh)


## 11 checks: with the switch off the Bomber has its rear gun; with it on the Bomber has one gun
## and no rear gun; with it on, no other hull's guns change.
func _group_tail_switch() -> void:
	var was: Variant = Game.options.get(TAIL_SWITCH, null)
	Game.options.erase(TAIL_SWITCH)
	var stock := {}
	for hull: String in Ships.ORDER:
		var s := _ship(hull, [])
		stock[hull] = _snap(s)
		if hull == "bomber":
			_expect(s.mounts.size() == 2 and _has_weapon(s, "tail_gun"), "bomber tail gun option off")
		_retire(s)
	Game.options[TAIL_SWITCH] = true
	for hull: String in Ships.ORDER:
		var s := _ship(hull, [])
		if hull == "bomber":
			_expect(s.mounts.size() == 1 and not _has_weapon(s, "tail_gun") and s.base_mounts == 1, "bomber tail gun skipped")
		else:
			_expect(_snap_equal(_snap(s), stock[hull]), "skip option other %s" % hull)
		_retire(s)
	if was == null:
		Game.options.erase(TAIL_SWITCH)
	else:
		Game.options[TAIL_SWITCH] = was


## 11 checks: the module limit is the number of utility slots, and each hull has "util1" and "util2".
func _group_invariants() -> void:
	_expect(Modules.MAX_PER_SHIP == Fit.MODULE_SLOTS.size(), "module slots count")
	for hull: String in Ships.ORDER:
		var ids: Array = []
		var slots: Array = Ships.HULLS[hull]["slots"]
		for slot: Dictionary in slots:
			ids.append(String(slot["id"]))
		_expect(ids.has("util1") and ids.has("util2"), "hull %s util slots" % hull)


## 2 checks: the repair-bay swap is gone: World and its hangar part (WorldHangar) no longer
## have swap_module_in_bay. Each is asked by name (has_method), so this file loads with or without it.
func _group_bay_swap_gone() -> void:
	_expect(not world.has_method("swap_module_in_bay"), "bay swap gone: World still has swap_module_in_bay")
	_expect(not world.hangar.has_method("swap_module_in_bay"), "bay swap gone: WorldHangar still has swap_module_in_bay")


# --- helpers ----------------------------------------------------------------------------

## Launch a ship of hull `hid` with the module list `mods` for team 1, the way
## WorldHangar.launch() makes it up to the spawn call: a fresh docked pilot with no gear, the
## spawner's own ship making, no driver.
func _ship(hid: String, mods: Array) -> Ship:
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), 1, 20 + world.profiles.size(), false)
	p.hull_id = hid
	p.modules.assign(mods)
	world.profiles.append(p)
	var s := world.spawner.spawn_pilot_ship(p, _home, 0.0)
	s.controller = null
	return s


## Put ship `s` away and make it dead.
func _retire(s: Ship) -> void:
	s.global_position = Vector2(-5000.0, -5000.0)
	s.alive = false


## True when ship `s` has a gun of weapon `wid`.
func _has_weapon(s: Ship, wid: String) -> bool:
	for gun: WeaponMount in s.mounts:
		if gun.weapon_id == wid:
			return true
	return false


## The guns of ship `s` as plain records, in order (weapon, mount type, offset, arc and face in
## radians, id, battery, idle boost).
func _snap(s: Ship) -> Array:
	var out: Array = []
	for gun: WeaponMount in s.mounts:
		out.append({
			"w": gun.weapon_id,
			"type": gun.mount_type,
			"off": gun.offset,
			"arc": gun.arc,
			"face": gun.face,
			"id": gun.id,
			"battery": gun.battery,
			"idle_boost": gun.idle_boost,
		})
	return out


## True when two gun lists are the same item by item, all eight keys.
func _snap_equal(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		var x: Dictionary = a[i]
		var y: Dictionary = b[i]
		for k: String in MOUNT_KEYS:
			if not x.has(k) or not y.has(k) or x[k] != y[k]:
				return false
	return true


## The guns the OLD Ship.setup() built for hull `hid` with modules `mods`, written from that
## code and calling no Fit: the hull's own rows in order (the offset, the arc and face in
## radians), then one automatic gun for each module that adds one.
func _oracle_mounts(hid: String, mods: Array) -> Array:
	var def: Dictionary = Ships.HULLS[hid]
	var out: Array = []
	var rows: Array = def["mounts"]
	for m: Dictionary in rows:
		out.append({
			"w": String(m["w"]),
			"type": int(WeaponMount.TYPE_IDS[m["type"]]),
			"off": m["off"],
			"arc": deg_to_rad(float(m["arc"])),
			"face": deg_to_rad(float(m.get("face", 0.0))),
			"id": String(m.get("id", "")),
			"battery": bool(m.get("battery", false)),
			"idle_boost": bool(def.get("side_battery", false)) and String(m["type"]) == "turret",
		})
	var radius := float(def["radius"])
	for mid: String in mods:
		var md: Dictionary = Modules.MODULES[mid]
		if md.has("adds_mount"):
			out.append({
				"w": String(md["adds_mount"]),
				"type": int(WeaponMount.TYPE_IDS["auto"]),
				"off": Vector2(-radius * 0.4, 0),
				"arc": deg_to_rad(180.0),
				"face": deg_to_rad(0.0),
				"id": "",
				"battery": false,
				"idle_boost": false,
			})
	return out


## The stat totals the OLD ShipStats.recompute() Step 1 gave: the pilot's gear, then the stats
## of each module added one at a time in the order of the list, from the module table.
func _oracle_stats(gear: Dictionary, mods: Array) -> StatBlock:
	var sb := StatBlock.new()
	sb.clear()
	sb.add_dict(gear)
	for mid: String in mods:
		sb.add_dict(Modules.MODULES[mid]["stats"])
	return sb


## What the OLD Ship.bounty_value() and PilotProfile.hull_value() added up: the hull's price,
## then each module's price for that hull in the order of the list.
func _oracle_worth(hid: String, mods: Array) -> float:
	var v := float(Ships.HULLS[hid]["price"])
	for mid: String in mods:
		v += Modules.price_for(mid, hid)
	return v


## True when two stat blocks have the same keys in the same order and equal totals.
func _stats_equal(a: StatBlock, b: StatBlock) -> bool:
	if a.v.keys() != b.v.keys():
		return false
	for k in a.v.keys():
		if a.v[k] != b.v[k]:
			return false
	return true
