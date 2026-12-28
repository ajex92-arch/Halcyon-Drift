extends Node
## WHAT THIS IS: the check of the hull data that game code reads instead of naming a hull: the
## role tags on each hull row (Ships.has_role), the default and free hull, the test wing, the
## special id of each hull (ten behaviour lines read it instead of the hull id), the wish lists
## and the Admiral's pairs in the data layer, and that every table keyed by hull has a row for
## every hull of Ships.ORDER.
## Group (f), CS5 slice 1: the two bomber hulls built ahead of their sale are rows of the data tables and are in no list a player or a computer pilot reads.
## Group (g), CS5 slice 2: the lane word list holds a word for every lane a weapon row can tag, and the fun probe's hull variety is read against the listed hulls.
##
## HOW IT WORKS: setup() runs the parts and prints "hull_data_check: N failures" (a FAIL line,
## labelled with the case's name, for each). The expected tags and specials are typed in this
## file from the hull table's own description, not read from it, so a wrong tag on a row shows.
## The moved lists are compared with the values they had before they moved (OLD_HULL_PREF and
## OLD_MOD_PREF, copied as text from the shopping code).
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --test=hull_data_check
##
## WHO USES IT: main.gd loads it for --test=hull_data_check (it calls setup()), and the check list
## runs it as the row hull_data.

## The ids each role tag must list, in the order of Ships.ORDER.
const EXPECTED_ROLES := {
	"torpedo": ["bomber"],
	"siege": ["bomber"],
	"heavy_hitter": ["lance", "bomber", "ion", "destroyer", "battlecruiser"],
	"no_hunt": ["scout", "logistics"],
	"beam": ["lance"],
	"fixed_beam": ["ion"],
}
## The special ability id of each hull ("" for the Lance: it has no ability).
const EXPECTED_SPECIAL := {
	"scout": "ping", "fighter": "snap", "lance": "", "bomber": "focus", "logistics": "emergency_repair",
	"support": "jam", "flak": "brace", "ion": "capdump", "destroyer": "overcharge", "battlecruiser": "broadside",
}
## The hull wish lists as they were before they moved into Ships.
const OLD_HULL_PREF := {
	"heavy": ["battlecruiser", "destroyer", "flak", "ion", "fighter"],
	"heavy_ion": ["battlecruiser", "destroyer", "ion", "flak", "fighter"],
	"striker": ["bomber", "lance", "fighter"],
	"support": ["support", "logistics", "fighter"],
	"dog": ["fighter"],
	"lancer": ["lance", "fighter"],
	"jungle": ["lance", "fighter"],
}
## The module lists as they were before they moved into Ships.
const OLD_MOD_PREF := {
	"scout": ["engines"], "fighter": ["weapons", "engines"], "lance": ["capacitor", "weapons"],
	"bomber": ["weapons", "shield_booster"], "logistics": ["shield_booster", "plating"],
	"support": ["sensor_suite", "shield_booster"], "flak": ["plating", "shield_booster"],
	"ion": ["capacitor", "plating"], "destroyer": ["plating", "weapons"], "battlecruiser": ["plating", "shield_booster"],
}

## How many checks failed.
var _fails := 0
## How many checks group (f) has made (it counts its own, so a group that stopped early shows).
var _unlisted_n := 0


## main.gd calls this once, right after the World is built.
func setup(_w: World) -> void:
	_roles()
	_constants()
	_specials()
	_lists()
	_tables()
	_unlisted()
	_lane_safety()
	print("hull_data_check: %d failures" % _fails)
	get_tree().create_timer(0.3).timeout.connect(func() -> void: get_tree().quit())


## Count one check; print a FAIL line when it did not hold.
func _check(what: String, ok: bool, detail: String = "") -> void:
	if not ok:
		_fails += 1
		print("FAIL ", what, ("  (" + detail + ")") if detail != "" else "")


