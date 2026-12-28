extends Node
## WHAT THIS IS: the half-turn check. It tests the map plan's "symmetry" field
## on a small made-up plan (tests/data/half_turn_plan.json) whose two halves
## are related by a half-turn (a turn through 180 degrees about the map's
## centre, so a point (x, y) has its partner at (W - x, H - y)), not by a
## left-right mirror. It builds the map from that plan and checks that every
## rock, node, camp, lane turret site, jungle entrance, lane post and cover
## patch of Aurelian's half has its partner on Vhorr's half. It also checks
## that the plan loader refuses bad files whole, that the standard map still
## loads from its own file with the numbers it always had, and that the
## standard plan is the active plan again when the check ends.
##
## HOW IT WORKS: setup() takes the finished World; the first physics tick runs
## everything at once and quits. Nothing here waits (no await), so no other
## script ever sees the test plan: it is made the active plan, the map is built
## from it with MapBuilder.build(), the answers are read, and the standard plan
## is put back, all inside one function call. Every access to a thing the map
## plan code adds (MapPlan, MapLayout.partner() and the other new functions) goes
## through the loaded script by name, never by a typed call, so a tree without
## them fails by assertion ("map_plan exists") instead of by a parse error. A
## case that needs a missing thing is skipped and counted. Every expected number
## is worked out here from the plan file or from its size, never read back from
## the code under test, except the numbers of the standard map, which are the
## pinned numbers it has always had.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the
## folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --test=half_turn_check
## It needs no match time (it ends within seconds).
##
## HOW TO READ THE OUTPUT: one line per case, "PASS <label>" or "FAIL <label>
## <what is wrong>", then "half_turn_check: N checks, M failures" and, when M is
## 0, "half_turn_check: 0 failures".
##
## WHO USES IT: main.gd loads it for --test=half_turn_check (for --test=<name>
## it loads tests/<name>.gd, adds it after the World and calls setup()).

## The made-up half-turn plan.
const PLAN_PATH := "res://tests/data/half_turn_plan.json"
## The script of the plan loader, tested for before it is loaded.
const PLAN_SCRIPT := "res://scripts/data/map_plan.gd"
## The script of the map facade whose new members are reached by name.
const LAYOUT_SCRIPT := "res://scripts/data/map_layout.gd"
## The functions of the map facade that the symmetry field adds.
const NEEDED := ["use_plan", "use_standard", "partner", "partner_lane", "partner_quad", "home_side", "copy_id"]
## How many cases there are (H01 to H15), for the skipped count when nothing can run.
const CASE_COUNT := 15

## The running match (set by setup()).
var world: World
## True once the checks have run (they run once).
var _done := false
## How many checks have printed a line.
var _checks := 0
## How many of them failed.
var _fails := 0
## How many cases could not run because a thing they need is missing.
var _skipped := 0
## The script of MapLayout, reached by name.
var _ml: Script
## The script of MapPlan, or null when the file is missing.
var _mp: Script
## The test plan as read from its file (every number a float).
var _d: Dictionary = {}
## The test plan's width, in world units.
var _w := 0.0
## The test plan's height, in world units.
var _h := 0.0
## The map built from the test plan.
var _info: MapInfo


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w


## Godot calls this every tick. On the first one, run every check, print the
## result and quit.
func _physics_process(_dt: float) -> void:
	if world == null or _done:
		return
	_done = true
	_run()
	get_tree().quit()


## Run every case, print the verdict.
func _run() -> void:
	var t0 := Time.get_ticks_msec()
	_ml = load(LAYOUT_SCRIPT)
	var names := {}
	for m: Dictionary in _ml.get_script_method_list():
		names[str(m["name"])] = true
	var missing: Array = []
	var have_plan := ResourceLoader.exists(PLAN_SCRIPT)
	if have_plan:
		_mp = load(PLAN_SCRIPT)
	else:
		missing.append("MapPlan")
	for n: String in NEEDED:
		if not names.has(n):
			missing.append(n)
	_check("map_plan exists", missing.is_empty(), "missing: " + str(missing))
	if missing.is_empty():
		_run_cases()
		_check("no case is skipped", _skipped == 0, "%d cases skipped" % _skipped)
	else:
		_skipped = CASE_COUNT
	print("half_turn_check: %d cases skipped" % _skipped)
	print("half_turn_check: %d checks, %d failures" % [_checks, _fails])
	if _fails == 0:
		print("half_turn_check: 0 failures")
	print("RESULT half_turn_check %d failures, %d ms" % [_fails, Time.get_ticks_msec() - t0])


