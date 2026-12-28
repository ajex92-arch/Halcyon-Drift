extends Node
## WHAT THIS IS: the exact check for the yard's build list (Production): what is paid
## and when, the order the ore goes in, cancel, hold, reorder, the queue depths, and
## what an unlocked Admiral skips.
##
## HOW IT WORKS: it runs in a small world, in the first tick, and drives the list of
## team 0 by hand: it sets the treasury, puts items in with Production.add_ship() and
## the other add functions (or the real queue_research() and AdmiralCommand
## functions), calls Production.tick() a few times and reads the list, the treasury,
## the old queues and the fleet limit. It puts the team back to empty between cases.
##   - Paying: a waiting item has paid nothing; an item pays its whole price when it
##     starts; an item with a missing unlock, a busy line or a full fleet does not
##     hold the ore turn, the first item that only lacks ore does.
##   - Cancel: a waiting item leaves free; a started item gives back all it paid, its
##     place in the fleet and its squad record.
##   - Hold: a held started item keeps its progress, its paid ore and its place and
##     frees its line; resuming it pays nothing again.
##   - Reorder moves an item one place; the queue depths (research 3, modules 2,
##     drones 6, ships 5) refuse the next one; no research twice, also against a
##     waiting copy.
##   - An unlocked Admiral (the test option) pays nothing and skips the unlock check,
##     and the fleet limit still binds.
##   - The ledger (the class Ledger: one pilot's list of purchases that have not flown, and its one
##     refund function): its own cases, and the ore Production.cancel gives back for a started item
##     against Ledger.refund of what the item paid, and the ore the Admiral's CANCEL order gives back against the same function.
##   - The ledger's door functions for a part (buy_part, part_sell_value, undo_newest) and the switch hangar_ledger, off by default.
##   - The drone counters of the test match's DRONES line: paid for, given free after a loss, lost.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that
## holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=production_check
##
## HOW TO READ THE OUTPUT: one line per check, "PASS <case> <details>" or "FAIL <case>
## <details>". The last line is "production_check: N failures (M checks)"; 0 failures
## means the list pays and orders as written.
##
## WHO USES IT: main.gd loads it for --test=production_check; run_checks runs it.

## The running match (set by setup()).
var world: World
## How many checks failed.
var fails := 0
## How many checks were made.
var checks := 0
## True once the cases have run (they all run in the first tick).
var _ran := false
## How many of the one ledger case that cancels a started item of the yard reached its point (printed by that case).
var _ledger_reached := 0

## How many of the one launch in the ledger's launch cases made a ship (printed by those cases).
var _launch_reached := 0
## How many of the four blocks of the computer Admiral's cases (adm1) held their set-up and ran (printed at their end).
var _adm1_reached := 0
## One tick, in seconds.
const DT := 1.0 / 60.0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	world.minion_director.next_wave = INF


## Run every case in the first tick, print the result and quit.
func _physics_process(_dt: float) -> void:
	if _ran or world == null:
		return
	_ran = true
	# The sight line (adm1): each team's share of the lane points in sight before any ship flies.
	world.visibility.refresh(0)
	world.visibility.refresh(1)
	var map_name := str(Game.opt("map", "trace"))
	print("production_check: adm1 sight map=%s team0=%.1f team1=%.1f" % [map_name, _sight_pct(0), _sight_pct(1)])
	# The standard map's row reads that line only.
	if map_name == "standard":
		get_tree().quit()
		return
	_pay_cases()
	_order_cases()
	_cancel_hold_cases()
	_depth_cases()
	_unlock_cases()
	_yard_order_cases()
	_computer_cases()
	_floor_cases()
	_adm1_cases()
	_reset()
	_ledger_cases()
	_ledger_launch_cases()
	_ledger_door_cases()
	_drone_count_cases()
	print("production_check: %d failures (%d checks)" % [fails, checks])
	get_tree().quit()


# --- helpers -----------------------------------------------------------------------

## Print one PASS or FAIL line for the check `name` (`ok` = it passed), and count it.
func _check(name: String, ok: bool, detail: String = "") -> void:
	checks += 1
	print("%s %s %s" % ["PASS" if ok else "FAIL", name, detail])
	if not ok:
		fails += 1


## Team 0's state and its build list.
func _ts() -> TeamState:
	return world.teams[0]


## Team 0's build list.
func _prod() -> Production:
	return world.teams[0].production


## Put team 0 back to an empty list, empty queues, an empty fleet and `money` credits.
func _reset(money: float = 0.0) -> void:
	var ts := _ts()
	ts.production.items.clear()
	ts.production.repeat.clear()
	ts.production.capacity.reserved = 0
	ts.production._cap_blocked = false
	ts.research.clear()
	ts.building.clear()
	ts.drone_queue.clear()
	ts.treasury = money
	for id: int in world.squads.keys():
		if (world.squads[id] as Squad).team == 0:
			world.squads.erase(id)
	world.squad_changes += 1  # records erased by hand within a tick: the team id lists are to be walked again
	Game.unlock_everything = false
	ts.admiral = "ai"


## Run the list of team 0 for `n` ticks.
func _run(n: int) -> void:
	for i in n:
		_prod().tick(DT)


## The item with id `id` of team 0's list, or an empty Dictionary.
func _item(id: String) -> Dictionary:
	return _prod().find(id)


## How many events of kind `kind` team 0 has filed since index `cursor`.
func _events(kind: String, cursor: int) -> Array:
	var out: Array = []
	for e: Dictionary in world.events_rts.read_from(0, cursor):
		if e["kind"] == kind:
			out.append(e)
	return out


# --- the cases ---------------------------------------------------------------------

## Paying at the start and nothing before it.
func _pay_cases() -> void:
	_reset(5000.0)
	var p := _prod()
	var cur: int = world.events_rts.next_index(0)
	var a := p.add_ship("fighter", 3)
	_check("pay: a Fighter squadron costs the pilot's price times three", int(a["price"]) == 450, str(a["price"]))
	_check("pay: before the first tick nothing is paid", _ts().treasury == 5000.0 and int(a["paid"]) == 0 and not a["started"])
	_run(1)
	_check("pay: the item pays its whole price when it starts", absf(_ts().treasury - 4550.0) < 0.001 and int(a["paid"]) == 450 and a["running"], "treasury %.1f" % _ts().treasury)
	_check("pay: build_started is filed once", _events("build_started", cur).size() == 1)
	_check("pay: the squad record exists and is launching", world.squads.has(int(a["squad"])) and (world.squads[int(a["squad"])] as Squad).state == 6 and (world.squads[int(a["squad"])] as Squad).kind == "squadron")
	_check("pay: its three places are reserved", p.capacity.reserved == 3 and p.capacity.used() == 3)
	_run(30)
	_check("pay: it keeps counting up and pays nothing more", int(a["done"]) == 30 and absf(_ts().treasury - 4550.0) < 0.001, "done %d" % int(a["done"]))
	# A waiting item has paid nothing.
	_reset(100.0)
	var b := _prod().add_ship("fighter", 3)
	_run(3)
	_check("pay: a waiting item has paid nothing and says what it needs", int(b["paid"]) == 0 and not b["started"] and _ts().treasury == 100.0 and p.state_text(b) == "waiting: funds (needs 350)", p.state_text(b))
	# The prices of the table, whole numbers.
	var want := {"fighter": 450, "lance": 900, "bomber": 1050, "logistics": 500, "support": 550, "flak": 1100, "ion": 1250, "destroyer": 2200, "battlecruiser": 3800, "scout": 150}
	var ok := true
	for hull: String in want:
		var n := RtsHulls.max_count(hull)
		ok = ok and RtsHulls.price_of(hull, n) == int(want[hull])
	_check("pay: the Admiral price of every hull is the table's", ok)
	_check("pay: the build times of the classes", RtsHulls.build_ticks("fighter") == 1200 and RtsHulls.build_ticks("logistics") == 1500 and RtsHulls.build_ticks("flak") == RtsHulls.BUILD_TICKS_FRIGATE and RtsHulls.build_ticks("destroyer") == RtsHulls.BUILD_TICKS_CAPITAL)


## The order of the ore turn.
func _order_cases() -> void:
	# Strict order: a cheap item behind an unaffordable head does not start.
	_reset(300.0)
	var p := _prod()
	var head := p.add_ship("fighter", 3)
	var cheap := p.add_drone("")
	_run(2)
	_check("order: a cheap item behind an unaffordable head waits", not head["started"] and not cheap["started"] and cheap["why"] == "turn", "%s / %s" % [p.state_text(head), p.state_text(cheap)])
	_ts().treasury = 500.0
	_run(1)
	_check("order: when the head can pay it starts first", head["started"] and not cheap["started"])
	_run(1)
	_check("order: then the next waits for its own ore", not cheap["started"] and cheap["why"] == "ore" and int(cheap["need"]) == 150, "need %d" % int(cheap["need"]))
	_ts().treasury += 1000.0
	_run(1)
	_check("order: and starts once it can pay", cheap["started"] and cheap["running"] and _ts().drone_queue.size() == 1)
	# A missing unlock does not hold the turn.
	_reset(5000.0)
	var locked := p.add_ship("bomber", 3)
	var open := p.add_ship("fighter", 3)
	_run(2)
	_check("order: an item with a missing unlock is skipped, the next one starts", not locked["started"] and locked["why"] == "unlock" and open["started"], p.state_text(locked))
	_check("order: the locked item says what it needs", p.state_text(locked).begins_with("waiting: unlock (needs "), p.state_text(locked))
	# A busy line does not hold the turn.
	_reset(9000.0)
	var s1 := p.add_ship("fighter", 3)
	var s2 := p.add_ship("fighter", 3)
	var s3 := p.add_ship("fighter", 3)
	var dr := p.add_drone("")
	_run(2)
	_check("order: the yard builds two at once", s1["running"] and s2["running"] and not s3["started"] and s3["why"] == "line", p.state_text(s3))
	_check("order: a busy line does not hold the turn: the drone behind starts", dr["started"] and dr["running"])
	# A full fleet does not hold the turn either, and files cap_full once.
	_reset(9000.0)
	var cur: int = world.events_rts.next_index(0)
	p.capacity.reserve(RtsHulls.CAP_IN_FORCE - 2)  # two places are left: a squadron of three does not fit
	var big := p.add_ship("fighter", 3)
	var small := p.add_drone("")
	_run(3)
	_check("order: a full fleet blocks the squadron with its reason", not big["started"] and big["why"] == "room" and p.state_text(big) == "waiting: fleet full", p.state_text(big))
	_check("order: and does not hold the turn: the drone starts", small["started"])
	_check("order: cap_full is filed once", _events("cap_full", cur).size() == 1, str(_events("cap_full", cur).size()))
	# Reorder.
	_reset(0.0)
	var r1 := p.add_ship("fighter", 3)
	var r2 := p.add_ship("fighter", 2)
	var r3 := p.add_ship("fighter", 1)
	_check("reorder: down one place", p.move(str(r1["id"]), 1) == "" and p.items[0] == r2 and p.items[1] == r1 and p.items[2] == r3)
	_check("reorder: up one place", p.move(str(r3["id"]), -1) == "" and p.items[1] == r3 and p.items[2] == r1)
	_check("reorder: at the end nothing happens", p.move(str(r2["id"]), -1) == "" and p.items[0] == r2)
	_check("reorder: an unknown item is refused", p.move("nope", 1) == OrderKinds.TEXT_NO_ITEM)
	# The order decides who is paid first when money arrives.
	_ts().treasury = 450.0
	_run(1)
	_check("reorder: the new head is paid first", r2["started"] and r3["started"] and not r1["started"], "%s / %s / %s" % [p.state_text(r2), p.state_text(r3), p.state_text(r1)])


