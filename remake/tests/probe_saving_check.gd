extends Node
## WHAT THIS IS: the check of the fun probe's readings of the computer pilots (tests/lib/fun_probe_economy.gd):
## what each pilot is saving for, what its drones are doing, and what was spent.
##
## HOW IT WORKS: in the first tick it launches one computer pilot of its own, sets its credits (and now and then its
## temperament, its brain's state or a team facility) by hand, makes a fresh accountant, and reads one "saving" row,
## the drone reading or the whole reading. The drone cases spawn drones, hand over their ore with the game's own
## delivery and shoot them down with the game's own damage code. Every case is one check; a case whose setting does
## not hold fails with "setup". "REACHED <n>" says that case n got as far as its expectations.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-jungle --no-admiral-ai --test=probe_saving_check
## The last line is "probe_saving_check: N failures (M checks)".
##
## WHO USES IT: main.gd loads it for --test=probe_saving_check. It is a check for anything that changes the fun
## probe's money or drone readings, or the computer's shop.

## The part of the fun probe under test.
const EconomyPart := preload("res://tests/lib/fun_probe_economy.gd")
## Two numbers this close count as equal.
const TOL := 0.01

## The running match (set by setup()).
var world: World
## How many checks failed.
var fails := 0
## How many checks were made.
var checks := 0
## True once the cases have run (they all run in the first tick).
var _ran := false
## The accountant of the case that is running.
var part: EconomyPart
## The test pilot (team 0): one pilot serves every case.
var pilot: PilotProfile
## The test pilot's brain.
var brain: PilotAI
## A pilot of team 1: its ship shoots the drones down.
var other: PilotProfile
## The "escort" amounts the test pilot was paid since the list was last emptied.
var _escort_amounts: Array = []


## main.gd calls this once, right after the World is built. Stop the minion
## waves and listen to the payments.
func setup(w: World) -> void:
	world = w
	world.minion_director.next_wave = INF
	Events.credits_earned.connect(_on_paid)


## A pilot was paid: tell the accountant, as the fun probe does, and keep the test pilot's escort pay.
func _on_paid(p: RefCounted, amount: float, reason: String) -> void:
	if part == null:
		return
	part.on_credits(p as PilotProfile, amount, reason)
	if p == pilot and reason == "escort":
		_escort_amounts.append(amount)


## Run every case in the first tick, print the result and quit.
func _physics_process(_dt: float) -> void:
	if _ran or world == null:
		return
	_ran = true
	_setup_case()
	_trip_cases()
	_gap_cases()
	_drone_cases()
	_money_cases()
	_sum_cases()
	print("probe_saving_check: %d failures (%d checks)" % [fails, checks])
	get_tree().quit()


# --- helpers for the cases ---------------------------------------------------------

## Print one PASS or FAIL line for the check `name` (`ok` = it passed), with
## the `detail`, and count it.
func _check(name: String, ok: bool, detail: String = "") -> void:
	checks += 1
	print("%s %s %s" % ["PASS" if ok else "FAIL", name, detail])
	if not ok:
		fails += 1


## The one check of case `number`. When its setting holds (`ready`), print REACHED and judge the expectations `wants`
## (each [what, holds, value read]); the detail names the first that failed, or "setup".
func _case(number: int, what: String, ready: bool, wants: Array) -> void:
	var ok := ready
	var detail := "" if ready else "setup"
	if ready:
		print("REACHED %d" % number)
		for want: Array in wants:
			if not want[1]:
				ok = false
				detail = "%s: read %s" % [want[0], str(want[2])]
				break
	_check("case %d: %s" % [number, what], ok, detail)


## Are the two numbers equal, within TOL?
func _near(a: float, b: float) -> bool:
	return absf(a - b) <= TOL


