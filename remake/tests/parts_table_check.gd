extends Node
## WHAT THIS IS: the parity check of the parts table (Parts) against the module list (Modules): the
## eight rows, the price multipliers and the two rules (price on a hull, fit on a hull) must give
## the same answers in both. It prints a "FAIL" line for each difference, then
## "parts_table_check: N checks, K failures" (and, only when K is 0, "parts_table_check: 0 failures").
##
## HOW IT WORKS: it builds the normal match and freezes it, but it reads and changes no match
## state: it is pure data. It compares the two id lists, the number of rows, then for each id the
## seven fields (label, price, blurb, stats, min_size, adds_mount, grants_boost; a field both rows
## lack counts as equal), then the two multiplier lists, then for each id on each hull of Ships.ORDER
## the price and the fit answer. The price check compares the raw base prices as well, so a change
## of less than one credit shows. EXPECTED_CHECKS is the number of checks the run must make: 1 (the
## id lists) + 2 (the row counts) + 8 ids x 7 fields + 1 (the multipliers) + 8 ids x 10 hulls x 2
## (price, fit) + 20 (group (f): the two engine rows built ahead of their sale) + 25 (group (g): the five stat parts) + 20 (group (h): the shop's refusal of the twenty unsold rows) + 1 (group (i): the drift floor) + 15 (group (j): the three utility parts) + 50 (group (k): the ten gun parts) = 351. A different count is itself a failure, so a check that quietly stops
## running cannot pass.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=parts_table_check
##
## WHO USES IT: main.gd loads it for --test=parts_table_check; a check list may run it. It only
## reads two data tables: the match stands still.

## The fields of a row that must agree.
const FIELDS := ["label", "price", "blurb", "stats", "min_size", "adds_mount", "grants_boost"]
## How many checks one run must make (counted from this file: 1 + 2 + 8 x 7 + 1 + 8 x 10 x 2 + 20 + 25 + 20 + 1 + 15 + 50).
const EXPECTED_CHECKS := 351

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0


## main.gd calls this once, right after the World is built. Freeze the match and start the run
## on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("parts_table_check: FAIL %s" % what)


