extends Node
## WHAT THIS IS: the check of the computer Admiral's simple drone rule. With the rule's switch on, the computer
## Admiral sends its free mining drones to the ore nodes it may mine, each node up to its limit (the second number
## of the node's X/Y figure), by the same DRONE_SEND order a human Admiral uses. With the switch off the rule does
## nothing at all.
##
## HOW IT WORKS: setup() loads the rule's script at run time (so a build without the rule fails by name instead of
## failing to parse), reads the switch (the table default is "on", so a run with no --variant for it judges the switch-on case; the off row must pass --variant=ai_drone_rule:off) (a value given with --variant,
## on or off, is honoured: that is how the second row and the off arm of a measure run), then watches the whole match and samples it every 10 seconds of match time. At each sample it
## reads the rule's list of sends (the `sent` records: uid, node_id, x, y, refused, cargo_before, cargo_after,
## picked_ore, best_ore), counts the computer's idle drones, and looks for a node of each class the filter must
## judge (a lane turret site of the enemy, the enemy's own jungle node, a node under 80 ore, a node the enemy
## holds, one of our own nodes). The two classes a 180 second match never makes (a node run dry, a node an enemy
## turret holds) are staged on a real node at the last sample when no sample found one, then put back at once. The
## cases, each with a minimum count so that a rule that sends nothing cannot pass:
##   (a) no send went to a node already at its limit (x at or above y), and the run made at least one send;
##   (b) with the switch off (the second row): the rule made no send, every drone's assign stayed empty, and a
##       computer drone was seen;
##   (c) the filter `wanted` is false for an enemy turret site, an enemy's own jungle node, a node under 80 ore and a
##       node the enemy holds, and true for one of our own nodes with 80 ore or more;
##   (d) no send was refused (every record's `refused` is empty);
##   (e) a drone that carried ore when it was sent still carries it (within 0.001), and at least one did carry ore;
##   (f) every send went to the wanted node below its limit, with no team loss in the last 150 seconds, that has the
##       most ore left (a tie goes to the lower node id; only the own-side nodes are ranked), and there was at least one. The
##       natural records are NOT judged for node order (a record's picked_ore and best_ore are set together, so they
##       always agree); only the staged sends are, against _expected_node(), which this check works out itself from
##       the rule's header sentences (not from the rule's loop);
##   (g) a staged send, made after a team loss was written on the node the rule would have picked, skipped that node
##       and went to the node _expected_node() names.
##   (h) the Admiral's own drone step (AdmiralAI._drone_rule) sends nothing when the AdmiralAI was built by the deputy (its deputy field is set, as deputy.gd sets it)
##       and still sends for the plain computer Admiral: staged call 4 makes both calls with the open state (see _stage_deputy).
##
## THE STAGED CALLS (the match never makes these cases, so the check makes them after the match loop, before any
## case is judged, with no frame in between, and puts every changed field back at once): (1) the richest wanted own-side node
## gets value 0 for one call, so its limit is 0 and the rule must take another node (this lets (a) and (f) fail); (2)
## a drone holds half its hold for one call and the rule is called once more (this lets (e) fail). When no team 0 drone
## is free, which is the likely case, one team 0 drone that already has an assign is freed for the call (its assign
## is cleared, and the call gives it a new one, which stays). Each staged call is printed as a NOTE line, and the
## count of natural loaded sends is printed as INFO (e) natural loaded sends. A staged pass is a test pass, not proof
## that the game ever sends a loaded drone. The on row always makes 23 checks (the check makes the team 0 drones a match left missing, so that two can be staged with; two things can stop the staged calls: with fewer than two of them alive all the same, each staged check fails under its own text; with fewer than two own-side wanted nodes to stage with, the limit call's check is replaced by that setup failure and its node check fails); the off row makes 4. A third staged call (3) writes
## one loss record (TeamState.note_drone_loss) at the node the rule would pick, after the match loop, and calls the rule
## once more: it must skip that node (case (g)). That loss record is written into the emptied loss log of the open state and is dropped when the
## log is put back. This check is written by the same build as the rule, so it is not independent of the rule's author.
## It prints a FAIL line for every case that does not hold, each starting with its case letter, then a
## MEASURE line (seed, switch, mean idle computer drones over the samples, ore each team delivered), then
## "ai_drone_rule_check: N failures (M checks)". The free drones that sit on a node over its limit (the automatic
## choice has no limit) are only printed (INFO (a)), never judged. Both teams are computer in this match, so the
## idle count adds both teams' drones.
##
## THE STAGE 1 PRINTS (lines starting "S1 ", read by a person, never judged): at the first sample at or after 180, 450
## and 900 match seconds the ore each team delivered and the X/Y figure of every node with ore; at every sample how many
## free drones (assign empty) each team has; for every record of the rule's list, at the sample that first reads it, the
## drone's team, state, cargo and position and the node's position (the record itself has none of these, so the time
## is an upper bound, one sample gap after the send); at every later sample one line for each drone the rule sent. A
## mining drone of either team that is killed prints one S1 death line when it dies (time, place, state, node, distance
## from its mothership, whether the rule sent it, and the attacker's fields), and a drone the rule sent that is gone at a
## sample with no death line prints S1 gone_nokill once. If the match ends early (Events.match_over) the check prints
## what it has and the MEASURE line, judges what was seen and prints its result line before the game quits; a check for
## something the run never saw then fails and says NOT SEEN.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/; the second line is
## the switch-off row, which needs the rule's switch to exist):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --sim-only --seed=7 --secs=180 --variant=ai_drone_rule:on --test=ai_drone_rule_check
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --sim-only --seed=7 --secs=180 --variant=ai_drone_rule:off --test=ai_drone_rule_check
##
## WHO USES IT: main.gd loads it for --test=ai_drone_rule_check (it calls setup()); the lead's check list (its rows for the rule
## are the lead's to add) and the twelve-seed measure.