## Cancel and hold of started items.
func _cancel_hold_cases() -> void:
	_reset(5000.0)
	var p := _prod()
	var cur: int = world.events_rts.next_index(0)
	var a := p.add_ship("fighter", 3)
	_run(10)
	var sid := int(a["squad"])
	_check("cancel: started and paid", a["running"] and absf(_ts().treasury - 4550.0) < 0.001)
	_check("cancel: a started build gives back all it paid", p.cancel(str(a["id"])) == "" and absf(_ts().treasury - 5000.0) < 0.001, "treasury %.1f" % _ts().treasury)
	_check("cancel: and its place and its squad record", p.capacity.reserved == 0 and not world.squads.has(sid) and p.items.is_empty())
	var ev := _events("item_cancelled", cur)
	_check("cancel: item_cancelled carries the refund", ev.size() == 1 and int(ev[0]["data"]["refund"]) == 450, str(ev))
	_reset(100.0)
	var w := p.add_ship("fighter", 3)
	_check("cancel: a waiting item leaves and refunds nothing", p.cancel(str(w["id"])) == "" and _ts().treasury == 100.0 and p.items.is_empty())
	_check("cancel: an unknown item is refused", p.cancel("nope") == OrderKinds.TEXT_NO_ITEM)
	# Hold keeps progress, paid ore and the place, and frees the line.
	_reset(9000.0)
	var h1 := p.add_ship("fighter", 3)
	var h2 := p.add_ship("fighter", 3)
	var h3 := p.add_ship("fighter", 3)
	_run(100)
	var done_before := int(h1["done"])
	var paid_before := int(h1["paid"])
	var money_before := _ts().treasury
	_check("hold: two building, the third waits for a line", h1["running"] and h2["running"] and not h3["started"])
	_check("hold: holding a started item succeeds", p.hold(str(h1["id"]), true) == "" and h1["held"] and not h1["running"])
	_check("hold: it keeps its progress, its paid ore and its place", int(h1["done"]) == done_before and int(h1["paid"]) == paid_before and p.capacity.reserved >= 3 and p.state_text(h1) == "on hold")
	_run(1)
	_check("hold: its line is free for the next item", h3["started"] and h3["running"], p.state_text(h3))
	_run(50)
	_check("hold: a held item does not count up", int(h1["done"]) == done_before, "%d vs %d" % [int(h1["done"]), done_before])
	var money_mid := _ts().treasury
	_check("hold: the next item paid its own price only", absf(money_before - money_mid - 450.0) < 0.001, "%.1f -> %.1f" % [money_before, money_mid])
	# Resume needs a free line; it pays nothing again.
	_check("hold: resuming marks it ready", p.hold(str(h1["id"]), false) == "" and not h1["held"])
	_run(1)
	_check("hold: with no free line it waits for one", not h1["running"] and h1["why"] == "line")
	p.cancel(str(h2["id"]))
	_run(1)
	_check("hold: with a free line it goes on, keeping its progress, paying nothing", h1["running"] and int(h1["done"]) >= done_before and absf(_ts().treasury - (money_mid + 450.0)) < 0.001, "done %d, treasury %.1f" % [int(h1["done"]), _ts().treasury])
	# Hold of a research: it leaves the old queue and comes back with its time left.
	_reset(5000.0)
	_ts().facilities["research"] = true
	_check("hold: a research queues", _ts().queue_research("lanceBeams") == "")
	_run(1)
	_check("hold: it started and sits in the research queue", _ts().research.size() == 1 and absf(_ts().treasury - 4450.0) < 0.001)
	_ts().research[0]["left"] = 20.0
	var rid := str((p.items[0] as Dictionary)["id"])
	_check("hold: holding it takes it out of the queue", p.hold(rid, true) == "" and _ts().research.is_empty() and absf(float(p.items[0]["left"]) - 20.0) < 0.001)
	_check("hold: it still counts as researching", _ts().is_researching("lanceBeams") and _ts().planned_tech().has("lanceBeams"))
	p.hold(rid, false)
	_run(1)
	_check("hold: resumed it is back with its time and nothing paid again", _ts().research.size() == 1 and absf(float(_ts().research[0]["left"]) - 20.0) < 0.001 and absf(_ts().treasury - 4450.0) < 0.001)
	_check("cancel: a started research gives back its price", p.cancel(rid) == "" and absf(_ts().treasury - 5000.0) < 0.001 and _ts().research.is_empty())


## The counters of the test match's DRONES line: a drone the Admiral pays for, the free
## one the mothership builds after losses, and the losses. It runs last: it shoots down
## team 0's drones.
func _drone_count_cases() -> void:
	_reset(5000.0)
	var ts := _ts()
	var p := _prod()
	var paid0 := ts.drones_paid
	var free0 := ts.drones_free
	var lost0 := ts.drones_lost
	p.add_drone("")
	_run(1)
	_check("drones: a drone that starts is counted as paid", ts.drones_paid == paid0 + 1 and ts.drones_free == free0, "paid %d, free %d" % [ts.drones_paid - paid0, ts.drones_free - free0])
	# The bay finishes it, the list drops its line, and then every drone is shot down.
	ts.drone_t = 0.0
	ts.drone_line.tick(DT)
	_run(1)
	var shot := 0
	for d: MiningDrone in world.mining_drones.duplicate():
		if d.team == 0 and d.alive:
			world.combat.kill(d, DamageInfo.from_unit(null, 1.0, Rules.W_BOLT, d.global_position))
			shot += 1
	_check("drones: every drone shot down is counted as lost", shot > 0 and ts.drones_lost == lost0 + shot, "%d shot, %d lost" % [shot, ts.drones_lost - lost0])
	ts.free_drone_t = 0.0
	ts.drone_line.tick(DT)
	_check("drones: the one the mothership then builds is counted as free, not paid", ts.drones_free == free0 + 1 and ts.drones_paid == paid0 + 1 and world.mining_drone_count(0) == 1, "paid %d, free %d, alive %d" % [ts.drones_paid - paid0, ts.drones_free - free0, world.mining_drone_count(0)])
	var given_up := p.add_drone("")
	_run(1)
	var started := ts.drones_paid
	_check("drones: a cancelled one is taken off the paid count", p.cancel(str(given_up["id"])) == "" and started == paid0 + 2 and ts.drones_paid == paid0 + 1, "%d then %d" % [started - paid0, ts.drones_paid - paid0])


## The queue depths and "never twice".
func _depth_cases() -> void:
	_reset(0.0)
	var ts := _ts()
	var p := _prod()
	ts.facilities["research"] = true
	ts.facilities["fighter"] = true
	ts.done["corvetteChassis"] = true
	# Research: three in all, the third counted even when the first started.
	_check("depth: research 1", ts.queue_research("fusionBombs") == "")
	_check("depth: research 2", ts.queue_research("lanceBeams") == "")
	_check("depth: research 3", ts.queue_research("scoutEmp") == "")
	var full := ts.queue_research("fighterDrive1")
	_check("depth: the fourth research is refused", full.begins_with("Research queue is full"), full)
	_check("depth: no research twice, also against a waiting copy", ts.queue_research("lanceBeams").begins_with("Already researched or queued"))
	# A chain can be stacked: a research needing a waiting one is accepted.
	_reset(0.0)
	ts.facilities["research"] = true
	ts.facilities["fighter"] = true
	_check("depth: a chain stacks (Fusion Bombs then Steady Sights)", ts.queue_research("fusionBombs") == "" and ts.queue_research("improvedBombs") == "")
	_ts().treasury = 100000.0
	_run(2)
	var second: Dictionary = p.items[1]
	_check("depth: the second of the chain waits for the first (unlock)", second["why"] == "unlock" or second["why"] == "line", str(second["why"]))
	# Modules: two.
	_reset(0.0)
	ts.facilities["research"] = true
	ts.done["corvetteChassis"] = true
	_check("depth: module 1", ts.queue_facility("platform") == "")
	_check("depth: module 2", ts.queue_facility("sensors") == "")
	var mfull := ts.queue_facility("corvette")
	_check("depth: the third module is refused", mfull.begins_with("Build queue is full"), mfull)
	_check("depth: no module twice", ts.queue_facility("platform").begins_with("Already built or being built"))
	# Drones: six in the list, and the order function counts them.
	_reset(0.0)
	var cmd := world.command
	var refused := ""
	var queued := 0
	for i in 8:
		var r := cmd.build_drone(0, "")
		if r == "":
			queued += 1
		else:
			refused = r
	_check("depth: six drones queue, the seventh is refused", queued == 6 and refused.begins_with("Drone build queue is full"), "%d, %s" % [queued, refused])
	_check("depth: drones_queued counts the waiting ones", ts.drones_queued() == 6)
	_check("depth: queuing a drone paid nothing", ts.treasury == 0.0)


## The computer Admiral's buying (AdmiralProduction): the fill schedule, the mix, the fundable head, the
## saving goal for a capital ship and the repeat.
func _computer_cases() -> void:
	var ts := _ts()
	var p := _prod()
	var ap := AdmiralProduction.new(world, 0, AdmiralLanes.new(world, 0))
	ap.prof.set_value("scouts", 0)
	var saved_time := world.time
	# The fill schedule: the schedule's percents of the fleet limit, rounded up, wanted by 6:00, 12:00 and 18:00
	# (30, 70 and 90 percent today). The expected numbers come from RtsHulls.FILL_PERCENT and CAP_IN_FORCE, never typed.
	var aims: Array[int] = []
	var aims_ok := true
	for i in RtsHulls.FILL_SECONDS.size():
		aims.append(ceili(float(RtsHulls.CAP_IN_FORCE * int(RtsHulls.FILL_PERCENT[i])) / 100.0))
		aims_ok = aims_ok and RtsHulls.fill_target(float(RtsHulls.FILL_SECONDS[i])) == aims[i]
	_check("computer: the fill targets are the schedule's percents of the fleet limit, rounded up", aims_ok and RtsHulls.fill_target(0.0) == 0 and RtsHulls.fill_target(5000.0) == aims[aims.size() - 1], "%s of %d" % [str(aims), RtsHulls.CAP_IN_FORCE])
	# The buying cases below start six ships short of the 6:00 target, whatever the limit is.
	_reset(5000.0)
	_pad_fleet(aims[0] - 6)
	world.time = 360.0
	ap.run(ts, 5000.0)
	_check("computer: below the target it buys a Fighter squadron for the push lane", p.ship_items() == 1 and p.items[0]["what"] == "fighter" and int(p.items[0]["count"]) == 3 and p.items[0]["rally"] == "lane", str(p.items.size()))
	_check("computer: while below the target the Fighter squadrons repeat", int(p.repeat.get("fighter", 0)) == 1)
	ap.run(ts, 5000.0)
	_check("computer: and again until the target is met", p.ship_items() == 2, str(p.ship_items()))
	ap.run(ts, 5000.0)
	_check("computer: then it stops (the 6:00 target is met)", p.ship_items() == 2)
	_check("computer: at the target the repeat goes off", int(p.repeat.get("fighter", 1)) == 0)
	_check("computer: every buy has a logged reason", ap.log.size() >= 2 and (ap.log[0] as String).begins_with("YARD t=360 team=0 buys Fighter x3 (450)"), ap.log[0] if not ap.log.is_empty() else "")

	# Money: it does not queue what the treasury cannot pay within 20 seconds, less the reserve.
	_reset(500.0)
	world.time = 700.0
	var ap2 := AdmiralProduction.new(world, 0, AdmiralLanes.new(world, 0))
	ap2.prof.set_value("scouts", 0)
	ap2.run(ts, 500.0)
	_check("computer: it does not buy what the money to spare cannot carry", p.ship_items() == 0)
	# The mix follows the unlocks.
	_reset(100000.0)
	world.time = 1100.0
	ts.facilities["corvette"] = true
	var ap3 := AdmiralProduction.new(world, 0, AdmiralLanes.new(world, 0))
	ap3.prof.set_value("scouts", 0)
	var seq: Array = []
	for i in 5:
		ap3.run(ts, 100000.0)
		if p.ship_items() > seq.size():
			seq.append(str((p.items[p.items.size() - 1] as Dictionary)["what"]))
		for it: Dictionary in p.items:
			it["started"] = true
			it["running"] = false
			it["held"] = true
	_check("computer: Fighter squadrons, then a corvette after three", seq.size() >= 4 and seq[0] == "fighter" and seq[1] == "fighter" and seq[2] == "fighter" and seq[3] == "logistics", str(seq))
	ts.facilities.erase("corvette")
	# The fundable head is held, and goes on when it can be paid.
	_reset(300.0)
	world.time = 800.0
	var ap4 := AdmiralProduction.new(world, 0, AdmiralLanes.new(world, 0))
	ap4.prof.set_value("scouts", 0)
	var big := p.add_ship("flak", 1)
	ts.facilities["frigate"] = true
	_run(2)
	_check("computer: a big item waits for ore at the head", big["why"] == "ore")
	ap4.run(ts, 100.0)
	_check("computer: alone in the list it is not held (nothing could start)", not big["held"])
	var small := p.add_ship("fighter", 1)
	_run(2)
	ap4.run(ts, 100.0)
	_check("computer: with another item waiting behind, it holds an unfundable head", big["held"] and not ap4.log.is_empty() and (ap4.log[ap4.log.size() - 1] as String).contains("holds Flak Frigate"), str(ap4.log))
	_run(2)
	_check("computer: and the item behind may start", small["started"], p.state_text(small))
	ts.treasury = 5000.0
	ap4.run(ts, 5000.0)
	_check("computer: it lets the held item go on when the treasury pays it", not big["held"])
	ts.facilities.erase("frigate")
	# The saving goal for a capital ship.
	_reset(700.0)
	world.time = 1000.0
	_unlock_capital_for_test()
	var ap5 := AdmiralProduction.new(world, 0, AdmiralLanes.new(world, 0))
	ap5.prof.set_value("scouts", 0)
	ap5.run(ts, 700.0)
	_check("computer: with a Capital Ship Facility it saves for a Destroyer and queues no other ship", p.ship_items() == 0 and ap5._saving_since >= 0.0 and (ap5.log[0] as String).contains("saves for a Destroyer (2200)"), str(ap5.log))
	ts.treasury = 2300.0
	ap5.run(ts, 2300.0)
	_check("computer: it queues the Destroyer when it is fundable", p.ship_items() == 1 and p.items[0]["what"] == "destroyer", str(p.items.size()))
	_reset(100.0)
	_unlock_capital_for_test()
	var ap6 := AdmiralProduction.new(world, 0, AdmiralLanes.new(world, 0))
	ap6.prof.set_value("scouts", 0)
	world.time = 1000.0
	ap6.run(ts, 100.0)
	world.time = 1000.0 + RtsHulls.SAVING_LAPSE_S + 5.0
	ap6.run(ts, 100.0)
	_check("computer: the saving goal is given up after 180 seconds", ap6._saving_since < 0.0 and ap6._no_saving_until > world.time and (ap6.log[ap6.log.size() - 1] as String).contains("gives up saving"), str(ap6.log))
	world.time = saved_time
	ts.done.erase("destroyerChassis")
	ts.facilities.erase("capital")
	_reset(0.0)