## Make the test plan the active plan, build the map from it, run the cases that
## read the built map, put the standard plan back and run the rest.
func _run_cases() -> void:
	_d = JSON.parse_string(FileAccess.get_file_as_string(PLAN_PATH))
	_w = float(_d["size"][0])
	_h = float(_d["size"][1])
	var loaded: Dictionary = _mp.call("load_file", PLAN_PATH)
	_case("H01 plan: the test plan loads, and each bad input is refused whole with a reason", _h01(loaded))
	if bool(loaded["ok"]):
		# From here to use_standard() nothing may wait: no other script sees the swap.
		_ml.call("use_plan", loaded["plan"])
		_info = MapBuilder.build()
		_case("H02 symmetry: partner is the half-turn (W-x, H-y); mirror stays (W-x, y)", _h02())
		_case("H03 home_side: 0 at Aurelian's mothership, 1 at Vhorr's, and the half-turn diagonal decides the rest", _h03())
		_case("H04 rocks: every built rock has its half-turn partner; the centre rock once; the unpaired rock once", _h04())
		_case("H05 rocks: a rock one unit off the centre is emitted with its partner", _h05())
		_case("H06 nodes: Vhorr's copy of h_top_outer is the bot-lane site at the half-turn position, and plan_node resolves it", _h06())
		_case("H07 nodes: h_j1 has its partner and slot_dir reads back exactly (0, -1)", _h07())
		_case("H08 camps: tl_a becomes br_a at the half-turn position", _h08())
		_case("H09 entrances: e_1 has its partner in quad br", _h09())
		_case("H10 lanes: lane_points of the bot lane for Vhorr starts at Vhorr's mothership; bot is top reversed and halved; mid is its own partner", _h10())
		_case("H11 posts: Vhorr's bot post is the half-turn of Aurelian's top post with along and side negated", _h11())
		_case("H12 cover: the pocket has its half-turn partner with the same size and rotation", _h12())
		_case("H13 stations: each lane's station reaches its partner lane's post", _h13())
		_ml.call("use_standard")
		_case("H14 standard: the standard plan loads from its file; partner is the mirror; home_side is x < CX; the pinned numbers hold", _h14())
	else:
		_skipped += CASE_COUNT - 2
	_case("H15 restore: the standard plan is active again after the check", _h15())


## Print one line for a case: PASS when `bad` is empty, else FAIL with what is wrong.
func _case(label: String, bad: Array) -> void:
	_check(label, bad.is_empty(), "; ".join(PackedStringArray(bad)))


## Print one PASS or FAIL line and count it.
func _check(label: String, ok: bool, detail: String) -> void:
	_checks += 1
	if ok:
		print("PASS %s" % label)
	else:
		_fails += 1
		print("FAIL %s %s" % [label, detail])


## The plan's [x, y] list `a` as a Vector2.
func _pt(a: Array) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))


## The half-turn partner of `p`, worked out here from the plan's size.
func _partner(p: Vector2) -> Vector2:
	return Vector2(_w - p.x, _h - p.y)


## Are `a` and `b` the same point (within a hundredth of a world unit)?
func _near(a: Vector2, b: Vector2) -> bool:
	return a.distance_to(b) < 0.01


## The entry of the built map's list `list` whose "id" is `id`, or an empty dictionary.
func _by_id(list: Array, id: String) -> Dictionary:
	for e: Dictionary in list:
		if str(e.get("id", "")) == id:
			return e
	return {}