## A new pilot `pilot_name` of team `team` in a Fighter, launched and standing still, in the world's records.
func _launch_pilot(pilot_name: String, team: int) -> PilotProfile:
	var p := PilotProfile.new(pilot_name, team, 40 + world.profiles.size(), false)
	p.hull_id = "fighter"
	world.profiles.append(p)
	var s := world.launch(p)
	s.velocity = Vector2.ZERO
	s.controller = null
	return p


## A fresh accountant, started on the match as it is now.
func _fresh() -> void:
	part = EconomyPart.new()
	part.start(world)


## Give the test pilot `credits`, start a fresh accountant and read the pilot's "saving" row.
func _row_with(credits: float) -> Dictionary:
	pilot.credits = credits
	_fresh()
	return part._saving_row(world, pilot)


## Is the test pilot flying a living ship?
func _flying() -> bool:
	return pilot.state == "flying" and pilot.ship != null and is_instance_valid(pilot.ship) and pilot.ship.alive


## The hulls the test pilot wants more than its Fighter and that its team has unlocked.
func _open_hulls() -> Array:
	var wanted: Array = brain.shopping.wish_list()
	var at := wanted.find("fighter")
	if at >= 0:
		wanted = wanted.slice(0, at)
	var ts: TeamState = world.teams[0]
	return wanted.filter(func(h: String) -> bool: return ts.ship_unlocked(h))


## A new mining drone of team 0 holding `cargo` ore.
func _drone(cargo: float) -> MiningDrone:
	var d := world.spawn_mining_drone(0, "")
	d.cargo = cargo
	return d


## Hand over the ore of drone `d` as the drone itself does at the mothership.
func _deliver(d: MiningDrone) -> void:
	Economy.deliver_ore(world, 0, d.cargo, d)
	d.cargo = 0.0
	d.escorts.clear()


## Shoot drone `d` down with a hit from the team 1 ship.
func _shoot_down(d: MiningDrone) -> void:
	world.combat.apply_damage(d, DamageInfo.from_unit(other.ship, 100000.0, Rules.W_PURE, d.global_position))


# --- the cases -----------------------------------------------------------------------

## Case 1: make the pilots, and see that no better hull is open to the dogfighter.
func _setup_case() -> void:
	pilot = _launch_pilot("Probe", 0)
	brain = PilotAI.new(world, pilot)
	world.pilot_ai[pilot] = brain
	brain.temperament = "dog"
	brain.state = "lane"
	other = _launch_pilot("Probe-V", 1)
	var open := _open_hulls()
	_check("case 1: setup: ship, brain and no better hull unlocked", _flying() and brain != null and open.is_empty(), "" if open.is_empty() else "unlocked " + str(open))


## Cases 2 to 4: a flying pilot that can pay. It is on a trip only when it goes home, or a trip test passes.
func _trip_cases() -> void:
	var row := _row_with(250.0)
	_case(2, "can pay, no trip test passes: dock", _flying(), [
		["reason dock", row["reason"] == "dock", row["reason"]],
		["can kit", row["can"] == "kit", row["can"]]])
	brain.state = "home"
	row = _row_with(250.0)
	_case(3, "can pay and is going home: trip", _flying(), [["reason trip", row["reason"] == "trip", row["reason"]]])
	brain.state = "lane"
	# Case 4 is about a trip for gear. With the cpu_templates switch on (the standard rule) a missing template part
	# would be the trip's reason, so the case sets the switch off for itself and puts it back.
	var templates := Game.variant("cpu_templates")
	Game.variants["cpu_templates"] = "off"
	var g: String = brain.shopping.next_gear()
	var price := 0.0
	if g != "":
		price = float(Items.ITEMS[g]["price"])
	row = _row_with(maxf(2500.0, 2.0 * price + 400.0))
	_case(4, "a gear trip is not hidden behind the kit", _flying() and g != "" and not PilotShopping.cpu_templates_on(pilot.team), [
		["reason trip", row["reason"] == "trip", row["reason"]],
		["can kit", row["can"] == "kit", row["can"]],
		["bank true", row["bank"] == true, row["bank"]],
		["why gear:" + g, row["why"] == "gear:" + g, row["why"]]])
	Game.variants["cpu_templates"] = templates