## Where the rule's script lives (reached at run time only, never named in code).
const RULE_PATH := "res://scripts/ai/admiral_drone_rule.gd"
## The rule's switch (a rule variant).
const SWITCH := "ai_drone_rule"
## Seconds of match time between two samples.
const SAMPLE_GAP := 10.0
## A node with less ore than this is dry for the rule (the automatic choice's cutoff).
const DRY_ORE := 80.0
## Longest a record's cargo may drift between the two reads and still count as kept.
const CARGO_TOLERANCE := 0.001
## How many match seconds the run lasts when --secs is not given.
const DEFAULT_SECS := 180.0
## The match seconds at which the stage 1 readout (ore each team delivered and the figure of every node) is printed,
## once each, at the first sample at or after the time.
const S1_READOUTS: Array[float] = [180.0, 450.0, 900.0]
## How many records the rule keeps (its KEEP_SENT). The check cannot read the rule's constant by name, and the rule
## drops its oldest record when its list is full, so a full list would read as no new send: it is a named failure.
const RULE_KEEP_SENT := 256

## The value each own-side wanted node gets for the four staged calls (see _stage_open): its limit Y is then far above X, so the node is below its limit. A team has at most 14 drones.
const OPEN_VALUE := 100.0

## The match.
var world: World
## How many checks ran.
var checks := 0
## How many of them failed.
var fails := 0
## The loaded rule script, or null when it is missing or lacks `wanted` or `sends`.
var rule: Script = null
## Is the switch off in this run (the second row)?
var switch_off := false
## The match seconds the run lasts.
var secs := DEFAULT_SECS
## How many samples were taken.
var samples := 0
## The sum over the samples of the computer's idle drones.
var idle_sum := 0.0
## Did any sample see a living computer drone?
var computer_seen := false
## How many of the rule's records were judged already.
var judged := 0
## Every record read so far (copies, so a later trim of the rule's list does not lose them).
var records: Array = []
## Texts of the drones sent to a node at its limit, by record.
var bad_a: PackedStringArray = PackedStringArray()
## Texts of the drones that had an assign while the switch was off.
var bad_b: PackedStringArray = PackedStringArray()
## Which node classes were judged by (c): class text -> true.
var judged_classes := {}
## The texts of the (c) judgements that failed.
var bad_c: PackedStringArray = PackedStringArray()
## The classes (c) judged, in the order they were judged (for the count of checks).
var class_log: PackedStringArray = PackedStringArray()
## Which of the S1_READOUTS were printed already (same order as S1_READOUTS).
var s1_done: Array[bool] = [false, false, false]
## The match time of the sample before the one being taken (the start of the window a new record was made in).
var s1_prev_t := 0.0
## The unit numbers of the drones the rule sent, in the order their records were read (for the S1 track lines).
var s1_uids: Array[int] = []
## Has the match-over handler run already?
var over_seen := false
## Was the MEASURE line printed already (by the match-over handler)?
var measure_printed := false
## Was the match decided before --secs ran out (Events.match_over)?
var decided := false
## Have the cases been judged already (_verdict)?
var verdict_done := false
## The records the rule made by itself, counted before any staged call.
var natural_n := 0
## Did a read find the rule's list at its cap (RULE_KEEP_SENT records or more)?
var cap_hit := false
## The unit number of the drone the staged limit call sent (-1 before it), so the staged loaded call takes another.
var staged_uid := -1
## The unit numbers of the mining drones whose S1 death line was printed (uid -> true).
var death_uids := {}
## The unit numbers whose S1 gone_nokill line was printed (uid -> true).
var gone_uids := {}
## The text of the (g) staging for the case (g) print ("" before the staging ran).
var g_line := ""
## The team of each drone the rule sent, by unit number, as read when its record was read (-1 when it was gone then).
var s1_team := {}

## The own-side wanted nodes' saved values while the open state is made (node -> its old value).
var _open_values: Dictionary = {}
## Team 0's loss log as it was before the open state emptied it.
var _open_log: Dictionary = {}
## Is the open state made (and not yet put back)?
var _open_made := false


## A stand-in for an enemy turret: it has only the two fields ResourceNode.owner_team reads. It is put in a node's
## slots for one call of the filter and taken out again at once.
class FakeTurret:
	extends RefCounted
	## It counts as alive.
	var alive := true
	## The team that holds the node through it.
	var team := 1


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	Events.match_over.connect(_on_match_over)
	Events.unit_killed.connect(_on_unit_killed)
	_run()


