class_name MapPlan
extends RefCounted
## WHAT THIS IS: one map's plan, read from a map file. A map file is a small
## JSON text file (a plain-text list of named values) that says how big the map
## is, where the motherships, lanes, lane turret sites, ore nodes, monster camps,
## jungle entrances and cover patches are, which of the two symmetries relates
## Aurelian's half to Vhorr's, and which parts of the map the map maker
## generates from the seed and which are written out in the file. This script
## reads such a file, checks it, and hands back a MapPlan holding the same
## things in the shapes the game's code already uses (Vector2 points, the node
## and camp dictionaries). A file that fails any check is refused whole, with
## one plain reason, and no half-made plan is ever returned.
##
## HOW IT WORKS: load_file() reads a file and from_dict() reads the same thing
## from an already parsed dictionary; both return {"ok": bool, "why": String,
## "plan": MapPlan}. "why" is empty when "ok" is true. Only whole numbers are
## allowed in a map file (a number with a fraction is refused), so the file
## never depends on how a decimal is rounded: the node value is stored in
## thousandths and the mothership facing in eighths of a half turn, and both
## are turned into the numbers the old constants held (value / 1000.0 is the
## same double as the literal; PI * k / 4.0 gives PI exactly for k = 4). Only
## Aurelian's half is stored (the other half is made from it by the symmetry),
## so the plan keeps the authored half only, except the motherships, whose
## second entry this script works out itself. The standard map is the first map
## file (data/maps/standard.json) and load_standard() reads it.
##
## Not checked here: how many things a file may hold (size caps are not
## enforced yet). The fields boss_spots, each node's "quad" and each rock's kind
## are read, checked for shape and kept on the plan, and nothing uses them yet;
## keep_clear is used by the plan step (MapBuilderPlan), rocks_breakable and the
## optional "scales" (turret and post size, in thousandths) by MapLayout.
##
## A "jungle_team" node may carry the optional key "ore_moves": [[ox, oy, nx, ny], ...]
## (whole numbers: an ore rock's old point and the new point the map maker moves it to
## after drawing it; MapBuilderNodes applies it). Any other kind, an entry that is not
## four numbers and more than ORE_MOVES_MAX entries are refused, naming the node.
##
## A node that has a "gate" may carry the optional key "via": [[x, y], ...] (whole numbers,
## one to VIA_MAX points inside the map): the points its road passes through, in order,
## between the gate's inside point and the node's centre (MapBuilderPlan makes the road).
## A node with no gate, an empty list, more than VIA_MAX points, a point that is not two
## whole numbers inside the map and a via that is not a list are refused, naming the node.
##
## Four optional keys serve the gate walls of a half_turn map: each entrance may
## carry "size" ("small" or "large") and "width" (the gate's gap, in whole units),
## and the top level may carry "level3_roads" (the ids of the nodes whose roads
## are size level 3) and "gate_walls" (the wall records MapBuilderPlan lays: "id",
## "points", "gaps" as [entrance id, 0 or 1], "mirror", and "square" when a gap sits
## on a squared stretch). A missing key is an empty list. A "level3_roads" id that
## is not a node id, a wall with fewer than two points, a point that is not two
## whole numbers, a gap whose id is not an entrance, a copy gap (1) of an entrance
## flagged "partner_closed", a copy gap in a "mirror" wall, a "square" index that is
## not a point before the wall's last, a "mirror" that is not true or false, a gate
## listed twice, and a plan that lists walls but does not cover every gate once
## (a file entrance listed with 0 in a "mirror" wall also covers its copy) are all
## refused, naming the record or id.
##
## The optional top-level key "pebbles": [[x, y, radius], ...] (whole numbers) lists
## small rocks that the map maker adds after every other rock, each with its
## half-turn partner. A plan whose symmetry is not "half_turn", an entry that is not
## three whole numbers, a radius under 1 or over 60 and more than 2000 entries are
## refused, naming the key. A missing key is an empty list.
##
## WHO USES IT: MapLayout holds the active plan and shows its numbers under the
## old constant names; tests/half_turn_check.gd tests the loader. This script
## never reads MapLayout.

## The "format" value every map file carries.
const FORMAT := "halcyon-map"
## The "version" value this script reads.
const VERSION := 1
## Where the standard map's file is.
const STANDARD_PATH := "res://data/maps/standard.json"
## The lane ids, in the order every plan lists them.
const LANE_IDS := ["top", "mid", "bot"]
## The kinds of lane turret site a plan may list.
const SITE_KINDS := ["outer", "inner", "inhibitor"]
## The turret site positions a plan with no "sites" list gets, as fractions of a
## lane's length in thousandths (outer, inner, inhibitor); only the standard map
## is made this way.
const SITE_FRACTIONS_MILLI := {"outer": 460, "inner": 380, "inhibitor": 300}
## The symmetries a plan may have: "mirror" flips left to right, "half_turn"
## turns the map through half a circle about its centre.
const SYMMETRIES := ["mirror", "half_turn"]
## The kinds of cover patch.
const COVER_KINDS := ["cloud", "pocket"]
## The switches in a plan's "generate" list.
const GENERATE_KEYS := ["jungle", "edge", "walls", "fill"]
## The pattern every id must match.
const ID_PATTERN := "^[a-z][a-z0-9_]{0,31}$"
## The smallest and largest turret or post scale a file may ask for, in thousandths.
const SCALE_MIN_MILLI := 500
## The largest turret or post scale a file may ask for, in thousandths.
const SCALE_MAX_MILLI := 5000
## The most entries a node's optional "ore_moves" may list (a sanity cap; the
## map maker checks the count against the node's ore rocks).
const ORE_MOVES_MAX := 12
## The most points a node's optional "via" may list (a sanity cap).
const VIA_MAX := 3
## The most entries the optional "pebbles" list may hold.
const PEBBLES_MAX := 2000
## The smallest radius a pebble may have (world units).
const PEBBLE_R_MIN := 1
## The largest radius a pebble may have (world units).
const PEBBLE_R_MAX := 60

