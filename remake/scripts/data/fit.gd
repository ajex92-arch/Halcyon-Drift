class_name Fit
extends RefCounted
## WHAT THIS IS: the three plain functions that answer questions about a ship build
## (stage B of the parts rework): is this build legal (validate), what guns and stats
## does it give (apply), and what is it worth (value). A build is a record from
## data/builds.gd: a hull id plus the parts a pilot fitted into its slots. The hull's
## slots are in ships.gd, the parts in parts.gd. Ship, ShipStats and PilotProfile call
## these functions; tests/fit_check.gd and tests/ship_fit_check.gd prove they agree with
## the game's own old sums. Four more helpers (build_from_modules, parts_in_order,
## add_stats, grants_boost) let a ship with a plain module list use them.
##
## HOW IT WORKS: every function is pure: it reads the data tables and the build it
## is given and changes nothing, and the same build always gives the same answer.
##   effective_parts(build)  slot id -> part id. Each slot starts with its stock (the
##                           hull's own gun, its special, the standard drive); the
##                           build's parts then replace it, and "" empties a slot.
##   validate(build)         {"errors": [...], "warnings": [...]}. Each error is
##                           {"code", "slot", "part", "msg"}. The codes, in the order the
##                           checks run: unknown_hull, unknown_part, slot_missing,
##                           wrong_kind, too_big, mount_type, too_small_hull,
##                           tonnage_over, empty_core_or_active, unique_twice, over_max,
##                           slot_full (a module build_from_modules found no free slot for).
##                           A stock fill (the stock gun, the special, the standard
##                           drive; the drive is the row "standard", sitting in the engine
##                           slot as that slot's own stock) is skipped by every rule,
##                           unknown_part included (Fit._filled leaves a stock fill out
##                           before any rule runs). An empty gun, ordnance or ancient slot
##                           is never an error, nor the active slot of a hull with no ability
##                           (an empty "actives" list). A warning is a record of the same four
##                           keys that never makes a build illegal. The one warning code: no_gun
##                           (the hull has gun slots and every one of them is empty).
##                           The optional second argument holds two test keys: "parts"
##                           (a parts table to use instead of Parts.ROWS) and
##                           "hull_tonnage" (a tonnage limit instead of the hull's own).
##   apply(build, options)   {"mounts": [...], "stats": {...}, "base_count": n}. The mounts
##                           are the hull's own guns, each with all eight keys (w, type,
##                           off, arc, face, id, battery, idle_boost), then one automatic
##                           gun for every fitted part that adds one, placed as Ship.setup()
##                           places it. The hull's own guns always come from the hull's
##                           mounts; a gun slot named by the build is ignored until the
##                           weapon rows exist. The stats are the fitted parts' stats added
##                           key by key (a stat two parts share is the sum of both).
##                           base_count is how many of the mounts are the hull's own guns.
##                           options may hold "skip_w": a list of weapon ids; a hull gun
##                           whose weapon is listed is left out and not counted in
##                           base_count (the test option that drops the Bomber's rear
##                           gun). The guns that parts add are never skipped.
##   build_from_modules(hull, mods)  the build a ship holds when it carries the module list
##                           `mods`: each module fills the first free slot of its part's kind (utility: see
##                           MODULE_SLOTS) and the list is also the purchase order.
##   parts_in_order(build)   the ids of the fitted table parts in purchase order.
##   add_stats(sb, build)    adds each fitted part's stats to the StatBlock `sb`, one part
##                           at a time in purchase order (the old module loop's exact sums),
##                           and answers grants_boost's question from the same walk.
##   grants_boost(build)    true when a fitted part grants the boost (the Boost Cell).
##   value(build)            the hull's price plus the list price of every fitted part,
##                           added in purchase order.
## Purchase order: the filled slots that hold a part from the table (not a stock fill),
## taken in the order of the build's "order" list (a repeated part takes the next slot
## that holds it, in slot order); slots whose part is not in "order" follow in slot order.
##
## WHO USES IT: Ship (the guns, through apply), ShipStats (the stats and the boost, through
## add_stats and grants_boost), Ship.bounty_value and PilotProfile.hull_value (through
## value), and tests/fit_check.gd.