## The fleet floor (fleet_floor_pct): under it the Fighter repeat runs whatever ship the mix is due, with no money held
## back for it; the fill schedule and the plan stay as they are. A Flak Frigate is due in most cases (1,100).
## 1,200 s: the target is 90 percent of the fleet limit.
func _floor_cases() -> void:
	var ts := _ts()
	var p := _prod()
	var saved_time := world.time
	var saved_facilities := ts.facilities.duplicate()
	var saved_done := ts.done.duplicate()
	var aim := RtsHulls.fill_target(1200.0)
	var low := aim * 3 / 10
	var high := aim * 9 / 10

	# f1: far under the floor, the frigate due and too dear.
	var a := _floor_admiral(80, low, 850.0)
	a.run(ts, 850.0)
	_check("floor f1: under the floor the Fighter repeat runs while a frigate is due", int(p.repeat.get("fighter", 0)) == 1, str(p.repeat))
	_check("floor f1: and nothing is bought beside it: the frigate keeps its turn", _floor_list() == "", _floor_list())
	_check("floor f1: and one yard line says so, once", _floor_said(a, "under its floor") == 1, str(a.log))

	# f2: at 90 percent of the target: over a floor of 80, today's rule.
	a = _floor_admiral(80, high, 850.0)
	a.run(ts, 850.0)
	_check("floor f2: over the floor the repeat is off while a frigate is due", int(p.repeat.get("fighter", 0)) == 0 and _floor_said(a, "floor") == 0, "%d of %d" % [high, aim])

	# f3: no money is asked for, whatever is due.
	var asked: Array[int] = []
	for since: int in [0, 2]:
		a = _floor_admiral(80, low, 0.0)
		a._since_frigate = since
		a.run(ts, 0.0)
		asked.append(int(p.repeat.get("fighter", 0)))
	_check("floor f3: with an empty treasury the repeat runs under the floor, a squadron due or a frigate", asked == [1, 1], str(asked))

	# f4: at 100 the floor is the target itself.
	a = _floor_admiral(100, aim - 1, 850.0)
	a.run(ts, 850.0)
	var short := int(p.repeat.get("fighter", 0))
	a = _floor_admiral(100, aim, 850.0)
	a.run(ts, 850.0)
	_check("floor f4: at 100 the repeat runs one ship short of the target and stops at it", short == 1 and int(p.repeat.get("fighter", 0)) == 0, "short %d" % short)

	# f5: the number at 0: today's rule, to the money.
	var today: Array[int] = []
	for case: Array in [[2, 1300.0], [0, 1300.0], [0, 850.0]]:
		a = _floor_admiral(0, low, float(case[1]))
		a._since_frigate = int(case[0])
		a.run(ts, float(case[1]))
		today.append(int(p.repeat.get("fighter", 0)))
	_check("floor f5: at 0 the repeat runs only while a squadron is due and the reserve and one squadron are there", today == [0, 1, 0] and _floor_said(a, "floor") == 0, str(today))

	# f6: saving for a capital ship: the repeat is off, floor or not.
	a = _floor_admiral(80, low, 850.0)
	_unlock_capital_for_test()
	a.run(ts, 850.0)
	_check("floor f6: while it saves for a capital ship the repeat is off under the floor too", a._saving_since >= 0.0 and int(p.repeat.get("fighter", 0)) == 0, str(a.log))
	ts.done.erase("destroyerChassis")
	ts.facilities.erase("capital")

	# f7: a human Admiral's chair has no floor.
	a = _floor_admiral(80, low, 0.0)
	ts.admiral = "human"
	a.run(ts, 0.0)
	_check("floor f7: a human Admiral's chair has no floor: a deputy buys as before and nothing is said", _floor_said(a, "floor") == 0 and not (a.has_method("under_floor") and bool(a.call("under_floor", ts))), str(a.log))
	ts.admiral = "ai"

	# f8: the switch is on when a squadron is finished, so the yard really queues the next one, and it counts for the mix.
	a = _floor_admiral(80, low, 1000.0)
	p.add_ship("fighter", 3)
	a.run(ts, 1000.0)
	var ticks := 0
	while p.requeued.is_empty() and ticks < 6000:
		_run(1)
		ticks += 1
	var again := p.requeued.size() == 1 and _adm1_count("fighter") == 1
	a.run(ts, ts.treasury)
	_check("floor f8: the yard queues the finished squadron again and the mix counts it", again and a._squadrons_bought == 1 and _floor_said(a, "repeats Fighter") == 1, "after %d ticks, %s" % [ticks, _floor_list()])

	# f9: no option typed: a computer seat's own profile, with the floor row left as it comes, has no floor; with the row
	# at 60 percent the floor is at 60 percent.
	var shares: Array[int] = []
	var at_sixty: Array[int] = []
	for tenths: int in [5, 7]:
		for sixty: bool in [false, true]:
			_reset(850.0)
			_pad_fleet(aim * tenths / 10)
			world.time = 1200.0
			ts.facilities["frigate"] = true
			a = _adm1_admiral()
			if sixty:
				a.prof.set_value("fleet_floor_pct", 60000)
			a._since_frigate = 2
			a.run(ts, 850.0)
			(at_sixty if sixty else shares).append(int(p.repeat.get("fighter", 0)))
	_check("floor f9: with no option typed there is no floor: the repeat is off at 50 and at 70 percent of the target", shares == [0, 0], "%s of %d" % [str(shares), aim])
	_check("floor f9: with the row at 60 the repeat runs at 50 percent of the target and not at 70", at_sixty == [1, 0], "%s of %d" % [str(at_sixty), aim])

	# p1: the research plan goes on under the floor: a whole think of the Admiral buys its next step.
	_reset(700.0)
	_pad_fleet(low)
	world.time = 1200.0
	ts.facilities.erase("frigate")
	ts.facilities["research"] = true
	for id: String in ["fusionBombs", "repairBays", "corvetteChassis"]:
		ts.done[id] = true
	var prof := AdmiralProfile.make("standard", 0)
	prof.set_value("fleet_floor_pct", 100000)
	for key: String in ["field", "siege", "mover", "wards", "bays"]:
		prof.set_value(key, 0)
	var ai := AdmiralAI.new(world, 0, prof)
	var step := AdmiralPlan.next_step(ts, prof.i("plan_lookahead"), ai.plan_front)
	ai.think_t = 0.0
	ai.tick(DT)
	_check("floor p1: under the floor the plan goes on: the Platform Control Module is bought", str(step.get("id", "")) == "platform" and ts.is_building("platform"), "next step %s, fleet %d of %d" % [str(step.get("id", "")), low, aim])

	ts.facilities = saved_facilities
	ts.done = saved_done
	world.time = saved_time
	_reset(0.0)


## An Admiral of team 0 with the floor at `share` percent, `fleet` living ships, `money` credits, the Frigate Facility
## standing and a frigate due.
func _floor_admiral(share: int, fleet: int, money: float) -> AdmiralProduction:
	_reset(money)
	_pad_fleet(fleet)
	world.time = 1200.0
	_ts().facilities["frigate"] = true
	var a := _adm1_admiral()
	a.prof.set_value("fleet_floor_pct", share * 1000)
	a._since_frigate = 2
	return a


## Team 0's list as one line: "hull xN" for each item.
func _floor_list() -> String:
	var out := PackedStringArray()
	for it: Dictionary in _prod().items:
		out.append("%s x%d" % [str(it["what"]), int(it["count"])])
	return ", ".join(out)


## How many of the Admiral's yard lines hold `text`.
func _floor_said(a: AdmiralProduction, text: String) -> int:
	return a.log.filter(func(line: String) -> bool: return line.contains(text)).size()


## Put `n` living fleet ships into team 0's squad records (plain unit numbers, no ships in the world), so a
## case can start with a fleet of a known size whatever the fleet limit is. _reset() clears them. Nothing
## is made for `n` of 0 or less.
func _pad_fleet(n: int) -> void:
	if n <= 0:
		return
	var s := Squad.new()
	s.id = world.next_uid()
	s.team = 0
	s.kind = "ship"
	s.max_members = n
	for i in n:
		s.member_uids.append(-1 - i)
	world.squads[s.id] = s


## Unlock the Destroyer for team 0 (the Capital Ship Facility and the chassis research).
func _unlock_capital_for_test() -> void:
	_ts().done["destroyerChassis"] = true
	_ts().facilities["capital"] = true