## The plan's authored points of lane `lane` as Vector2s.
func _lane_pts(lane: String) -> Array:
	for l: Dictionary in _d["lanes"]:
		if str(l["id"]) == lane:
			var out: Array = []
			for p: Array in l["points"]:
				out.append(_pt(p))
			return out
	return []


## H01: the file loads, and each bad input is refused whole with a reason.
func _h01(loaded: Dictionary) -> Array:
	var bad: Array = []
	if not bool(loaded["ok"]):
		bad.append("the test plan was refused: " + str(loaded["why"]))
	var tries := {}
	tries["missing path"] = _mp.call("load_file", "res://tests/data/no_such_plan.json")
	var d: Dictionary = _d.duplicate(true)
	d["format"] = "other"
	tries["format other"] = _mp.call("from_dict", d)
	d = _d.duplicate(true)
	d["lanes"][2]["points"][1] = [3000, 10600]
	tries["bot lane is not the reversed half-turn of top"] = _mp.call("from_dict", d)
	d = _d.duplicate(true)
	d["sites"][0]["lane"] = "no_such_lane"
	tries["site on an unknown lane"] = _mp.call("from_dict", d)
	d = _d.duplicate(true)
	d["rocks"][0][0] = 3000.5
	tries["fractional number"] = _mp.call("from_dict", d)
	d = _d.duplicate(true)
	d["generate"]["walls"] = true
	tries["half-turn plan with walls on"] = _mp.call("from_dict", d)
	for k: String in tries:
		var r: Dictionary = tries[k]
		if bool(r["ok"]):
			bad.append("%s was accepted" % k)
		elif str(r["why"]) == "":
			bad.append("%s was refused with no reason" % k)
	return bad


## H02: partner is the half-turn, mirror is the left-right flip.
func _h02() -> Array:
	var bad: Array = []
	var p := Vector2(1700, 5000)
	var got: Vector2 = _ml.call("partner", p)
	if got != _partner(p):
		bad.append("partner(%s) is %s, want %s" % [p, got, _partner(p)])
	var mir: Vector2 = _ml.call("mirror", p)
	if mir != Vector2(_w - p.x, p.y):
		bad.append("mirror(%s) is %s, want %s" % [p, mir, Vector2(_w - p.x, p.y)])
	return bad


## H03: home_side at the motherships and at two points the mirror rule gets wrong.
func _h03() -> Array:
	var bad: Array = []
	var m0 := _pt(_d["motherships"][0]["pos"])
	var tries := [[m0, 0], [_partner(m0), 1], [Vector2(2000, 1000), 1], [Vector2(10000, 11000), 0]]
	for t: Array in tries:
		var got: int = int(_ml.call("home_side", t[0]))
		if got != int(t[1]):
			bad.append("home_side(%s) is %d, want %d" % [t[0], got, int(t[1])])
	return bad


## The built rocks that are not ore rocks, as [{p, r}] in the order they were built.
func _plain_rocks() -> Array:
	var out: Array = []
	for i in _info.rock_pos.size():
		if _info.rock_node[i] == 0:
			out.append({"p": _info.rock_pos[i], "r": float(_info.rock_r[i])})
	return out