## The role tags: every row has a list of known tags, each tag lists exactly its hulls, has_role answers right.
func _roles() -> void:
	var all_known := true
	for id: String in Ships.ORDER:
		var row: Dictionary = Ships.HULLS[id]
		if not row.has("roles") or not (row["roles"] is Array):
			all_known = false
			continue
		for tag: Variant in (row["roles"] as Array):
			if not (tag is String) or not Ships.ROLE_TAGS.has(tag):
				all_known = false
	_check("roles: every hull has a roles list of known tags", all_known)
	for tag: String in EXPECTED_ROLES:
		var got: Array[String] = []
		for id: String in Ships.ORDER:
			if Ships.has_role(id, tag):
				got.append(id)
		var want: Array = EXPECTED_ROLES[tag]
		_check("roles: %s lists exactly %s" % [tag, ", ".join(PackedStringArray(want))], str(got) == str(want), "got %s" % str(got))
	_check("roles: ROLE_TAGS holds the six tags", str(Ships.ROLE_TAGS) == str(EXPECTED_ROLES.keys()), str(Ships.ROLE_TAGS))
	var answers := Ships.has_role("bomber", "torpedo") and not Ships.has_role("fighter", "torpedo")
	answers = answers and not Ships.has_role("", "torpedo") and not Ships.has_role("no_such_hull", "torpedo")
	answers = answers and not Ships.has_role("bomber", "no_such_tag")
	_check("roles: has_role answers by hull and tag", answers)


## The default hull, the free hull and the test wing.
func _constants() -> void:
	_check("hulls: DEFAULT_HULL is fighter and costs credits", Ships.DEFAULT_HULL == "fighter" and float(Ships.HULLS[Ships.DEFAULT_HULL]["price"]) > 0.0)
	_check("hulls: FREE_HULL is scout and is free", Ships.FREE_HULL == "scout" and float(Ships.HULLS[Ships.FREE_HULL]["price"]) == 0.0)
	_check("hulls: TEST_WING is scout, fighter, bomber", str(Ships.TEST_WING) == str(["scout", "fighter", "bomber"]))


## The special id of every hull: the lines that read it instead of the hull id depend on these.
func _specials() -> void:
	for id: String in Ships.ORDER:
		var want := String(EXPECTED_SPECIAL.get(id, ""))
		var got := String(Ships.HULLS[id].get("special", ""))
		_check("special: %s is %s" % [id, want], got == want, "got %s" % got)


## The lists in the data layer: every hull they name exists, and the moved lists are the old ones.
func _lists() -> void:
	var named: Array[String] = []
	for k: String in Ships.HULL_PREF:
		named.append_array(_strings(Ships.HULL_PREF[k]))
	named.append_array(_strings(Ships.MOD_PREF.keys()))
	named.append_array(_strings(Ships.WISH_LATE_FIRST.values()))
	for k: String in Ships.WISH_CALL:
		named.append_array(_strings(Ships.WISH_CALL[k]))
	named.append(Ships.WISH_CALL_FIRST)
	named.append_array(_strings(Ships.TEST_WING))
	named.append_array(_strings(RtsHulls.FRIGATE_PAIR))
	named.append_array(_strings(RtsHulls.CORVETTE_PAIR))
	named.append_array(_strings(RtsHulls.SPECIAL_PAIR))
	named.append_array(_strings(RtsHulls.CAPITAL_PAIR))
	var missing: Array[String] = []
	for id: String in named:
		if not Ships.ORDER.has(id):
			missing.append(id)
	_check("lists: every hull named in a data list exists", missing.is_empty(), "unknown: %s" % str(missing))
	_check("lists: the moved lists equal their old values", _same_lists(Ships.HULL_PREF, OLD_HULL_PREF) and _same_lists(Ships.MOD_PREF, OLD_MOD_PREF))