## Run every group, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	# (a) and (b): the id lists and the row counts.
	_expect(Parts.ORDER == Modules.ORDER, "ORDER differs from the module list")
	_expect(Parts.ORDER.size() == 8, "ORDER has %d entries, wanted 8" % Parts.ORDER.size())
	_expect(Parts.ROWS.size() == 32, "ROWS has %d keys, wanted thirty-two (the eight of ORDER, standard, the three Standard core rows, the two engine rows, the five stat parts, the three utility parts and the ten gun parts built ahead of their sale)" % Parts.ROWS.size())
	# (c): every field of every row.
	for id: String in Parts.ORDER:
		var pr: Dictionary = Parts.ROWS[id]
		var mr: Dictionary = Modules.MODULES[id]
		for f: String in FIELDS:
			var has_p := pr.has(f)
			var has_m := mr.has(f)
			_expect(has_p == has_m and (not has_p or pr[f] == mr[f]), "row %s %s" % [id, f])
	# (d): the price multipliers.
	_expect(Parts.PRICE_MUL == Modules.PRICE_MUL, "PRICE_MUL differs from the module list")
	# (e): the price and the fit answer of every part on every hull.
	for id: String in Parts.ORDER:
		for hull: String in Ships.ORDER:
			_expect(Parts.price_for(id, hull) == Modules.price_for(id, hull), "price_for %s %s" % [id, hull])
			_expect(Parts.fit_blocker(id, hull) == Modules.fit_blocker(id, hull), "fit_blocker %s %s" % [id, hull])
	_group_unsold()
	_group_stat_parts()
	_group_shop()
	_group_drift_floor()
	_group_utility_parts()
	_group_gun_parts()
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("parts_table_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("parts_table_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("parts_table_check: 0 failures")
	get_tree().quit()


## Group (f): 20 checks (CS4a slice 1). The two engine rows built ahead of their sale, Interceptor drive and Vector drive: each is a
## row of ROWS that is not in ORDER (no card on the Parts tab) and not for sale; it has its words, the engine kind, size 1, price 130,
## no tonnage yet and no limit; its stats are the plan's starting values and name a gain and a cost; no computer pilot's shopping
## list holds it, on any hull; and fitted to a Fighter's build its stats reach the sum a ship uses. The words and numbers are typed
## here as the check's answer (the plan's starting values; none is a final word).
func _group_unsold() -> void:
	var want := {
		"interceptor_drive": {"label": "Interceptor drive", "blurb": "+12% top speed and acceleration, -10% turn rate.", "stats": {"speed_pct": 0.12, "accel_pct": 0.12, "turn_pct": -0.10}},
		"vector_drive": {"label": "Vector drive", "blurb": "+15% turn rate and drift, -10% top speed.", "stats": {"turn_pct": 0.15, "drift_pct": 0.15, "speed_pct": -0.10}},
	}
	for id: String in want:
		var row: Dictionary = Parts.ROWS.get(id, {})
		_expect(not row.is_empty() and not Parts.ORDER.has(id) and not Parts.for_sale(id), "(f) %s is a row of ROWS, is not in ORDER and is not for sale" % id)
	for id: String in want:
		var row: Dictionary = Parts.ROWS.get(id, {})
		var w: Dictionary = want[id]
		_expect(String(row.get("label", "")) == String(w["label"]) and String(row.get("blurb", "")) == String(w["blurb"]) and String(row.get("kind", "")) == "engine" and int(row.get("size", 0)) == 1 and float(row.get("price", 0.0)) == 130.0 and int(row.get("tonnage", -1)) == 0 and int(row.get("max", -1)) == 0, "(f) %s has its words, the engine kind, size 1, price 130, tonnage 0 and no limit" % id)
	for id: String in want:
		var row: Dictionary = Parts.ROWS.get(id, {})
		var w: Dictionary = want[id]
		_expect(row.get("stats", {}) == w["stats"], "(f) %s stats %s, wanted %s" % [id, str(row.get("stats", {})), str(w["stats"])])
	for id: String in want:
		var row: Dictionary = Parts.ROWS.get(id, {})
		var st: Dictionary = row.get("stats", {})
		var gain := false
		var cost := false
		for k: String in st:
			gain = gain or float(st[k]) > 0.0
			cost = cost or float(st[k]) < 0.0
		_expect(gain and cost, "(f) %s names a gain and a cost in its stats" % id)
	for hid: String in Ships.ORDER:
		var order: Array = PilotShopping.sale_order(hid)
		var leaked: Array = []
		for u: String in Parts.UNSOLD:
			if order.has(u):
				leaked.append(u)
		_expect(leaked.is_empty(), "(f) the computer pilot's shopping list on %s holds no unsold row: %s" % [hid, str(order)])
	for id: String in want:
		var w: Dictionary = want[id]
		var sb := StatBlock.new()
		Fit.add_stats(sb, Fit.build_from_modules("fighter", [id]))
		var ok := true
		for k: String in w["stats"]:
			ok = ok and is_equal_approx(sb.g(k), float(w["stats"][k]))
		_expect(ok, "(f) %s fitted to a Fighter gives its stats to the sum: %s" % [id, str(sb.v)])


## Group (g): 25 checks (CS4a slice 2a). The five stat parts built ahead of their sale: Deep cells and Hot core (the reactor core),
## Bulwark and Rapid (the shield core) and Heavy plating (the armour core). Each is a row of ROWS that is not in ORDER (no card on the
## Parts tab), is named in UNSOLD and is not for sale; it has its words, its core kind, size 1, the price of the old part it stands in
## for, no tonnage yet and no limit; its stats are the plan's starting values (the shield rows' numbers are a guess where the plan gives
## words only) and name a gain and a cost; and fitted to a Fighter's build it lands in the Fighter's slot of its kind, the build has
## no error and its stats reach the sum a ship uses. The words and numbers are typed here as the check's answer (none is a final word).
func _group_stat_parts() -> void:
	var want := {
		"deep_cells": {"label": "Deep cells", "blurb": "+40% energy pool, -15% energy recharge.", "kind": "reactor", "price": 110.0, "stats": {"energy_pct": 0.40, "energy_regen_pct": -0.15}},
		"hot_core": {"label": "Hot core", "blurb": "+30% energy recharge, -20% energy pool.", "kind": "reactor", "price": 110.0, "stats": {"energy_regen_pct": 0.30, "energy_pct": -0.20}},
		"bulwark_shield": {"label": "Bulwark", "blurb": "+30% shields, -20% shield regeneration, shields start refilling 1 second later.", "kind": "shield", "price": 140.0, "stats": {"shield_pct": 0.30, "shield_regen_pct": -0.20, "shield_delay": 1.0}},
		"rapid_shield": {"label": "Rapid", "blurb": "Shields start refilling 2 seconds sooner, -20% shields.", "kind": "shield", "price": 140.0, "stats": {"shield_delay": -2.0, "shield_pct": -0.20}},
		"heavy_plating": {"label": "Heavy plating", "blurb": "+25% hull, -8% acceleration and turn rate.", "kind": "armour", "price": 120.0, "stats": {"hull_pct": 0.25, "accel_pct": -0.08, "turn_pct": -0.08}},
	}
	for id: String in want:
		var row: Dictionary = Parts.ROWS.get(id, {})
		_expect(not row.is_empty() and not Parts.ORDER.has(id) and Parts.UNSOLD.has(id) and not Parts.for_sale(id), "(g) %s is a row of ROWS, is not in ORDER, is in UNSOLD and is not for sale" % id)
	for id: String in want:
		var row: Dictionary = Parts.ROWS.get(id, {})
		var w: Dictionary = want[id]
		_expect(String(row.get("label", "")) == String(w["label"]) and String(row.get("blurb", "")) == String(w["blurb"]) and String(row.get("kind", "")) == String(w["kind"]) and int(row.get("size", 0)) == 1 and float(row.get("price", 0.0)) == float(w["price"]) and int(row.get("tonnage", -1)) == 0 and int(row.get("max", -1)) == 0, "(g) %s has its words, its core kind, size 1, its price, tonnage 0 and no limit" % id)
	for id: String in want:
		var row: Dictionary = Parts.ROWS.get(id, {})
		var w: Dictionary = want[id]
		_expect(row.get("stats", {}) == w["stats"], "(g) %s stats %s, wanted %s" % [id, str(row.get("stats", {})), str(w["stats"])])
	for id: String in want:
		var row: Dictionary = Parts.ROWS.get(id, {})
		var st: Dictionary = row.get("stats", {})
		var gain := false
		var cost := false
		for k: String in st:
			var v := float(st[k])
			if k == "shield_delay":
				v = -v
			gain = gain or v > 0.0
			cost = cost or v < 0.0
		_expect(gain and cost, "(g) %s names a gain and a cost in its stats" % id)
	for id: String in want:
		var w: Dictionary = want[id]
		var b: Dictionary = Fit.build_from_modules("fighter", [id])
		var errs: Array = Fit.validate(b)["errors"]
		var placed: Dictionary = b["parts"]
		var sb := StatBlock.new()
		Fit.add_stats(sb, b)
		var ok: bool = placed.get(String(w["kind"]), "") == id and (b["unplaced"] as Array).is_empty() and errs.is_empty()
		for k: String in w["stats"]:
			ok = ok and is_equal_approx(sb.g(k), float(w["stats"][k]))
		_expect(ok, "(g) %s fitted to a Fighter lands in its %s slot, builds with no error and gives its stats to the sum: placed %s, errors %d, sum %s" % [id, String(w["kind"]), str(placed), errs.size(), str(sb.v)])


## The twenty rows built ahead of their sale, in the order they were built (slice 1's two engine rows, the five stat parts, the three utility parts, then the ten gun parts): the
## ids group (h) asks the shop about. Each must be in Parts.UNSOLD.
const UNSOLD_ALL := ["interceptor_drive", "vector_drive", "deep_cells", "hot_core", "bulwark_shield", "rapid_shield", "heavy_plating", "sensor_mast", "repair_drone_bay", "command_array", "gun_pulse", "gun_autocannon", "gun_pd", "gun_tail", "gun_bolt", "gun_light_turret", "gun_flak", "gun_ion_cannon", "gun_heavy_cannon", "gun_ion_turret"]
## How many times the real shop was asked about an unsold row (printed once, so a run that never reached the shop shows it).
var shop_asked := 0


## Group (h): 20 checks (CS4a slices 2a and 2b, the slice 1 merge read's follow-up). The shop refuses every unsold row: a person's module_blocker
## and toggle_module both answer Parts.RETURNING_REFUSAL for it, and toggle_module changes nothing (no part is added, no credit is paid).
func _group_shop() -> void:
	for id: String in UNSOLD_ALL:
		var why := _shop_says(id)
		_expect(why == "", "(h) the shop refuses %s as a part not for sale: %s" % [id, why])
	print("parts_table_check: REACHED the shop was asked about %d unsold rows" % shop_asked)


## "" when the shop refuses part `id` as it should, else the reason it does not. The shop is asked only for a row that is in ROWS, is in
## UNSOLD and is not for sale (asking about an id that is not a row, or one that is for sale, would reach the module list, which has no
## such key), so a missing row or a row that is for sale is a plain FAIL line, never a script error.
func _shop_says(id: String) -> String:
	if not Parts.ROWS.has(id):
		return "it is not a row of ROWS"
	if not Parts.UNSOLD.has(id) or Parts.for_sale(id):
		return "it is for sale or not in UNSOLD"
	var pr := PilotProfile.new("statparts", 0, 40, false)
	pr.hull_id = "fighter"
	pr.credits = 100000.0
	shop_asked += 1
	var asked: String = pr.shop.module_blocker(id)
	if asked != Parts.RETURNING_REFUSAL:
		return "module_blocker answered [%s]" % asked
	var tried: String = pr.shop.toggle_module(id)
	if tried != Parts.RETURNING_REFUSAL or not pr.modules.is_empty() or pr.credits != 100000.0:
		return "toggle_module answered [%s] with %d parts and %d credits" % [tried, pr.modules.size(), int(pr.credits)]
	return ""


## Group (i): 1 check (CS4a slice 2a, the slice 1 merge read's follow-up). Every part row keeps the stat "drift_pct" above -1: the
## flight code reads it as 1 + the sum (a multiple of 0 or less would drain the energy and never drift), and a build carries one
## engine part, so the row is the limit. The check reads the real table, Parts.ROWS, every row (the unsold ones too), and wants at least one
## row to carry the key (so an empty table cannot pass it).
func _group_drift_floor() -> void:
	var low: Array = []
	var carriers := 0
	for id: String in Parts.ROWS:
		var st: Dictionary = Parts.ROWS[id]["stats"]
		if st.has("drift_pct"):
			carriers += 1
			if float(st["drift_pct"]) <= -1.0:
				low.append(id)
	print("parts_table_check: REACHED drift_pct is carried by %d rows of ROWS (the unsold ones included)" % carriers)
	_expect(carriers >= 1 and low.is_empty(), "(i) every part row keeps drift_pct above -1: rows at or below it %s, rows carrying it %d" % [str(low), carriers])


## The helper of groups (j) and (k) (CS4a slice 2b): 4 checks for each id of the typed table `want`, every one a plain _expect line. Each row
## of `want` is a row of ROWS that is not in ORDER (no card on the Parts tab), is named in UNSOLD and is not for sale; it has its words, kind,
## size, price, no tonnage yet, no limit and its extra fields (the weapon id and mount types of a gun row) and no min_size; its stats are the
## typed ones (and the row exists); and fitted to the typed hull's build it lands in the typed slot, the build has no error and its stats reach
## the sum a ship uses. `tag` is the group letter in the label. The words and numbers are typed in the callers as the check's answer (the plan's
## starting values or this slice's own starting values; none is a final number).
func _part_rows(tag: String, want: Dictionary) -> void:
	for id: String in want:
		var row: Dictionary = Parts.ROWS.get(id, {})
		_expect(not row.is_empty() and not Parts.ORDER.has(id) and Parts.UNSOLD.has(id) and not Parts.for_sale(id), "%s %s is a row of ROWS, is not in ORDER, is in UNSOLD and is not for sale" % [tag, id])
	for id: String in want:
		var row: Dictionary = Parts.ROWS.get(id, {})
		var w: Dictionary = want[id]
		var extra: Dictionary = w["extra"]
		var ok: bool = String(row.get("label", "")) == String(w["label"]) and String(row.get("blurb", "x")) == String(w["blurb"]) and String(row.get("kind", "")) == String(w["kind"]) and int(row.get("size", 0)) == int(w["size"]) and float(row.get("price", -1.0)) == float(w["price"]) and int(row.get("tonnage", -1)) == 0 and int(row.get("max", -1)) == 0 and not row.has("min_size")
		for k: String in extra:
			ok = ok and row.get(k) == extra[k]
		_expect(ok, "%s %s has its words, kind, size, price, tonnage 0, no limit and its extra fields" % [tag, id])
	for id: String in want:
		var row: Dictionary = Parts.ROWS.get(id, {})
		var w: Dictionary = want[id]
		_expect(not row.is_empty() and row.get("stats", {}) == w["stats"], "%s %s stats %s, wanted %s" % [tag, id, str(row.get("stats", {})), str(w["stats"])])
	for id: String in want:
		var w: Dictionary = want[id]
		var b: Dictionary = Fit.build_from_modules(String(w["hull"]), [id])
		var errs: Array = Fit.validate(b)["errors"]
		var placed: Dictionary = b["parts"]
		var sb := StatBlock.new()
		Fit.add_stats(sb, b)
		var ok: bool = placed.get(String(w["slot"]), "") == id and (b["unplaced"] as Array).is_empty() and errs.is_empty()
		for k: String in w["stats"]:
			ok = ok and is_equal_approx(sb.g(k), float(w["stats"][k]))
		_expect(ok, "%s %s fitted to a %s lands in slot %s, builds with no error and gives its stats to the sum: placed %s, errors %d, sum %s" % [tag, id, String(w["hull"]), String(w["slot"]), str(placed), errs.size(), str(sb.v)])


## Group (j): 15 checks (CS4a slice 2b). The three utility parts built ahead of their sale: the Sensor mast, the Repair drone bay and the
## Command array. Each goes in a utility slot (the Fighter's util1), names a gain (a positive stat) and costs a price and a
## utility slot. The stat keys vision_add, repair_drones and aura are read by ShipStats, Ship and ShipAbilities, and WorldSupport (part_wiring_check.gd checks them).
func _group_utility_parts() -> void:
	var want := {
		"sensor_mast": {"label": "Sensor mast", "blurb": "+1,600 vision range.", "kind": "utility", "size": 1, "price": 100.0, "stats": {"vision_add": 1600.0}, "extra": {}, "hull": "fighter", "slot": "util1"},
		"repair_drone_bay": {"label": "Repair drone bay", "blurb": "Carries 2 repair drones.", "kind": "utility", "size": 1, "price": 150.0, "stats": {"repair_drones": 2.0}, "extra": {}, "hull": "fighter", "slot": "util1"},
		"command_array": {"label": "Command array", "blurb": "Nearby allies get +6% turning, +6% damage and +8% reach.", "kind": "utility", "size": 1, "price": 150.0, "stats": {"aura": 1.0}, "extra": {}, "hull": "fighter", "slot": "util1"},
	}
	_part_rows("(j)", want)
	for id: String in want:
		var row: Dictionary = Parts.ROWS.get(id, {})
		var st: Dictionary = row.get("stats", {})
		var gain := false
		for k: String in st:
			gain = gain or float(st[k]) > 0.0
		_expect(gain and float(row.get("price", 0.0)) > 0.0 and String(row.get("kind", "")) == "utility", "(j) %s names a gain and a cost (a positive stat, a price and a utility slot)" % id)


## Group (k): 50 checks (CS4a slice 2b). The ten gun parts built ahead of their sale, the gun variants per size of the plan's part list whose
## weapon already exists in the weapon table: size 1 Pulse gun, Autocannon, PD gun and Tail turret; size 2 Bolt, Light turret and Flak; size 3
## Ion cannon and Heavy cannon; size 4 Ion turret. A gun row carries its weapon id and the mount types its weapon sits in today, no stat and no
## price yet (the price slice's), and is fitted to a hull whose first gun slot takes it. Fit.apply reads no gun part yet, so the rows change no mount.
func _group_gun_parts() -> void:
	var want := {
		"gun_pulse": {"label": "Pulse gun", "blurb": "", "kind": "gun", "size": 1, "price": 0.0, "stats": {}, "extra": {"weapon": "scout_gun", "mount_types": ["fixed"]}, "hull": "fighter", "slot": "m1"},
		"gun_autocannon": {"label": "Autocannon", "blurb": "", "kind": "gun", "size": 1, "price": 0.0, "stats": {}, "extra": {"weapon": "fighter_cannon", "mount_types": ["fixed"]}, "hull": "fighter", "slot": "m1"},
		"gun_pd": {"label": "PD gun", "blurb": "", "kind": "gun", "size": 1, "price": 0.0, "stats": {}, "extra": {"weapon": "pd_gun", "mount_types": ["auto"]}, "hull": "bomber", "slot": "m2"},
		"gun_tail": {"label": "Tail turret", "blurb": "", "kind": "gun", "size": 1, "price": 0.0, "stats": {}, "extra": {"weapon": "tail_gun", "mount_types": ["auto"]}, "hull": "bomber", "slot": "m2"},
		"gun_bolt": {"label": "Bolt", "blurb": "", "kind": "gun", "size": 2, "price": 0.0, "stats": {}, "extra": {"weapon": "lance_beam", "mount_types": ["fixed"]}, "hull": "lance", "slot": "m1"},
		"gun_light_turret": {"label": "Light turret", "blurb": "", "kind": "gun", "size": 2, "price": 0.0, "stats": {}, "extra": {"weapon": "light_turret", "mount_types": ["turret"]}, "hull": "logistics", "slot": "m1"},
		"gun_flak": {"label": "Flak", "blurb": "", "kind": "gun", "size": 2, "price": 0.0, "stats": {}, "extra": {"weapon": "flak_battery", "mount_types": ["turret"]}, "hull": "logistics", "slot": "m1"},
		"gun_ion_cannon": {"label": "Ion cannon", "blurb": "", "kind": "gun", "size": 3, "price": 0.0, "stats": {}, "extra": {"weapon": "ion_cannon", "mount_types": ["fixed"]}, "hull": "ion", "slot": "m1"},
		"gun_heavy_cannon": {"label": "Heavy cannon", "blurb": "", "kind": "gun", "size": 3, "price": 0.0, "stats": {}, "extra": {"weapon": "heavy_cannon", "mount_types": ["turret"]}, "hull": "flak", "slot": "m1"},
		"gun_ion_turret": {"label": "Ion turret", "blurb": "", "kind": "gun", "size": 4, "price": 0.0, "stats": {}, "extra": {"weapon": "ion_turret", "mount_types": ["turret"]}, "hull": "battlecruiser", "slot": "ion_port"},
	}
	_part_rows("(k)", want)
	for id: String in want:
		var row: Dictionary = Parts.ROWS.get(id, {})
		var types: Array = row.get("mount_types", [])
		_expect(Weapons.WEAPONS.has(String(row.get("weapon", ""))) and not types.is_empty(), "(k) %s names a weapon of the weapon table and its mount types" % id)