## The ledger and the launch (CS2 S3, the flown mark): a new pilot record has an empty ledger; a docked pilot's ledger is emptied when
## World.launch launches it (what was bought has flown); a launch that is refused (the pilot not docked) keeps the same ledger and its lines. The ledger is
## read by name (get("ledger")), so the file loads where the member is missing and the missing answer fails its check. Computer pilots
## are launched (the clear is the same line for a human), and the launched ship is left still.
func _ledger_launch_cases() -> void:
	var p0: PilotProfile = PilotProfile.new("cs2s3new", 0, 40 + world.profiles.size(), false)
	var led0: Variant = p0.get("ledger")
	_check("ledger: a new pilot record has an empty ledger", led0 is Ledger and (led0 as Ledger).size() == 0, str(led0))
	var p1: PilotProfile = PilotProfile.new("cs2s3go", 0, 41 + world.profiles.size(), false)
	p1.hull_id = "fighter"
	world.profiles.append(p1)
	var led1: Variant = p1.get("ledger")
	var filed1: int = 0
	if led1 is Ledger:
		(led1 as Ledger).add("hull", "fighter", -1, 150, world.tick_count)
		(led1 as Ledger).add("kit", "kit", 0, 60, world.tick_count)
		filed1 = (led1 as Ledger).size()
	var s1: Ship = world.launch(p1)
	if s1 != null:
		_launch_reached += 1
		s1.velocity = Vector2.ZERO
		s1.controller = null
	var left1: int = (led1 as Ledger).size() if led1 is Ledger else -1
	_check("ledger: a launch empties the pilot's ledger (what was bought has flown)", s1 != null and p1.state == "flying" and filed1 == 2 and left1 == 0, "launched %s, filed %d, left %d" % [str(s1 != null), filed1, left1])
	var p2: PilotProfile = PilotProfile.new("cs2s3no", 0, 42 + world.profiles.size(), false)
	p2.hull_id = "fighter"
	p2.state = "dead"
	var led2: Variant = p2.get("ledger")
	if led2 is Ledger:
		(led2 as Ledger).add("part", "pd_module", -1, 80, world.tick_count)
	var s2: Ship = world.launch(p2)
	var after2: Variant = p2.get("ledger")
	var same2: bool = led2 is Ledger and after2 == led2
	var left2: int = (led2 as Ledger).size() if led2 is Ledger else -1
	var paid2: int = (led2 as Ledger).paid_total() if led2 is Ledger else -1
	var kept2: bool = same2 and left2 == 1 and paid2 == 80 and String((led2 as Ledger).newest().get("id", "")) == "pd_module"
	_check("ledger: a refused launch keeps the lines", s2 == null and kept2, "launched %s, same ledger %s, left %d, paid %d" % [str(s2 != null), str(same2), left2, paid2])
	print("production_check REACHED ledger_launch: %d of 1" % _launch_reached)


## The ledger's door functions for a part and the switch that will turn them on (CS2 S4): buy_part files a part line at the
## price made a whole number and gives back what was paid; part_sell_value gives all that was paid while the part's line is
## there and the flown share (Rules.SELL_BACK) of the price once it has flown; undo_newest takes the newest line out with its
## refund. The functions are called by name (has_method, callv), so the file loads where they are missing and the missing
## answer fails its check.
func _ledger_door_cases() -> void:
	var dflt: Variant = Rules.VARIANT_DEFAULTS.get("hangar_ledger", "")
	var now: Variant = Game.variant("hangar_ledger")
	_check("ledger door: the switch hangar_ledger is declared off by default and is off in this match", str(dflt) == "off" and str(now) == "off", "default '%s', match '%s'" % [str(dflt), str(now)])
	var la: Ledger = Ledger.new()
	var pa: Variant = _door(la, "buy_part", ["pd_module", 300.0, 12])
	var na: Dictionary = la.newest()
	var line_ok: bool = String(na.get("kind", "")) == "part" and String(na.get("id", "")) == "pd_module" and int(na.get("slot", 0)) == -1 and int(na.get("paid", 0)) == 300 and int(na.get("tick", 0)) == 12
	_check("ledger door: buy_part files one part line at its price and gives back what was paid", _is_int(pa, 300) and la.size() == 1 and line_ok, "%s, %d lines, %s" % [str(pa), la.size(), str(na)])
	var lb: Ledger = Ledger.new()
	var pb: Variant = _door(lb, "buy_part", ["pd_module", 99.9, 13])
	var paid_b: int = int(lb.newest().get("paid", -1))
	_check("ledger door: buy_part makes a price with a fraction a whole number, rounded down", _is_int(pb, 99) and paid_b == 99, "%s, paid %d" % [str(pb), paid_b])
	var pc: Variant = _door(lb, "buy_part", ["", 50.0, 14])
	_check("ledger door: buy_part files nothing for an empty id and says -1", _is_int(pc, -1) and lb.size() == 1, "%s, %d lines" % [str(pc), lb.size()])
	var lz: Ledger = Ledger.new()
	var p0: Variant = _door(lz, "buy_part", ["pd_module", 0.0, 15])
	var pn: Variant = _door(lz, "buy_part", ["plating", -40.0, 16])
	_check("ledger door: buy_part files 0 for a price of 0 (an unlocked pilot) and for a price below 0", _is_int(p0, 0) and _is_int(pn, 0) and lz.size() == 2 and lz.paid_total() == 0, "%s %s, %d lines, %d paid" % [str(p0), str(pn), lz.size(), lz.paid_total()])
	var ls: Ledger = Ledger.new()
	ls.add("part", "pd_module", -1, 300, 20)
	var v1: Variant = _door(ls, "part_sell_value", ["pd_module", 480.0])
	_check("ledger door: part_sell_value gives all that was paid while the part's line is there, and removes nothing", _is_int(v1, 300) and ls.size() == 1, "%s, %d lines" % [str(v1), ls.size()])
	var v2: Variant = _door(ls, "part_sell_value", ["plating", 481.0])
	var flown_481: int = int(floorf(481.0 * Rules.SELL_BACK))
	_check("ledger door: part_sell_value gives the flown share of the list price, rounded down, for a part with no line (it has flown)", _is_int(v2, flown_481) and _is_int(v2, Ledger.refund(481, true)), "%s, want %d" % [str(v2), flown_481])
	ls.clear()
	var v3: Variant = _door(ls, "part_sell_value", ["pd_module", 480.0])
	var flown_480: int = int(floorf(480.0 * Rules.SELL_BACK))
	_check("ledger door: after a launch empties the ledger the same part sells for the flown share", _is_int(v3, flown_480), "%s, want %d" % [str(v3), flown_480])
	var lu: Ledger = Ledger.new()
	lu.add("part", "plating", -1, 120, 30)
	lu.add("part", "pd_module", -1, 300, 31)
	var u1: Variant = _door(lu, "undo_newest", [])
	var u1_ok: bool = false
	if u1 is Dictionary and (u1 as Dictionary).get("line", null) is Dictionary:
		var u1_line: Dictionary = (u1 as Dictionary)["line"]
		u1_ok = String(u1_line.get("id", "")) == "pd_module" and _is_int((u1 as Dictionary).get("refund", null), 300)
	_check("ledger door: undo_newest takes the newest line out and gives back all it paid", u1_ok and lu.size() == 1 and String(lu.newest().get("id", "")) == "plating", "%s, %d lines" % [str(u1), lu.size()])
	var le: Ledger = Ledger.new()
	var u0: Variant = _door(le, "undo_newest", [])
	_check("ledger door: undo_newest on an empty ledger gives back an empty answer and changes nothing", u0 is Dictionary and (u0 as Dictionary).is_empty() and le.size() == 0, str(u0))
	var lr: Ledger = Ledger.new()
	lr.add("hull", "fighter", -1, 150, 40)
	var p_r: Variant = _door(lr, "buy_part", ["pd_module", 320.0, 41])
	var ur: Variant = _door(lr, "undo_newest", [])
	var ur_back: Variant = (ur as Dictionary).get("refund", null) if ur is Dictionary else null
	_check("ledger door: a part bought and undone gives back what buy_part took and leaves the ledger as before", _is_int(p_r, 320) and _is_int(ur_back, 320) and lr.size() == 1 and String(lr.newest().get("id", "")) == "fighter", "%s %s, %d lines" % [str(p_r), str(ur_back), lr.size()])


## Call the ledger function `fn` by name with `args`, or answer null when the class has no such function (the check that
## reads the answer then fails, and the file still loads).
func _door(led: Ledger, fn: String, args: Array) -> Variant:
	if not led.has_method(fn):
		return null
	return led.callv(fn, args)


## True when `v` is a whole number equal to `n`.
func _is_int(v: Variant, n: int) -> bool:
	return v is int and int(v) == n


## An unlocked Admiral, and the fleet limit.
func _unlock_cases() -> void:
	_reset(100.0)
	var p := _prod()
	var ts := _ts()
	Game.unlock_everything = true
	ts.admiral = "human"
	var b := p.add_ship("bomber", 3)
	_run(2)
	_check("unlock: a locked hull starts at once for an unlocked Admiral", b["started"] and b["running"])
	_check("unlock: and pays nothing", ts.treasury == 100.0 and int(b["paid"]) == 0)
	_check("unlock: cancelling it refunds nothing", p.cancel(str(b["id"])) == "" and ts.treasury == 100.0)
	# The limit still binds.
	p.capacity.reserve(RtsHulls.CAP_IN_FORCE - 2)  # two places are left: a squadron of three does not fit, one of two does
	var c := p.add_ship("fighter", 3)
	_run(2)
	_check("unlock: the fleet limit still binds", not c["started"] and c["why"] == "room", p.state_text(c))
	var d := p.add_ship("fighter", 2)
	_run(2)
	_check("unlock: a squadron of two still fits under the limit", d["started"] and p.capacity.used() == RtsHulls.CAP_IN_FORCE, str(p.capacity.used()))
	# An unlocked Admiral queues a research with no prerequisite.
	_reset(0.0)
	ts.facilities.erase("research")
	Game.unlock_everything = true
	ts.admiral = "human"
	_check("unlock: an unlocked Admiral queues research with nothing built", ts.queue_research("fusionBombs") == "")
	_run(1)
	_check("unlock: it starts and costs nothing", ts.research.size() == 1 and ts.treasury == 0.0)
	_reset(0.0)

## Send one order of the Admiral's seat through the queue's same-tick door. Returns "" or the reason.
func _send(kind: String, settings: Dictionary = {}, target_kind: String = "none", target = null) -> String:
	return world.orders.apply_now(Order.make(kind, 0, Rules.ADMIRAL_SEAT, false, settings, [], target_kind, target))