## Cases 5 to 9: the gap of a pilot that can pay nothing is the smallest one, and it is exact.
func _gap_cases() -> void:
	var ts: TeamState = world.teams[0]
	var flak := float(Ships.HULLS["flak"]["price"])
	brain.temperament = "heavy"
	ts.facilities["frigate"] = true
	var ready := _flying() and _open_hulls() == ["flak"]
	var row := _row_with(150.0)
	_case(5, "a near kit wins over a dear hull", ready, [
		["reason kit", row["reason"] == "kit", row["reason"]],
		["short 51", int(row["short"]) == 51, row["short"]],
		["also hull_price", row["also"] == "hull_price", row["also"]]])
	var gap := ceili(flak + 120.0 - (150.0 + pilot.hull_value() * Rules.HULL_TRADE_IN))
	_case(6, "the hull gap stays readable", ready, [
		["hull_short %d" % gap, int(row.get("hull_short", -1)) == gap, row.get("hull_short", -1)]])
	row = _row_with(flak + 120.0 - pilot.hull_value() * Rules.HULL_TRADE_IN)
	_case(9, "a hull is payable at exactly price plus 120", ready, [["can hull:flak", row["can"] == "hull:flak", row["can"]]])
	ts.facilities.erase("frigate")
	brain.temperament = "dog"
	row = _row_with(199.0)
	_case(7, "at 199 credits a kit is 2 short", _flying(), [
		["reason kit", row["reason"] == "kit", row["reason"]],
		["short 2", int(row["short"]) == 2, row["short"]]])
	row = _row_with(200.0)
	_case(8, "at 200 credits a kit is 1 short", _flying(), [
		["reason kit", row["reason"] == "kit", row["reason"]],
		["short 1", int(row["short"]) == 1, row["short"]],
		["can nothing", row["can"] == "", row["can"]]])


## Cases 10 to 12: the drone watch.
func _drone_cases() -> void:
	_dying_drone_case()
	_dry_drone_case()
	_two_deliveries_case()


## Case 10: a drone that unloads and is shot down in one tick is a delivery; one shot down with its ore is not.
func _dying_drone_case() -> void:
	world.mining_drones.clear()
	var d := _drone(300.0)
	var d2 := _drone(200.0)
	pilot.credits = 0.0
	_fresh()
	var before: Dictionary = part._drone_reading(world)
	part.tick(world)
	_deliver(d)
	_shoot_down(d)
	_shoot_down(d2)
	var ready := not d.alive and not d2.alive
	part.tick(world)
	var r: Dictionary = part._drone_reading(world)
	var runs := int(r["deliveries"][0]) - int(before["deliveries"][0])
	var ore := float(r["probe_ore"][0]) - float(before["probe_ore"][0])
	_case(10, "a drone that unloads and dies in one tick is counted", ready, [
		["deliveries up by 1", runs == 1, runs],
		["probe_ore up by 300", _near(ore, 300.0), ore]])


## Case 11: a dry drone standing at home is "dry at home"; one far out is stalled.
func _dry_drone_case() -> void:
	world.mining_drones.clear()
	var node: ResourceNode = null
	for n: ResourceNode in world.nodes:
		if n.ore.size() > 0:
			node = n
			break
	var saved := PackedFloat32Array()
	var ready := false
	var d: MiningDrone = null
	var e: MiningDrone = null
	if node != null:
		saved = node.ore.duplicate()
		var drained := node.ore.duplicate()
		drained.fill(1.0)
		node.ore = drained
		d = _drone(0.0)
		e = _drone(0.0)
		d.global_position = world.mothership(0).global_position
		e.global_position = d.global_position + Vector2(20000.0, 0.0)
		for drone: MiningDrone in [d, e]:
			drone.node_id = node.node_id
			drone.assign = node.node_id
			drone.state = "out"
			drone.rock = -1
		ready = node.best_rock(d.global_position) < 0 and node.best_rock(e.global_position) < 0 and world.node_by_id(node.node_id) == node and world.drop_off_dist(0, d.global_position) < 140.0 and world.drop_off_dist(0, e.global_position) > 140.0
	pilot.credits = 0.0
	_fresh()
	world.time += 5.0
	part.tick(world)
	var r: Dictionary = part._drone_reading(world)
	if node != null:
		node.ore = saved
	var dry: Array = r.get("dry_home_s", [0.0, 0.0])
	_case(11, "a dry drone at home is not a stall", ready, [
		["dry_home_s 5", _near(float(dry[0]), 5.0), dry[0]],
		["stall_s 5", _near(float(r["stall_s"][0]), 5.0), r["stall_s"][0]]])