## The map's id (a short lower-case name).
var id := ""
## The map's name as players read it.
var display_name := ""
## The map's width (world units).
var w := 0.0
## The map's height (world units).
var h := 0.0
## The number that starts the map's random number sequence.
var rng_seed := 0
## "mirror" or "half_turn".
var symmetry := "mirror"
## Which lane is each lane's partner: lane id to lane id.
var lane_partner := {}
## Whether the map's rocks can be broken (MapLayout shows it as ROCKS_BREAKABLE;
## AsteroidField.damage() reads it).
var rocks_breakable := true
## How big the map's turrets are, in thousandths (1000 = the usual size): the file's
## optional "scales" {"turret", "post"}; 1000 when the file has none.
var turret_scale_milli := 1000
## How big the map's defense posts are, in thousandths (see turret_scale_milli).
var post_scale_milli := 1000
## Where each team's mothership starts, by team, as [{"pos", "facing"}].
var motherships: Array = []
## No random rocks within this distance (world units) of a mothership.
var base_clear_radius := 0.0
## The lanes: lane id to {"label", "half", "points"} (a list of Vector2).
var lanes := {}
## The plan's own lane turret sites, as [{"id", "lane", "kind", "pos"}] plus
## "slot_dir" (a Vector2) where the site has one; empty when the sites are made
## from site_fractions.
var sites: Array = []
## The site fractions of a plan with no "sites" list (kind to thousandths).
var site_fractions := {}
## One station per lane, as [{"id", "lane", "pos"}]: where the lane's defense
## post stands. Empty for a plan whose posts are worked out from the lane.
var stations: Array = []
## The ore nodes, in the shape of an entry of the old node list: "id", "name",
## "pos", "kind", "lane", "value", "slots", "ore" (only if the file has it),
## "gate" (the index of the entrance, only if the file has it), "slot_dir" (a
## Vector2, only if the file has it), "quad" (only if the file has it) and
## "ore_moves" (only if the file has it: [[Vector2 old, Vector2 new]]) and
## "via" (only if the file has it: [Vector2], the points its road passes through).
var nodes: Array = []
## Aurelian's monster camps, as [{"id", "type", "pos", "quad"}].
var camps: Array = []
## The camps on the centre line, same shape.
var camps_centre: Array = []
## The extra camps of the "camp4" variant, same shape.
var camps_extra: Array = []
## The jungle entrances, as [{"quad", "lane", "inside"}] (the two points are
## Vector2s), plus "partner_closed": true for an entrance whose file entry says its
## partner is shut by a drawn rock, so no partner entrance is made for it, and
## "size" ("small" or "large") and "width" (whole units) where the file has them.
var entrances: Array = []
## The ids of the nodes whose roads are size level 3 (the file's "level3_roads";
## empty when the file has none).
var level3_roads: Array = []
## The gate wall records of the file's "gate_walls" (empty when it has none), each
## as {"id": String, "points": Array of Vector2, "gaps": Array of [entrance id,
## 0 or 1, the entrance's index in `entrances`], "mirror": bool, "square": Array
## of int}.
var gate_walls: Array = []
## The id of each entrance, in the same order as entrances.
var entrance_ids: Array = []
## The cover patches the plan authors, as [{"id", "kind", "pos", "size",
## "rot_deg"}] (pos and size are Vector2s, rot_deg a whole number of degrees).
var cover: Array = []
## The boss spots, as [{"id", "pos", "clear"}] (kept, nothing uses them yet).
var boss_spots: Array = []
## The keep-clear circles, as [{"pos", "r"}] (MapLayout shows them as KEEP_CLEAR; the
## plan step adds them to the map builder's keep-out list).
var keep_clear: Array = []
## Which parts of the map are made from the seed: "jungle", "edge", "walls",
## "fill" to true or false.
var generate := {}
## The rocks written out in the file, each as [x, y, radius, kind] (whole
## numbers); each is followed by its partner when the map is built.
var rocks: Array = []
## The rocks written out in the file that have no partner, same shape.
var rocks_unpaired: Array = []
## The pebbles written out in the file (the optional "pebbles" key), each as
## [x, y, radius] (whole numbers); each is followed by its partner when the map
## is built, after every other rock. Empty when the file has none.
var pebbles: Array = []