## The ledger (the class Ledger): one pilot's list of purchases that have not flown, and the one refund function. Twenty-two checks read the class on its own; the last two cancel a started item of the yard (by hand, and by the Admiral's CANCEL order) and compare the ore Production.cancel gives back with Ledger.refund of what the item paid, so the one place the refund is called from keeps today's number. Every local is typed by hand and every answer of a function under test goes into a Variant local.
func _ledger_cases() -> void:
	var led: Ledger = Ledger.new()
	var n0: Variant = led.size()
	var e0: Variant = led.newest()
	_check("ledger: a new ledger holds no lines and has no newest line", n0 == 0 and e0 is Dictionary and (e0 as Dictionary).is_empty(), "%s %s" % [str(n0), str(e0)])
	var ok1: Variant = led.add("part", "pd_module", -1, 300, 12)
	var ok2: Variant = led.add("kit", "repair_kit", 2, 60, 13)
	var ok3: Variant = led.add("hull", "destroyer", -1, 2200, 14)
	var n3: Variant = led.size()
	_check("ledger: add files three good lines", ok1 == true and ok2 == true and ok3 == true and n3 == 3, "%s %s %s, %s lines" % [str(ok1), str(ok2), str(ok3), str(n3)])
	var nw: Variant = led.newest()
	var nw_ok: bool = nw is Dictionary and String((nw as Dictionary).get("kind", "")) == "hull" and String((nw as Dictionary).get("id", "")) == "destroyer" and int((nw as Dictionary).get("slot", 0)) == -1 and int((nw as Dictionary).get("paid", 0)) == 2200 and int((nw as Dictionary).get("tick", 0)) == 14
	_check("ledger: newest is the line filed last, with its five fields", nw_ok, str(nw))
	var i_kit: Variant = led.find("kit", "repair_kit", 2)
	var i_slot: Variant = led.find("kit", "repair_kit", 3)
	var i_kind: Variant = led.find("part", "repair_kit", 2)
	_check("ledger: find gives the index of a line by kind, id and slot", i_kit == 1, str(i_kit))
	_check("ledger: find gives -1 when the slot or the kind differs", i_slot == -1 and i_kind == -1, "%s %s" % [str(i_slot), str(i_kind)])
	var ok4: Variant = led.add("kit", "repair_kit", 2, 55, 15)
	var i_new: Variant = led.find("kit", "repair_kit", 2)
	_check("ledger: find gives the newest of two lines alike", ok4 == true and i_new == 3, "%s %s" % [str(ok4), str(i_new)])
	var tot: Variant = led.paid_total()
	_check("ledger: paid_total is the sum of every paid", tot == 2615, str(tot))
	var t_low: Variant = led.take(-1)
	var t_high: Variant = led.take(4)
	var n_bad: Variant = led.size()
	_check("ledger: take of an index outside the list gives an empty line and removes nothing", t_low is Dictionary and (t_low as Dictionary).is_empty() and t_high is Dictionary and (t_high as Dictionary).is_empty() and n_bad == 4, "%s %s %s" % [str(t_low), str(t_high), str(n_bad)])
	var t_ok: Variant = led.take(1)
	var n_left: Variant = led.size()
	_check("ledger: take removes the line at its index and gives it back", t_ok is Dictionary and String((t_ok as Dictionary).get("kind", "")) == "kit" and int((t_ok as Dictionary).get("paid", 0)) == 60 and n_left == 3, "%s, %s lines" % [str(t_ok), str(n_left)])
	var nw2: Variant = led.newest()
	var f_part: Variant = led.find("part", "pd_module", -1)
	var f_hull: Variant = led.find("hull", "destroyer", -1)
	var f_kit: Variant = led.find("kit", "repair_kit", 2)
	_check("ledger: the lines left keep their order", nw2 is Dictionary and int((nw2 as Dictionary).get("tick", 0)) == 15 and f_part == 0 and f_hull == 1 and f_kit == 2, "%s %s %s %s" % [str(nw2), str(f_part), str(f_hull), str(f_kit)])
	var n_before: Variant = led.size()
	var r_kind: Variant = led.add("toy", "plating", -1, 100, 20)
	var r_id: Variant = led.add("part", "", -1, 100, 20)
	var r_neg: Variant = led.add("part", "pd_module", -1, -1, 20)
	var n_after: Variant = led.size()
	_check("ledger: add refuses a kind that is not hull, part or kit", r_kind == false, str(r_kind))
	_check("ledger: add refuses an empty id", r_id == false, str(r_id))
	_check("ledger: add refuses a negative price", r_neg == false, str(r_neg))
	_check("ledger: a refused add files nothing", n_before == 3 and n_after == 3, "%s %s" % [str(n_before), str(n_after)])
	var gift: Ledger = Ledger.new()
	var ok_gift: Variant = gift.add("hull", "fighter", -1, 0, 5)
	var n_gift: Variant = gift.size()
	_check("ledger: a free purchase (paid 0) is filed", ok_gift == true and n_gift == 1, "%s %s" % [str(ok_gift), str(n_gift)])
	led.clear()
	var n_clear: Variant = led.size()
	var tot_clear: Variant = led.paid_total()
	_check("ledger: clear removes every line", n_clear == 0 and tot_clear == 0, "%s %s" % [str(n_clear), str(tot_clear)])
	var r100u: Variant = Ledger.refund(100, false)
	var r100f: Variant = Ledger.refund(100, true)
	var r101f: Variant = Ledger.refund(101, true)
	var r1f: Variant = Ledger.refund(1, true)
	var r0u: Variant = Ledger.refund(0, false)
	var r0f: Variant = Ledger.refund(0, true)
	var rnu: Variant = Ledger.refund(-5, false)
	var rnf: Variant = Ledger.refund(-5, true)
	_check("ledger: refund of an unflown purchase is everything paid", r100u == 100, str(r100u))
	_check("ledger: refund of a flown purchase is half of what was paid", r100f == 50, str(r100f))
	_check("ledger: a flown refund rounds down to whole credits", r101f == 50 and r1f == 0, "%s %s" % [str(r101f), str(r1f)])
	_check("ledger: refund of a free purchase is 0, flown or not", r0u == 0 and r0f == 0, "%s %s" % [str(r0u), str(r0f)])
	_check("ledger: refund of a negative sum is 0, flown or not", rnu == 0 and rnf == 0, "%s %s" % [str(rnu), str(rnf)])
	_check("ledger: Rules.SELL_BACK is still one half", Rules.SELL_BACK == 0.5, str(Rules.SELL_BACK))
	# The one place the refund is called from: Production.cancel of a started item.
	_reset(5000.0)
	var pr: Production = _prod()
	var item: Dictionary = pr.add_ship("fighter", 3)
	_run(10)
	var paid_item: int = int(item["paid"])
	var before_cancel: float = _ts().treasury
	var cancel_err: Variant = pr.cancel(str(item["id"]))
	var gave_back: float = _ts().treasury - before_cancel
	var want_back: Variant = Ledger.refund(paid_item, false)
	var same: bool = paid_item > 0 and cancel_err == "" and want_back == paid_item and absf(gave_back - float(paid_item)) < 0.001
	_check("ledger: the ore Production.cancel gives back for a started item is Ledger.refund of what it paid", same, "%d paid, %.1f back, refund %s, '%s'" % [paid_item, gave_back, str(want_back), str(cancel_err)])
	if same:
		_ledger_reached += 1
	print("production_check REACHED ledger_cancel: %d of 1" % _ledger_reached)
	# The Admiral's CANCEL order (the order queue's same-tick door) gives back exactly what Ledger.refund answers for what a started
	# item paid, whatever that answer is: the check that the cancel goes through the function, not through a copy of its number.
	_reset(5000.0)
	var item2: Dictionary = pr.add_ship("fighter", 3)
	_run(10)
	var paid2: int = int(item2["paid"])
	var before2: float = _ts().treasury
	var err2: Variant = _send(OrderKinds.CANCEL, {}, "item", str(item2["id"]))
	var back2: float = _ts().treasury - before2
	var want2: Variant = Ledger.refund(paid2, false)
	var through: bool = paid2 > 0 and err2 == "" and absf(back2 - float(want2)) < 0.001
	_check("ledger: the Admiral's CANCEL order gives back exactly Ledger.refund of what a started item paid", through, "%d paid, %.1f back, refund %s, '%s'" % [paid2, back2, str(want2), str(err2)])
	_reset(0.0)


## The six yard orders through the order queue.
func _yard_order_cases() -> void:
	_reset(5000.0)
	var p := _prod()
	var cur: int = world.events_rts.next_index(0)
	var r := _send(OrderKinds.PRODUCE, {"hull": "fighter", "count": 3, "repeat": 1, "rally": "point", "rx": 100, "ry": -200})
	_check("orders: PRODUCE is accepted", r == "", r)
	var a: Dictionary = p.items[0] if not p.items.is_empty() else {}
	_check("orders: it puts the item in the list with its rally and stance", not a.is_empty() and a["what"] == "fighter" and int(a["count"]) == 3 and a["rally"] == "point" and int(a["rx"]) == 100 and int(a["ry"]) == -200)
	_check("orders: the repeat of the hull is on", int(p.repeat.get("fighter", 0)) == 1)
	_check("orders: order_done is filed for it", _events("order_done", cur).size() == 1)
	_run(1)
	_check("orders: it pays at its start", a["started"] and absf(_ts().treasury - 4550.0) < 0.001)
	# Refusals at once.
	var locked := _send(OrderKinds.PRODUCE, {"hull": "bomber", "count": 3})
	_check("orders: a locked hull is refused: unlock", OrderKinds.reason_code(locked) == "unlock" and locked.begins_with("Needs "), locked)
	var many := _send(OrderKinds.PRODUCE, {"hull": "destroyer", "count": 3})
	_check("orders: a count of 3 for a large ship is refused: value", OrderKinds.reason_code(many) == "value", many)
	var norx := _send(OrderKinds.PRODUCE, {"hull": "fighter", "count": 1, "rally": "point"})
	_check("orders: a rally point without its point is refused: value", OrderKinds.reason_code(norx) == "value", norx)
	var nohull := _send(OrderKinds.PRODUCE, {"hull": "nope", "count": 1})
	_check("orders: an unknown hull is refused: value", OrderKinds.reason_code(nohull) == "value", nohull)
	# Never refused for money or a full fleet.
	_reset(0.0)
	_check("orders: PRODUCE with no money is accepted and waits", _send(OrderKinds.PRODUCE, {"hull": "fighter", "count": 3}) == "")
	p.capacity.reserve(RtsHulls.CAP_IN_FORCE)
	_check("orders: PRODUCE with a full fleet is accepted and waits", _send(OrderKinds.PRODUCE, {"hull": "fighter", "count": 3}) == "")
	_run(2)
	_check("orders: both say the fleet is full", p.state_text(p.items[0]) == "waiting: fleet full" and p.state_text(p.items[1]) == "waiting: fleet full", "%s / %s" % [p.state_text(p.items[0]), p.state_text(p.items[1])])
	# The ship list holds five.
	_reset(0.0)
	var accepted := 0
	var last := ""
	for i in 7:
		var res := _send(OrderKinds.PRODUCE, {"hull": "fighter", "count": 1})
		if res == "":
			accepted += 1
		else:
			last = res
	_check("orders: five ship items fit, the next is refused: room", accepted == 5 and OrderKinds.reason_code(last) == "room", "%d, %s" % [accepted, last])
	# CANCEL, MOVE_ITEM, HOLD_ITEM, SET_REPEAT and SET_RALLY.
	_reset(5000.0)
	var x := p.add_ship("fighter", 3)
	var y := p.add_ship("fighter", 2)
	_run(1)
	cur = world.events_rts.next_index(0)
	_check("orders: MOVE_ITEM moves an item down", _send(OrderKinds.MOVE_ITEM, {"dir": 1}, "item", str(x["id"])) == "" and p.items[1] == x)
	_check("orders: HOLD_ITEM holds a started item", _send(OrderKinds.HOLD_ITEM, {"hold": 1}, "item", str(x["id"])) == "" and x["held"] and not x["running"])
	_check("orders: and lets it go on", _send(OrderKinds.HOLD_ITEM, {"hold": 0}, "item", str(x["id"])) == "" and not x["held"])
	_check("orders: SET_REPEAT turns a hull's repeat on and off", _send(OrderKinds.SET_REPEAT, {"repeat": 1}, "id", "lance") == "" and int(p.repeat["lance"]) == 1 and _send(OrderKinds.SET_REPEAT, {"repeat": 0}, "id", "lance") == "" and int(p.repeat["lance"]) == 0)
	_check("orders: SET_RALLY gives a ship item a new rally", _send(OrderKinds.SET_RALLY, {"rally": "point", "rx": 5, "ry": 6}, "item", str(y["id"])) == "" and y["rally"] == "point" and int(y["rx"]) == 5 and int(y["ry"]) == 6)
	var money := _ts().treasury
	_check("orders: CANCEL takes an item out and refunds a started one", _send(OrderKinds.CANCEL, {}, "item", str(x["id"])) == "" and _ts().treasury > money and p.find(str(x["id"])).is_empty())
	var gone := _send(OrderKinds.CANCEL, {}, "item", "t0i999")
	_check("orders: an item that is not there is refused: value", OrderKinds.reason_code(gone) == "value", gone)
	var dr := p.add_drone("")
	var notship := _send(OrderKinds.SET_RALLY, {"rally": "mothership"}, "item", str(dr["id"]))
	_check("orders: SET_RALLY on a drone is refused", notship != "", notship)
	var lance := _send(OrderKinds.SET_REPEAT, {"repeat": 1}, "id", "zz")
	_check("orders: SET_REPEAT of no hull is refused", lance != "", lance)
	_check("orders: the rally points are whole numbers on the map", p.rally_point("point", 7, 8) == Vector2i(7, 8) and p.rally_point("mothership", 0, 0) != Vector2i.ZERO and p.rally_point("lane", 0, 0) != Vector2i.ZERO)
	_reset(0.0)


# --- the computer Admiral's Battlecruisers, Scouts, jump and torpedo turrets (adm1) -----------------