## Case 12: two deliveries in one tick, each with its own escort payment, each binned by its own drone.
func _two_deliveries_case() -> void:
	world.mining_drones.clear()
	var d1 := _drone(300.0)
	var d2 := _drone(200.0)
	pilot.ship.global_position = d1.global_position
	d2.global_position = d1.global_position + Vector2(20000.0, 0.0)
	pilot.credits = 0.0
	_fresh()
	part.tick(world)
	world.time += 10.0
	part.tick(world)
	d1.escorts[pilot] = true
	d2.escorts[pilot] = true
	_escort_amounts.clear()
	_deliver(d1)
	_deliver(d2)
	part.tick(world)
	var a1 := 0.0
	var a2 := 0.0
	if _escort_amounts.size() == 2:
		a1 = float(_escort_amounts[0])
		a2 = float(_escort_amounts[1])
	var split: Dictionary = part._drone_reading(world)["escort_pay"]
	_case(12, "two deliveries in one tick are told apart", _flying() and a1 > 0.0 and a2 > 0.0 and a1 > a2, [
		["ge75 %d" % roundi(a1), int(split["ge75"]) == roundi(a1), split["ge75"]],
		["lt25 %d" % roundi(a2), int(split["lt25"]) == roundi(a2), split["lt25"]],
		["unmatched 0", int(split["unmatched"]) == 0, split["unmatched"]]])


## Cases 13 and 14: what the treasury and the pilots spent, and how long a pilot that could pay waited.
func _money_cases() -> void:
	_treasury_case()
	_debit_case()
	_short_wait_case()


## Case 13: the treasury's own spent counter is read, also when income hides the spending in the same tick.
func _treasury_case() -> void:
	var ts: TeamState = world.teams[0]
	ts.treasury = 1000.0
	pilot.credits = 0.0
	_fresh()
	var before: Array = part._snapshot(world).get("treasury_spent", [0.0, 0.0])
	var paid := ts.spend(500.0)
	ts.treasury += 500.0
	part.tick(world)
	var after: Array = part._snapshot(world).get("treasury_spent", [0.0, 0.0])
	var rise := float(after[0]) - float(before[0])
	_case(13, "the treasury's spending is read", paid, [["treasury_spent up by 500", _near(rise, 500.0), rise]])


## Case 14: a purchase hidden by pay in the same tick is still a debit, and the wait from "can pay" to it is read.
func _debit_case() -> void:
	pilot.credits = 250.0
	pilot.state = "docked"
	_fresh()
	part.tick(world)
	world.time += 7.0
	var refusal := pilot.buy_kit()
	pilot.earn(60.0, "minion")
	part.tick(world)
	pilot.state = "flying"
	var debits: Dictionary = part._snapshot(world).get("debits", {})
	var visits: int = int(debits.get("visits", [0, 0])[0])
	var credits := float(debits.get("credits", [0.0, 0.0])[0])
	var timed: int = int(debits.get("timed", [0, 0])[0])
	var waited := float(debits.get("wait_s", [0.0, 0.0])[0])
	world.time += 3.0
	var row: Dictionary = part._saving_row(world, pilot)
	var open: Array = part._snapshot(world).get("debits", {}).get("open_s", [-1.0, -1.0])
	var total := 0.0
	for r: Dictionary in part._saving(world):
		if int(r["team"]) == 0:
			total += float(r["wait_s"])
	_case(14,"a purchase hidden by pay is counted, with its wait", refusal == "", [
		["visits 1", visits == 1, visits],
		["credits 60", _near(credits, 60.0), credits],
		["timed 1", timed == 1, timed],
		["wait_s 7", _near(waited, 7.0), waited],
		["row wait_s 3", _near(float(row.get("wait_s", -1.0)), 3.0), row.get("wait_s", -1.0)],
		["open_s is the team's open waits", total >= 2.99 and absf(float(open[0]) - total) < 0.5, open]])


