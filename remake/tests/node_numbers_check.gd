extends Node
## WHAT THIS IS: the check of the figure on each ore node: "X/Y" (X the viewer's team's drones at the node, Y the most
## drones the node supports without running dry), its colour by how full the node is, the danger triangle's rule, the
## fade of the figure and the tint of the whole node as the camera pulls out, and that the key that decides when a node is
## drawn again holds what the figure shows. The model behind Y (the ore a drone really brings in each second over a whole
## trip) is held against a real drone's deliveries.
##
## HOW IT WORKS: setup() waits for the match's starting drones and then walks the cases: (a) the numbers of every node,
## (b) the pure arithmetic, (c) the bands on two real nodes with their ore set to chosen fractions (put back afterwards),
## (d) the colours and their distances from the team, scum and danger colours, (e) the fade, also through the real camera,
## (f) a measured case: one drone sent to the nearest ore node and timed over three deliveries, (g) the figure's words and
## the redraw key on a node of each kind with the camera on it, (h) the danger triangle's rule, (i) a look by the screen
## between two reads of a node's haul leaves the second read as it was, (j) and (k) the ore and economy numbers of the
## option --tune and their refusals. The drawing itself is never
## run (a headless run draws nothing). It prints a FAIL line for every case that does not hold, each starting with its case
## letter, INFO lines for the numbers a person may want to read, then "node_numbers_check: N failures (M checks)".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=input --no-admiral-ai --force-hud --seed=7 --test=node_numbers_check
##
## WHO USES IT: main.gd loads it for --test=node_numbers_check (it calls setup()); the lead's run_checks list.

## How far apart two look-alike colours must be: the game's own limit for team and highlight colours, as the flash check
## uses it (its LOOK_DISTANCE), measured in red, green and blue.
const LOOK_DISTANCE := 0.15

## The match.
var world: World
## How many checks ran.
var checks := 0
## How many of them failed.
var fails := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run()