## The four blocks of cases, in this order: Battlecruisers (B), Scouts (S), the jump (J) and torpedo turrets (T).
## J runs before T (the T cases leave unfinished turrets at the home sites). What a block changes it puts back,
## except the turrets the T cases buy back.
func _adm1_cases() -> void:
	var ts := _ts()
	var view := TeamView.of(world, 0)
	var saved_time := world.time
	var saved_facilities := ts.facilities.duplicate()
	var saved_done := ts.done.duplicate()
	var saved_torp := ts.turret_torp
	var saved_sees := view.sees_all
	if _adm1_b_cases():
		_adm1_reached += 1
	_adm1_restore(saved_time, saved_facilities, saved_done)
	view.sees_all = saved_sees
	view.reset()
	if _adm1_s_cases():
		_adm1_reached += 1
	_adm1_restore(saved_time, saved_facilities, saved_done)
	if _adm1_j_cases():
		_adm1_reached += 1
	_adm1_restore(saved_time, saved_facilities, saved_done)
	view.sees_all = saved_sees
	view.reset()
	if _adm1_t_cases():
		_adm1_reached += 1
	_adm1_restore(saved_time, saved_facilities, saved_done)
	ts.turret_torp = saved_torp
	print("production_check: adm1 REACHED %d of 4" % _adm1_reached)
	print("production_check: adm1 K set-up held=%s" % str(_adm1_k_cases()))
	_adm1_restore(saved_time, saved_facilities, saved_done)
	view.sees_all = saved_sees
	view.reset()


## Put the match clock and team 0's buildings and research back as they were.
func _adm1_restore(time: float, facilities: Dictionary, done: Dictionary) -> void:
	var ts := _ts()
	world.time = time
	ts.facilities.clear()
	ts.facilities.merge(facilities)
	ts.done.clear()
	ts.done.merge(done)


## B: the Battlecruiser rule. True when its set-up held (the enemy Destroyer and both pilot ships appeared, the
## sight share could be set).
func _adm1_b_cases() -> bool:
	var ts := _ts()
	var p := _prod()
	var view := TeamView.of(world, 0)
	var held := view.enabled()
	# B1: one capital ship in three.
	_reset(100000.0)
	_unlock_capital_for_test()
	ts.done["battlecruiserChassis"] = true
	world.time = 1000.0
	view.reset()
	var b1 := _adm1_admiral()
	var got: Array = []
	for i in 3:
		b1.run(ts, 100000.0)
		got.append(_adm1_capital())
		_adm1_pay(b1)
		p.items.clear()
		ts.treasury = 100000.0
	_check("adm1 B1: the third capital ship is a Battlecruiser, and the log says so", got == ["destroyer", "destroyer", "battlecruiser"] and _adm1_log_has(b1.log, "picks a Battlecruiser"), str(got))
	# B3: a lapsed Battlecruiser goal is followed by a Destroyer goal.
	view.reset()
	_reset(100.0)
	var b3 := _adm1_admiral()
	b3.set("_capitals_bought", 2)
	world.time = 1000.0
	b3.run(ts, 100.0)
	world.time = 1000.0 + RtsHulls.SAVING_LAPSE_S + 5.0
	b3.run(ts, 100.0)
	world.time = 1000.0 + 2.0 * RtsHulls.SAVING_LAPSE_S + 15.0
	b3.run(ts, 100.0)
	_check("adm1 B3: after a lapsed Battlecruiser goal the next goal is a Destroyer", _adm1_log_in_order(b3.log, ["saves for a Battlecruiser (3800)", "gives up saving", "saves for a Destroyer (2200)"]), str(b3.log))
	# B6: a full list of five repeating Fighter squadrons gives up its oldest place.
	view.reset()
	ts.done.erase("battlecruiserChassis")
	_reset(100000.0)
	_adm1_full_list()
	world.time = 1000.0
	var b6a := _adm1_admiral()
	b6a.run(ts, 100000.0)
	_check("adm1 B6a: with a full list the oldest repeating Fighters give their place to the Destroyer", _adm1_count("destroyer") == 1 and _adm1_count("fighter") == 4 and int(p.repeat.get("fighter", 0)) == 1, _adm1_list())
	view.reset()
	ts.facilities.erase("capital")
	_reset(100000.0)
	_adm1_full_list()
	world.time = 360.0
	held = _light(23) and held
	var b6b := _adm1_admiral(1)
	b6b.set("_squadrons_bought", 1)
	b6b.run(ts, 100000.0)
	_check("adm1 B6b: with a full list the oldest repeating Fighters give their place to the Scouts", _adm1_count("scout") == 1 and _adm1_count("fighter") == 4 and int(p.repeat.get("fighter", 0)) == 1, _adm1_list())
	# B2: an enemy Destroyer the team sees.
	view.reset()
	_unlock_capital_for_test()
	ts.done["battlecruiserChassis"] = true
	world.teams[1].production.spawn_now("destroyer", 1)
	held = _adm1_ships(1, "destroyer").size() == 1 and held
	_reset(100000.0)
	world.time = 1000.0
	var b2 := _adm1_admiral()
	view.sees_all = true
	view.refresh()
	var has_hull := false
	for id: int in view._ships:
		if str((view._ships[id] as Dictionary).get("hull", "")) == "destroyer":
			has_hull = true
	_check("adm1 B2a: the team's record of an enemy ship holds its hull", has_hull, str(view._ships.values()))
	b2.run(ts, 100000.0)
	_check("adm1 B2b: it buys a Battlecruiser when it knows more enemy Destroyers than it has", _adm1_capital() == "battlecruiser", _adm1_list())
	# B4: the enemy's Destroyer lead against a lapsed goal.
	view.reset()
	view.sees_all = true
	view.refresh()
	_reset(100.0)
	var b4 := _adm1_admiral()
	world.time = 1000.0
	b4.run(ts, 100.0)
	world.time = 1000.0 + RtsHulls.SAVING_LAPSE_S + 5.0
	b4.run(ts, 100.0)
	ts.treasury = 100000.0
	world.time = 1000.0 + 2.0 * RtsHulls.SAVING_LAPSE_S + 15.0
	b4.run(ts, 100000.0)
	var third := _adm1_capital()
	_adm1_pay(b4)
	p.items.clear()
	ts.treasury = 100000.0
	world.time += 1.0
	b4.run(ts, 100000.0)
	var fourth := _adm1_capital()
	_check("adm1 B4: after a lapsed Battlecruiser goal the counter waits one goal: Destroyer, then Battlecruiser", third == "destroyer" and fourth == "battlecruiser", "%s then %s" % [third, fourth])
	# B5: a goal being saved for is kept.
	view.reset()
	view.sees_all = false
	_reset(100.0)
	var b5 := _adm1_admiral()
	world.time = 1000.0
	b5.run(ts, 100.0)
	view.sees_all = true
	view.refresh()
	ts.treasury = 100000.0
	world.time = 1001.0
	b5.run(ts, 100000.0)
	_check("adm1 B5: a goal being saved for keeps its hull when an enemy Destroyer comes into sight", _adm1_capital() == "destroyer", _adm1_list())
	# B7: one enemy pilot's Destroyer against one of our pilot's.
	for s: Ship in _adm1_ships(1, "destroyer"):
		world.combat.kill_silently(s)
	var mine := _adm1_pilot(0, 60)
	var theirs := _adm1_pilot(1, 61)
	held = mine.ship != null and theirs.ship != null and held
	if theirs.ship != null:
		theirs.ship.visible_mask |= 1
	view.reset()
	view.sees_all = false
	view.refresh()
	_reset(100000.0)
	world.time = 1000.0
	var b7 := _adm1_admiral()
	b7.run(ts, 100000.0)
	_check("adm1 B7: pilots' Destroyers count on both sides: one against one buys a Destroyer", _adm1_capital() == "destroyer", _adm1_list())
	# B8: the same enemy ship hidden, then seen, with none of ours.
	if mine.ship != null:
		world.combat.kill_silently(mine.ship)
	if theirs.ship != null:
		theirs.ship.visible_mask &= ~1
	view.reset()
	view.refresh()
	_reset(100000.0)
	var b8a := _adm1_admiral()
	b8a.run(ts, 100000.0)
	_check("adm1 B8a: an enemy Destroyer the team does not see is not counted", _adm1_capital() == "destroyer", _adm1_list())
	if theirs.ship != null:
		theirs.ship.visible_mask |= 1
	view.refresh()
	_reset(100000.0)
	var b8b := _adm1_admiral()
	b8b.run(ts, 100000.0)
	_check("adm1 B8b: an enemy pilot's Destroyer the team sees is counted", _adm1_capital() == "battlecruiser", _adm1_list())
	if theirs.ship != null:
		world.combat.kill_silently(theirs.ship)
	for pp: PilotProfile in [mine, theirs]:
		world.profiles.erase(pp)
		world.pilot_ai.erase(pp)
	_reset(0.0)
	return held


## A capital ship counts when it is paid: the listed one is started, as the production tick would, and `a` thinks once.
func _adm1_pay(a: AdmiralProduction) -> void:
	for it: Dictionary in _prod().items:
		if RtsHulls.is_capital(str(it["what"])):
			it["started"] = true
	a.run(_ts(), 100000.0)


## An admiral with no fill schedule, over a full list of repeating Fighters and `money` credits.
func _adm1_full_admiral(money: float = 100000.0) -> AdmiralProduction:
	_reset(money)
	_adm1_full_list()
	var a := _adm1_admiral()
	for k: String in ["fill_p1_pct", "fill_p2_pct", "fill_p3_pct"]:
		a.prof.set_value(k, 0)
	return a