## Case 17: a wait under one second is measured, and a purchase with no measured start is counted.
func _short_wait_case() -> void:
	pilot.credits = 150.0
	_fresh()
	part.tick(world)
	var before := str(part._saving_row(world, pilot)["can"])
	world.time += 0.2
	pilot.credits = 250.0
	part.tick(world)
	var able := str(part._saving_row(world, pilot)["can"])
	world.time += 0.3
	pilot.credits = 150.0
	part.tick(world)
	pilot.earn(100.0, "minion")
	pilot.credits -= 150.0
	part.tick(world)
	var debits: Dictionary = part._snapshot(world).get("debits", {})
	var visits: int = int(debits.get("visits", [0, 0])[0])
	var timed: int = int(debits.get("timed", [0, 0])[0])
	var waited := float(debits.get("wait_s", [0.0, 0.0])[0])
	var untimed: int = int(debits.get("untimed", [-1, -1])[0])
	_case(17, "a wait under one second is measured", before == "" and able != "", [
		["visits 2", visits == 2, visits],
		["timed 1", timed == 1, timed],
		["wait_s 0.3", _near(waited, 0.3), waited],
		["untimed 1", untimed == 1, untimed]])


## Cases 15 and 16: the strict sum of a kit, a part, gear and Mk II, and the plain sum of a hull.
func _sum_cases() -> void:
	_gear_sum_case()
	_short_case()


## Case 15: the shop needs strictly more than price plus 120 for gear.
func _gear_sum_case() -> void:
	pilot.credits = 300.0
	for i in 3:
		if pilot.kit_count() < 2:
			pilot.buy_kit()
	var g: String = brain.shopping.next_gear()
	var need := 0.0
	if g != "":
		need = float(Items.ITEMS[g]["price"]) + 120.0
	var ready := pilot.kit_count() == 2 and g != "" and PilotShopping.sale_order("fighter", "dog").is_empty()
	var below := _row_with(need - 1.0)
	var at := _row_with(need)
	_case(15, "gear is payable only above price plus 120", ready, [
		["reason gear", below["reason"] == "gear", below["reason"]],
		["want gear:" + g, below["want"] == "gear:" + g, below["want"]],
		["short 2", int(below["short"]) == 2, below["short"]],
		["can nothing", below["can"] == "", below["can"]],
		["short 1", int(at["short"]) == 1, at["short"]],
		["can nothing at the figure", at["can"] == "", at["can"]]])


## Case 16: the one function all four sums go through: [need, have, strict, short].
func _short_case() -> void:
	_fresh()
	var wants: Array = []
	if not part.has_method("_short"):
		wants.append(["a function _short", false, "no such function"])
	else:
		for sum: Array in [[620.0, 619.0, true, 2], [620.0, 620.0, true, 1], [620.0, 619.5, true, 1], [1220.0, 1219.0, false, 1], [1220.0, 1219.5, false, 1], [1220.0, 1100.5, false, 120]]:
			var got: int = part.call("_short", sum[0], sum[1], sum[2])
			wants.append(["_short(%.1f, %.1f, %s) is %d" % [sum[0], sum[1], sum[2], sum[3]], got == int(sum[3]), got])
	_case(16, "the four sums are exact", true, wants)