## Count one check; print a FAIL line (starting with the case letter in `what`) when it does not hold.
func _check(what: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if not ok:
		fails += 1
		print("FAIL ", what, ("  (" + detail + ")") if detail != "" else "")


## Wait `n` physics frames (one match tick each).
func _tick(n: int = 1) -> void:
	for i in n:
		await get_tree().physics_frame


## Wait `n` drawn frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## The living drones of `team`, in their stored order.
func _drones_of(team: int) -> Array[MiningDrone]:
	var out: Array[MiningDrone] = []
	for d in world.mining_drones:
		if d.team == team and d.alive:
			out.append(d)
	return out


## The first node of kind `kind` that has ore rocks, or null.
func _first_of_kind(kind: String) -> ResourceNode:
	for n in world.nodes:
		if n.node_kind == kind and n.ore.size() > 0:
			return n
	return null


## The straight-line distance between two colours in red, green and blue.
func _dist(a: Color, b: Color) -> float:
	return sqrt((a.r - b.r) * (a.r - b.r) + (a.g - b.g) * (a.g - b.g) + (a.b - b.b) * (a.b - b.b))


## Case (a): the numbers of every node.
func _case_a() -> void:
	var digits := RegEx.new()
	digits.compile("^[0-9]+/[0-9]+$")
	var mine_rate := float(Structures.MINING_DRONE["mine_rate"])
	var keys := ["drones", "refill", "draw", "breakeven", "fullness"]
	for n in world.nodes:
		if n.ore.size() == 0:
			_check("(a) %s has no rocks: numbers(0) is empty" % n.node_id, n.numbers(0).is_empty())
			_check("(a) %s has no rocks: figure_text(0) is empty" % n.node_id, n.figure_text(0) == "")
			continue
		var nums := n.numbers(0)
		var has_keys := nums.size() == keys.size()
		for k in keys:
			has_keys = has_keys and nums.has(k)
		_check("(a) %s: numbers(0) has exactly the five keys" % n.node_id, has_keys, str(nums.keys()))
		if not has_keys:
			continue
		var count := 0
		for d in world.mining_drones:
			if d.team == 0 and d.node_id == n.node_id:
				count += 1
		_check("(a) %s: drones is the count of team 0 drones there" % n.node_id, int(nums["drones"]) == count, "%d vs %d" % [int(nums["drones"]), count])
		var refill := MapLayout.ORE_REGEN * n.value * float(n.ore.size())
		_check("(a) %s: refill is regrowth x value x rocks" % n.node_id, is_equal_approx(float(nums["refill"]), refill), "%f vs %f" % [float(nums["refill"]), refill])
		var draw := float(nums["draw"])
		_check("(a) %s: 0 < draw < mine_rate" % n.node_id, draw > 0.0 and draw < mine_rate, "draw=%f" % draw)
		_check("(a) %s: breakeven x draw is refill" % n.node_id, absf(float(nums["breakeven"]) * draw - float(nums["refill"])) < 0.001)
		var full := n.total_ore() / n.total_ore_max()
		_check("(a) %s: fullness is ore left over most ore" % n.node_id, absf(float(nums["fullness"]) - full) < 0.000001, "%f vs %f" % [float(nums["fullness"]), full])
		_check("(a) %s: numbers(-1) is empty" % n.node_id, n.numbers(-1).is_empty())
		var text := n.figure_text(0)
		var want := "%d/%d" % [count, ResourceNode.drones_supported(float(nums["refill"]), draw)]
		_check("(a) %s: figure_text is drones/supported" % n.node_id, text == want, "%s vs %s" % [text, want])
		_check("(a) %s: figure_text is digits, a slash and digits" % n.node_id, digits.search(text) != null, text)
		var low := text.to_lower()
		_check("(a) %s: figure_text holds no nan, inf or null" % n.node_id, not ("nan" in low or "inf" in low or "null" in low), text)
		print("INFO (a) %s: figure %s, refill %.1f, draw %.2f, breakeven %.2f" % [n.node_id, text, float(nums["refill"]), draw, float(nums["breakeven"])])


## Case (j): the three ore numbers are rule tunables whose defaults are today's numbers (ORE_PER_ROCK 1200, ORE_REGEN 6, the
## node value scale 1), and each reaches the code that reads it: the start ore of a rock, the figure's refill and a rock's
## regrowth in a tick, the map value after the scale, and the launch option --tune's reader. The new names are reached
## through has_method() and call(), and the tunables through Game.tunables, so the check parses on code that has none of them
## (it is then red on its own FAIL lines). The case awaits nothing, and puts Game.tunables and the rocks' ore back.
func _case_j() -> void:
	var n := _first_of_kind("jungle_team")
	_check("(j) setup: a jungle_team node with ore exists", n != null)
	if n == null:
		return
	var saved_tunables: Dictionary = Game.tunables.duplicate()
	var saved_ore := n.ore.duplicate()
	for tn: String in ["ore_per_rock", "ore_regen", "node_value_scale"]:
		Game.tunables.erase(tn)
	# The defaults are today's numbers.
	_check("(j) the constants are 1200 and 6", MapLayout.ORE_PER_ROCK == 1200.0 and MapLayout.ORE_REGEN == 6.0, "%f and %f" % [MapLayout.ORE_PER_ROCK, MapLayout.ORE_REGEN])
	# A team node's id is built from the plan's id (map_builder_nodes.gd:78, MapLayout.copy_id), so only the nodes whose
	# id is the plan's own are compared with the map file's value; the INFO (j) line names how many and which.
	var compared: Array = []
	for node in world.nodes:
		if node.ore.size() == 0:
			continue
		var from_map := -1.0
		for nd: Dictionary in MapLayout.NODES:
			if str(nd["id"]) == node.node_id:
				from_map = float(nd["value"])
		if from_map >= 0.0:
			_check("(j) %s: the value is the map file's, unscaled" % node.node_id, node.value == from_map, "%f vs %f" % [node.value, from_map])
			compared.append(str(node.node_id))
		var full := true
		for i in node.ore_max.size():
			full = full and float(node.ore_max[i]) == 1200.0 * node.value
		_check("(j) %s: every rock holds 1200 x the value" % node.node_id, full)
	var rocks := float(n.ore.size())
	var plain_refill := float(n.numbers(0)["refill"])
	_check("(j) at the defaults the refill is 6 x value x rocks", plain_refill == 6.0 * n.value * rocks, "%f vs %f" % [plain_refill, 6.0 * n.value * rocks])
	for i in n.ore.size():
		n.ore[i] = 0.0
	n.tick(1.0)
	var plain_grown := float(n.ore[0])
	_check("(j) at the defaults a drained rock regrows 6 x value in a second", plain_grown == minf(float(n.ore_max[0]), 6.0 * n.value * 1.0), "%f" % plain_grown)
	n.ore = saved_ore.duplicate()
	# A tuned ore_regen reaches the refill and the regrowth.
	Game.tunables["ore_regen"] = 7.0
	var tuned_refill := float(n.numbers(0)["refill"])
	_check("(j) ore_regen 7 reaches the refill", tuned_refill == 7.0 * n.value * rocks, "%f vs %f" % [tuned_refill, 7.0 * n.value * rocks])
	for i in n.ore.size():
		n.ore[i] = 0.0
	n.tick(1.0)
	var tuned_grown := float(n.ore[0])
	_check("(j) ore_regen 7 reaches a rock's regrowth", tuned_grown == minf(float(n.ore_max[0]), 7.0 * n.value * 1.0), "%f" % tuned_grown)
	n.ore = saved_ore.duplicate()
	Game.tunables.erase("ore_regen")
	# The helpers and the reader of --tune exist, and the other two tunables reach them.
	var has_rock := n.has_method("rock_ore")
	_check("(j) a node has rock_ore(): the ore in one full rock of a given value", has_rock)
	var has_scale := n.has_method("scaled_value")
	_check("(j) a node has scaled_value(): a map value after the node value scale", has_scale)
	var has_parse := Game.has_method("read_tune_pairs")
	_check("(j) Game has read_tune_pairs(): the reader of the option --tune", has_parse)
	var rock_default := -1.0
	var rock_tuned := -1.0
	var scaled_default := -1.0
	var scaled_tuned := -1.0
	if has_rock:
		rock_default = float(n.call("rock_ore", 2.0))
		_check("(j) rock_ore(2) is 2400 at the default", rock_default == 2400.0, "%f" % rock_default)
		Game.tunables["ore_per_rock"] = 1500.0
		rock_tuned = float(n.call("rock_ore", 2.0))
		_check("(j) ore_per_rock 1500 reaches rock_ore(2): 3000", rock_tuned == 3000.0, "%f" % rock_tuned)
		Game.tunables.erase("ore_per_rock")
		Game.tunables["ore_per_rock"] = 1600.0
		var rock_old := float(n.call("rock_ore", 2.0))
		_check("(j) ore_per_rock 1600 gives the old rock: rock_ore(2) is 3200", rock_old == 3200.0, "%f" % rock_old)
		Game.tunables.erase("ore_per_rock")
	if has_scale:
		scaled_default = float(n.call("scaled_value", 1.25))
		_check("(j) scaled_value(1.25) is 1.25 at the default", scaled_default == 1.25, "%f" % scaled_default)
		Game.tunables["node_value_scale"] = 0.5
		scaled_tuned = float(n.call("scaled_value", 1.25))
		_check("(j) node_value_scale 0.5 reaches scaled_value(1.25): 0.625", scaled_tuned == 0.625, "%f" % scaled_tuned)
		Game.tunables.erase("node_value_scale")
	if has_parse:
		var good: Dictionary = Game.call("read_tune_pairs", "ore_regen:7,ore_per_rock:1500")
		var pairs: Dictionary = good["pairs"]
		_check("(j) read_tune_pairs reads two pairs", str(good["error"]) == "" and pairs.size() == 2 and float(pairs.get("ore_regen", -1.0)) == 7.0 and float(pairs.get("ore_per_rock", -1.0)) == 1500.0, str(good))
		var none: Dictionary = Game.call("read_tune_pairs", "")
		_check("(j) read_tune_pairs of an empty text is no pairs and no error", str(none["error"]) == "" and (none["pairs"] as Dictionary).is_empty(), str(none))
		for bad: String in ["ore_regen:x", "nope:1", "ore_regen:-1", "node_value_scale:0", "ore_per_rock:0", "ore_regen", "ore_regen:1:2"]:
			var refused: Dictionary = Game.call("read_tune_pairs", bad)
			_check("(j) read_tune_pairs refuses %s" % bad, str(refused["error"]) != "", str(refused))
		var zero: Dictionary = Game.call("read_tune_pairs", "ore_regen:0")
		_check("(j) read_tune_pairs allows ore_regen 0 (no regrowth)", str(zero["error"]) == "" and (zero["pairs"] as Dictionary).size() == 1, str(zero))
	print("INFO (j) %s: constants %.1f and %.1f, refill %.4f (6 x value x %d rocks), regrowth in a second %.4f; tuned ore_regen 7: refill %.4f, regrowth %.4f; rock_ore(2) %.1f then %.1f, scaled_value(1.25) %.4f then %.4f (-1 = not there); the map value compared on %d nodes (%s)" % [n.node_id, MapLayout.ORE_PER_ROCK, MapLayout.ORE_REGEN, plain_refill, n.ore.size(), plain_grown, tuned_refill, tuned_grown, rock_default, rock_tuned, scaled_default, scaled_tuned, compared.size(), ", ".join(PackedStringArray(compared))])
	Game.tunables.clear()
	Game.tunables.merge(saved_tunables)
	n.ore = saved_ore


## Case (k): the three economy numbers passive_income, ore_treasury_share and escort_bonus can be set by the launch
## option --tune, like the ore numbers of case (j): read_tune_pairs() reads them, allows 0 for each, refuses a negative
## number and a share above 1 (ore_treasury_share and escort_bonus: Economy pays the pilots 1 minus the treasury's
## share), and keeps the ore rule; tune_clash() (the refusal of --tune beside the variant econ:play) is quiet in this
## match, which runs without econ:play; and a tuned number reaches its reader in Economy (_case_k_readers()). The new
## names are reached through has_method() and call(), so the check parses on code that has none of them (it is then red
## on its own FAIL lines). The case awaits nothing.
func _case_k() -> void:
	var has_parse := Game.has_method("read_tune_pairs")
	_check("(k) setup: Game has read_tune_pairs()", has_parse)
	if not has_parse:
		return
	var three: Dictionary = Game.call("read_tune_pairs", "passive_income:2,ore_treasury_share:0.5,escort_bonus:0.1")
	var tp: Dictionary = three["pairs"]
	_check("(k) read_tune_pairs reads the three economy pairs", str(three["error"]) == "" and tp.size() == 3 and float(tp.get("passive_income", -1.0)) == 2.0 and float(tp.get("ore_treasury_share", -1.0)) == 0.5 and float(tp.get("escort_bonus", -1.0)) == 0.1, str(three))
	for good: String in ["passive_income:0", "ore_treasury_share:0", "escort_bonus:0", "ore_treasury_share:1", "escort_bonus:1", "passive_income:100"]:
		var allowed: Dictionary = Game.call("read_tune_pairs", good)
		_check("(k) read_tune_pairs allows %s" % good, str(allowed["error"]) == "" and (allowed["pairs"] as Dictionary).size() == 1, str(allowed))
	for bad: String in ["passive_income:-1", "ore_treasury_share:-0.1", "escort_bonus:-0.1", "ore_treasury_share:1.5", "escort_bonus:1.01"]:
		var refused: Dictionary = Game.call("read_tune_pairs", bad)
		_check("(k) read_tune_pairs refuses %s" % bad, str(refused["error"]) != "", str(refused))
	for kept: String in ["ore_per_rock:0", "node_value_scale:0"]:
		var still: Dictionary = Game.call("read_tune_pairs", kept)
		_check("(k) the ore rule stands: read_tune_pairs refuses %s" % kept, str(still["error"]) != "", str(still))
	var has_clash := Game.has_method("tune_clash")
	_check("(k) Game has tune_clash(): the refusal of --tune beside econ:play", has_clash)
	var econ_off := Game.variant("econ") != "play" and Game.variant_for(0, "econ") != "play" and Game.variant_for(1, "econ") != "play"
	_check("(k) setup: this match runs without econ:play", econ_off)
	if has_clash:
		var quiet := str(Game.call("tune_clash", {"passive_income": 1.0}))
		_check("(k) tune_clash() is quiet without econ:play", quiet == "", quiet)
		var no_pairs := str(Game.call("tune_clash", {}))
		_check("(k) tune_clash() of no pairs is quiet", no_pairs == "", no_pairs)
	_case_k_readers()


## The readers of case (k): Economy's passive trickle, the treasury's share of delivered ore and the escort bonus, each at
## three settings of its tuned number, read through a team 0 pilot record that is not a crew, the team 0 treasury and a
## team 0 mining drone with that pilot as its one escort. Each reading is a difference, so the gear's income, the bounty
## gear and the income multipliers cancel out: the change from the low setting to the high one must be twice the change
## from the low setting to the middle one. It awaits nothing, and puts back Game.tunables, the team's treasury and ore
## count, every pilot's credits and pay, and the drone's escorts.
func _case_k_readers() -> void:
	var p: PilotProfile = null
	for q: PilotProfile in world.profiles:
		if p == null and q.team == 0 and not q.is_crew and q.state != "dead":
			p = q
	var drones := _drones_of(0)
	_check("(k) setup: a team 0 pilot record and a team 0 drone", p != null and not drones.is_empty())
	if p == null or drones.is_empty():
		return
	var d: MiningDrone = drones[0]
	var ts: TeamState = world.teams[0]
	var saved_tunables: Dictionary = Game.tunables.duplicate()
	var saved_credits: Array[float] = []
	var saved_earned: Array[float] = []
	for q: PilotProfile in world.profiles:
		saved_credits.append(q.credits)
		saved_earned.append(q.earned)
	var saved_treasury := ts.treasury
	var saved_ore := ts.ore_delivered
	var saved_escorts: Dictionary = d.escorts.duplicate()
	# The passive trickle: one second at passive_income 0, 1.5 (the default) and 3.
	var trickle: Array[float] = []
	for v: float in [0.0, 1.5, 3.0]:
		Game.tunables["passive_income"] = v
		var before_t := p.earned
		Economy.passive_income(world, 1.0)
		trickle.append(p.earned - before_t)
	_check("(k) passive_income 3 pays twice the base of the default 1.5", trickle[1] - trickle[0] > 0.0 and absf((trickle[2] - trickle[0]) - 2.0 * (trickle[1] - trickle[0])) < 0.001, str(trickle))
	Game.tunables.erase("passive_income")
	# The treasury's share: 100 ore delivered at ore_treasury_share 0, 0.3 and 0.6 (the default).
	var share: Array[float] = []
	for v: float in [0.0, 0.3, 0.6]:
		Game.tunables["ore_treasury_share"] = v
		var before_s := ts.treasury
		Economy.deliver_ore(world, 0, 100.0, null)
		share.append(ts.treasury - before_s)
	_check("(k) ore_treasury_share 0 pays the treasury nothing", absf(share[0]) < 0.001, str(share))
	_check("(k) ore_treasury_share 0.6 pays the treasury twice 0.3", share[1] > 0.0 and absf(share[2] - 2.0 * share[1]) < 0.001, str(share))
	Game.tunables.erase("ore_treasury_share")
	# The escort bonus: 100 ore delivered by the drone with the pilot as its one escort, at escort_bonus 0, 0.2 (the
	# default) and 0.4; the pilot's own ore share is the same in all three.
	var escort: Array[float] = []
	for v: float in [0.0, 0.2, 0.4]:
		Game.tunables["escort_bonus"] = v
		d.escorts.clear()
		d.escorts[p] = true
		var before_e := p.earned
		Economy.deliver_ore(world, 0, 100.0, d)
		escort.append(p.earned - before_e)
	_check("(k) escort_bonus 0.4 pays the escort twice the default 0.2", escort[1] - escort[0] > 0.0 and absf((escort[2] - escort[0]) - 2.0 * (escort[1] - escort[0])) < 0.001, str(escort))
	print("INFO (k) trickle %s, treasury share %s, escort %s (the earned or treasury change at the three settings of each check)" % [str(trickle), str(share), str(escort)])
	# Put everything back.
	d.escorts.clear()
	d.escorts.merge(saved_escorts)
	ts.treasury = saved_treasury
	ts.ore_delivered = saved_ore
	for i in world.profiles.size():
		world.profiles[i].credits = saved_credits[i]
		world.profiles[i].earned = saved_earned[i]
	Game.tunables.clear()
	Game.tunables.merge(saved_tunables)


## Case (b): the pure arithmetic.
func _case_b() -> void:
	_check("(b) trip_draw with no haul is the mining rate", is_equal_approx(ResourceNode.trip_draw(300.0, 40.0, 460.0, 0.0), 40.0))
	var long_trip := ResourceNode.trip_draw(300.0, 40.0, 460.0, 9200.0)
	_check("(b) trip_draw over a haul of 9200 is 300 / (7.5 + 40)", absf(long_trip - 300.0 / 47.5) < 0.01, "%f" % long_trip)
	_check("(b) drones_supported(30, 6.32) is 4", ResourceNode.drones_supported(30.0, 6.32) == 4)
	_check("(b) drones_supported(45, 9) is 5", ResourceNode.drones_supported(45.0, 9.0) == 5)
	_check("(b) drones_supported(30, 40) is 0", ResourceNode.drones_supported(30.0, 40.0) == 0)
	_check("(b) drones_supported(30, 0) is 0, never a division by zero", ResourceNode.drones_supported(30.0, 0.0) == 0)


## Set every rock of node `n` to `f` times its most ore.
func _fill(n: ResourceNode, f: float) -> void:
	for i in n.ore.size():
		n.ore[i] = n.ore_max[i] * f


## Case (c): the bands, on the pure function and on two real nodes.
func _case_c() -> void:
	_check("(c) fullness 1.0 is green", ResourceNode.fullness_band(1.0) == ResourceNode.BAND_GREEN)
	_check("(c) fullness 0.75 is green", ResourceNode.fullness_band(0.75) == ResourceNode.BAND_GREEN)
	_check("(c) fullness 0.7499 is yellow", ResourceNode.fullness_band(0.7499) == ResourceNode.BAND_YELLOW)
	_check("(c) fullness 0.15 is yellow", ResourceNode.fullness_band(0.15) == ResourceNode.BAND_YELLOW)
	_check("(c) fullness 0.1499 is low", ResourceNode.fullness_band(0.1499) == ResourceNode.BAND_LOW)
	_check("(c) fullness 0.0 is low", ResourceNode.fullness_band(0.0) == ResourceNode.BAND_LOW)
	var fractions := [1.0, 0.80, 0.70, 0.20, 0.10]
	var bands := [0, 0, 1, 1, 2]
	for kind in ["jungle_team", "jungle_shared"]:
		var n := _first_of_kind(kind)
		_check("(c) setup: the map has a %s node with ore" % kind, n != null)
		if n == null:
			continue
		var saved := n.ore.duplicate()
		var first_text := ""
		for i in fractions.size():
			var f: float = fractions[i]
			_fill(n, f)
			var nums := n.numbers(0)
			var fullness := float(nums["fullness"])
			_check("(c) %s at %.2f: fullness is %.2f" % [kind, f, f], absf(fullness - f) < 0.001, "%f" % fullness)
			_check("(c) %s at %.2f: the band is %d" % [kind, f, bands[i]], ResourceNode.fullness_band(fullness) == bands[i], "band %d" % ResourceNode.fullness_band(fullness))
			var text := n.figure_text(0)
			if i == 0:
				first_text = text
			_check("(c) %s at %.2f: the figure does not depend on the ore left" % [kind, f], text == first_text, "%s vs %s" % [text, first_text])
		n.ore = saved


## Case (d): the colours.
func _case_d() -> void:
	_check("(d) the low band is the game's danger colour", ResourceNode.band_color(ResourceNode.BAND_LOW) == Palette.DANGER)
	var g := ResourceNode.band_color(ResourceNode.BAND_GREEN)
	var y := ResourceNode.band_color(ResourceNode.BAND_YELLOW)
	var l := ResourceNode.band_color(ResourceNode.BAND_LOW)
	_check("(d) the three band colours are three different colours", g != y and y != l and g != l)
	print("INFO (d) the distance limit is %.2f (the flash check's LOOK_DISTANCE)" % LOOK_DISTANCE)
	var others := {"DANGER": Palette.DANGER, "AMBER": Palette.AMBER, "SCUM_HAZARD": Palette.SCUM_HAZARD, "SCUM_GLOW": Palette.SCUM_GLOW}
	var mine := {"NODE_GREEN": ResourceNode.NODE_GREEN, "NODE_YELLOW": ResourceNode.NODE_YELLOW}
	for mine_name in mine:
		for other_name in others:
			var dist := _dist(mine[mine_name], others[other_name])
			print("INFO (d) %s is %.3f from %s" % [mine_name, dist, other_name])
			_check("(d) %s is more than %.2f from %s" % [mine_name, LOOK_DISTANCE, other_name], dist > LOOK_DISTANCE, "%.3f" % dist)


## Case (e): the fade, on the pure functions and through the real camera.
func _case_e() -> void:
	var full_w := ResourceNode.FIGURE_FULL_VIEW_W
	var gone_w := ResourceNode.FIGURE_GONE_VIEW_W
	var mid_w := (full_w + gone_w) * 0.5
	_check("(e) the figure is fully shown at the near limit", is_equal_approx(ResourceNode.figure_alpha(full_w), 1.0))
	_check("(e) the figure is gone at the far limit", is_equal_approx(ResourceNode.figure_alpha(gone_w), 0.0))
	_check("(e) the figure is half shown in the middle", absf(ResourceNode.figure_alpha(mid_w) - 0.5) < 0.001)
	_check("(e) the figure is fully shown below the near limit", is_equal_approx(ResourceNode.figure_alpha(full_w - 500.0), 1.0))
	_check("(e) the figure is gone above the far limit", is_equal_approx(ResourceNode.figure_alpha(gone_w + 500.0), 0.0))
	_check("(e) no tint at the near limit", is_equal_approx(ResourceNode.tint_alpha(full_w), 0.0))
	_check("(e) the full tint at the far limit", is_equal_approx(ResourceNode.tint_alpha(gone_w), ResourceNode.TINT_ALPHA))
	_check("(e) half the tint in the middle", absf(ResourceNode.tint_alpha(mid_w) - ResourceNode.TINT_ALPHA * 0.5) < 0.001)
	_check("(e) the opening view (6000 across) shows no figure", is_equal_approx(ResourceNode.figure_alpha(6000.0), 0.0))
	_check("(e) the opening view (6000 across) shows the full tint", is_equal_approx(ResourceNode.tint_alpha(6000.0), ResourceNode.TINT_ALPHA))
	var n := _first_of_kind("jungle_team")
	if n == null or world.camera == null:
		_check("(e) setup: a node and the camera exist", false)
		return
	var vw := get_viewport().get_visible_rect().size.x
	for view in [2000.0, 8000.0]:
		world.camera.target_zoom = vw / view
		var settled := false
		for i in 120:
			if absf(world.camera.zoom.x - world.camera.target_zoom) <= 0.005 * world.camera.target_zoom:
				settled = true
				break
			await _frames(1)
		_check("(e) the camera reached the %d view (the camera never reached the close view)" % int(view), settled, "zoom %f target %f" % [world.camera.zoom.x, world.camera.target_zoom])
		var seen := n._view_w()
		var expect := vw / world.camera.zoom.x
		_check("(e) the node reads the view width at %d across" % int(view), absf(seen - expect) <= 0.01 * expect, "%f vs %f" % [seen, expect])
		if view < full_w:
			_check("(e) at %d across the figure shows fully" % int(view), is_equal_approx(ResourceNode.figure_alpha(seen), 1.0), "%f" % ResourceNode.figure_alpha(seen))
		else:
			_check("(e) at %d across the figure is gone" % int(view), is_equal_approx(ResourceNode.figure_alpha(seen), 0.0), "%f" % ResourceNode.figure_alpha(seen))
			_check("(e) at %d across the tint is full" % int(view), is_equal_approx(ResourceNode.tint_alpha(seen), ResourceNode.TINT_ALPHA), "%f" % ResourceNode.tint_alpha(seen))


## Case (f): a drone is sent to the nearest ore node and timed over three deliveries; the model's draw is held against it.
func _case_f() -> void:
	var mine := _drones_of(0)
	if mine.is_empty():
		_check("(f) setup: a living team 0 drone", false)
		return
	var d := mine[0]
	var home := world.mothership(0).global_position
	var near: ResourceNode = null
	for n in world.nodes:
		if n.ore.size() == 0 or (MapLayout.is_team_kind(n.node_kind) and n.side != 0):
			continue
		if near == null or n.global_position.distance_to(home) < near.global_position.distance_to(home):
			near = n
	if near == null:
		_check("(f) setup: an ore node the team may mine", false)
		return
	d.cargo = 0.0
	d.send_to(near.node_id)
	var times: Array[float] = []
	var loads: Array[float] = []
	var prev := d.cargo
	var start := world.time
	var died := false
	while times.size() < 3 and world.time - start < 240.0:
		await _tick()
		if not d.alive:
			died = true
			break
		if prev > 0.5 and d.cargo == 0.0:
			times.append(world.time)
			loads.append(prev)
		prev = d.cargo
	if died or times.size() < 3:
		_check("(f) the drone never finished three trips", false, "deliveries %d, died %s, time %.1f" % [times.size(), str(died), world.time - start])
		return
	var measured := (loads[1] + loads[2]) / (times[2] - times[0])
	var predicted := float(near.numbers(0)["draw"])
	var ratio := predicted / measured if measured > 0.0 else 0.0
	print("INFO (f) node %s: measured draw %.3f, predicted draw %.3f, predicted over measured %.3f" % [near.node_id, measured, predicted, ratio])
	_check("(f) the predicted draw is within a factor of 2 of the measured one", measured > 0.0 and predicted <= 2.0 * measured and predicted >= 0.5 * measured, "measured %.3f predicted %.3f" % [measured, predicted])


## Case (g): the figure on the nodes a player sees: the words and the redraw key, with the camera on one node of each kind.
func _case_g() -> void:
	if world.camera == null:
		_check("(g) setup: the camera exists", false)
		return
	# The screen shows a node's numbers only while the team sees it: the case gives the team sight by switching the fog off.
	var fog_was := Game.fog_off
	Game.fog_off = true
	for kind in ["jungle_team", "jungle_shared"]:
		var n := _first_of_kind(kind)
		_check("(g) setup: the map has a %s node with ore" % kind, n != null)
		if n == null:
			continue
		world.camera.look_at_point(n.global_position)
		await _frames(10)
		var text := n.figure_text(world.viewer_team)
		_check("(g) %s: the viewer's figure is not empty" % kind, text != "", text)
		_check("(g) %s: the node was asked for a picture while the camera was on it" % kind, n._look.size() > 0)
		var key := n._look_key()
		var nums := n.numbers(world.viewer_team)
		var band := ResourceNode.fullness_band(float(nums["fullness"]))
		var tail := key.slice(key.size() - 5)
		var want_y := ResourceNode.drones_supported(float(nums["refill"]), float(nums["draw"]))
		_check("(g) %s: the key ends with the band" % kind, tail[0] == band, str(tail))
		_check("(g) %s: the key holds X" % kind, tail[1] == int(nums["drones"]), str(tail))
		_check("(g) %s: the key holds Y" % kind, tail[2] == want_y, str(tail))
		_check("(g) %s: the key holds the triangle flag" % kind, tail[4] == (1 if ResourceNode.shows_danger(band) else 0), str(tail))
	Game.fog_off = fog_was


## Case (h): the danger triangle goes with the low band and with nothing else.
func _case_h() -> void:
	_check("(h) no triangle in the green band", not ResourceNode.shows_danger(ResourceNode.BAND_GREEN))
	_check("(h) no triangle in the yellow band", not ResourceNode.shows_danger(ResourceNode.BAND_YELLOW))
	_check("(h) a triangle in the low band", ResourceNode.shows_danger(ResourceNode.BAND_LOW))
	var fractions := [1.0, 0.80, 0.70, 0.20, 0.10]
	var want := [false, false, false, false, true]
	for kind in ["jungle_team", "jungle_shared"]:
		var n := _first_of_kind(kind)
		if n == null:
			_check("(h) setup: the map has a %s node with ore" % kind, false)
			continue
		var saved := n.ore.duplicate()
		for i in fractions.size():
			_fill(n, fractions[i])
			var shown := ResourceNode.shows_danger(ResourceNode.fullness_band(float(n.numbers(0)["fullness"])))
			_check("(h) %s at %.2f: the triangle is %s" % [kind, fractions[i], str(want[i])], shown == want[i], str(shown))
		n.ore = saved


## Case (i): a look by the screen between two reads of the game leaves the second read as it was. A node keeps its haul
## (the route length to the drop-off point) per team and works it out again only once the drop-off point has moved more
## than HAUL_REDO, so the moment of that work decides the length. The case moves the viewer's team's mothership (and with
## it the drop-off point) by hand, with no tick in between, and reads the node's draw at the far point twice: once with no
## look between the two reads of the game, once with the screen's own call (_look_key()) between them while the
## mothership is half way. Both second reads must be the same. The mothership and the node's kept hauls are put back.
func _case_i() -> void:
	var t := world.viewer_team
	_check("(i) setup: the viewer has a team", t >= 0, "viewer_team %d" % t)
	if t < 0:
		return
	var ms := world.mothership(t)
	var n := _first_of_kind("jungle_team")
	_check("(i) setup: the viewer's mothership and a jungle_team node with ore exist", ms != null and n != null)
	if ms == null or n == null:
		return
	var home := ms.global_position
	var saved: Dictionary = n._hauls.duplicate(true)
	var away := (WorldMining.drop_off_point(world, t, n.global_position) - n.global_position).normalized()
	var half := home + away * (1.5 * ResourceNode.HAUL_REDO)
	var far := home + away * (2.4 * ResourceNode.HAUL_REDO)
	# The draw half way and the draw at the far point, each worked out fresh.
	n._hauls = {}
	ms.global_position = half
	var draw_half := float(n.numbers(t)["draw"])
	n._hauls = {}
	ms.global_position = far
	var draw_far := float(n.numbers(t)["draw"])
	_check("(i) setup: the draw half way and the draw at the far point differ", not is_equal_approx(draw_half, draw_far), "%f and %f" % [draw_half, draw_far])
	# Two reads of the game with no look between them: at home, then at the far point.
	n._hauls = {}
	ms.global_position = home
	var _home_plain := n.numbers(t)
	ms.global_position = far
	var plain := float(n.numbers(t)["draw"])
	# The same two reads with the screen's own call between them, the mothership half way.
	n._hauls = {}
	ms.global_position = home
	var _home_looked := n.numbers(t)
	ms.global_position = half
	# With the fog off, so that the screen's call reaches the haul whether or not the team sees the node.
	var fog_was := Game.fog_off
	Game.fog_off = true
	var _key := n._look_key()
	Game.fog_off = fog_was
	ms.global_position = far
	var looked := float(n.numbers(t)["draw"])
	_check("(i) a look by the screen between two reads of the game leaves the second read as it was", is_equal_approx(looked, plain), "with the look %f, without %f" % [looked, plain])
	print("INFO (i) %s team %d: draw half way %.4f, at the far point %.4f; second read without a look %.4f, with a look %.4f" % [n.node_id, t, draw_half, draw_far, plain, looked])
	ms.global_position = home
	n._hauls = saved


## Wait for the starting drones, run the cases, print the result.
func _run() -> void:
	var ok := true
	for i in 120:
		if not _drones_of(0).is_empty():
			break
		await _tick()
	ok = not _drones_of(0).is_empty()
	_check("(setup) team 0 has a living drone", ok)
	if not ok:
		_finish()
		return
	_case_a()
	_case_b()
	_case_j()
	_case_k()
	_case_c()
	_case_d()
	_case_h()
	_case_i()
	await _case_e()
	await _case_g()
	await _case_f()
	_finish()


## Print the result line and end the run.
func _finish() -> void:
	print("node_numbers_check: %d failures (%d checks)" % [fails, checks])
	get_tree().quit()