## K: whose items give room, payment, the pause after the Scouts, the landing and a vanished ship. True when the set-up held.
func _adm1_k_cases() -> bool:
	var ts := _ts()
	var p := _prod()
	_unlock_capital_for_test()
	ts.done.erase("battlecruiserChassis")
	world.time = 1000.0
	# K1: room is made only by the computer's own chair, from its own items, the least progressed first.
	var seat: String = world.teams[0].admiral
	var k1a := _adm1_full_admiral()
	world.teams[0].admiral = "human"
	k1a.run(ts, 100000.0)
	world.teams[0].admiral = seat
	_check("adm1 K1a: a deputy takes nothing out of a full list", _adm1_count("fighter") == 5 and _adm1_capital() == "", _adm1_list())
	_reset(100000.0)
	_adm1_full_list()
	for it: Dictionary in p.items:
		it["queued"] = world.tick_count - 100
	var k1b := _adm1_admiral()
	k1b.run(ts, 100000.0)
	_check("adm1 K1b: items queued before the admiral took its chair are not taken out", _adm1_count("fighter") == 5 and _adm1_capital() == "", _adm1_list())
	var k1c := _adm1_full_admiral()
	var done: Array = [600, 500, 100, 400, 300]
	for i in 5:
		p.items[i]["started"] = true
		p.items[i]["done"] = done[i]
	var least := str(p.items[2]["id"])
	k1c.run(ts, 100000.0)
	_check("adm1 K1c: the item taken out is the one with the least progress", p.find(least).is_empty() and _adm1_count("fighter") == 4 and _adm1_capital() == "destroyer", _adm1_list())
	var k1d := _adm1_full_admiral()
	k1d.run(ts, 100000.0)
	var taken := _adm1_count("fighter") == 4
	_adm1_pay(k1d)
	p.items.assign(p.items.filter(func(it: Dictionary) -> bool: return str(it["what"]) != "destroyer"))
	# No further capital ship is due in this think (else the next one makes room at once): only the return is asked about.
	k1d.prof.set_value("saves_capital", 0)
	k1d.run(ts, 100000.0)
	_check("adm1 K1d: the repeat taken out comes back when the capital ship is done", taken and _adm1_count("fighter") == 5, _adm1_list())
	# K1e: a Fighter squadron may give its place up for a due capital ship without being on repeat, and is queued again.
	var k1e := _adm1_full_admiral()
	p.set_repeat("fighter", false)
	k1e.run(ts, 100000.0)
	var gave := _adm1_count("fighter") == 4 and _adm1_capital() == "destroyer" and int(p.repeat.get("fighter", 0)) == 0
	_adm1_pay(k1e)
	p.items.assign(p.items.filter(func(it: Dictionary) -> bool: return str(it["what"]) != "destroyer"))
	k1e.prof.set_value("saves_capital", 0)
	k1e.run(ts, 100000.0)
	_check("adm1 K1e: a Fighter squadron not on repeat gives way to a due capital ship and is queued again later", gave and _adm1_count("fighter") == 5 and _adm1_log_has(k1e.log, "queues again the Fighter"), _adm1_list())
	# K2: payment and the deadline.
	_reset(100000.0)
	var k2a := _adm1_admiral()
	k2a.run(ts, 100000.0)
	var unpaid := int(k2a.get("_capitals_bought")) == 0 and float(k2a.get("_saving_since")) >= 0.0
	_adm1_pay(k2a)
	_check("adm1 K2a: a capital ship counts as bought when it is paid", unpaid and int(k2a.get("_capitals_bought")) == 1 and float(k2a.get("_saving_since")) < 0.0, str(unpaid))
	_reset(100000.0)
	var k2b := _adm1_admiral()
	k2b.run(ts, 100000.0)
	world.time = 1000.0 + RtsHulls.SAVING_LAPSE_S + 5.0
	k2b.run(ts, 100000.0)
	_check("adm1 K2b: a capital ship not paid by the deadline is given up", _adm1_capital() == "" and int(k2b.get("_capitals_bought")) == 0 and _adm1_log_has(k2b.log, "gives up saving"), _adm1_list())
	world.time = 1000.0
	_reset(100.0)
	p.set_repeat("fighter", true)
	var k2c := _adm1_admiral()
	k2c.run(ts, 100.0)
	_check("adm1 K2c: while it saves for a capital ship no repeating squadron is started again", int(p.repeat.get("fighter", 0)) == 0, str(p.repeat))
	# K2d: the same as a deputy, on a team with a human Admiral: the human's repeat is left alone.
	_reset(100.0)
	p.set_repeat("fighter", true)
	world.teams[0].admiral = "human"
	var k2d := _adm1_admiral()
	k2d.run(ts, 100.0)
	world.teams[0].admiral = seat
	_check("adm1 K2d: a deputy that saves for a capital ship leaves the repeat alone", float(k2d.get("_saving_since")) >= 0.0 and int(p.repeat.get("fighter", 0)) == 1, "saving since %.0f, %s" % [float(k2d.get("_saving_since")), str(p.repeat)])
	# K3: Scouts that lived and died between two thinks; no scan with the switch off.
	ts.facilities.erase("capital")
	_reset(5000.0)
	world.time = 360.0
	var held := _light(23)
	var k3a := _adm1_admiral(1)
	k3a.set("_squadrons_bought", 1)
	world.teams[0].production.spawn_now("scout", 3)
	var killed := 0
	for s: Ship in _adm1_ships(0, "scout"):
		if s.profile != null and s.profile.is_crew:
			world.combat.kill(s, DamageInfo.from_unit(null, 1.0, Rules.W_BOLT, s.global_position))
			killed += 1
	held = killed == 3 and held
	_reset(5000.0)
	held = _light(23) and held
	world.time = 361.0
	k3a.run(ts, 5000.0)
	var none_before := _adm1_count("scout") == 0
	world.time = 452.0
	k3a.run(ts, 5000.0)
	_check("adm1 K3a: the pause starts at the last Scout's death, also between two thinks", none_before and _adm1_count("scout") == 1, _adm1_list())
	_reset(5000.0)
	var k3b := _adm1_admiral()
	_adm1_scout_record()
	k3b.run(ts, 5000.0)
	_check("adm1 K3b: with the switch off the squads are not counted", int(k3b.get("_scouts_alive")) == 0, str(k3b.get("_scouts_alive")))
	# K4: the landing leaves room for the turret and the ship.
	_reset(0.0)
	ts.facilities["hyperspace"] = true
	var turret := _adm1_turret(_adm1_node("mid", "outer"))
	var jump: Variant = world.features.get("redeploy")
	for hull: String in ["battlecruiser", "fighter"]:
		var before: Variant = world.admiral_profile[0]
		var f := _adm1_seat(hull)
		jump.start(f.profile, turret)
		f.profile.state = "docked"  # as MatchRules does when the spool ends
		jump.finish(f.profile)
		var ship := f.profile.ship
		var gap := ship.global_position.distance_to(turret.global_position) if ship != null else -1.0
		var room := turret.radius + ship.radius + 60.0 if ship != null else 0.0
		print("production_check: adm1 K4 hull=%s site_radius=%.0f room=%.0f gap=%.0f" % [hull, turret.radius, room, gap])
		if hull == "battlecruiser":
			_check("adm1 K4a: a big ship lands clear of the turret", ship != null and gap >= room - 1.0, "%.0f of %.0f" % [gap, room])
		else:
			_check("adm1 K4b: a Fighter lands where it did", ship != null and absf(gap - RedeployFeature.LANDING_DIST) < 1.0, "%.0f" % gap)
		_adm1_unseat(f, before)
	# K5: a vanished ship leaves the memory early only when the team saw it at that moment.
	var view := TeamView.of(world, 0)
	view.sees_all = false
	for seen: bool in [false, true]:
		view.reset()
		world.teams[1].production.spawn_now("destroyer", 1)
		var e: Ship = _adm1_ships(1, "destroyer")[0]
		var id := e.get_instance_id()
		e.visible_mask |= 1
		world.time += 1.0
		view.refresh()
		held = view._ships.has(id) and held
		if seen:
			e.visible_mask &= ~1
			world.time += 1.0
			view.refresh()
			e.visible_mask |= 1
		else:
			e.visible_mask &= ~1
		world.combat.kill_silently(e)
		e.free()
		world.time += 1.0
		view.refresh()
		if seen:
			_check("adm1 K5b: a ship seen as it vanishes is taken off the list", not view._ships.has(id), "")
		else:
			_check("adm1 K5a: a ship that vanishes unseen stays on the list", view._ships.has(id), "")
	_reset(0.0)
	return held


## S: the Scout squadron. True when its set-up held (every sight share was set exactly).
func _adm1_s_cases() -> bool:
	var ts := _ts()
	var held := true
	# S1: it buys one, after its first squadron.
	_reset(5000.0)
	world.time = 360.0
	held = _light(23) and held
	var s1 := _adm1_admiral(1)
	s1.run(ts, 5000.0)
	s1.run(ts, 5000.0)
	var count := 0
	for it: Dictionary in _prod().items:
		if str(it["what"]) == "scout":
			count = int(it["count"])
	_check("adm1 S1: with little of the lanes in sight it buys one Scout squadron after its first squadron", _adm1_count("fighter") >= 1 and _adm1_count("scout") == 1 and count == 3 and _adm1_log_has(s1.log, "buys Scout"), _adm1_list())
	# S2: not before the first combat squadron.
	_reset(5000.0)
	var s2 := _adm1_admiral(1)
	s2.run(ts, 5000.0)
	_check("adm1 S2: no Scout squadron before the first combat squadron", _adm1_count("scout") == 0, _adm1_list())
	# S3: one alive is enough.
	_reset(5000.0)
	var s3 := _adm1_admiral(1)
	s3.set("_squadrons_bought", 1)
	_adm1_scout_record()
	s3.run(ts, 5000.0)
	_check("adm1 S3: no second Scout squadron while one is alive", _adm1_count("scout") == 0, _adm1_list())
	# S4: it sees enough (24 of 60 points is 40 percent).
	_reset(5000.0)
	held = _light(24) and held
	var s4 := _adm1_admiral(1)
	s4.set("_squadrons_bought", 1)
	s4.run(ts, 5000.0)
	_check("adm1 S4: no Scout squadron while its team sees enough of the lanes", _adm1_count("scout") == 0, _adm1_list())
	# S5: a pause after a loss.
	_reset(5000.0)
	held = _light(23) and held
	var s5 := _adm1_admiral(1)
	s5.set("_squadrons_bought", 1)
	var rec := _adm1_scout_record()
	world.time = 360.0
	s5.run(ts, 5000.0)
	world.squads.erase(rec)
	world.time = 361.0
	s5.run(ts, 5000.0)
	var none_before := _adm1_count("scout") == 0
	world.time = 452.0
	s5.run(ts, 5000.0)
	_check("adm1 S5: no new Scout squadron for 90 seconds after one is lost, then one", none_before and _adm1_count("scout") == 1, _adm1_list())
	# S6: the price and the reserve once.
	world.time = 360.0
	_reset(450.0)
	var s6a := _adm1_admiral(1)
	s6a.set("_squadrons_bought", 1)
	s6a.run(ts, 450.0)
	_check("adm1 S6a: the price of the Scouts and the reserve once is enough", _adm1_count("scout") == 1, _adm1_list())
	_reset(449.0)
	var s6b := _adm1_admiral(1)
	s6b.set("_squadrons_bought", 1)
	s6b.run(ts, 449.0)
	_check("adm1 S6b: one credit short of it buys no Scouts", _adm1_count("scout") == 0, _adm1_list())
	# S7: while saving for a capital ship, only under half the sight share.
	_unlock_capital_for_test()
	world.time = 1000.0
	_reset(600.0)
	held = _light(11) and held
	var s7a := _adm1_admiral(1)
	s7a.set("_squadrons_bought", 1)
	s7a.run(ts, 600.0)
	_check("adm1 S7a: while saving for a capital ship it buys Scouts when its team sees under half the share", _adm1_count("scout") == 1 and float(s7a.get("_saving_since")) >= 0.0, _adm1_list())
	_reset(600.0)
	held = _light(12) and held
	var s7b := _adm1_admiral(1)
	s7b.set("_squadrons_bought", 1)
	s7b.run(ts, 600.0)
	_check("adm1 S7b: while saving for a capital ship it waits at half the share or more", _adm1_count("scout") == 0, _adm1_list())
	_reset(0.0)
	return held