## H04: the plain rocks are the plan's rocks, each followed by its partner (the
## rock on the centre once), then the unpaired ones; the ore rocks come in pairs.
func _h04() -> Array:
	var bad: Array = []
	var want: Array = []
	for rk: Array in _d["rocks"]:
		var p := _pt(rk)
		want.append({"p": p, "r": float(rk[2])})
		if p.distance_to(_partner(p)) > 1.0:
			want.append({"p": _partner(p), "r": float(rk[2])})
	for rk: Array in _d["rocks_unpaired"]:
		want.append({"p": _pt(rk), "r": float(rk[2])})
	var got := _plain_rocks()
	if got.size() != want.size():
		bad.append("%d plain rocks, want %d" % [got.size(), want.size()])
	for i in mini(got.size(), want.size()):
		if got[i]["p"] != want[i]["p"] or absf(float(got[i]["r"]) - float(want[i]["r"])) > 0.001:
			bad.append("rock %d is %s r %s, want %s r %s" % [i, got[i]["p"], got[i]["r"], want[i]["p"], want[i]["r"]])
			break
	var centre := Vector2(_w * 0.5, _h * 0.5)
	var at_centre := 0
	var at_unpaired := 0
	var at_wrong := 0
	var unpaired := _pt(_d["rocks_unpaired"][0])
	for g: Dictionary in got:
		at_centre += 1 if g["p"] == centre else 0
		at_unpaired += 1 if g["p"] == unpaired else 0
		at_wrong += 1 if g["p"] == _partner(unpaired) else 0
	if at_centre != 1:
		bad.append("the centre rock appears %d times, want 1" % at_centre)
	if at_unpaired != 1:
		bad.append("the unpaired rock appears %d times, want 1" % at_unpaired)
	if at_wrong != 0:
		bad.append("the unpaired rock has a copy")
	var ore: Array = []
	for i in _info.rock_pos.size():
		if _info.rock_node[i] == 1:
			ore.append({"p": _info.rock_pos[i], "r": float(_info.rock_r[i])})
	var ore_want := 0
	for nd: Dictionary in _d["nodes"]:
		ore_want += 2 * int(nd["ore"])
	if ore.size() != ore_want:
		bad.append("%d ore rocks, want %d" % [ore.size(), ore_want])
	for o: Dictionary in ore:
		var found := false
		for q: Dictionary in ore:
			if _near(q["p"], _partner(o["p"])) and absf(float(q["r"]) - float(o["r"])) < 0.001:
				found = true
				break
		if not found:
			bad.append("ore rock at %s has no partner" % o["p"])
			break
	return bad


## H05: the rock one unit off the centre is followed by its partner, same radius.
func _h05() -> Array:
	var bad: Array = []
	var near := Vector2(_w * 0.5 + 1.0, _h * 0.5)
	var got := _plain_rocks()
	var at := -1
	for i in got.size():
		if got[i]["p"] == near:
			at = i
			break
	if at < 0:
		return ["the rock at %s was not built" % near]
	var pr := Vector2(_w * 0.5 - 1.0, _h * 0.5)
	if at + 1 >= got.size() or got[at + 1]["p"] != pr:
		bad.append("the rock at %s is not followed by %s" % [near, pr])
	elif absf(float(got[at + 1]["r"]) - float(got[at]["r"])) > 0.001:
		bad.append("its partner has radius %s, want %s" % [got[at + 1]["r"], got[at]["r"]])
	return bad


## H06: Vhorr's copies of the lane sites stand on the partner lanes at the partner positions.
func _h06() -> Array:
	var bad: Array = []
	var lane_of: Dictionary = _d["lane_partner"]
	for s: Dictionary in _d["sites"]:
		var lane := str(s["lane"])
		var built_id := "cin_%s_%s" % [str(lane_of[lane]), str(s["kind"])]
		var nd := _by_id(_info.nodes, built_id)
		if nd.is_empty():
			bad.append("no node %s" % built_id)
			continue
		if str(nd["lane"]) != str(lane_of[lane]):
			bad.append("%s is on lane %s, want %s" % [built_id, nd["lane"], lane_of[lane]])
		if not _near(nd["pos"], _partner(_pt(s["pos"]))):
			bad.append("%s is at %s, want %s" % [built_id, nd["pos"], _partner(_pt(s["pos"]))])
		var src: Dictionary = _ml.call("plan_node", built_id)
		if str(src.get("id", "")) != str(s["id"]):
			bad.append("plan_node(%s) is %s, want %s" % [built_id, src.get("id", ""), s["id"]])
	return bad


