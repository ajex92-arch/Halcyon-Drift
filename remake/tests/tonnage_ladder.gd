extends Node
## WHAT THIS IS: a report of PROPOSED tonnage numbers (CS4a, the tonnage ladder, measured
## before any number is written into a table). It changes no table and no rule: today every
## hull's tonnage is 999 and Fit weighs no stock fill, so the real numbers wait for a later
## slice and the designer's starting values. It weighs each hull's stock build with the proposed
## weight table below, proposes a tonnage (the stock weight divided by STOCK_SHARE, rounded
## up: the plan's rule that a stock build uses about 75% of its hull's tonnage), weighs the
## heaviest fitting part of every slot (summed, with no tonnage cap), prints the ladder by size
## class beside Starsector's 1 : 2 : 3 : 6-8, and prints a whole-number price proposal for
## the rows built ahead of their sale.
##
## HOW IT WORKS: it builds the normal match and freezes it, but it reads no match state: it
## reads Parts.ROWS, Parts.UNSOLD and Ships.HULLS. Two checks per hull: every stock gun and
## torpedo of the hull has a weight (a gun row of the parts table carries its weapon id, or
## it is one of NO_ROW_YET, weighed by its slot), and no slot is dead under the proposed
## tonnage (every slot that starts empty takes some part that fits it within the tonnage;
## the active and ancient slots are left out). Plus one check of the hull count and one
## of the number of checks. It prints a FAIL line for each failed check, the REPORT, LADDER
## and PRICE lines, then "tonnage_ladder: N checks, K failures" (and, only when K is 0,
## "tonnage_ladder: 0 failures").
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=tonnage_ladder
##
## WHO USES IT: main.gd loads it for --test=tonnage_ladder; a check list may run it. It only
## reads two data tables: the match stands still.

## The PROPOSED weight of a part [tonnage points], by the kind of slot it fits and its size
## (1 small .. 4 capital). A starting proposal for the lead and the designer, not a rule.
const WEIGHT := {
	"gun": {1: 2, 2: 4, 3: 6, 4: 10},
	"ordnance": {1: 2, 2: 4, 3: 6, 4: 10},
	"utility": {1: 2, 2: 4, 3: 6, 4: 10},
	"engine": {1: 2, 2: 4, 3: 6, 4: 10},
	"reactor": {1: 2, 2: 4, 3: 6, 4: 10},
	"shield": {1: 2, 2: 4, 3: 6, 4: 10},
	"armour": {1: 2, 2: 4, 3: 6, 4: 10},
}
## The PROPOSED weight of a Standard core part (the stock drive, reactor, shield and armour).
const STANDARD_WEIGHT := 1
## The rows weighed as Standard.
const STANDARD := ["standard", "standard_reactor", "standard_shield", "standard_armour"]
## The stock weapons that have no part row yet (the three torpedo guns and the capitals'
## flak): each is weighed as a part of its slot's kind and size.
const NO_ROW_YET := ["torpedo", "lancet", "heavy_salvo", "flak_auto"]
## The share of its hull's tonnage a stock build should use (the plan's rule).
const STOCK_SHARE := 0.75
## The PROPOSED base price of a gun row by its size [credits], whole numbers.
const GUN_PRICE := {1: 60, 2: 120, 3: 200, 4: 320}
## How many hull rows Ships.HULLS holds at the base of this report (the ten listed hulls and
## the two bombers built ahead of their sale).
const HULLS_AT_BASE := 12
## How many checks one run makes before the count check: 1 (the hull count) + 2 per hull.
const EXPECTED_CHECKS := 25

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many checks failed.
var failures := 0


## main.gd calls this once, right after the World is built. Freeze the match and start the
## report on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Count a check, and a failure with its FAIL line when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL %s" % what)