## The kinds of slot that hold nothing outside the frame: the ancient slot is not
## counted in the tonnage.
const KIND_ANCIENT := "ancient"

## The utility slots the old module list fills, in order: module number one goes in
## "util1", module number two in "util2".
const MODULE_SLOTS := ["util1", "util2"]


## The part in every slot of the build, after the stock is put in and the build's own
## parts are laid over it: slot id -> part id. A slot the hull does not have is left
## out (validate reports it). An unknown hull gives an empty dictionary.
static func effective_parts(build: Dictionary) -> Dictionary:
	var out := {}
	var hull := String(build.get("hull", ""))
	if not Ships.HULLS.has(hull):
		return out
	var known := {}
	var slots: Array = Ships.HULLS[hull]["slots"]
	for slot: Dictionary in slots:
		known[slot["id"]] = true
		if String(slot["stock"]) != "":
			out[slot["id"]] = String(slot["stock"])
	var named: Dictionary = build.get("parts", {})
	for key in named.keys():
		var sid := String(key)
		if not known.has(sid):
			continue
		var pid := String(named[key])
		if pid == "":
			out.erase(sid)
		else:
			out[sid] = pid
	return out


## Is build `build` legal? {"errors": Array of {"code", "slot", "part", "msg"},
## "warnings": Array of the same records, which never block}. See the header for the twelve
## error codes and the one warning code. `context`
## may hold "parts" and "hull_tonnage" (test keys, see the header).
static func validate(build: Dictionary, context: Dictionary = {}) -> Dictionary:
	var errors: Array = []
	var hull := String(build.get("hull", ""))
	if not Ships.HULLS.has(hull):
		errors.append(_err("unknown_hull", "", "", "hull %s is not in the hull table" % hull))
		return {"errors": errors, "warnings": []}
	var rows: Dictionary = context.get("parts", Parts.ROWS)
	var def: Dictionary = Ships.HULLS[hull]
	var cap := float(context.get("hull_tonnage", def.get("tonnage", 0)))
	var slots: Array = def["slots"]
	var known := {}
	for slot: Dictionary in slots:
		known[slot["id"]] = true
	var eff := effective_parts(build)
	var filled := _filled(hull, eff)

	# unknown_part: a filled slot holds an id that is not a table row (and not its stock).
	for item: Dictionary in filled:
		var pid: String = item["part"]
		if not rows.has(pid):
			errors.append(_err("unknown_part", _slot_id(item), pid, "part %s is not in the parts table" % pid))
	# slot_missing: the build names a slot the hull does not have.
	var named: Dictionary = build.get("parts", {})
	for key in named.keys():
		if not known.has(String(key)):
			errors.append(_err("slot_missing", String(key), String(named[key]), "the hull has no slot %s" % String(key)))
	# wrong_kind: the part's kind is not the slot's kind.
	for item: Dictionary in filled:
		var pid: String = item["part"]
		if not rows.has(pid):
			continue
		var row: Dictionary = rows[pid]
		var slot: Dictionary = item["slot"]
		if String(row.get("kind", "")) != String(slot["kind"]):
			errors.append(_err("wrong_kind", _slot_id(item), pid, "part %s is a %s part, slot %s takes %s" % [pid, String(row.get("kind", "")), _slot_id(item), String(slot["kind"])]))
	# too_big: the part is bigger than the slot.
	for item: Dictionary in filled:
		var pid: String = item["part"]
		if not rows.has(pid):
			continue
		var row: Dictionary = rows[pid]
		var slot: Dictionary = item["slot"]
		if int(row.get("size", 1)) > int(slot["size"]):
			errors.append(_err("too_big", _slot_id(item), pid, "part %s is too big for slot %s" % [pid, _slot_id(item)]))
	# mount_type: the part wants some mount types and the slot offers none of them.
	for item: Dictionary in filled:
		var pid: String = item["part"]
		if not rows.has(pid):
			continue
		var row: Dictionary = rows[pid]
		var slot: Dictionary = item["slot"]
		var slot_types: Array = slot["types"]
		if row.has("mount_types") and not slot_types.is_empty():
			var shared := false
			for t in row["mount_types"]:
				if slot_types.has(t):
					shared = true
					break
			if not shared:
				errors.append(_err("mount_type", _slot_id(item), pid, "part %s does not fit the mount type of slot %s" % [pid, _slot_id(item)]))
	# too_small_hull: the hull's size class is below the part's minimum.
	var hull_size := Ships.size_of(hull)
	for item: Dictionary in filled:
		var pid: String = item["part"]
		if not rows.has(pid):
			continue
		var row: Dictionary = rows[pid]
		if hull_size < int(row.get("min_size", 0)):
			errors.append(_err("too_small_hull", _slot_id(item), pid, "part %s needs a bigger hull" % pid))
	# tonnage_over: the fitted parts weigh more than the hull allows.
	var weight := 0.0
	for item: Dictionary in filled:
		var pid: String = item["part"]
		var slot: Dictionary = item["slot"]
		if not rows.has(pid) or String(slot["kind"]) == KIND_ANCIENT:
			continue
		var row: Dictionary = rows[pid]
		weight += float(row.get("tonnage", 0))
	if weight > cap:
		errors.append(_err("tonnage_over", "", "", "the parts weigh %s, the hull allows %s" % [str(weight), str(cap)]))
	# empty_core_or_active: an engine or an active slot has nothing in it.
	for slot: Dictionary in slots:
		var kind := String(slot["kind"])
		# A hull with no ability (an empty "actives" list) may leave its active slot empty.
		if kind == "active" and (def.get("actives", []) as Array).is_empty():
			continue
		if (kind == "engine" or kind == "active") and not eff.has(String(slot["id"])):
			errors.append(_err("empty_core_or_active", String(slot["id"]), "", "slot %s must not be empty" % String(slot["id"])))
	# unique_twice and over_max: count each table part over the filled slots.
	var counts := {}
	var last_slot := {}
	for item: Dictionary in filled:
		var pid: String = item["part"]
		if not rows.has(pid):
			continue
		counts[pid] = int(counts.get(pid, 0)) + 1
		last_slot[pid] = _slot_id(item)
	for key in counts.keys():
		var pid := String(key)
		var row: Dictionary = rows[pid]
		if bool(row.get("unique", false)) and int(counts[key]) > 1:
			errors.append(_err("unique_twice", String(last_slot[key]), pid, "part %s may be fitted only once" % pid))
	for key in counts.keys():
		var pid := String(key)
		var row: Dictionary = rows[pid]
		var most := int(row.get("max", 0))
		if most > 0 and int(counts[key]) > most:
			errors.append(_err("over_max", String(last_slot[key]), pid, "part %s may be fitted at most %d times" % [pid, most]))
	# slot_full: a module build_from_modules found no free slot of its kind for.
	var unplaced: Array = build.get("unplaced", [])
	for up: Variant in unplaced:
		errors.append(_err("slot_full", "", String(up), "part %s found no free slot of its kind" % String(up)))
	return {"errors": errors, "warnings": _warnings(hull, eff)}