## H07: the jungle node and its partner, and the exact slot direction.
func _h07() -> Array:
	var bad: Array = []
	var plan_nd: Dictionary = _d["nodes"][0]
	var a := _by_id(_info.nodes, "hal_j1")
	var b := _by_id(_info.nodes, "cin_j1")
	if a.is_empty() or b.is_empty():
		return ["hal_j1 or cin_j1 is missing"]
	if not _near(a["pos"], _pt(plan_nd["pos"])):
		bad.append("hal_j1 is at %s, want %s" % [a["pos"], _pt(plan_nd["pos"])])
	if not _near(b["pos"], _partner(a["pos"])):
		bad.append("cin_j1 is at %s, want %s" % [b["pos"], _partner(a["pos"])])
	var sa: PackedVector2Array = a["slot_pos"]
	var sb: PackedVector2Array = b["slot_pos"]
	if sa.size() != sb.size() or sa.is_empty():
		bad.append("slot counts %d and %d" % [sa.size(), sb.size()])
	else:
		for i in sa.size():
			if not _near(sb[i], _partner(sa[i])):
				bad.append("slot %d of cin_j1 is at %s, want %s" % [i, sb[i], _partner(sa[i])])
	var nodes: Array = _ml.get("NODES")
	var dir: Vector2 = nodes[0]["slot_dir"]
	if dir != Vector2(0, -1):
		bad.append("slot_dir is %s, want (0, -1) exactly" % dir)
	return bad


## H08: the camp tl_a and its partner br_a.
func _h08() -> Array:
	var bad: Array = []
	var plan_camp: Dictionary = _d["camps"][0]
	var p := _pt(plan_camp["pos"])
	var a := _by_id(_info.camps, "tl_a")
	var b := _by_id(_info.camps, "br_a")
	if a.is_empty() or not _near(a["pos"], p):
		bad.append("tl_a is missing or not at %s" % p)
	if b.is_empty() or not _near(b["pos"], _partner(p)):
		bad.append("br_a is missing or not at %s" % _partner(p))
	elif str(b["quad"]) != "br":
		bad.append("br_a is in quad %s" % b["quad"])
	return bad


## H09: the entrance in quad tl and its partner in quad br.
func _h09() -> Array:
	var bad: Array = []
	var a: Dictionary = {}
	var b: Dictionary = {}
	for e: Dictionary in _info.entrances:
		if str(e["quad"]) == "tl":
			a = e
		elif str(e["quad"]) == "br":
			b = e
	if a.is_empty() or b.is_empty():
		return ["an entrance in tl or br is missing (%d entrances)" % _info.entrances.size()]
	var pe: Dictionary = _d["entrances"][0]
	if not _near(a["lane"], _pt(pe["lane_pt"])) or not _near(a["inside"], _pt(pe["inside"])):
		bad.append("the tl entrance is not the plan's")
	for k: String in ["lane", "inside", "edge"]:
		if not _near(b[k], _partner(a[k])):
			bad.append("br %s is %s, want %s" % [k, b[k], _partner(a[k])])
	return bad


## H10: Vhorr's bot lane starts at its mothership; each lane is the reversed partner of its partner lane.
func _h10() -> Array:
	var bad: Array = []
	var pts: PackedVector2Array = _ml.call("lane_points", "bot", 1)
	if pts.is_empty() or not _near(pts[0], _info.mothership_pos[1]):
		bad.append("lane_points(bot, 1) does not start at Vhorr's mothership")
	if not _near(_info.mothership_pos[1], _partner(_info.mothership_pos[0])):
		bad.append("Vhorr's mothership is not the partner of Aurelian's")
	var lanes: Dictionary = _ml.get("LANES")
	var lane_of: Dictionary = _ml.get("LANE_PARTNER")
	for lane: String in lanes:
		var mine: Array = lanes[lane]["points"]
		var other: Array = lanes[str(lane_of[lane])]["points"]
		if mine.size() != other.size():
			bad.append("%s has %d points, its partner lane %d" % [lane, mine.size(), other.size()])
			continue
		for i in mine.size():
			var j := other.size() - 1 - i
			if not _near(mine[i], _partner(other[j])):
				bad.append("%s point %d is %s, want %s" % [lane, i, mine[i], _partner(other[j])])
				break
	return bad