## The whole report, then the verdict, then quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_expect(Ships.HULLS.size() == HULLS_AT_BASE, "ladder: Ships.HULLS holds %d hulls, wanted %d" % [Ships.HULLS.size(), HULLS_AT_BASE])
	var by_size := {0: [], 1: [], 2: [], 3: []}
	for hid: String in Ships.HULLS:
		var tons: int = _hull(hid)
		var size: int = Ships.size_of(hid)
		if by_size.has(size):
			(by_size[size] as Array).append(tons)
	_ladder(by_size)
	_prices()
	_expect(checks == EXPECTED_CHECKS, "ladder: the run made %d checks, wanted %d" % [checks, EXPECTED_CHECKS])
	print("tonnage_ladder: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("tonnage_ladder: 0 failures")
	get_tree().quit()


## The proposed weight of a part of kind `kind` and size `size`; -1 when the table has none.
func _by_kind(kind: String, size: int) -> int:
	if not WEIGHT.has(kind):
		return -1
	var table: Dictionary = WEIGHT[kind]
	return int(table.get(size, -1))


## The proposed weight of `pid` in slot `slot`: a Standard row weighs STANDARD_WEIGHT; a row
## of the parts table weighs by its own kind and size; a stock weapon weighs as the gun row
## that carries its weapon id, or, when it is one of NO_ROW_YET, as a part of the slot's kind
## and size. -1 when it has no weight.
func _weight_of(pid: String, slot: Dictionary) -> int:
	if STANDARD.has(pid):
		return STANDARD_WEIGHT
	if Parts.ROWS.has(pid):
		var row: Dictionary = Parts.ROWS[pid]
		return _by_kind(String(row.get("kind", "")), int(row.get("size", 1)))
	for rid: String in Parts.ROWS:
		var r: Dictionary = Parts.ROWS[rid]
		if String(r.get("weapon", "")) == pid:
			return _by_kind(String(r.get("kind", "")), int(r.get("size", 1)))
	if NO_ROW_YET.has(pid):
		return _by_kind(String(slot["kind"]), int(slot["size"]))
	return -1


## True when part row `row` fits slot `slot` of a hull of size class `hull_size` by Fit's
## rules: the same kind, no bigger than the slot, the hull at least the part's min_size, and
## a shared mount type when both the part and the slot name some.
func _fits(row: Dictionary, slot: Dictionary, hull_size: int) -> bool:
	if String(row.get("kind", "")) != String(slot["kind"]):
		return false
	if int(row.get("size", 1)) > int(slot["size"]):
		return false
	if hull_size < int(row.get("min_size", 0)):
		return false
	var slot_types: Array = slot["types"]
	if row.has("mount_types") and not slot_types.is_empty():
		var shared := false
		for t in row["mount_types"]:
			if slot_types.has(t):
				shared = true
		return shared
	return true


## The two checks and the REPORT line of hull `hid`; returns its proposed tonnage.
func _hull(hid: String) -> int:
	var def: Dictionary = Ships.HULLS[hid]
	var hull_size: int = Ships.size_of(hid)
	var slots: Array = def["slots"]
	var stock := 0
	var heaviest := 0
	var unknown := PackedStringArray()
	for slot: Dictionary in slots:
		var kind := String(slot["kind"])
		if kind == "ancient" or kind == "active":
			continue
		var sp := String(slot["stock"])
		var top := 0
		if sp != "":
			var sw: int = _weight_of(sp, slot)
			if sw < 0:
				unknown.append("%s %s" % [String(slot["id"]), sp])
			else:
				stock += sw
				top = sw
		for rid: String in Parts.ROWS:
			var row: Dictionary = Parts.ROWS[rid]
			if _fits(row, slot, hull_size):
				top = maxi(top, _weight_of(rid, slot))
		heaviest += top
	_expect(unknown.is_empty(), "ladder: %s's stock weapons have no weight: %s" % [hid, ", ".join(unknown)])
	var tons: int = int(ceil(float(stock) / STOCK_SHARE))
	var dead := PackedStringArray()
	for slot: Dictionary in slots:
		var kind := String(slot["kind"])
		if kind == "ancient" or kind == "active" or String(slot["stock"]) != "":
			continue
		var lightest := -1
		for rid: String in Parts.ROWS:
			var row: Dictionary = Parts.ROWS[rid]
			if _fits(row, slot, hull_size):
				var pw: int = _weight_of(rid, slot)
				if pw >= 0 and (lightest < 0 or pw < lightest):
					lightest = pw
		if lightest < 0:
			dead.append("%s: no part fits" % String(slot["id"]))
		elif stock + lightest > tons:
			dead.append("%s: the lightest part weighs %d, %d left" % [String(slot["id"]), lightest, tons - stock])
	_expect(dead.is_empty(), "ladder: %s has a dead slot under the proposed tonnage %d (%s)" % [hid, tons, "; ".join(dead)])
	print("tonnage_ladder: REPORT %s size %d stock %d heaviest %d proposed %d (the heaviest fill, with no tonnage cap, is %d%% of it)" % [hid, hull_size, stock, heaviest, tons, int(round(100.0 * float(heaviest) / float(maxi(1, tons))))])
	return tons


## The LADDER line: the mean proposed tonnage of each size class and its ratio to the small
## class, beside Starsector's 1 : 2 : 3 : 6-8 (the plan's sanity check, not a target).
func _ladder(by_size: Dictionary) -> void:
	var means := PackedFloat64Array()
	for s in 4:
		var list: Array = by_size[s]
		var total := 0.0
		for t in list:
			total += float(t)
		means.append(total / float(maxi(1, list.size())))
	var small := maxf(1.0, means[0])
	print("tonnage_ladder: LADDER mean proposed tonnage small %.1f, medium %.1f, large %.1f, capital %.1f; 1 : %.2f : %.2f : %.2f beside Starsector's 1 : 2 : 3 : 6-8" % [means[0], means[1], means[2], means[3], means[1] / small, means[2] / small, means[3] / small])


## The PRICE lines: every row built ahead of its sale that holds a weapon id gets the
## whole-number price of its size from GUN_PRICE; every other unsold row keeps its own price.
func _prices() -> void:
	for rid: String in Parts.UNSOLD:
		if not Parts.ROWS.has(rid):
			continue
		var row: Dictionary = Parts.ROWS[rid]
		var size: int = int(row.get("size", 1))
		var now := float(row.get("price", 0.0))
		var proposed: float = float(GUN_PRICE.get(size, 0)) if row.has("weapon") else now
		var note := "" if proposed == floorf(proposed) else " (not a whole number)"
		print("tonnage_ladder: PRICE %s size %d now %.0f proposed %.0f%s" % [rid, size, now, proposed, note])