## The guns and stats of build `build`: {"mounts": Array, "stats": Dictionary,
## "base_count": int}. The mounts are the hull's own guns in order, each with all eight
## keys, then one automatic gun per fitted part that adds one. The stats add the fitted
## parts' stats key by key. `options` may hold "skip_w", a list of weapon ids: a hull
## gun whose weapon is listed is left out and is not counted in base_count (the guns
## that parts add are never skipped). base_count is the number of the hull's own guns
## in the list. The hull's own guns always come from the hull's mounts: a gun slot
## named by the build is ignored until the weapon rows exist. Pure: nothing is changed.
static func apply(build: Dictionary, options: Dictionary = {}) -> Dictionary:
	var hull := String(build.get("hull", ""))
	if not Ships.HULLS.has(hull):
		return {"mounts": [], "stats": {}, "base_count": 0}
	var def: Dictionary = Ships.HULLS[hull]
	var side_battery := bool(def.get("side_battery", false))
	var mounts: Array = []
	var own: Array = def["mounts"]
	var skip: Array = options.get("skip_w", [])
	for m: Dictionary in own:
		if skip.has(String(m["w"])):
			continue
		var kind := String(m["type"])
		mounts.append({
			"w": String(m["w"]),
			"type": kind,
			"off": m["off"],
			"arc": float(m["arc"]),
			"face": float(m.get("face", 0.0)),
			"id": String(m.get("id", "")),
			"battery": bool(m.get("battery", false)),
			"idle_boost": side_battery and kind == "turret",
		})
	var base_count := mounts.size()
	var radius := float(def["radius"])
	var stats := {}
	for pid: String in parts_in_order(build):
		var row: Dictionary = Parts.ROWS[pid]
		if row.has("adds_mount"):
			mounts.append({
				"w": String(row["adds_mount"]),
				"type": "auto",
				"off": Vector2(-radius * 0.4, 0),
				"arc": 180.0,
				"face": 0.0,
				"id": "",
				"battery": false,
				"idle_boost": false,
			})
		var part_stats: Dictionary = row["stats"]
		for stat in part_stats.keys():
			stats[stat] = float(stats.get(stat, 0.0)) + float(part_stats[stat])
	return {"mounts": mounts, "stats": stats, "base_count": base_count}