## CS5 slice 1: the ten hulls of Ships.ORDER as they were before the two bomber hulls were built ahead of their sale.
const TEN_HULLS := ["scout", "fighter", "lance", "bomber", "logistics", "support", "flak", "ion", "destroyer", "battlecruiser"]
## How many checks group (f) makes: 3 about the tables as a whole and 10 for each of the two bomber hulls. It is checked last.
const UNLISTED_CHECKS := 23
## The two bomber hulls built ahead of their sale, typed as the check's answer (the plan's starting values; none is a final
## word). "slots" and "mounts" are the rows' lists written out as one text by _unlisted_hull(); the two bands are the plan's spacing
## against the Fighter (light: speed -10 to -15% and turn -25 to -35%; heavy: about -50% speed and -75% turn).
const NEW_HULLS := {
	"bomber_light": {
		"label": "Light Bomber", "blurb": "Fast single-torpedo strike craft", "price": 280.0, "roles": ["torpedo", "heavy_hitter"],
		"hull": 120.0, "shield": 200.0, "energy": 110.0, "radius": 13.0, "length": 36.0, "armour": 2,
		"slots": "m1:ordnance:2:lancet,util1:utility:1:,util2:utility:1:,engine:engine:1:standard,reactor:reactor:1:standard_reactor,shield:shield:1:standard_shield,armour:armour:1:standard_armour,active:active:1:focus,ancient:ancient:1:",
		"mounts": "lancet:fixed:18.0:0.0:0:0",
		"max": 560.0, "turn": 2.24, "accel": 430.0, "reverse": 290.0, "strafe": 250.0, "boost": true,
		"max_band": [0.85, 0.90], "turn_band": [0.65, 0.75],
		"weapon": "lancet", "label_w": "Lancet", "lanes": 1, "dmg": 90.0, "speed": 640.0, "windup": 0.9,
	},
	"bomber_heavy": {
		"label": "Heavy Bomber", "blurb": "Slow five-torpedo siege craft", "price": 480.0, "roles": ["torpedo", "siege", "heavy_hitter"],
		"hull": 230.0, "shield": 300.0, "energy": 140.0, "radius": 17.0, "length": 60.0, "armour": 4,
		"slots": "m1:ordnance:3:heavy_salvo,m2:gun:1:tail_gun,m3:gun:1:tail_gun,util1:utility:1:,engine:engine:1:standard,reactor:reactor:1:standard_reactor,shield:shield:1:standard_shield,armour:armour:1:standard_armour,active:active:1:focus,ancient:ancient:1:",
		"mounts": "heavy_salvo:fixed:30.0:0.0:0:0,tail_gun:auto:-14.0:0.0:60:180,tail_gun:auto:8.0:0.0:90:0",
		"max": 320.0, "turn": 0.8, "accel": 150.0, "reverse": 110.0, "strafe": 70.0, "boost": false,
		"max_band": [0.45, 0.55], "turn_band": [0.20, 0.30],
		"weapon": "heavy_salvo", "label_w": "Heavy salvo", "lanes": 5, "dmg": 80.0, "speed": 480.0, "windup": 2.2,
	},
}


## Count one check of group (f), then make it with _check. The group's own count is compared with the number it must make, last.
func _u(what: String, ok: bool, detail: String = "") -> void:
	_unlisted_n += 1
	_check(what, ok, detail)


## Group (f): 23 checks (CS5 slice 1). Three about the tables as a whole, then ten for each of the two hulls (_unlisted_hull). The two
## bomber hulls are rows of Ships.HULLS and Handling.TABLE with a weapon row each, and they are in no list a player or a computer pilot
## reads: not in Ships.ORDER (no hangar card, no list of unlocked hulls), in no wish list, pair or the test wing.
func _unlisted() -> void:
	_u("unlisted: Ships.ORDER is still the ten hulls it was", str(Ships.ORDER) == str(TEN_HULLS), str(Ships.ORDER))
	var named: String = str(Ships.HULL_PREF) + str(Ships.WISH_CALL) + str(Ships.WISH_LATE_FIRST) + str(Ships.WISH_CALL_FIRST) + str(Ships.TEST_WING) + str(Ships.MOD_PREF.keys()) + str(RtsHulls.FRIGATE_PAIR) + str(RtsHulls.CORVETTE_PAIR) + str(RtsHulls.SPECIAL_PAIR)
	_u("unlisted: no wish list, pair or the test wing names either bomber hull", not named.contains("bomber_light") and not named.contains("bomber_heavy"), named)
	var mb: Dictionary = Handling.TABLE["bomber"]
	var mh: Dictionary = Ships.HULLS["bomber"]
	var mm: Array = mh["mounts"]
	var torp: Dictionary = Weapons.WEAPONS["torpedo"]
	var same: bool = is_equal_approx(float(mb["max"]), 400.0) and is_equal_approx(float(mb["turn"]), 1.15) and is_equal_approx(float(mb["accel"]), 220.0) and not bool(mb["has_boost"])
	same = same and is_equal_approx(float(mh["hull"]), 170.0) and is_equal_approx(float(mh["radius"]), 17.0) and mm.size() == 2 and int(torp["lanes"]) == 3
	_u("unlisted: the Medium Bomber (today's Bomber) is as it was", same, "")
	var fighter: Dictionary = Handling.TABLE["fighter"]
	for id: String in NEW_HULLS:
		_unlisted_hull(id, NEW_HULLS[id], fighter)
	_check("unlisted: group (f) made %d checks, wanted %d" % [_unlisted_n, UNLISTED_CHECKS], _unlisted_n == UNLISTED_CHECKS)