## J: the Admiral's own jump. True when its set-up held (the redeploy feature is on, the far alarm is far, the near one
## near, the known and the live siege stage points differ).
func _adm1_j_cases() -> bool:
	var ts := _ts()
	var ms := world.mothership(0)
	var has_redeploy := world.features.has("redeploy")
	var held := has_redeploy
	var seat_before: Variant = world.admiral_profile[0]
	var point_before := ts.defend_point
	var until_before := ts.defend_until
	var lane_before := ts.siege_lane
	var phase_before := ts.siege_phase
	ts.facilities["hyperspace"] = true
	ts.siege_lane = ""
	ts.siege_phase = ""
	var mid_outer := _adm1_node("mid", "outer")
	var turret := _adm1_turret(mid_outer)
	# J1: a far base alarm.
	var f1 := _adm1_seat("")
	ts.defend_point = turret.global_position
	ts.defend_until = world.time + 100.0
	var far := ms.launch_point(f1.profile.slot).distance_to(ts.defend_point)
	print("production_check: adm1 J1 redeploy=%s launch_to_point=%.0f min_gain=%.0f" % [str(has_redeploy), far, RedeployFeature.MIN_GAIN])
	held = far > RedeployFeature.MIN_GAIN and held
	f1._launch_step("defend")
	_check("adm1 J1: on a far base alarm the Admiral's ship jumps to the turret there", f1.profile.state == "spooling" and f1.profile.spool_site == turret, "%s %s" % [f1.profile.state, str(f1.profile.spool_site)])
	_adm1_unseat(f1, seat_before)
	# J2: an alarm at home.
	var f2 := _adm1_seat("")
	ts.defend_point = ms.launch_point(f2.profile.slot)
	f2._launch_step("defend")
	_check("adm1 J2: on an alarm at home it launches the normal way", f2.profile.state == "flying", f2.profile.state)
	_adm1_unseat(f2, seat_before)
	# J3: the switch off.
	var f3 := _adm1_seat("")
	ts.defend_point = turret.global_position
	f3.prof.set_value("field_jump", 0)
	f3._launch_step("defend")
	_check("adm1 J3: with the switch off it launches the normal way", f3.profile.state == "flying", f3.profile.state)
	_adm1_unseat(f3, seat_before)
	# J4: a real frontal alarm is near home.
	world.time = 1000.0
	var f4 := _adm1_seat("")
	world.teams[1].production.spawn_now("destroyer", 1)
	world.teams[1].production.spawn_now("destroyer", 1)
	var two := _adm1_ships(1, "destroyer")
	var at := ms.global_position + Vector2.from_angle(ms.rotation) * 6500.0
	for i in two.size():
		var s: Ship = two[i]
		s.global_position = at + Vector2(0.0, 200.0 * float(i))
		s.visible_mask |= 1
	ts.defense.update()
	var alarm := ts.defending(world.time)
	var near := ms.launch_point(f4.profile.slot).distance_to(ts.defend_point)
	print("production_check: adm1 J4 ships=%d alarm=%s launch_to_point=%.0f" % [two.size(), str(alarm), near])
	held = two.size() == 2 and alarm and near < RedeployFeature.MIN_GAIN and held
	f4.update(ts)
	var why := str(f4.trips[0]["reason"]) if not f4.trips.is_empty() else ""
	_check("adm1 J4: on a real frontal alarm it launches the normal way", why == "defend" and f4.profile.state == "flying" and f4.profile.spool_site == null, "%s %s" % [why, f4.profile.state])
	_adm1_unseat(f4, seat_before)
	for s: Ship in two:
		world.combat.kill_silently(s)
	# J5: two pilots down during a siege: it jumps to the front of the lane it covers.
	var down: Array = []
	for pair: Array in [["top", 50], ["bot", 51]]:
		var d := PilotProfile.new("adm1" + str(pair[0]), 0, int(pair[1]), false)
		d.role = str(pair[0])
		d.state = "dead"
		world.profiles.append(d)
		world.pilot_ai[d] = PilotAI.new(world, d)
		down.append(d)
	ts.siege_lane = "mid"
	ts.siege_phase = "assault"
	ts.defend_until = 0.0
	var f5 := _adm1_seat("")
	world.time = 1000.0
	f5.update(ts)
	var top_home := _adm1_node("top", "inhibitor")
	_check("adm1 J5: with two pilots down in a siege its Scout jumps to the front of the top lane", f5.profile.state == "spooling" and f5.profile.spool_site != null and top_home.slots.has(f5.profile.spool_site) and str(f5.get("jump_aim")).contains("front of the top lane"), "%s %s %s" % [f5.profile.state, str(f5.profile.spool_site), str(f5.get("jump_aim"))])
	_adm1_unseat(f5, seat_before)
	for d: PilotProfile in down:
		world.profiles.erase(d)
		world.pilot_ai.erase(d)
	# J6: a siege trip aims at the enemy mothership the team knows.
	ts.siege_lane = "mid"
	ts.siege_phase = "gather"
	world.time = 1000.0
	var f6 := _adm1_seat("bomber")
	var enemy_ms := world.mothership(1)
	var enemy_home := enemy_ms.global_position
	f6.view.reset()
	f6.view.sees_all = false
	f6.view.refresh()
	enemy_ms.global_position = Util.polyline_at(MapLayout.lane_points("mid", 0), 12000.0)
	# (The live stage point: the team's own memory of the mothership is put aside for this one reading.)
	var memory_before := ts.ms_memory
	ts.ms_memory = false
	var live_stage := ts.siege_stage_point("mid")
	ts.ms_memory = memory_before
	var differ := f6.view.stage_point("mid") != live_stage
	f6._launch_step("defend")
	print("production_check: adm1 J6 hull=%s stage_points_differ=%s" % [f6.profile.hull_id, str(differ)])
	held = f6.profile.hull_id == "bomber" and differ and held
	_check("adm1 J6: a siege hull jumps for the siege place on the mothership its team knows", f6.profile.state == "spooling" and f6.profile.spool_site != null and mid_outer.slots.has(f6.profile.spool_site) and str(f6.get("jump_aim")).contains("siege"), "%s %s %s" % [f6.profile.state, str(f6.profile.spool_site), str(f6.get("jump_aim"))])
	enemy_ms.global_position = enemy_home
	_adm1_unseat(f6, seat_before)
	ts.defend_point = point_before
	ts.defend_until = until_before
	ts.siege_lane = lane_before
	ts.siege_phase = phase_before
	return held


## T: the torpedo turrets at the home sites. True when its set-up held (six home sites).
func _adm1_t_cases() -> bool:
	var ts := _ts()
	var home: Array = []
	for n: ResourceNode in world.nodes:
		if n.side == 0 and n.node_kind in TurretData.TORP_SITE_KINDS:
			home.append(n)
	if home.size() != 6:
		print("production_check: adm1 T home sites=%d" % home.size())
	if home.is_empty():
		return false
	var b := AdmiralBuilder.new(world, 0, AdmiralLanes.new(world, 0))
	# T1: the first one.
	_reset(5000.0)
	ts.turret_torp = true
	_adm1_empty_site(home[0])
	b.rebuy_lost_sites(ts)
	_check("adm1 T1: a lost home turret comes back as a torpedo turret", _adm1_type(home[0]) == "torp", _adm1_type(home[0]))
	# T2: one in three of the home sites.
	for i in range(1, home.size()):
		_adm1_empty_site(home[i])
	_reset(5000.0)
	ts.turret_torp = true
	b.rebuy_lost_sites(ts)
	var types: Array = home.map(_adm1_type)
	_check("adm1 T2: two of the six home turrets are torpedo turrets and all six stand", types.count("torp") == 2 and types.count("") == 0, str(types))
	# T3: no research, no torpedo turret.
	ts.turret_torp = false
	for n: ResourceNode in home:
		_adm1_empty_site(n)
	_reset(5000.0)
	b.rebuy_lost_sites(ts)
	types = home.map(_adm1_type)
	_check("adm1 T3: without Platform Missiles every turret bought back is a PD turret", types.count("pd") == home.size(), str(types))
	# T4: a post is paid first; the torpedo turret only with its full price left.
	ts.turret_torp = true
	var site := world.defense_posts.site_of(0, "top")
	for money: float in [1199.0, 1200.0]:
		if site.post != null and is_instance_valid(site.post) and site.post.alive:
			world.combat.kill_silently(site.post)
		site.state = "ready"
		_adm1_empty_site(home[0])
		_reset(money)
		b.rebuild_posts(ts)
		b.rebuy_lost_sites(ts)
		var want := "pd" if money < 1200.0 else "torp"
		var label := "adm1 T4a: one credit short, the post is rebuilt and the turret is a PD turret" if money < 1200.0 else "adm1 T4b: with the price of both, the post is rebuilt and the turret is a torpedo turret"
		_check(label, site.state != "ready" and _adm1_type(home[0]) == want, "%s %s" % [site.state, _adm1_type(home[0])])
	_reset(0.0)
	return home.size() == 6


## A new computer production Admiral of team 0, with its Scout rule off (`scouts` 0) or on (1).
func _adm1_admiral(scouts: int = 0) -> AdmiralProduction:
	var a := AdmiralProduction.new(world, 0, AdmiralLanes.new(world, 0))
	a.prof.set_value("scouts", scouts)
	return a


## The hull of the capital ship in team 0's list, or "".
func _adm1_capital() -> String:
	for it: Dictionary in _prod().items:
		if it["kind"] == Production.SHIP and RtsHulls.is_capital(str(it["what"])):
			return str(it["what"])
	return ""


## How many items of team 0's list are for `what`.
func _adm1_count(what: String) -> int:
	var n := 0
	for it: Dictionary in _prod().items:
		if str(it["what"]) == what:
			n += 1
	return n


## Team 0's list as one line.
func _adm1_list() -> String:
	var out := PackedStringArray()
	for it: Dictionary in _prod().items:
		out.append("%s x%d" % [str(it["what"]), int(it["count"])])
	return ", ".join(out)


## Five Fighter squadrons with Fighters on repeat: a full list.
func _adm1_full_list() -> void:
	_prod().set_repeat("fighter", true)
	for i in 5:
		_prod().add_ship("fighter", 3)


## Does a line of `lines` contain `text`?
func _adm1_log_has(lines: Array[String], text: String) -> bool:
	return _adm1_log_in_order(lines, [text])


## Do the texts of `texts` appear in `lines` in this order?
func _adm1_log_in_order(lines: Array[String], texts: Array) -> bool:
	var at := 0
	for line: String in lines:
		if at < texts.size() and line.contains(str(texts[at])):
			at += 1
	return at == texts.size()


## A Scout squadron record of team 0 with one living member (a plain unit number); returns its id.
func _adm1_scout_record() -> int:
	var s := Squad.new()
	s.id = world.next_uid()
	s.team = 0
	s.kind = "squadron"
	s.hull_id = "scout"
	s.max_members = 3
	s.member_uids.append(-101)
	world.squads[s.id] = s
	return s.id


## The living ships of team `team` in hull `hull`.
func _adm1_ships(team: int, hull: String) -> Array:
	var out: Array = []
	for s: Ship in world.ships:
		if s.team == team and s.alive and s.hull_id == hull:
			out.append(s)
	return out


## A computer pilot of team `team` in seat `seat`, launched in a Destroyer.
func _adm1_pilot(team: int, seat: int) -> PilotProfile:
	var pp := PilotProfile.new("adm1p%d" % seat, team, seat, false)
	pp.hull_id = "destroyer"
	world.profiles.append(pp)
	world.launch(pp)
	return pp


## Team 0's Admiral seat made new (no credits, the hull `hull` or none), with its brain, and a field part for it.
func _adm1_seat(hull: String) -> AdmiralField:
	var pp := PilotProfile.new("adm1", 0, Rules.ADMIRAL_SEAT, false)
	pp.role = "admiral"
	pp.credits = 0.0
	pp.hull_id = hull
	world.profiles.append(pp)
	world.admiral_profile[0] = pp
	world.pilot_ai[pp] = PilotAI.new(world, pp)
	return AdmiralField.new(world, 0)


## Take the seat of field part `f` out again (its ship too) and give the match its own seat `before` back.
func _adm1_unseat(f: AdmiralField, before: Variant) -> void:
	var pp := f.profile
	if pp.ship != null and is_instance_valid(pp.ship) and pp.ship.alive:
		world.combat.kill_silently(pp.ship)
	world.pilot_ai.erase(pp)
	world.profiles.erase(pp)
	world.admiral_profile[0] = before


## Our resource node of kind `kind` on lane `lane`, or null.
func _adm1_node(lane: String, kind: String) -> ResourceNode:
	for n: ResourceNode in world.nodes:
		if n.side == 0 and n.lane == lane and n.node_kind == kind:
			return n
	return null


## The living turret of team 0 at node `n`, or null.
func _adm1_turret(n: ResourceNode) -> Turret:
	for t in n.slots:
		if t != null and is_instance_valid(t) and t.alive and t.team == 0:
			return t as Turret
	return null


## The type of the turret at node `n` ("pd" or "torp"), or "" with none.
func _adm1_type(n: ResourceNode) -> String:
	var t := _adm1_turret(n)
	return "" if t == null else t.ttype


## Take every living turret off node `n`, the game's own way.
func _adm1_empty_site(n: ResourceNode) -> void:
	for t in n.slots:
		if t != null and is_instance_valid(t) and t.alive:
			world.combat.kill_silently(t)


## The 60 points the sight share is read at: twenty spread along each lane from team `team`'s end.
func _sight_points(team: int) -> Array:
	var out: Array = []
	for lane: String in MapLayout.LANE_ORDER:
		var pts := MapLayout.lane_points(lane, team)
		var length := Util.polyline_length(pts)
		for k in 20:
			out.append(Util.polyline_at(pts, length * (float(k) + 0.5) / 20.0))
	return out


## How many of those points team `team` sees now.
func _seen_count(team: int) -> int:
	var n := 0
	for p: Vector2 in _sight_points(team):
		if world.vision.is_visible(team, p):
			n += 1
	return n


## The percent of those points team `team` sees now.
func _sight_pct(team: int) -> float:
	return 100.0 * float(_seen_count(team)) / 60.0


## Light the fog so that team 0 sees exactly `n` of its 60 points. True when exactly `n` end visible.
func _light(n: int) -> bool:
	world.vision.stamp[0] = int(world.vision.stamp[0]) + 1
	var now := int(world.vision.stamp[0])
	for p: Vector2 in _sight_points(0):
		var c := world.vision.cell_of(p)
		world.vision.lit[0][c] = now
		if _seen_count(0) > n:
			world.vision.lit[0][c] = now - 1
	return _seen_count(0) == n