## What build `build` is worth, in credits: the hull's price, then the list price
## (Parts.price_for) of each fitted table part in purchase order. Stock fills add
## nothing. An unknown hull is worth 0.
static func value(build: Dictionary) -> float:
	var hull := String(build.get("hull", ""))
	if not Ships.HULLS.has(hull):
		return 0.0
	var total := float(Ships.HULLS[hull]["price"])
	for pid: String in parts_in_order(build):
		total += Parts.price_for(pid, hull)
	return total


## The build a ship holds when it carries the module list `mods` on hull `hull`: the
## modules fill the free slots of their parts' kinds (see _free_slot) in the order given; the list is also the
## purchase order. A module with no free slot of its kind is listed in "unplaced"; "bought"
## lists every module in the order given (placed or not), and the readers count it. Pure.
static func build_from_modules(hull: String, mods: Array) -> Dictionary:
	var parts := {}
	var order: Array = []
	var unplaced: Array = []
	var bought: Array = []
	for m: Variant in mods:
		var pid := String(m)
		bought.append(pid)
		var sid := _free_slot(hull, pid, parts)
		if sid == "":
			unplaced.append(pid)
			continue
		parts[sid] = pid
		order.append(pid)
	return {"v": 1, "hull": hull, "parts": parts, "order": order, "name": "", "role": "ship", "tags": [], "unplaced": unplaced, "bought": bought}


## The first slot of hull `hull` that the part `pid` may go in and that `taken` (slot id to
## part id) does not hold yet, or "" when there is none. A utility part (and an id that is not
## in the parts table) takes the utility slots MODULE_SLOTS in order; a part of another kind
## takes the hull's slots of that kind in slot order. Pure.
static func _free_slot(hull: String, pid: String, taken: Dictionary) -> String:
	var kind := "utility"
	if Parts.ROWS.has(pid):
		kind = String(Parts.ROWS[pid]["kind"])
	if kind == "utility":
		for sid: String in MODULE_SLOTS:
			if not taken.has(sid):
				return sid
		return ""
	if not Ships.HULLS.has(hull):
		return ""
	for slot: Dictionary in Ships.HULLS[hull]["slots"]:
		var sid := String(slot["id"])
		if String(slot["kind"]) == kind and not taken.has(sid):
			return sid
	return ""