## The ten checks of group (f) for hull `id`, whose typed answer is `want`; `fighter` is the Fighter's handling row.
func _unlisted_hull(id: String, want: Dictionary, fighter: Dictionary) -> void:
	var row: Dictionary = Ships.HULLS.get(id, {})
	var hand: Dictionary = Handling.TABLE.get(id, {})
	_u("unlisted: %s is a row of Ships.HULLS and is not in Ships.ORDER" % id, not row.is_empty() and not Ships.ORDER.has(id), str(Ships.ORDER))
	var roles: Array = row.get("roles", [])
	_u("unlisted: %s has its words, size 0, price, roles and special" % id, String(row.get("label", "")) == String(want["label"]) and String(row.get("blurb", "")) == String(want["blurb"]) and int(row.get("size", -1)) == 0 and is_equal_approx(float(row.get("price", -1.0)), float(want["price"])) and str(roles) == str(want["roles"]) and String(row.get("special", "")) == "focus", str(row.get("label", "")))
	_u("unlisted: %s has its hull, shield, energy, radius, length and armour numbers" % id, is_equal_approx(float(row.get("hull", 0.0)), float(want["hull"])) and is_equal_approx(float(row.get("shield", 0.0)), float(want["shield"])) and is_equal_approx(float(row.get("energy", 0.0)), float(want["energy"])) and is_equal_approx(float(row.get("radius", 0.0)), float(want["radius"])) and is_equal_approx(float(row.get("length", 0.0)), float(want["length"])) and int(row.get("armour", -1)) == int(want["armour"]), str(row.get("hull", 0.0)))
	var slots: Array = row.get("slots", [])
	var slot_text: Array[String] = []
	var weapon_slots: Array[String] = []
	for s: Dictionary in slots:
		slot_text.append("%s:%s:%d:%s" % [s["id"], s["kind"], int(s["size"]), s["stock"]])
		if String(s["kind"]) == "gun" or String(s["kind"]) == "ordnance":
			weapon_slots.append(String(s["stock"]))
	var slots_joined: String = ",".join(PackedStringArray(slot_text))
	_u("unlisted: %s frame (slot ids, kinds, sizes and stock parts)" % id, slots_joined == String(want["slots"]), slots_joined)
	var mount_rows: Array = row.get("mounts", [])
	var mount_text: Array[String] = []
	var mount_weapons: Array[String] = []
	for m: Dictionary in mount_rows:
		var off: Vector2 = m["off"]
		mount_text.append("%s:%s:%.1f:%.1f:%.0f:%.0f" % [m["w"], m["type"], off.x, off.y, float(m["arc"]), float(m.get("face", 0.0))])
		mount_weapons.append(String(m["w"]))
	var mounts_joined: String = ",".join(PackedStringArray(mount_text))
	_u("unlisted: %s mounts (weapon, type, place, arc and face)" % id, mounts_joined == String(want["mounts"]), mounts_joined)
	_u("unlisted: %s weapon slots and mounts name the same weapons in the same order" % id, not weapon_slots.is_empty() and weapon_slots == mount_weapons, str(weapon_slots) + " / " + str(mount_weapons))
	_u("unlisted: %s handling row (top speed, push, turn, booster)" % id, not hand.is_empty() and is_equal_approx(float(hand.get("max", 0.0)), float(want["max"])) and is_equal_approx(float(hand.get("turn", 0.0)), float(want["turn"])) and is_equal_approx(float(hand.get("accel", 0.0)), float(want["accel"])) and is_equal_approx(float(hand.get("reverse", 0.0)), float(want["reverse"])) and is_equal_approx(float(hand.get("strafe", 0.0)), float(want["strafe"])) and bool(hand.get("has_boost", not bool(want["boost"]))) == bool(want["boost"]), str(hand))
	var rs: float = float(hand.get("max", 0.0)) / float(fighter["max"])
	var rt: float = float(hand.get("turn", 0.0)) / float(fighter["turn"])
	var sb: Array = want["max_band"]
	var tb: Array = want["turn_band"]
	print("hull_data_check: SPACING %s: top speed x%.3f and turn x%.3f of the Fighter's (the plan's bands: %s and %s)" % [id, rs, rt, str(sb), str(tb)])
	_u("unlisted: %s top speed and turn against the Fighter are inside the plan's bands" % id, rs >= float(sb[0]) and rs <= float(sb[1]) and rt >= float(tb[0]) and rt <= float(tb[1]), "speed x%.3f turn x%.3f" % [rs, rt])
	var wid: String = String(want["weapon"])
	var def: Dictionary = Weapons.WEAPONS.get(wid, {})
	var pierce: Variant = def.get("pierce")
	_u("unlisted: %s weapon %s (a torpedo run weapon: words, lanes, damage, speed, wind-up, integer pierce)" % [id, wid], not def.is_empty() and String(def.get("label", "")) == String(want["label_w"]) and String(def.get("kind", "")) == "torp" and int(def.get("lanes", -1)) == int(want["lanes"]) and is_equal_approx(float(def.get("dmg", 0.0)), float(want["dmg"])) and is_equal_approx(float(def.get("speed", 0.0)), float(want["speed"])) and is_equal_approx(float(def.get("windup", 0.0)), float(want["windup"])) and pierce is int and int(pierce) == Weapons.PIERCE_TORPEDO, str(def))
	var torp_row: Dictionary = Weapons.WEAPONS["torpedo"]
	var missing: Array[String] = []
	for k: String in torp_row:
		if not def.has(k):
			missing.append(k)
	_u("unlisted: %s weapon %s carries every field the Medium Bomber's torpedo carries" % [id, wid], not def.is_empty() and missing.is_empty(), "missing: " + str(missing))