## H11: Vhorr's bot post is the half-turn of Aurelian's top post.
func _h11() -> Array:
	var bad: Array = []
	var a: Dictionary = _ml.call("lane_post", "top", 0)
	var b: Dictionary = _ml.call("lane_post", "bot", 1)
	if not _near(b["pos"], _partner(a["pos"])):
		bad.append("pos is %s, want %s" % [b["pos"], _partner(a["pos"])])
	if not _near(b["launch"], _partner(a["launch"])):
		bad.append("launch is %s, want %s" % [b["launch"], _partner(a["launch"])])
	if not _near(b["along"], -(a["along"] as Vector2)):
		bad.append("along is %s, want %s" % [b["along"], -(a["along"] as Vector2)])
	if not _near(b["side"], -(a["side"] as Vector2)):
		bad.append("side is %s, want %s" % [b["side"], -(a["side"] as Vector2)])
	return bad


## H12: the plan's pocket and its partner, with the same size and rotation, and no cloud.
func _h12() -> Array:
	var bad: Array = []
	var pc: Dictionary = _d["cover"][0]
	var patches: Array = MapCover.patches()
	var a := _by_id(patches, str(pc["id"]))
	var b := _by_id(patches, str(pc["id"]) + "_m")
	if a.is_empty() or b.is_empty():
		return ["%s or %s_m is missing" % [pc["id"], pc["id"]]]
	var p := _pt(pc["pos"])
	if not _near(a["pos"], p):
		bad.append("%s is at %s, want %s" % [pc["id"], a["pos"], p])
	if not _near(b["pos"], _partner(p)):
		bad.append("the copy is at %s, want %s" % [b["pos"], _partner(p)])
	if not _near(a["size"], _pt(pc["size"])) or not _near(b["size"], _pt(pc["size"])):
		bad.append("the sizes are %s and %s, want %s" % [a["size"], b["size"], _pt(pc["size"])])
	if int(a.get("rot_deg", -9999)) != int(pc["rot_deg"]) or int(b.get("rot_deg", -9999)) != int(pc["rot_deg"]):
		bad.append("the rotations are %s and %s, want %d" % [a.get("rot_deg", "none"), b.get("rot_deg", "none"), int(pc["rot_deg"])])
	for e: Dictionary in patches:
		if str(e["kind"]) == "cloud":
			bad.append("a cloud %s is on the half-turn map" % e["id"])
	return bad


## H13: each lane's team 0 post stands at the plan's station, and team 1's post on
## that lane is the partner of team 0's post on the partner lane.
func _h13() -> Array:
	var bad: Array = []
	var lane_of: Dictionary = _d["lane_partner"]
	for st: Dictionary in _d["stations"]:
		var lane := str(st["lane"])
		var a: Dictionary = _ml.call("lane_post", lane, 0)
		if not _near(a["pos"], _pt(st["pos"])):
			bad.append("%s post of team 0 is at %s, want %s" % [lane, a["pos"], _pt(st["pos"])])
		var other: Dictionary = _ml.call("lane_post", str(lane_of[lane]), 0)
		var b: Dictionary = _ml.call("lane_post", lane, 1)
		if not _near(b["pos"], _partner(other["pos"])):
			bad.append("%s post of team 1 is at %s, want %s" % [lane, b["pos"], _partner(other["pos"])])
	return bad