## The ids of the fitted table parts of build `build`, in purchase order (stock fills
## are left out). An unknown hull gives an empty list. Pure.
## A build that carries "bought" (build_from_modules makes one) answers with its ids that the
## parts table holds, in the order bought, placed or not (the lead's ruling N7B).
static func parts_in_order(build: Dictionary) -> Array:
	var out: Array = []
	var hull := String(build.get("hull", ""))
	if not Ships.HULLS.has(hull):
		return out
	if build.has("bought"):
		for b: Variant in build["bought"]:
			if Parts.ROWS.has(String(b)):
				out.append(String(b))
		return out
	for item: Dictionary in _purchase_order(build, _filled(hull, effective_parts(build))):
		if Parts.ROWS.has(String(item["part"])):
			out.append(String(item["part"]))
	return out


## Adds the stats of every fitted part of build `build` to the StatBlock `sb`, one part
## at a time in purchase order, so the sums match the old module loop to the last bit
## (a float sum changes in its last digit with the order of its terms). Pure apart from
## the block it is given. Returns true when one of those parts grants the boost
## (grants_boost's answer, from the same walk).
static func add_stats(sb: StatBlock, build: Dictionary) -> bool:
	var boost := false
	for pid: String in parts_in_order(build):
		sb.add_dict(Parts.ROWS[pid]["stats"])
		boost = boost or bool(Parts.ROWS[pid].get("grants_boost", false))
	return boost


## True when a fitted part of build `build` grants the boost (the Boost Cell does). Pure.
static func grants_boost(build: Dictionary) -> bool:
	for pid: String in parts_in_order(build):
		if bool(Parts.ROWS[pid].get("grants_boost", false)):
			return true
	return false


## The warnings of a build on hull hull whose slots hold eff (effective_parts): a list of
## records with the four keys of an error, none of which makes the build illegal. One code
## today: no_gun, when the hull has gun slots and every one of them is empty.
static func _warnings(hull: String, eff: Dictionary) -> Array:
	var out: Array = []
	var guns: int = 0
	var armed: int = 0
	for slot: Dictionary in Ships.HULLS[hull]["slots"]:
		if String(slot["kind"]) != "gun":
			continue
		guns += 1
		if eff.has(String(slot["id"])):
			armed += 1
	if guns > 0 and armed == 0:
		out.append(_err("no_gun", "", "", "the build has no gun"))
	return out


## One error record.
static func _err(code: String, slot: String, part: String, msg: String) -> Dictionary:
	return {"code": code, "slot": slot, "part": part, "msg": msg}


## The id of the slot of a filled-slot item.
static func _slot_id(item: Dictionary) -> String:
	var slot: Dictionary = item["slot"]
	return String(slot["id"])


## The filled slots whose part is not the slot's own stock, in the hull's slot order:
## a list of {"slot": the slot, "part": the part id}.
static func _filled(hull: String, eff: Dictionary) -> Array:
	var out: Array = []
	var slots: Array = Ships.HULLS[hull]["slots"]
	for slot: Dictionary in slots:
		var sid := String(slot["id"])
		if not eff.has(sid):
			continue
		var pid := String(eff[sid])
		if pid == String(slot["stock"]):
			continue
		out.append({"slot": slot, "part": pid})
	return out


## The filled items in purchase order: first by the build's "order" list (each id takes
## the next unused slot that holds it), then the rest in slot order. An id in "order"
## that no slot holds is skipped.
static func _purchase_order(build: Dictionary, filled: Array) -> Array:
	var out: Array = []
	var taken := {}
	var order: Array = build.get("order", [])
	for want in order:
		var wid := String(want)
		for i in filled.size():
			if taken.has(i):
				continue
			var item: Dictionary = filled[i]
			if String(item["part"]) == wid:
				taken[i] = true
				out.append(item)
				break
	for i in filled.size():
		if not taken.has(i):
			out.append(filled[i])
	return out