## Group (g): 4 checks (CS5 slice 2, the five-lane safety slice). A weapon row that sends N torpedo lanes tags the lane numbers 0 to N - 1
## (RunFan.launch), and a torpedo that hits something counts under "torpedo_lane_hit_" plus RunFan.LANE_WORDS[lane] (ProjectilesImpact.hit), so
## the word list must be at least as long as the widest weapon row, its words must differ (or two lanes would share one counter) and its
## first three must stay left, centre and right (the counters of the one-lane and three-lane runs keep their names). The fun probe's hull
## variety is read against the listed hulls (Ships.ORDER), so every listed hull flown equally must read 1.0 whatever the number of hull
## rows built ahead of their sale. The group reads tables and one pure function; it never calls the code that fires a lane.
const TimePart := preload("res://tests/lib/fun_probe_time.gd")
## The words the first three lanes have always been counted under (the one-lane and three-lane runs).
const FIRST_WORDS := ["left", "centre", "right"]
## How many weapon rows carry a "lanes" key at the base of this slice (the Medium Bomber's torpedo, the Lancet and the Heavy salvo).
const LANE_ROWS := 3
## How many checks group (g) makes. It is checked last.
const LANE_CHECKS := 4
## How many checks group (g) has made.
var _lane_n := 0


## Count one check of group (g), then make it with _check.
func _lane_u(what: String, ok: bool, detail: String = "") -> void:
	_lane_n += 1
	_check(what, ok, detail)