## H14: the standard plan from its file, and the numbers the old constants had.
func _h14() -> Array:
	var bad: Array = []
	var w: Variant = _ml.get("W")
	var h: Variant = _ml.get("H")
	var cx: Variant = _ml.get("CX")
	var cy: Variant = _ml.get("CY")
	if typeof(w) != TYPE_FLOAT or typeof(h) != TYPE_FLOAT:
		bad.append("W or H is not a float")
	if w != 40000.0 or h != 31200.0 or cx != 20000.0 or cy != 15600.0:
		bad.append("size is %s x %s, centre %s, %s" % [w, h, cx, cy])
	var seed_v: Variant = _ml.get("SEED")
	if typeof(seed_v) != TYPE_INT or seed_v != 4141:
		bad.append("SEED is %s" % seed_v)
	if _ml.get("BASE_CLEAR_RADIUS") != 6000.0:
		bad.append("BASE_CLEAR_RADIUS is %s" % _ml.get("BASE_CLEAR_RADIUS"))
	var ms: Array = _ml.get("MOTHERSHIPS")
	if ms[1]["pos"] != Vector2(36400, 15600) or ms[1]["facing"] != PI:
		bad.append("the second mothership is %s facing %s" % [ms[1]["pos"], ms[1]["facing"]])
	var lanes: Dictionary = _ml.get("LANES")
	var want_pts := {"top": 4, "mid": 6, "bot": 4}
	var want_half := {"top": 900.0, "mid": 2700.0, "bot": 900.0}
	for lane: String in want_pts:
		if lanes[lane]["points"].size() != want_pts[lane] or lanes[lane]["half"] != want_half[lane]:
			bad.append("lane %s has %d points, half %s" % [lane, lanes[lane]["points"].size(), lanes[lane]["half"]])
	if lanes["mid"]["points"][3] != Vector2(21200, 14200):
		bad.append("mid point 3 is %s" % lanes["mid"]["points"][3])
	var nodes: Array = _ml.get("NODES")
	if nodes.size() != 6:
		bad.append("%d nodes, want 6" % nodes.size())
	else:
		var n2: Dictionary = nodes[2]
		if n2["value"] != 1.25 or n2["ore"] != 6 or n2["gate"] != 3:
			bad.append("NODES[2] is value %s ore %s gate %s" % [n2["value"], n2["ore"], n2["gate"]])
		for nd: Dictionary in nodes:
			if typeof(nd["slots"]) != TYPE_INT or typeof(nd["gate"]) != TYPE_INT:
				bad.append("%s slots or gate is not an int" % nd["id"])
		if (nodes[0] as Dictionary).has("ore") or (nodes[1] as Dictionary).has("ore"):
			bad.append("h_jtop or h_jbot has an ore key")
	var counts := {"CAMPS": 6, "CAMPS_CENTRE": 2, "CAMPS_EXTRA": 2, "ENTRANCES": 10}
	for k: String in counts:
		var arr: Array = _ml.get(k)
		if arr.size() != counts[k]:
			bad.append("%s has %d entries, want %d" % [k, arr.size(), counts[k]])
	var ent: Array = _ml.get("ENTRANCES")
	if ent.size() > 4 and (ent[4]["lane"] != Vector2(6360, 8760) or ent[4]["inside"] != Vector2(7660, 9280)):
		bad.append("ENTRANCES[4] is %s and %s" % [ent[4]["lane"], ent[4]["inside"]])
	var plan_nodes: Array = _ml.call("plan_nodes")
	if plan_nodes.size() != 15:
		bad.append("plan_nodes has %d entries, want 15" % plan_nodes.size())
	var patches: Array = MapCover.patches()
	if patches.size() != 18:
		bad.append("MapCover.patches has %d entries, want 18" % patches.size())
	for p: Vector2 in [Vector2(3600, 15600), Vector2(20000, 5000), Vector2(36400, 15600), Vector2(19999, 100), Vector2(20001, 300)]:
		if _ml.call("partner", p) != _ml.call("mirror", p):
			bad.append("partner(%s) is not the mirror" % p)
		var side := 0 if p.x < float(cx) else 1
		if int(_ml.call("home_side", p)) != side:
			bad.append("home_side(%s) is not %d" % [p, side])
	if _mp.get("SITE_KINDS") != _ml.get("LANE_SITE_KINDS"):
		bad.append("MapPlan.SITE_KINDS differs from MapLayout.LANE_SITE_KINDS")
	return bad


## H15: the standard plan is active again (read at the very end).
func _h15() -> Array:
	var bad: Array = []
	if _ml.get("W") != 40000.0 or _ml.get("H") != 31200.0:
		bad.append("the size is %s x %s, not the standard map's" % [_ml.get("W"), _ml.get("H")])
	if str(_ml.get("SYMMETRY")) != "mirror":
		bad.append("the symmetry is %s, not mirror" % _ml.get("SYMMETRY"))
	return bad