## Count one check; print a FAIL line (starting with the case letter in `what`) when it does not hold.
func _check(what: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if not ok:
		fails += 1
		print("FAIL ", what, ("  (" + detail + ")") if detail != "" else "")


## A check for something the run has to have seen: in a match decided early, its failure says NOT SEEN.
func _check_seen(what: String, ok: bool, detail: String = "") -> void:
	_check(what, ok, ("NOT SEEN: match decided at t=%.1f; " % world.time if decided else "") + detail)


## Load the rule's script now, at run time. Null when the file is missing or does not have both functions.
func _load_rule() -> Script:
	if not ResourceLoader.exists(RULE_PATH):
		return null
	var s := load(RULE_PATH) as Script
	if s == null or not s.has_method("wanted") or not s.has_method("sends"):
		return null
	return s


## The living mining drones of `team`, in their stored order.
func _drones_of(team: int) -> Array[MiningDrone]:
	var out: Array[MiningDrone] = []
	for d in world.mining_drones:
		if d.team == team and d.alive:
			out.append(d)
	return out


## May `team` mine at node `n` as the rule's filter sees it (rocks, not the other team's own node)?
func _mineable(n: ResourceNode, team: int) -> bool:
	return n.ore.size() > 0 and not (MapLayout.is_team_kind(n.node_kind) and n.side != team)


## The rule's list of sends, or an empty list when the rule is missing or the list cannot be read.
func _sent_list() -> Array:
	if rule == null:
		return []
	var v: Variant = rule.get("sent")
	if v is Array:
		return v
	return []


## Read the records added since the last read, and judge each one for (a), (d), (e) and (f).
func _read_records() -> void:
	var sent := _sent_list()
	if sent.size() >= RULE_KEEP_SENT:
		cap_hit = true
	if sent.size() < judged:
		judged = 0
	for i in range(judged, sent.size()):
		var r: Variant = sent[i]
		if not (r is Dictionary):
			continue
		var rec: Dictionary = (r as Dictionary).duplicate()
		records.append(rec)
		_s1_send(rec)
	judged = sent.size()


## One sample of the match: idle computer drones, free drones over a node's limit, drones with an assign, the
## records, and the node classes.
func _sample() -> void:
	samples += 1
	_s1_track()
	var idle := 0
	var over := 0
	for t in 2:
		for d in _drones_of(t):
			computer_seen = true
			if d.state == "idle":
				idle += 1
			if switch_off and d.assign != "":
				bad_b.append("t=%.0f drone %d assign=%s" % [world.time, d.uid, d.assign])
			if d.assign == "":
				var n := world.node_by_id(d.node_id)
				if n != null:
					var nums := n.numbers(t)
					if not nums.is_empty() and int(nums["drones"]) > ResourceNode.drones_supported(float(nums["refill"]), float(nums["draw"])):
						over += 1
	idle_sum += float(idle)
	if not switch_off:
		print("INFO (a) automatic free drones over limit: %d (t=%.0f)" % [over, world.time])
		_read_records()
		if rule != null:
			_find_classes(false)
	_s1_sample()


## The living mining drone with unit number `uid`, or null when it is gone.
func _drone_by_uid(uid: int) -> MiningDrone:
	for d in world.mining_drones:
		if d.uid == uid and d.alive:
			return d
	return null


## How many living mining drones of `team` have an empty assign (the drones the rule could send).
func _free_count(team: int) -> int:
	var n := 0
	for d in _drones_of(team):
		if d.assign == "":
			n += 1
	return n


## The figure of node `n` for `team` as Vector2i(x, y): x is how many of the team's drones are at the node, y how many
## it supports (the same two numbers the rule reads). Vector2i(-1, -1) for a node with no rocks.
func _figure(n: ResourceNode, team: int) -> Vector2i:
	var nums := n.numbers(team)
	if nums.is_empty():
		return Vector2i(-1, -1)
	return Vector2i(int(nums["drones"]), ResourceNode.drones_supported(float(nums["refill"]), float(nums["draw"])))


## The ore each team has delivered so far, as the MEASURE line reads it: Vector2i(team 0, team 1).
func _ore_delivered() -> Vector2i:
	return Vector2i(int(world.teams[0].ore_delivered), int(world.teams[1].ore_delivered))


## Stage 1 prints of one sample (prints only, nothing is judged): the ore and node-figure readout for each readout time
## reached for the first time, and the count of free drones of each team.
func _s1_sample() -> void:
	for k in S1_READOUTS.size():
		if s1_done[k] or world.time < S1_READOUTS[k]:
			continue
		s1_done[k] = true
		var ore := _ore_delivered()
		print("S1 ore t=%.1f ore0=%d ore1=%d" % [world.time, ore.x, ore.y])
		for n in world.nodes:
			if n.ore.size() == 0 or n.total_ore() <= 0.0:
				continue
			var f0 := _figure(n, 0)
			var f1 := _figure(n, 1)
			print("S1 figure t=%.1f node=%s kind=%s x0=%d y0=%d x1=%d y1=%d ore=%.0f" % [world.time, n.node_id, n.node_kind, f0.x, f0.y, f1.x, f1.y, n.total_ore()])
	print("S1 free t=%.1f free0=%d free1=%d" % [world.time, _free_count(0), _free_count(1)])
	s1_prev_t = world.time


## Stage 1 print of one new record of the rule's list, read at this sample. The record has no team, time or position,
## so the line gives the ones the live drone has at this sample, an upper bound of one sample gap after the send.
func _s1_send(rec: Dictionary) -> void:
	var uid := int(rec["uid"])
	if not s1_uids.has(uid):
		s1_uids.append(uid)
	var n := world.node_by_id(str(rec["node_id"]))
	var node_pos := "gone"
	if n != null:
		node_pos = "(%.0f,%.0f)" % [n.global_position.x, n.global_position.y]
	var d := _drone_by_uid(uid)
	s1_team[uid] = -1 if d == null else d.team
	if d == null:
		print("S1 send uid=%d team=gone node=%s seen_t=%.1f prev_t=%.1f drone_pos=gone node_pos=%s state=gone cargo=gone x=%d y=%d" % [uid, str(rec["node_id"]), world.time, s1_prev_t, node_pos, int(rec["x"]), int(rec["y"])])
		return
	print("S1 send uid=%d team=%d node=%s seen_t=%.1f prev_t=%.1f drone_pos=(%.0f,%.0f) node_pos=%s state=%s cargo=%.1f x=%d y=%d" % [uid, d.team, str(rec["node_id"]), world.time, s1_prev_t, d.global_position.x, d.global_position.y, node_pos, d.state, d.cargo, int(rec["x"]), int(rec["y"])])


## Stage 1 print, one line for each drone the rule sent so far: its state, assign, cargo and position now.
func _s1_track() -> void:
	for uid in s1_uids:
		var d := _drone_by_uid(uid)
		if d == null:
			if not death_uids.has(uid) and not gone_uids.has(uid):
				gone_uids[uid] = true
				print("S1 gone_nokill t=%.1f uid=%d team=%d" % [world.time, uid, int(s1_team.get(uid, -1))])
			print("S1 track t=%.1f uid=%d state=gone assign=gone cargo=gone pos=gone" % [world.time, uid])
		else:
			print("S1 track t=%.1f uid=%d state=%s assign=%s cargo=%.1f pos=(%.0f,%.0f)" % [world.time, uid, d.state, d.assign, d.cargo, d.global_position.x, d.global_position.y])


## A unit was killed (Events.unit_killed): for a mining drone of team 0 or 1 print one S1 death line (print only, nothing
## is judged). The drone's alive field is already false when this runs, so it is not tested. When the kill has no known
## attacker (no info, or a source_uid below 0) every killer field and the weapon read "-". The attacker's label
## killer_ship is the DamageInfo field source_is_pilot, which is true when the attacker was a ship. Only the signal's
## argument is read, no reference to the attacker is kept.
func _on_unit_killed(unit: Node, info: RefCounted) -> void:
	if not (unit is MiningDrone):
		return
	var d := unit as MiningDrone
	if d.team != 0 and d.team != 1:
		return
	death_uids[d.uid] = true
	var home_dist := -1.0
	var ms := world.mothership(d.team)
	if is_instance_valid(ms):
		home_dist = ms.hull_dist(d.global_position)
	var by_rule := false
	for r in _sent_list():
		if r is Dictionary and int((r as Dictionary)["uid"]) == d.uid:
			by_rule = true
			break
	var di := info as DamageInfo
	var known := di != null and di.source_uid >= 0
	var killer := "killer_known=false killer_team=- killer_uid=- killer_minion=- killer_ship=- killer_size=- weapon=-"
	if known:
		killer = "killer_known=true killer_team=%d killer_uid=%d killer_minion=%s killer_ship=%s killer_size=%d weapon=%s" % [di.source_team, di.source_uid, str(di.source_is_minion), str(di.source_is_pilot), di.source_size, str(di.kind)]
	print("S1 death t=%.1f uid=%d team=%d pos=(%.0f,%.0f) state=%s node=%s assign=%s home_dist=%.0f sent_by_rule=%s %s" % [world.time, d.uid, d.team, d.global_position.x, d.global_position.y, d.state, d.node_id, d.assign, home_dist, str(by_rule), killer])


## The match is over (Events.match_over): the game's own handler quits the run, which would skip the end of _run, so
## print what the run has now (once): the S1 readouts not reached yet, then the MEASURE line; and when the match was
## decided before --secs, say so; then print the verdict (_verdict) whenever it is still missing, so the run never ends without its result line.
func _on_match_over(_winner: int, _reason: String) -> void:
	if over_seen:
		return
	over_seen = true
	print("S1 match over t=%.1f" % world.time)
	for k in S1_READOUTS.size():
		if not s1_done[k]:
			print("S1 ore not reached t=%.1f" % world.time)
	_print_measure()
	if verdict_done:
		return
	if world.time < secs:
		decided = true
		print("NOTE the match was decided at t=%.1f, before %.0f seconds: the verdict is on what was seen" % [world.time, secs])
	_verdict()


## Print the MEASURE line (seed, switch, mean idle computer drones, ore each team delivered), once.
func _print_measure() -> void:
	if measure_printed:
		return
	measure_printed = true
	var idle_mean := idle_sum / float(maxi(samples, 1))
	var ore := _ore_delivered()
	print("MEASURE seed=%d switch=%s idle_mean=%.3f ore0=%d ore1=%d" % [int(Game.opt("seed", -1)), "off" if switch_off else "on", idle_mean, ore.x, ore.y])


## The node of the first class below that the match has now, by the rules of (c) for team 0, never by id.
## Returns the nodes by class text ("" when the match has none of it now). Own is one of team 0's nodes with ore
## 80 or more that no enemy turret holds (a jungle node of team 0 first).
func _class_nodes() -> Dictionary:
	var found := {"site": null, "enemy_jungle": null, "dry": null, "held": null, "own": null}
	for n in world.nodes:
		if n.ore.size() == 0:
			if found["site"] == null and MapLayout.is_lane_site_kind(n.node_kind) and n.side != 0:
				found["site"] = n
			continue
		if MapLayout.is_team_kind(n.node_kind) and n.side != 0:
			if found["enemy_jungle"] == null:
				found["enemy_jungle"] = n
			continue
		var ore := n.total_ore()
		if ore < DRY_ORE:
			if found["dry"] == null:
				found["dry"] = n
		elif n.owner_team() == Rules.enemy_of(0):
			if found["held"] == null:
				found["held"] = n
		elif n.owner_team() != Rules.enemy_of(0):
			var better: bool = found["own"] == null or (n.node_kind == "jungle_team" and (found["own"] as ResourceNode).node_kind != "jungle_team")
			if better:
				found["own"] = n
	return found


## What each class must answer from the filter, and its words.
const CLASS_WORDS := {
	"site": "an enemy turret site",
	"enemy_jungle": "an enemy's own jungle node",
	"dry": "a node under 80 ore",
	"held": "a node the enemy holds",
	"own": "one of our own nodes with 80 ore or more",
}


## Ask the filter about node `n` as team 0 and write the answer down for class `cls`.
func _judge(cls: String, n: ResourceNode, how: String) -> void:
	if judged_classes.has(cls):
		return
	judged_classes[cls] = true
	var want_true := cls == "own"
	var got := bool(rule.call("wanted", n, 0))
	class_log.append("%s (%s)" % [cls, how])
	if got != want_true:
		bad_c.append("%s: wanted=%s for %s (%s)" % [cls, str(got), n.node_id, how])


## Look for a node of each class not judged yet and judge it. With `stage` set (the last sample) a class the match
## never made is made on a real node for the one call: a node run dry (its ore put to 1 for the call), a node an
## enemy turret holds (a stand-in turret in its slots for the call); both are put back at once.
func _find_classes(stage: bool) -> void:
	var found := _class_nodes()
	for cls in ["site", "enemy_jungle", "dry", "held", "own"]:
		if judged_classes.has(cls):
			continue
		var n: ResourceNode = found[cls]
		if n != null:
			_judge(cls, n, "found in the run")
	if not stage:
		return
	var own: ResourceNode = found["own"]
	if own == null:
		return
	if not judged_classes.has("dry"):
		var kept := own.ore.duplicate()
		for i in own.ore.size():
			own.ore[i] = 1.0
		print("NOTE (c) staged: dry on node %s" % own.node_id)
		_judge("dry", own, "staged: ore put to 1 for the call")
		own.ore = kept
	if not judged_classes.has("held"):
		var fake := FakeTurret.new()
		own.slots.append(fake)
		print("NOTE (c) staged: held on node %s" % own.node_id)
		_judge("held", own, "staged: a stand-in enemy turret in the slots for the call")
		own.slots.erase(fake)


## How many of the records read so far were sent while the drone carried ore (cargo_before above 0). Read before any
## staging, so it counts only the natural match: this is the try 1 finding, printed as INFO (e) natural loaded sends.
func _natural_loaded() -> int:
	var n := 0
	for r in records:
		if float(r["cargo_before"]) > 0.0:
			n += 1
	return n


## The own-side wanted node (side 0) with the most ore left for team 0 whose numbers are not empty, whatever its X and Y are (a tie goes
## to the lower node id). Null when there is none or the rule is not loaded.
func _richest_wanted() -> ResourceNode:
	var best: ResourceNode = null
	if rule == null:
		return null
	for n in world.nodes:
		if not bool(rule.call("wanted", n, 0)) or n.numbers(0).is_empty() or n.side != 0:
			continue
		var ore := n.total_ore()
		if best == null or ore > best.total_ore() or (is_equal_approx(ore, best.total_ore()) and n.node_id < best.node_id):
			best = n
	return best


## Does node `a` come before node `b` in the rule's order for team 0 (written here from the rule's header sentences): more
## ore first (exact compare), then the lower node id. Only own-side nodes (side 0) reach this compare, because _candidates leaves the others out. Ore counts as equal
## when is_equal_approx says so.
func _ranks_before(a: ResourceNode, b: ResourceNode) -> bool:
	var oa := a.total_ore()
	var ob := b.total_ore()
	if oa > ob:
		return true
	if not is_equal_approx(oa, ob):
		return false
	return a.node_id < b.node_id


## The candidates for team 0 right now, best first: each own-side node (side 0) the rule's filter `wanted` accepts, whose figure is not
## empty and has X below Y, and (with `skip_loss`) with no team 0 drone loss at it in the last 150 seconds. Sorted by
## _ranks_before. Empty when there is none or the rule is not loaded.
func _candidates(skip_loss: bool) -> Array[ResourceNode]:
	var out: Array[ResourceNode] = []
	if rule == null:
		return out
	for n in world.nodes:
		if not bool(rule.call("wanted", n, 0)):
			continue
		if n.side != 0:
			continue
		var nums := n.numbers(0)
		if nums.is_empty():
			continue
		var x := int(nums["drones"])
		var y := ResourceNode.drones_supported(float(nums["refill"]), float(nums["draw"]))
		if x >= y:
			continue
		if skip_loss and world.teams[0].drone_danger(n.node_id, world.time) > 0:
			continue
		var at := out.size()
		while at > 0 and _ranks_before(n, out[at - 1]):
			at -= 1
		out.insert(at, n)
	return out


## The node the rule should pick for team 0 right now, worked out here from the rule's header sentences, never from its
## loop and never from its record: the first of _candidates(true) (wanted, below its limit, no team loss in the last 150
## seconds; most ore, then lower node id; own-side nodes only). Null when there is none or the rule is not loaded. NOTE: this
## check is written by the same build as the rule, so it is not independent of the rule's author.
func _expected_node() -> ResourceNode:
	var c := _candidates(true)
	return null if c.is_empty() else c[0]


## The first of _candidates(false): the node the rule would pick before any loss filter. Used to stage a loss on it. Null
## when there is none or the rule is not loaded. (It is not _richest_wanted(), which ignores X and Y.)
func _richest_open() -> ResourceNode:
	var c := _candidates(false)
	return null if c.is_empty() else c[0]


## Print how many candidates (_candidates(true)) tie at the top ore, and the most of them that share one side (the node id
## compare runs only between two nodes of one side, so a tie flip can only show with that number at 2 or more).
func _print_tie() -> void:
	var c := _candidates(true)
	var n := 0
	var per_side := {}
	if not c.is_empty():
		var top := c[0].total_ore()
		for node in c:
			if is_equal_approx(node.total_ore(), top):
				n += 1
				per_side[node.side] = int(per_side.get(node.side, 0)) + 1
	var m := 0
	for k in per_side:
		m = maxi(m, int(per_side[k]))
	print("INFO (f) nodes tied at the top ore for team 0: %d, same side: %d" % [n, m])

## The drone team 0's rule will take for a call, the rule's own choice near `at` (nearest free team 0 drone). When none
## is free, which is the likely case because the rule sends a free drone as soon as it appears, one team 0 drone that
## already has an assign (the lowest unit number not in `skip`) gets its assign cleared and is returned. That is a
## test-side write of a game field, made after the match loop with no frame after it; the call then gives the drone
## a new assign (MiningDrone.send_to), so the old assign is not put back. Null when there is no such drone.
func _free_for_call(at: Vector2, skip: Array) -> MiningDrone:
	var found := rule.call("_free_drone_near", 0, world, at) as MiningDrone
	if found != null:
		return found
	var pick: MiningDrone = null
	for c in _drones_of(0):
		if c.assign == "" or skip.has(c.uid):
			continue
		if pick == null or c.uid < pick.uid:
			pick = c
	if pick == null:
		return null
	print("NOTE (stage) freed drone %d (assign %s cleared for the one call; the call gives it a new assign, so the old assign is not restored)" % [pick.uid, pick.assign])
	pick.assign = ""
	return pick


## The state the four staged calls need, made on purpose: team 0's loss log is emptied (no node is skipped for a recent
## loss) and every own-side wanted node with a figure gets OPEN_VALUE (it is below its limit), each old value saved. The
## match is over and no frame runs between this and _stage_close(), so nothing else reads the changed fields. At the end of a
## long match the own side is full or in loss memory, so without this the staged calls find no node to take.
func _stage_open() -> void:
	if rule == null or _open_made:
		return
	_open_made = true
	_open_log = world.teams[0].drone_loss_log
	world.teams[0].drone_loss_log = {}
	_open_values = {}
	for n in world.nodes:
		if n.side == 0 and not n.numbers(0).is_empty() and bool(rule.call("wanted", n, 0)):
			_open_values[n] = n.value
			n.value = OPEN_VALUE
	print("NOTE (stage) open state: %d own-side wanted nodes at value %.0f, team 0 loss log emptied for the staged calls (put back after)" % [_open_values.size(), OPEN_VALUE])


## Put the values and the loss log back (the staged loss record of _stage_danger goes with the emptied log).
func _stage_close() -> void:
	if not _open_made:
		return
	_open_made = false
	for n in _open_values:
		(n as ResourceNode).value = float(_open_values[n])
	world.teams[0].drone_loss_log = _open_log


## Staged call 1 (the limit): the richest wanted own-side node R gets value 0.0 for one call, so its limit Y is 0 (the limit
## reads value only) and the rule must leave it out and take the expected node instead. The rule is called once, then
## value is put back at once. Two checks, always both made: the call made a send, and the send went to the node this
## check worked out (the natural records are not judged for node order; only the staged sends are). A drone may be
## freed for the call (see _free_for_call).
func _stage_limit() -> void:
	var what_call := "(stage) the limit call made a send"
	var what_node := "(f) the staged limit send went to the expected node"
	if rule == null:
		_check(what_call, false, "rule not loaded")
		_check(what_node, false, "rule not loaded")
		return
	if _open_values.size() < 2:
		_check("(setup) two own-side wanted nodes to stage with", false, "own-side wanted nodes with a figure: %d" % _open_values.size())
		_check(what_node, false, "fewer than two own-side wanted nodes to stage with")
		return
	var rich := _richest_wanted()
	if rich == null:
		_check(what_call, false, "no wanted node to stage the limit on")
		_check(what_node, false, "no wanted node to stage the limit on")
		return
	var saved := rich.value
	rich.value = 0.0
	var want := _expected_node()
	var drone: MiningDrone = null
	if want != null:
		drone = _free_for_call(want.global_position, [])
	if want == null or drone == null:
		rich.value = saved
		var cause := "no expected node with the limit staged" if want == null else "no team 0 drone to send"
		_check(what_call, false, cause)
		_check(what_node, false, cause)
		return
	var before := _sent_list().size()
	_print_tie()
	rule.call("sends", 0, world)
	rich.value = saved
	print("NOTE (a) staged: limit on node %s (value 0 for the one call, so Y is 0)" % rich.node_id)
	staged_uid = drone.uid
	_judge_staged(what_call, what_node, before, want, drone, false)


## Staged call 2 (the loaded drone): the rule is called once with the value back to normal, with the drone it will
## take holding half its hold, then the hold is put back at once. Two checks, always both made: the call sent that
## drone, and the send went to the node this check worked out. A drone may be freed for the call, never the one the
## staged limit call used.
func _stage_cargo() -> void:
	var what_call := "(stage) the loaded call sent the loaded drone"
	var what_node := "(f) the staged loaded send went to the expected node"
	if rule == null:
		_check(what_call, false, "rule not loaded")
		_check(what_node, false, "rule not loaded")
		return
	var want := _expected_node()
	var drone: MiningDrone = null
	if want != null:
		drone = _free_for_call(want.global_position, [staged_uid])
	if want == null or drone == null:
		var cause := "no expected node" if want == null else "no team 0 drone to send"
		_check(what_call, false, cause)
		_check(what_node, false, cause)
		return
	var saved := drone.cargo
	drone.cargo = 0.5 * float(Structures.MINING_DRONE["capacity"])
	var before := _sent_list().size()
	_print_tie()
	rule.call("sends", 0, world)
	drone.cargo = saved
	print("NOTE (e) staged: cargo on drone %d (half its hold for the one call; restored at once)" % drone.uid)
	_judge_staged(what_call, what_node, before, want, drone, true)


## Staged call 3 (the loss): R2 is the node the rule would pick before any loss filter (_richest_open). One loss record
## is written at R2 for team 0 (a test-side write, after the match loop; the match is over, so it stays), and the rule is
## called once: it must skip R2 and take the node _expected_node() names now. Two checks, always both made: the call made
## a send, and the send went to that node and not to R2. A drone may be freed for the call (see _free_for_call).
func _stage_danger() -> void:
	var what_call := "(stage) the danger call made a send"
	var what_node := "(g) the staged send skipped the node with a recent team loss"
	if rule == null:
		_check(what_call, false, "rule not loaded")
		_check(what_node, false, "rule not loaded")
		return
	var r2 := _richest_open()
	if r2 == null:
		g_line = "not staged: no wanted node below its limit to stage a loss on"
		_check(what_call, false, "no wanted node below its limit to stage a loss on")
		_check(what_node, false, "no wanted node below its limit to stage a loss on")
		return
	var fig := _figure(r2, 0)
	world.teams[0].note_drone_loss(r2.node_id, world.time)
	print("NOTE (g) staged: a loss recorded at node %s with x=%d y=%d (one loss record, test-side, after the match loop)" % [r2.node_id, fig.x, fig.y])
	var expect := _expected_node()
	if expect == null:
		g_line = "not staged: no expected node after the staged loss"
		_check(what_call, false, "no expected node after the staged loss")
		_check(what_node, false, "no expected node after the staged loss")
		return
	var drone := _free_for_call(expect.global_position, [])
	if drone == null:
		g_line = "not staged: no free drone to stage the danger call"
		_check(what_call, false, "no free drone to stage the danger call")
		_check(what_node, false, "no free drone to stage the danger call")
		return
	var before := _sent_list().size()
	rule.call("sends", 0, world)
	var sent := _sent_list()
	var made := sent.size() > before
	var last: Dictionary = {}
	if made and sent.back() is Dictionary:
		last = sent.back()
	var sent_to := str(last["node_id"]) if last.has("node_id") else "none"
	g_line = "loss at node %s; expected node %s; sent to %s" % [str(r2.node_id), str(expect.node_id), sent_to]
	var detail := "list before=%d after=%d; loss node %s; expected node %s; sent to %s" % [before, sent.size(), str(r2.node_id), str(expect.node_id), sent_to]
	_check(what_call, made, detail)
	_check(what_node, made and sent_to == str(expect.node_id) and sent_to != str(r2.node_id), detail)


## Staged call 4 (the deputy gate, case (h)): the Admiral's own drone step, AdmiralAI._drone_rule(), is called twice for team 0 with the open
## state made. First with the field `deputy` set to a Deputy made for the call (deputy.gd sets that field on the AdmiralAI it builds for a
## human Admiral's team): it must send nothing and leave the rule's list as it was. Then with the field put back (empty for the computer
## Admiral of this match): it must send one drone. A drone may be freed for the call (see _free_for_call). One check, always made.
func _stage_deputy() -> void:
	var what := "(h) a deputy-built Admiral's drone step sent no drone and a plain computer Admiral's drone step sent one"
	if rule == null:
		_check(what, false, "rule not loaded")
		return
	var ai := world.admiral_ai[0] as AdmiralAI
	if ai == null:
		_check(what, false, "team 0 has no computer Admiral")
		return
	var want := _expected_node()
	var drone: MiningDrone = null
	if want != null:
		drone = _free_for_call(want.global_position, [])
	if want == null or drone == null:
		_check(what, false, "no expected node" if want == null else "no team 0 drone to send")
		return
	var before := _sent_list().size()
	var saved: Deputy = ai.deputy
	ai.deputy = Deputy.new(world, 0)
	var made_deputy: int = ai._drone_rule()
	var after_deputy := _sent_list().size()
	ai.deputy = saved
	var made_plain: int = ai._drone_rule()
	var after_plain := _sent_list().size()
	var detail := "deputy call returned %d (list %d to %d); plain call returned %d (list %d to %d)" % [made_deputy, before, after_deputy, made_plain, after_deputy, after_plain]
	_check(what, made_deputy == 0 and after_deputy == before and made_plain == 1 and after_plain == before + 1, detail)


## The two checks of a staged call: the first is true when the rule's list grew (a send was made), or, with
## `need_drone`, when the last record also names the drone `drone`; the second is true when the last record names the
## node `want`. `before` is the size of the rule's list before the call.
func _judge_staged(what_call: String, what_node: String, before: int, want: ResourceNode, drone: MiningDrone, need_drone: bool) -> void:
	var sent := _sent_list()
	var made := sent.size() > before
	var last: Dictionary = {}
	if made and sent.back() is Dictionary:
		last = sent.back()
	var drone_ok := made and last.has("uid") and int(last["uid"]) == drone.uid
	var node_ok := made and last.has("node_id") and str(last["node_id"]) == str(want.node_id)
	var sent_to := str(last["node_id"]) if last.has("node_id") else "none"
	var sent_uid := int(last["uid"]) if last.has("uid") else -1
	var detail := "list before=%d after=%d; expected node %s drone %d; sent to %s drone %d" % [before, sent.size(), str(want.node_id), drone.uid, sent_to, sent_uid]
	_check(what_call, drone_ok if need_drone else made, detail)
	_check(what_node, node_ok, detail)


## Print what the rule did, one line a send (for reading a red or a measure; nothing is judged here).
func _print_records() -> void:
	print("INFO (records) sends made: %d" % records.size())
	for n in world.nodes:
		if n.ore.size() > 0:
			var nums := n.numbers(0)
			print("INFO (nodes) %s kind=%s side=%d ore=%.0f figure(team 0)=%s" % [n.node_id, n.node_kind, n.side, n.total_ore(), n.figure_text(0) if not nums.is_empty() else ""])
	for r in records:
		print("INFO (records) uid=%d node=%s x=%d y=%d refused=[%s] cargo_before=%.1f cargo_after=%.1f picked_ore=%.1f best_ore=%.1f" % [int(r["uid"]), str(r["node_id"]), int(r["x"]), int(r["y"]), str(r["refused"]), float(r["cargo_before"]), float(r["cargo_after"]), float(r["picked_ore"]), float(r["best_ore"])])


## Case (a): no send at a limit; at least one send. Printed with the records' counts.
func _case_a() -> void:
	if rule == null:
		_check("(a) rule script missing: the limit cannot be judged", false)
		return
	for r in records:
		if int(r["x"]) >= int(r["y"]):
			bad_a.append("uid %d to %s at %d of %d" % [int(r["uid"]), str(r["node_id"]), int(r["x"]), int(r["y"])])
	_check("(a) no drone was sent to a node already at its limit (x at or above y)", bad_a.is_empty(), "; ".join(bad_a))
	_check_seen("(a) the run made at least one send", natural_n >= 1, "natural records=%d" % natural_n)


## Case (b), the switch off: no send by the rule, no drone with an assign, a computer drone seen.
func _case_b() -> void:
	var made := _sent_list().size()
	_check("(b) the rule made no send with its switch off", made == 0, "records=%d" % made)
	_check("(b) no drone has an assign with the switch off", bad_b.is_empty(), "; ".join(bad_b.slice(0, 4)))
	_check_seen("(b) a computer drone was seen in the run", computer_seen)


## Case (c): the filter's answer for each class, each class found in the run (or staged on a real node).
func _case_c() -> void:
	if rule == null:
		_check("(c) rule script missing: the wanted filter cannot be judged", false)
		return
	for cls in ["site", "enemy_jungle", "dry", "held", "own"]:
		if not judged_classes.has(cls):
			_check_seen("(c) no %s node found" % CLASS_WORDS[cls], false)
			continue
		var bad := ""
		for b in bad_c:
			if b.begins_with(cls + ":"):
				bad = b
		_check("(c) wanted answers right for %s" % CLASS_WORDS[cls], bad == "", bad)


## Case (d): no send was refused.
func _case_d() -> void:
	if rule == null:
		_check("(d) rule script missing: the sends cannot be judged", false)
		return
	var refused := 0
	var first := ""
	for r in records:
		if str(r["refused"]) != "":
			refused += 1
			if first == "":
				first = str(r["refused"])
	print("INFO (d) refused sends: %d" % refused)
	_check("(d) no send was refused", refused == 0, "refused=%d first: %s" % [refused, first])
	_check_seen("(d) the run made at least one send to judge", natural_n >= 1, "natural records=%d" % natural_n)


## Case (e): a drone sent with ore keeps it.
func _case_e() -> void:
	if rule == null:
		_check("(e) rule script missing: the ore a sent drone keeps cannot be judged", false)
		return
	var loaded := 0
	var lost := PackedStringArray()
	for r in records:
		if float(r["cargo_before"]) > 0.0:
			loaded += 1
			if absf(float(r["cargo_after"]) - float(r["cargo_before"])) > CARGO_TOLERANCE:
				lost.append("uid %d %.3f to %.3f" % [int(r["uid"]), float(r["cargo_before"]), float(r["cargo_after"])])
	_check("(e) every drone sent with ore kept it", lost.is_empty(), "; ".join(lost))
	_check_seen("(e) at least one drone was sent while it carried ore", loaded >= 1, "loaded sends=%d" % loaded)


## Case (f): every send went to the wanted node below its limit with the most ore left. The natural records are not
## judged for node order here (their picked_ore and best_ore are set together, so they always agree); the node order is
## judged by the two staged sends, in _judge_staged.
func _case_f() -> void:
	if rule == null:
		_check("(f) rule script missing: the node order cannot be judged", false)
		return
	var wrong := PackedStringArray()
	for r in records:
		if not is_equal_approx(float(r["picked_ore"]), float(r["best_ore"])):
			wrong.append("uid %d picked %.1f best %.1f" % [int(r["uid"]), float(r["picked_ore"]), float(r["best_ore"])])
	if not records.is_empty():
		print("INFO (f) first record: picked_ore=%.1f best_ore=%.1f" % [float(records[0]["picked_ore"]), float(records[0]["best_ore"])])
	_check("(f) every send went to the wanted node with the most ore left", wrong.is_empty(), "; ".join(wrong.slice(0, 4)))
	_check_seen("(f) at least one send was ranked", natural_n >= 1, "natural records=%d" % natural_n)


## Case (g): prints what the staged loss call did (its two checks are made in _stage_danger, so this makes none).
func _case_g() -> void:
	print("INFO (g) staged loss call: %s" % (g_line if g_line != "" else "not run"))


## Wait for the match, sampling every SAMPLE_GAP seconds, then judge the cases and print the result.
func _run() -> void:
	secs = float(Game.opt("secs", DEFAULT_SECS))
	# The switch: the table default is "on", so a missing --variant runs the switch-on case; the off row passes
	# --variant=ai_drone_rule:off. The branch below fills in "on" only for an empty value, which the table default never gives.
	if Game.variant(SWITCH) == "":
		Game.variants[SWITCH] = "on"
	switch_off = Game.variant(SWITCH) == "off"
	rule = _load_rule()
	var next_sample := SAMPLE_GAP
	var frames := 0
	var frame_cap := int(secs * 60.0 * 4.0) + 600
	while world.time < secs and frames < frame_cap:
		await get_tree().physics_frame
		frames += 1
		if world.time >= next_sample:
			next_sample += SAMPLE_GAP
			_sample()
	_verdict()


## Judge the cases on what the run has seen and print the result, once: at the end of _run, or from the match-over
## handler when the match was decided early.
func _verdict() -> void:
	if verdict_done:
		return
	verdict_done = true
	_check("(setup) the match reached %.0f seconds or was decided" % secs, world.time >= secs or decided, "time=%.1f" % world.time)
	if samples == 0:
		_sample()
	if not switch_off:
		_read_records()
		natural_n = records.size()
		if rule != null:
			_find_classes(true)
			print("INFO (free) team 0 free drones: %d" % _free_count(0))
			print("INFO (e) natural loaded sends=%d" % _natural_loaded())
			_print_tie()
		# The staged calls need two living team 0 drones. How many the match leaves is the enemy's doing, not the
		# rule's, so what is missing is made here: after the match loop, with no frame after it.
		var made := 0
		while rule != null and _drones_of(0).size() < 2 and made < 2:
			world.spawn_mining_drone(0, "")
			made += 1
		if made > 0:
			print("NOTE (stage) made %d team 0 drone(s) for the staged calls: the match left fewer than two" % made)
		var live0 := _drones_of(0).size()
		_check_seen("(setup) a living team 0 drone to stage with after the match loop", rule == null or live0 >= 2,"living team 0 drones=%d (two are needed: the limit call takes one, the loaded call another)" % live0)
		if rule == null or live0 >= 2:
			_stage_open()
			_stage_limit()
			_stage_cargo()
			_stage_danger()
			_stage_deputy()
			_stage_close()
		else:
			print("NOTE (stage) not staged: fewer than two living team 0 drones to stage with; the staged calls are not made, and each of their checks fails")
			_check("(stage) the limit call made a send", false, "not staged: fewer than two living team 0 drones")
			_check("(f) the staged limit send went to the expected node", false, "not staged: fewer than two living team 0 drones")
			_check("(stage) the loaded call sent the loaded drone", false, "not staged: fewer than two living team 0 drones")
			_check("(f) the staged loaded send went to the expected node", false, "not staged: fewer than two living team 0 drones")
			_check("(stage) the danger call made a send", false, "not staged: fewer than two living team 0 drones")
			_check("(g) the staged send skipped the node with a recent team loss", false, "not staged: fewer than two living team 0 drones")
			_check("(h) a deputy-built Admiral's drone step sent no drone and a plain computer Admiral's drone step sent one", false, "not staged: fewer than two living team 0 drones")
		_read_records()
		if rule != null:
			_print_records()
		_check("(setup) the rule's list stayed under its cap of %d records" % RULE_KEEP_SENT, not cap_hit, "the rule's list reached %d records" % RULE_KEEP_SENT)
		_case_a()
		_case_c()
		_case_d()
		_case_e()
		_case_f()
		_case_g()
	else:
		_case_b()
	_finish()


## Print the measure line and the result line and end the run.
func _finish() -> void:
	print("INFO (c) classes judged: %s" % ", ".join(class_log))
	_print_measure()
	print("ai_drone_rule_check: %d failures (%d checks)" % [fails, checks])
	get_tree().quit()