## The four checks of group (g) and one REACHED line that says what the first check read.
func _lane_safety() -> void:
	var words: Array = RunFan.LANE_WORDS
	var seen := 0
	var widest := 0
	var short := PackedStringArray()
	for wid: String in Weapons.WEAPONS:
		var row: Dictionary = Weapons.WEAPONS[wid]
		if row.has("lanes"):
			seen += 1
			widest = maxi(widest, int(row["lanes"]))
			if int(row["lanes"]) > words.size():
				short.append("%s sends %d lanes" % [wid, int(row["lanes"])])
	print("hull_data_check: REACHED the lane check read %d weapon rows that send lanes, the widest sends %d lanes, LANE_WORDS holds %d words" % [seen, widest, words.size()])
	_lane_u("lanes: every weapon row that sends lanes has a counter word for each lane", seen >= LANE_ROWS and short.is_empty(), "%s; LANE_WORDS holds %d words; rows with lanes: %d" % [", ".join(short), words.size(), seen])
	var distinct := true
	for a in words.size():
		distinct = distinct and String(words[a]) != ""
		for b in range(a + 1, words.size()):
			distinct = distinct and String(words[a]) != String(words[b])
	_lane_u("lanes: the counter words are all different and none is empty", distinct, str(words))
	_lane_u("lanes: the first three counter words stay left, centre and right", str(words.slice(0, 3)) == str(FIRST_WORDS), str(words))
	var tp = TimePart.new()
	var flown := {}
	for hid: String in Ships.ORDER:
		flown[hid] = 1.0
	tp.hull_minutes = flown
	var variety: float = float(tp.hull_variety())
	_lane_u("lanes: the fun probe's hull variety reads 1.0 when every listed hull is flown equally", absf(variety - 1.0) < 0.0001, "variety %.4f over %d listed hulls and %d hull rows" % [variety, Ships.ORDER.size(), Ships.HULLS.size()])
	_check("lanes: group (g) made %d checks, wanted %d" % [_lane_n, LANE_CHECKS], _lane_n == LANE_CHECKS)


## Every hull of Ships.ORDER has a row in each table keyed by hull.
func _tables() -> void:
	_has_rows("Ships.HULLS", Ships.HULLS.keys())
	_has_rows("Handling.TABLE", Handling.TABLE.keys())
	_has_rows("AurelianShapes.HULLS", AurelianShapes.HULLS.keys())
	_has_rows("CinderShapes.HULLS", CinderShapes.HULLS.keys())
	_has_rows("Formations.HULL_SHORT", Formations.HULL_SHORT.keys())
	_has_rows("Ships.MOD_PREF", Ships.MOD_PREF.keys())
	_has_rows("HullTables.OUTLINES", HullTables.OUTLINES.keys())
	_has_rows("HullTables.TAGS", HullTables.TAGS.keys())
	_has_rows("HullTables.ICON_SHAPES", HullTables.ICON_SHAPES.keys())
	var trial_hulls: Array = []
	for r: Dictionary in HullTables.TRIALS:
		trial_hulls.append(r["hull"])
	_has_rows("HullTables.TRIALS", trial_hulls)


## One case: `keys` holds every hull of Ships.ORDER.
func _has_rows(table: String, keys: Array) -> void:
	var missing: Array[String] = []
	for id: String in Ships.ORDER:
		if not keys.has(id):
			missing.append(id)
	_check("tables: %s has a row for every hull" % table, missing.is_empty(), "missing: %s" % str(missing))


## `values` as a list of texts (a value that is not a text is kept as its text form, so it can never match an id).
func _strings(values: Array) -> Array[String]:
	var out: Array[String] = []
	for v: Variant in values:
		out.append(str(v))
	return out


## Do two tables of lists hold the same keys with the same lists, in the same order?
func _same_lists(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for k: Variant in a:
		if not b.has(k) or str(a[k]) != str(b[k]):
			return false
	return true