## The first reason the file was refused ("" while it is fine).
var _why := ""
## The ids seen so far, as "group/id", to refuse a repeated id.
var _seen := {}
## The pattern every id must match, compiled.
var _id_re := RegEx.new()


## Read the map file at `path` and return {"ok", "why", "plan"}: the plan when
## the file is sound, else ok false with the reason and a null plan.
static func load_file(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return _refused("cannot read the file %s" % path)
	var parsed := JSON.new()
	if parsed.parse(f.get_as_text()) != OK:
		return _refused("the file is not valid JSON (line %d: %s)" % [parsed.get_error_line(), parsed.get_error_message()])
	if not (parsed.data is Dictionary):
		return _refused("the file is not a JSON object")
	return from_dict(parsed.data)


## Check the parsed map file `d` and return {"ok", "why", "plan"}: the plan when
## it is sound, else ok false with the first reason and a null plan.
static func from_dict(d: Dictionary) -> Dictionary:
	var p := MapPlan.new()
	p._read(d)
	if p._why != "":
		return _refused(p._why)
	return {"ok": true, "why": "", "plan": p}


## The standard map's plan, read from its file. The file is part of the game, so
## a refusal is an error and an empty plan comes back (which nothing uses).
static func load_standard() -> MapPlan:
	var r := load_file(STANDARD_PATH)
	if not bool(r["ok"]):
		push_error("MapPlan: the standard map file is unusable: %s" % str(r["why"]))
		return MapPlan.new()
	return r["plan"]


## The answer for a refused file.
static func _refused(why: String) -> Dictionary:
	return {"ok": false, "why": why, "plan": null}


## Remember the first reason the file is refused.
func _fail(msg: String) -> void:
	if _why == "":
		_why = msg


## Read the whole file; the first failed check ends it (`_why` is set).
func _read(d: Dictionary) -> void:
	_id_re.compile(ID_PATTERN)
	if str(d.get("format", "")) != FORMAT:
		_fail("format is not %s" % FORMAT)
		return
	if not _is_num(d.get("version")) or int(d["version"]) != VERSION:
		_fail("version is not %d" % VERSION)
		return
	_scan_whole(d, "plan")
	if _why != "":
		return
	_read_frame(d)
	if _why == "":
		_read_lanes(d)
	if _why == "":
		_read_motherships(d)
	if _why == "":
		_read_entrances(d)
	if _why == "":
		_read_sites_and_stations(d)
	if _why == "":
		_read_nodes(d)
	if _why == "":
		_read_camps(d)
	if _why == "":
		_read_cover(d)
	if _why == "":
		_read_rest(d)
	if _why == "":
		_read_gate_walls(d)
	if _why == "":
		_check_symmetry_rules()


## The name, size, seed and symmetry.
func _read_frame(d: Dictionary) -> void:
	id = _id(d, "map", "plan")
	display_name = _get_str(d, "name", "plan")
	var size := _get_arr(d, "size", "plan")
	if _why == "":
		if size.size() != 2 or int(size[0]) <= 0 or int(size[1]) <= 0:
			_fail("size is not two positive numbers")
			return
		w = float(int(size[0]))
		h = float(int(size[1]))
	rng_seed = _get_int(d, "seed", "plan")
	symmetry = _get_str(d, "symmetry", "plan")
	if _why == "" and not (symmetry in SYMMETRIES):
		_fail("symmetry %s is not one of %s" % [symmetry, str(SYMMETRIES)])
	rocks_breakable = _get_bool(d, "rocks_breakable", "plan")
	base_clear_radius = float(_get_int(d, "base_clear_radius", "plan"))
	if _why == "" and base_clear_radius < 0.0:
		_fail("base_clear_radius is negative")


## The lanes, the lane partners, and the rule that each lane is the reversed
## partner of its partner lane.
func _read_lanes(d: Dictionary) -> void:
	var list := _get_arr(d, "lanes", "plan")
	if _why != "":
		return
	if list.size() != LANE_IDS.size():
		_fail("lanes are not exactly %s" % str(LANE_IDS))
		return
	for i in list.size():
		var where := "lanes[%d]" % i
		var l := _as_dict(list[i], where)
		var lane_id := _id(l, "lane", where)
		if _why != "":
			return
		if lane_id != LANE_IDS[i]:
			_fail("%s is %s, want %s" % [where, lane_id, LANE_IDS[i]])
			return
		var half := _get_int(l, "half", where)
		if _why == "" and half <= 0:
			_fail("%s half is not positive" % where)
		var raw := _get_arr(l, "points", where)
		if _why == "" and raw.size() < 2:
			_fail("%s has fewer than two points" % where)
		var pts: Array = []
		for j in raw.size():
			pts.append(_to_point(raw[j], "%s.points[%d]" % [where, j]))
		if _why != "":
			return
		lanes[lane_id] = {"label": _get_str(l, "label", where), "half": float(half), "points": pts}
	var want := {}
	for lane_id: String in LANE_IDS:
		want[lane_id] = lane_id
	if symmetry == "half_turn":
		want = {"top": "bot", "mid": "mid", "bot": "top"}
	var given := _get_dict(d, "lane_partner", "plan")
	if _why != "":
		return
	if given.size() != want.size():
		_fail("lane_partner does not list exactly the lanes")
		return
	for lane_id: String in LANE_IDS:
		if str(given.get(lane_id, "")) != str(want[lane_id]):
			_fail("lane_partner of %s is %s, want %s" % [lane_id, str(given.get(lane_id, "")), str(want[lane_id])])
			return
		lane_partner[lane_id] = str(want[lane_id])
	for lane_id: String in LANE_IDS:
		var mine: Array = lanes[lane_id]["points"]
		var other: Array = lanes[lane_partner[lane_id]]["points"]
		if mine.size() != other.size():
			_fail("lane %s and its partner lane have different point counts" % lane_id)
			return
		for i in mine.size():
			if mine[i] != _partner(other[other.size() - 1 - i]):
				_fail("lane %s point %d is not the partner of its partner lane's reversed points" % [lane_id, i])
				return


## Aurelian's mothership; Vhorr's is worked out from it by the symmetry.
func _read_motherships(d: Dictionary) -> void:
	var list := _get_arr(d, "motherships", "plan")
	if _why == "" and list.size() != 1:
		_fail("motherships must list team 0 only")
	if _why != "":
		return
	var m := _as_dict(list[0], "motherships[0]")
	if _why == "" and _get_int(m, "team", "motherships[0]") != 0:
		_fail("motherships[0] is not team 0")
	var pos := _get_point(m, "pos", "motherships[0]")
	var k0 := _get_int(m, "facing_eighths", "motherships[0]")
	if _why != "":
		return
	var other_pos := Vector2(w - pos.x, pos.y)
	var k1 := 4 - k0
	if symmetry == "half_turn":
		other_pos = Vector2(w - pos.x, h - pos.y)
		k1 = k0 + 4
	motherships = [
		{"pos": pos, "facing": PI * float(k0) / 4.0},
		{"pos": other_pos, "facing": PI * float(k1) / 4.0},
	]


## The jungle entrances.
func _read_entrances(d: Dictionary) -> void:
	var list := _get_arr(d, "entrances", "plan")
	for i in list.size():
		var where := "entrances[%d]" % i
		var e := _as_dict(list[i], where)
		var eid := _id(e, "entrance", where)
		var quad := _get_str(e, "quad", where)
		var lane_pt := _get_point(e, "lane_pt", where)
		var inside := _get_point(e, "inside", where)
		if _why != "":
			return
		var entry := {"quad": quad, "lane": lane_pt, "inside": inside}
		if e.has("partner_closed") and _get_bool(e, "partner_closed", where):
			entry["partner_closed"] = true
		if e.has("size"):
			var sz := _get_str(e, "size", where)
			if _why == "" and sz != "small" and sz != "large":
				_fail("%s size is not small or large" % where)
			entry["size"] = sz
		if e.has("width"):
			var wd := _get_int(e, "width", where)
			if _why == "" and wd <= 0:
				_fail("%s width is not positive" % where)
			entry["width"] = wd
		if _why != "":
			return
		entrance_ids.append(eid)
		entrances.append(entry)


## The lane turret sites (or the fractions that make them) and the stations.
func _read_sites_and_stations(d: Dictionary) -> void:
	var list := _get_arr(d, "sites", "plan")
	for i in list.size():
		var where := "sites[%d]" % i
		var s := _as_dict(list[i], where)
		var sid := _id(s, "node", where)
		var lane := _get_lane(s, "lane", where)
		var kind := _get_str(s, "kind", where)
		if _why == "" and not (kind in SITE_KINDS):
			_fail("%s kind %s is not one of %s" % [where, kind, str(SITE_KINDS)])
		var pos := _get_point(s, "pos", where)
		if _why != "":
			return
		var site := {"id": sid, "lane": lane, "kind": kind, "pos": pos}
		if s.has("slot_dir"):
			site["slot_dir"] = _to_dir(s["slot_dir"], where + ".slot_dir")
		sites.append(site)
	if _why != "":
		return
	if sites.is_empty():
		var fr := _get_dict(d, "site_fractions_milli", "plan")
		if _why != "":
			return
		if fr.size() != SITE_FRACTIONS_MILLI.size():
			_fail("site_fractions_milli does not list exactly the three site kinds")
			return
		for kind: String in SITE_FRACTIONS_MILLI:
			if not fr.has(kind) or int(fr[kind]) != int(SITE_FRACTIONS_MILLI[kind]):
				_fail("site_fractions_milli of %s is not %d" % [kind, int(SITE_FRACTIONS_MILLI[kind])])
				return
			site_fractions[kind] = int(fr[kind])
	var slist := _get_arr(d, "stations", "plan")
	for i in slist.size():
		var where := "stations[%d]" % i
		var st := _as_dict(slist[i], where)
		var stid := _id(st, "station", where)
		var lane := _get_lane(st, "lane", where)
		var pos := _get_point(st, "pos", where)
		if _why != "":
			return
		stations.append({"id": stid, "lane": lane, "pos": pos})
	if stations.is_empty() and symmetry == "half_turn":
		_fail("a half_turn plan needs one station per lane")
	elif not stations.is_empty():
		if stations.size() != LANE_IDS.size():
			_fail("stations are neither empty nor one per lane")
			return
		for lane_id: String in LANE_IDS:
			var count := 0
			for st: Dictionary in stations:
				count += 1 if str(st["lane"]) == lane_id else 0
			if count != 1:
				_fail("lane %s has %d stations, want 1" % [lane_id, count])
				return


## The ore nodes.
func _read_nodes(d: Dictionary) -> void:
	var list := _get_arr(d, "nodes", "plan")
	for i in list.size():
		var where := "nodes[%d]" % i
		var n := _as_dict(list[i], where)
		var nid := _id(n, "node", where)
		var nm := _get_str(n, "name", where)
		var kind := _get_str(n, "kind", where)
		var lane := _get_lane(n, "lane", where)
		var pos := _get_point(n, "pos", where)
		var milli := _get_int(n, "value_milli", where)
		var slots := _get_int(n, "slots", where)
		if _why == "" and (milli <= 0 or slots < 1 or slots > 3):
			_fail("%s has a value or slot count out of range" % where)
		if _why != "":
			return
		var node := {"id": nid, "name": nm, "pos": pos, "kind": kind, "lane": lane, "value": float(milli) / 1000.0, "slots": slots}
		if n.has("ore"):
			node["ore"] = _get_int(n, "ore", where)
		if n.has("ore_moves"):
			node["ore_moves"] = _read_ore_moves(n["ore_moves"], kind, "%s (%s)" % [where, nid])
		if n.has("gate"):
			var gate := _get_str(n, "gate", where)
			var at := entrance_ids.find(gate)
			if _why == "" and at < 0:
				_fail("%s gate %s is not an entrance" % [where, gate])
			node["gate"] = at
		if n.has("via"):
			node["via"] = _read_via(n["via"], n.has("gate"), "%s (%s)" % [where, nid])
		if n.has("slot_dir"):
			node["slot_dir"] = _to_dir(n["slot_dir"], where + ".slot_dir")
		if n.has("quad"):
			node["quad"] = _get_str(n, "quad", where)
		if _why != "":
			return
		nodes.append(node)


## The optional "ore_moves" of the node record `where` (of kind `kind`): a list of
## [ox, oy, nx, ny] (whole numbers, the old and the new point of one ore rock),
## returned as [[Vector2 old, Vector2 new]]. Refused (`_fail`, naming the node)
## on any kind but "jungle_team", on an entry that is not four numbers and on
## more than ORE_MOVES_MAX entries. How many entries the node can take is checked
## when the map is built.
func _read_ore_moves(v: Variant, kind: String, where: String) -> Array:
	if kind != "jungle_team":
		_fail("%s has ore_moves but is not a jungle_team node" % where)
		return []
	var list := _as_arr(v, where + ".ore_moves")
	if _why == "" and list.size() > ORE_MOVES_MAX:
		_fail("%s.ore_moves has more than %d entries" % [where, ORE_MOVES_MAX])
	var out: Array = []
	for k in list.size():
		if _why != "":
			return []
		var at := "%s.ore_moves[%d]" % [where, k]
		var e := _as_arr(list[k], at)
		if _why == "" and (e.size() != 4 or not (_is_num(e[0]) and _is_num(e[1]) and _is_num(e[2]) and _is_num(e[3]))):
			_fail("%s is not [ox, oy, nx, ny]" % at)
		if _why != "":
			return []
		var old_p := _to_point([e[0], e[1]], at)
		var new_p := _to_point([e[2], e[3]], at)
		if _why != "":
			return []
		out.append([old_p, new_p])
	return out


## The optional "via" of the node record `where`: a list of [x, y] points (whole numbers
## inside the map), returned as [Vector2] in the order given. `has_gate` is whether the node
## has a "gate". Refused (`_fail`, naming the node) on a node with no gate, on an empty list,
## on more than VIA_MAX points and on a point that is not [x, y] inside the map.
func _read_via(v: Variant, has_gate: bool, where: String) -> Array:
	if _why != "":
		return []
	if not has_gate:
		_fail("%s has via but no gate" % where)
		return []
	var list := _as_arr(v, where + ".via")
	if _why == "" and (list.is_empty() or list.size() > VIA_MAX):
		_fail("%s.via must list 1 to %d points" % [where, VIA_MAX])
	var out: Array = []
	for k in list.size():
		if _why != "":
			return []
		out.append(_to_point(list[k], "%s.via[%d]" % [where, k]))
	if _why != "":
		return []
	return out


## The three camp lists.
func _read_camps(d: Dictionary) -> void:
	camps = _read_camp_list(d, "camps")
	if _why == "":
		camps_centre = _read_camp_list(d, "camps_centre")
	if _why == "":
		camps_extra = _read_camp_list(d, "camps_extra")


## One camp list under `key`, as [{"id", "type", "pos", "quad"}].
func _read_camp_list(d: Dictionary, key: String) -> Array:
	var out: Array = []
	var list := _get_arr(d, key, "plan")
	for i in list.size():
		var where := "%s[%d]" % [key, i]
		var c := _as_dict(list[i], where)
		var cid := _id(c, "camp", where)
		var ctype := _get_str(c, "type", where)
		var quad := _get_str(c, "quad", where)
		var pos := _get_point(c, "pos", where)
		if _why != "":
			return []
		out.append({"id": cid, "type": ctype, "pos": pos, "quad": quad})
	return out


## The cover patches.
func _read_cover(d: Dictionary) -> void:
	var list := _get_arr(d, "cover", "plan")
	for i in list.size():
		var where := "cover[%d]" % i
		var c := _as_dict(list[i], where)
		var cid := _id(c, "cover", where)
		var kind := _get_str(c, "kind", where)
		if _why == "" and not (kind in COVER_KINDS):
			_fail("%s kind %s is not one of %s" % [where, kind, str(COVER_KINDS)])
		var pos := _get_point(c, "pos", where)
		var size := _get_arr(c, "size", where)
		if _why == "" and (size.size() != 2 or int(size[0]) <= 0 or int(size[1]) <= 0):
			_fail("%s size is not two positive numbers" % where)
		var rot := 0
		if c.has("rot_deg"):
			rot = _get_int(c, "rot_deg", where)
		if _why != "":
			return
		cover.append({"id": cid, "kind": kind, "pos": pos, "size": Vector2(float(int(size[0])), float(int(size[1]))), "rot_deg": rot})


## The optional "scales" {"turret": n, "post": n} (thousandths, whole numbers from
## SCALE_MIN_MILLI to SCALE_MAX_MILLI); a file without it keeps 1000 each.
func _read_scales(d: Dictionary) -> void:
	if not d.has("scales"):
		return
	var sc := _get_dict(d, "scales", "plan")
	if _why != "":
		return
	if sc.size() != 2 or not sc.has("turret") or not sc.has("post"):
		_fail("scales does not list exactly turret and post")
		return
	var t := _get_int(sc, "turret", "scales")
	var p := _get_int(sc, "post", "scales")
	if _why != "":
		return
	if t < SCALE_MIN_MILLI or t > SCALE_MAX_MILLI or p < SCALE_MIN_MILLI or p > SCALE_MAX_MILLI:
		_fail("scales %d and %d are not between %d and %d thousandths" % [t, p, SCALE_MIN_MILLI, SCALE_MAX_MILLI])
		return
	turret_scale_milli = t
	post_scale_milli = p


## The boss spots, keep-clear circles, the generate switches and the rocks.
func _read_rest(d: Dictionary) -> void:
	_read_scales(d)
	if _why != "":
		return
	var bosses := _get_arr(d, "boss_spots", "plan")
	for i in bosses.size():
		var where := "boss_spots[%d]" % i
		var b := _as_dict(bosses[i], where)
		var bid := _id(b, "boss", where)
		var pos := _get_point(b, "pos", where)
		var clear := _get_int(b, "clear", where)
		if _why != "":
			return
		boss_spots.append({"id": bid, "pos": pos, "clear": clear})
	var keeps := _get_arr(d, "keep_clear", "plan")
	for i in keeps.size():
		var where := "keep_clear[%d]" % i
		var k := _as_dict(keeps[i], where)
		var pos := _get_point(k, "pos", where)
		var r := _get_int(k, "r", where)
		if _why != "":
			return
		keep_clear.append({"pos": pos, "r": r})
	var gen := _get_dict(d, "generate", "plan")
	if _why != "":
		return
	if gen.size() != GENERATE_KEYS.size():
		_fail("generate does not list exactly %s" % str(GENERATE_KEYS))
		return
	for key: String in GENERATE_KEYS:
		generate[key] = _get_bool(gen, key, "generate")
	rocks = _read_rock_list(d, "rocks")
	if _why == "":
		rocks_unpaired = _read_rock_list(d, "rocks_unpaired")
	if _why == "":
		_read_pebbles(d)


## The optional "pebbles" list: [[x, y, radius]] of whole numbers, only on a
## half_turn plan (see the header for what is refused). A missing key is an
## empty list.
func _read_pebbles(d: Dictionary) -> void:
	if not d.has("pebbles"):
		return
	if symmetry != "half_turn":
		_fail("pebbles needs a half_turn plan")
		return
	var list := _get_arr(d, "pebbles", "plan")
	if _why == "":
		if list.size() > PEBBLES_MAX:
			_fail("pebbles lists more than %d entries" % PEBBLES_MAX)
	for i in list.size():
		if _why != "":
			return
		var where := "pebbles[%d]" % i
		var pb := _as_arr(list[i], where)
		if _why == "" and pb.size() != 3:
			_fail("%s is not [x, y, radius]" % where)
		if _why == "":
			_to_point([pb[0], pb[1]], where)
		if _why == "" and (not _is_num(pb[2]) or int(pb[2]) < PEBBLE_R_MIN or int(pb[2]) > PEBBLE_R_MAX):
			_fail("%s radius is not between %d and %d" % [where, PEBBLE_R_MIN, PEBBLE_R_MAX])
		if _why != "":
			return
		pebbles.append([int(pb[0]), int(pb[1]), int(pb[2])])


## The optional "level3_roads" and "gate_walls" lists (see the header for what is
## refused). A plan with no "gate_walls" key is not asked to cover its gates.
func _read_gate_walls(d: Dictionary) -> void:
	if d.has("level3_roads"):
		var ids := _get_arr(d, "level3_roads", "plan")
		for i in ids.size():
			var where := "level3_roads[%d]" % i
			if _why != "":
				return
			if not (ids[i] is String):
				_fail("%s is not text" % where)
				return
			var nid := str(ids[i])
			var known := false
			for n: Dictionary in nodes:
				if str(n["id"]) == nid:
					known = true
			if not known:
				_fail("%s %s is not a node id" % [where, nid])
				return
			level3_roads.append(nid)
	if not d.has("gate_walls"):
		return
	var list := _get_arr(d, "gate_walls", "plan")
	var covered := {}
	for i in list.size():
		var where := "gate_walls[%d]" % i
		var rec := _as_dict(list[i], where)
		var wid := _id(rec, "wall", where)
		if _why != "":
			return
		where = "gate_walls %s" % wid
		var raw_pts := _get_arr(rec, "points", where)
		if _why == "" and raw_pts.size() < 2:
			_fail("%s has fewer than 2 points" % where)
		var pts: Array = []
		for k in raw_pts.size():
			pts.append(_to_point(raw_pts[k], "%s.points[%d]" % [where, k]))
		var mir := _get_bool(rec, "mirror", where)
		var raw_gaps := _get_arr(rec, "gaps", where)
		var gaps: Array = []
		for k in raw_gaps.size():
			if _why != "":
				return
			var g := _as_arr(raw_gaps[k], "%s.gaps[%d]" % [where, k])
			if _why == "" and (g.size() != 2 or not (g[0] is String) or not _is_num(g[1]) or (int(g[1]) != 0 and int(g[1]) != 1)):
				_fail("%s.gaps[%d] is not [entrance id, 0 or 1]" % [where, k])
			if _why != "":
				return
			var eid := str(g[0])
			var copy := int(g[1])
			var at := entrance_ids.find(eid)
			if at < 0:
				_fail("%s gap %s is not an entrance" % [where, eid])
				return
			var closed := bool((entrances[at] as Dictionary).get("partner_closed", false))
			if copy == 1 and closed:
				_fail("%s gap %s has a copy, but its partner is closed" % [where, eid])
				return
			if copy == 1 and mir:
				_fail("%s gap %s is a copy gap in a mirror wall" % [where, eid])
				return
			var cover_keys: Array = ["%s/%d" % [eid, copy]]
			if mir and not closed:
				cover_keys.append("%s/1" % eid)
			for key: String in cover_keys:
				if covered.has(key):
					_fail("%s lists gate %s twice" % [where, key])
					return
				covered[key] = true
			gaps.append([eid, copy, at])
		var square: Array = []
		if _why == "" and rec.has("square"):
			var raw_sq := _get_arr(rec, "square", where)
			for k in raw_sq.size():
				if _why == "" and (not _is_num(raw_sq[k]) or int(raw_sq[k]) < 0 or int(raw_sq[k]) >= pts.size() - 1):
					_fail("%s.square[%d] is not a point before the last" % [where, k])
				if _why == "":
					square.append(int(raw_sq[k]))
		if _why != "":
			return
		gate_walls.append({"id": wid, "points": pts, "gaps": gaps, "mirror": mir, "square": square})
	if list.is_empty():
		return
	for k in entrance_ids.size():
		var eid: String = entrance_ids[k]
		var closed := bool((entrances[k] as Dictionary).get("partner_closed", false))
		if not covered.has(eid + "/0"):
			_fail("gate_walls do not cover gate %s" % eid)
			return
		if not closed and not covered.has(eid + "/1"):
			_fail("gate_walls do not cover the copy of gate %s" % eid)
			return


## One rock list under `key`, as [[x, y, radius, kind]] of whole numbers.
func _read_rock_list(d: Dictionary, key: String) -> Array:
	var out: Array = []
	var list := _get_arr(d, key, "plan")
	for i in list.size():
		var where := "%s[%d]" % [key, i]
		var rk := _as_arr(list[i], where)
		if _why == "" and rk.size() != 4:
			_fail("%s is not [x, y, radius, kind]" % where)
		if _why == "":
			_to_point([rk[0], rk[1]], where)
		if _why == "" and int(rk[2]) <= 0:
			_fail("%s radius is not positive" % where)
		if _why != "":
			return []
		out.append([int(rk[0]), int(rk[1]), int(rk[2]), int(rk[3])])
	return out


## The rules that only a half_turn plan has: a copy on the centre line is not a
## half-turn partner, and the generators that work by mirroring stay off.
func _check_symmetry_rules() -> void:
	if symmetry != "half_turn":
		return
	if not camps_centre.is_empty():
		_fail("a half_turn plan cannot have camps_centre")
		return
	for n: Dictionary in nodes:
		if str(n["kind"]) == "jungle_shared":
			_fail("a half_turn plan cannot have a jungle_shared node (%s)" % str(n["id"]))
			return
	for key: String in ["edge", "walls", "fill"]:
		if bool(generate[key]):
			_fail("a half_turn plan cannot have generate.%s on" % key)
			return


## The partner of point `p` under this plan's symmetry.
func _partner(p: Vector2) -> Vector2:
	if symmetry == "half_turn":
		return Vector2(w - p.x, h - p.y)
	return Vector2(w - p.x, p.y)


## Is `v` a number (JSON gives whole and fractional numbers as floats)?
func _is_num(v: Variant) -> bool:
	return v is float or v is int


## Refuse any number in `v` (looked into, lists and dictionaries too) that has a
## fraction. `where` names the place for the reason.
func _scan_whole(v: Variant, where: String) -> void:
	if _why != "":
		return
	if v is Dictionary:
		for k in v:
			_scan_whole(v[k], "%s.%s" % [where, str(k)])
	elif v is Array:
		for i in v.size():
			_scan_whole(v[i], "%s[%d]" % [where, i])
	elif v is float:
		if not is_finite(v) or v != floorf(v):
			_fail("%s is not a whole number" % where)


## The value at `key` of `d` if it is there, else a failure naming `where`.
func _need(d: Dictionary, key: String, where: String) -> Variant:
	if _why != "":
		return null
	if not d.has(key):
		_fail("%s has no %s" % [where, key])
		return null
	return d[key]


## A string field.
func _get_str(d: Dictionary, key: String, where: String) -> String:
	var v: Variant = _need(d, key, where)
	if _why != "":
		return ""
	if not (v is String):
		_fail("%s.%s is not text" % [where, key])
		return ""
	return v


## A whole-number field.
func _get_int(d: Dictionary, key: String, where: String) -> int:
	var v: Variant = _need(d, key, where)
	if _why != "":
		return 0
	if not _is_num(v):
		_fail("%s.%s is not a number" % [where, key])
		return 0
	return int(v)


## A true-or-false field.
func _get_bool(d: Dictionary, key: String, where: String) -> bool:
	var v: Variant = _need(d, key, where)
	if _why != "":
		return false
	if not (v is bool):
		_fail("%s.%s is not true or false" % [where, key])
		return false
	return v


## A list field.
func _get_arr(d: Dictionary, key: String, where: String) -> Array:
	var v: Variant = _need(d, key, where)
	if _why != "":
		return []
	if not (v is Array):
		_fail("%s.%s is not a list" % [where, key])
		return []
	return v


## A dictionary field.
func _get_dict(d: Dictionary, key: String, where: String) -> Dictionary:
	var v: Variant = _need(d, key, where)
	if _why != "":
		return {}
	if not (v is Dictionary):
		_fail("%s.%s is not an object" % [where, key])
		return {}
	return v


## `v` as a dictionary, else a failure naming `where`.
func _as_dict(v: Variant, where: String) -> Dictionary:
	if _why != "":
		return {}
	if not (v is Dictionary):
		_fail("%s is not an object" % where)
		return {}
	return v


## `v` as a list, else a failure naming `where`.
func _as_arr(v: Variant, where: String) -> Array:
	if _why != "":
		return []
	if not (v is Array):
		_fail("%s is not a list" % where)
		return []
	return v


## The id field of `d`, which must match ID_PATTERN and not repeat within `group`.
func _id(d: Dictionary, group: String, where: String) -> String:
	var s := _get_str(d, "id", where)
	if _why != "":
		return ""
	if _id_re.search(s) == null:
		_fail("%s id '%s' does not match %s" % [where, s, ID_PATTERN])
		return ""
	var key := "%s/%s" % [group, s]
	if _seen.has(key):
		_fail("%s id '%s' is used twice" % [where, s])
		return ""
	_seen[key] = true
	return s


## A lane id field, which must name one of the lanes.
func _get_lane(d: Dictionary, key: String, where: String) -> String:
	var s := _get_str(d, key, where)
	if _why == "" and not (s in LANE_IDS):
		_fail("%s.%s names the unknown lane %s" % [where, key, s])
		return ""
	return s


## A point field: [x, y] of whole numbers inside the map.
func _get_point(d: Dictionary, key: String, where: String) -> Vector2:
	var v: Variant = _need(d, key, where)
	return _to_point(v, "%s.%s" % [where, key])


## `v` as a point: [x, y] of whole numbers inside [0, size].
func _to_point(v: Variant, where: String) -> Vector2:
	if _why != "":
		return Vector2.ZERO
	if not (v is Array) or (v as Array).size() != 2 or not _is_num(v[0]) or not _is_num(v[1]):
		_fail("%s is not [x, y]" % where)
		return Vector2.ZERO
	var p := Vector2(float(int(v[0])), float(int(v[1])))
	if p.x < 0.0 or p.y < 0.0 or p.x > w or p.y > h:
		_fail("%s %s lies outside the map" % [where, str(p)])
		return Vector2.ZERO
	return p


## `v` as a direction: [dx, dy] of whole numbers, made length 1 only when it is
## not already (so an axis direction stays exact).
func _to_dir(v: Variant, where: String) -> Vector2:
	if _why != "":
		return Vector2.ZERO
	if not (v is Array) or (v as Array).size() != 2 or not _is_num(v[0]) or not _is_num(v[1]):
		_fail("%s is not [dx, dy]" % where)
		return Vector2.ZERO
	var dir := Vector2(float(int(v[0])), float(int(v[1])))
	if dir == Vector2.ZERO:
		_fail("%s is the zero direction" % where)
		return Vector2.ZERO
	if dir.length() != 1.0:
		dir = dir.normalized()
	return dir
