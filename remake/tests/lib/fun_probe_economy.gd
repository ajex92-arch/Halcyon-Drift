extends RefCounted
## WHAT THIS IS: the fun probe's accountant. It follows the money: what
## pilots are paid for (playing or just waiting), how unevenly pilots earn,
## how much money piles up unspent, and how busy the admiral seat is late in
## the match (docs/FUN_RESEARCH.md, fun model ingredients 9 and 10).
##
## HOW IT WORKS:
##   - on_credits() (every Events.credits_earned): adds the payment to its
##     reason ("kill", "minion", "ore", "stipend" ...). Pay for PLAYING is
##     the reasons in PLAY_REASONS plus any reason with "bounty" in it (for
##     bounty mechanics that forks may add). play_income_share = play pay /
##     everything the AI pilots earned (PilotProfile.earned, which also
##     holds the passive trickle that sends no event).
##   - tick() (every tick): each team's treasury change. A rise is income,
##     a fall is spending. (A purchase and some income in the very same tick
##     (1/60 s) would cancel out a little, which is rare and small. The game's
##     own counter, TeamState.spent, is gross and only the treasury's: the
##     readings carry it beside these sums as "treasury_spent".) From 30:00 on
##     the sums are added up for late_spend_ratio = spent / income.
##   - sample_30s() (every 30 s): from 30:00 on, the mean treasury of the
##     two teams (treasury_float_late averages these).
##   - on_admiral_result() (every Events.admiral_result): from 30:00 on, a
##     successful admiral order counts as a decision if it is not a drone,
##     a waypoint or a yard order other than a buy (so: facilities, research,
##     turrets, bays, wards, fleet ship purchases, mothership moves, and any
##     new order a fork
##     adds), at most one per order type per team in each 30-s block.
##   - sample_minute() (v1): the pilots' unspent credits and both
##     treasuries at 30:00.
##
##   - E1 (stage 5, the economy): marks. sample_minute() also takes three marks (10, 20 and 30 minutes of
##     match time; --econ-marks=<a>,<b>,<c> moves them, a test option): at each, the AI pilots' average unspent credits,
##     both treasuries and how many AI pilots fly a capital ship (the share of them). on_research() notes when each team
##     finished each research (Events.research_done). econ_report() gives them, with the three ore numbers in effect, for
##     the one line ECON_E1 that tests/fun_probe.gd prints at the end, with one more reading, "end": the fields of a mark
##     (without "mark"), taken when econ_report() runs, that is at the match's end. E4: every reading also holds "pay",
##     where the AI pilots' credits came from so far (the helper named _pay, below). It only reads.
##   - Every reading also holds "saving" (one row per AI pilot: why it holds money, what it wants and how many credits it
##     is short, worked out from the shop's rules without ever calling the shop) and "drones" (ore deliveries, the seconds
##     drones stand waiting, "dry_home_s" for a dry drone at the mothership, and the escort pay split by how long the paid
##     pilot was near; tick() watches the drones, and a drone that unloads and is shot down in one tick is counted when
##     it dies). "treasury_spent" is the treasury's own counter; "debits" are the pilots' spending and the seconds they
##     waited. All of it only reads the match: it buys nothing, changes no unit and draws no random number.
##     "untimed" are the debits with no measured start and "open_s" the waits still open, beside the finished ones. Only
##     the totals of the "end" reading are summed over matches, never those of the marks.
##   - A row's "wait_s" is the seconds since the pilot first could pay for something (read every tick; 0 when it
##     cannot), and "hull_short" the smallest gap to an unlocked better hull (0 when there is none or one is payable).
##   - What each reason means:
##     - trip: it can pay while flying and is going home, or its money passes one of the computer's trip tests, so only
##       the trip is missing.
##     - dock: it can pay while flying but no trip test passes, so it buys when it next docks or respawns.
##     - dead: it can pay and is dead; it buys at the respawn.
##     - other: it can pay and is docked; the shop's next visit buys.
##     - hull_price: it can pay nothing, and the smallest gap is to a better unlocked hull (or the Fighter, when it has
##       no hull).
##     - kit, part, gear: it can pay nothing, and the smallest gap is to a repair kit, a part, or a gear item or Mk II
##       upgrade.
##     - hull_locked: it can pay nothing, no better hull is unlocked, no item is missing, and a better hull is locked.
##     - nothing: no better hull is wanted and no item is missing.
##   - What the reading leaves out: "trip" means the money is there and only the way home stands between; the opening's
##     own order, the first 150 seconds after a launch, an enemy near, a siege or a long way home may hold the pilot
##     longer, and the reading does not ask them. A dead pilot reads "dead: it buys at the respawn" also while its
##     mothership is out of action, when it may launch through a bay without shopping. "debits" are every credit that
##     left a pilot, net of a trade-in: the shop, and also a buyback, a squad buy and an extractor; "visits" counts the
##     ticks with a debit (one shop visit buys several things in one tick), not the things bought. The wait closes on any
##     debit; it does not follow the wanted item. "treasury_spent" is the treasury's own counter and is gross: a refund
##     is not taken off.
## WHO USES IT: tests/fun_probe.gd makes one, calls it from its timers and
## from the game's events, and merges results() into FUN_JSON.

## Helper maths (percentiles, ratios, rank correlation).
const FunStats := preload("res://tests/lib/fun_stats.gd")
## Match time (seconds) of 30:00, where "late" starts here.
const LATE_T := 1800.0
## Payment reasons that are pay for playing (kills, assists, last hits,
## minion assists, objectives). "ore", "escort", "stipend" and the passive
## trickle are not. ("minion assist" came with T-25.)
const PLAY_REASONS := ["kill", "assist", "minion", "minion assist", "turret", "derelict", "repair bay", "drone", "ward", "repair drone"]
## Admiral orders that are NOT counted as decisions.
const NOT_DECISIONS := ["drone", "waypoint", "order", "squad_escort", "squad_attack", "squad_hold", "squad_move", "squad_guard", "squad_formation", "squad_stance", "yard"]
## The decision cap: at most one per order type per this many seconds.
const DECISION_BLOCK := 30.0
## The credits the computer's shop keeps unspent (scripts/ai/pilot_shopping.gd:69, `reserve`).
const SHOP_RESERVE := 120.0
## The shop buys repair kits only while the pilot holds more than this (pilot_shopping.gd:101).
const KIT_FLOOR := 200.0
## A trip home for a better hull needs its price plus this (pilot_shopping.gd:377).
const TRIP_HULL_SPARE := 200.0
## A trip home for gear needs at least this bank (pilot_shopping.gd:405; scripts/features/gear_mk2.gd:118).
const TRIP_GEAR_BANK := 2500.0
## A trip home for gear or a part needs twice its price plus this (pilot_shopping.gd:387 and :405; gear_mk2.gd:118).
const TRIP_GEAR_SPARE := 400.0
## Below half hull, the price of the gear plus this is enough for a trip home (pilot_shopping.gd:405; gear_mk2.gd:118).
const TRIP_GEAR_LOW := 100.0
## Below this share of its hull a ship counts as badly hurt for a gear trip (pilot_shopping.gd:405).
const LOW_HULL := 0.5
## The keys of the escort pay split: the share of the trip the paid pilot was near (_settle_escort_pay()).
const ESCORT_BINS := ["lt25", "to50", "to75", "ge75", "unmatched"]
## A pilot with no hull buys a Fighter from this many credits plus the reserve (pilot_shopping.gd:94).
const FIGHTER_COST := 150.0
## A jungle pilot wants its corvette only after this many monster kills (pilot_shopping.gd:311).
const CORVETTE_KILLS := 1
## A drone this near its mothership's hull is at home: it unloads there (scripts/entities/mining_drone.gd:243).
const HOME_REACH := 140.0
## A fall of more than this many credits that pay does not explain is a debit.
const DEBIT_MIN := 0.5
## How often (match seconds) the watch asks who could pay for something.
const CAN_EVERY := 1.0

## The match times (seconds) of the three marks: 10, 20 and 30 minutes (--econ-marks changes them).
var mark_secs: Array = [600.0, 1200.0, 1800.0]
## The marks taken so far, one Dictionary each: "mark" (the wanted second), "t" (the second it was taken), the fields of
## money() and "pilots" (AI pilots), "capital_pilots" (of them in a capital ship now) and "capital_share" (their ratio).
var marks: Array = []
## When each team finished each research: [team 0's, team 1's], each {research id: match second}.
var research_secs: Array = [{}, {}]
## The index of the next mark to take.
var _next_mark := 0
## The match clock (seconds) when the watch began (a --late match starts at 25:00, so its first two marks are skipped).
var _start_t := 0.0
## The v1 money snapshot at 30:00 (empty until then).
var money_30 := {}
## Credits paid to AI pilots per reason (reason -> credits).
var earned_by_reason := {}
## Each team's treasury at the last tick (credits).
var _tr_last: Array = [0.0, 0.0]
## Treasury income per team from 30:00 on (credits).
var inc_late: Array = [0.0, 0.0]
## Treasury spending per team from 30:00 on (credits).
var spent_late: Array = [0.0, 0.0]
## Treasury income per team over the whole watch (credits).
var inc_all: Array = [0.0, 0.0]
## Treasury spending per team over the whole watch (credits).
var spent_all: Array = [0.0, 0.0]
## The mean treasury of both teams, every 30 s from 30:00 on (credits).
var tr_late: Array = []
## Counted admiral decisions from 30:00 on (both teams).
var decisions_late := 0
## Decisions already counted: "team:action:block" -> true.
var _decided := {}
## Ore deliveries the drone watch saw, per team.
var deliveries: Array = [0, 0]
## Ore the drone watch saw handed over, per team.
var probe_ore: Array = [0.0, 0.0]
## Seconds drones stood in state "idle" (no node to go to), per team.
var idle_s: Array = [0.0, 0.0]
## Seconds drones stood at a node with no rock left to mine, away from the mothership, per team.
var stall_s: Array = [0.0, 0.0]
## Seconds drones with no rock to mine stood at the mothership, per team.
var dry_home_s: Array = [0.0, 0.0]
## Escort pay to AI pilots per bin of ESCORT_BINS (credits).
var escort_pay := {"lt25": 0.0, "to50": 0.0, "to75": 0.0, "ge75": 0.0, "unmatched": 0.0}
## What the watch remembers of each living drone: uid -> {"cargo", "since", "near" (profile -> seconds)}.
var _watched := {}
## The deliveries seen since the escort pay was last settled, each {"team", "uid", "trip", "near"}.
var _delivered: Array = []
## The escort payments since the last tick, each [profile, amount, uids of the drones that could be paying].
var _escort_pending: Array = []
## The match clock (seconds) at the last tick of the drone watch.
var _last_t := 0.0
## The match the watch reads (start() sets it).
var _world: World = null
## Each AI pilot's money at the last tick: profile -> [earned, credits].
var _money_last := {}
## Since when each AI pilot could pay for something: profile -> match second.
var _can_since := {}
## The match second at which the watch next asks who could pay.
var _next_can_t := 0.0
## The credits at which each AI pilot can next pay for something, from its last "saving" row: profile -> credits.
var _can_at := {}
## What that row was worked out under: profile -> [hull id, state, its team's count of facilities and research].
var _can_seen := {}
## Ticks in which an AI pilot's credits fell, per team.
var debit_visits: Array = [0, 0]
## Credits that left AI pilots, per team.
var debit_credits: Array = [0.0, 0.0]
## Debits whose pilot had been able to pay before them, per team.
var debit_timed: Array = [0, 0]
## Summed seconds from "can pay" to the debit, over the timed debits, per team.
var debit_wait_s: Array = [0.0, 0.0]
## The longest of those waits (seconds), per team.
var debit_longest_s: Array = [0.0, 0.0]


## Remember both treasuries now, so the first tick sees no false change.
## The probe calls this at the end of its setup (after a --late start
## filled the treasuries).
func start(world: World) -> void:
	_start_t = world.time
	_last_t = world.time
	var asked: Variant = Game.opt("econ-marks")
	if asked != null:
		var parts := str(asked).split(",", false)
		if parts.size() == 3 and parts[0].is_valid_float() and parts[1].is_valid_float() and parts[2].is_valid_float():
			mark_secs = [parts[0].to_float(), parts[1].to_float(), parts[2].to_float()]
	for t in 2:
		_tr_last[t] = world.teams[t].treasury
	_world = world
	if not Events.unit_killed.is_connected(_on_unit_killed):
		Events.unit_killed.connect(_on_unit_killed)
	_watch_money(world)
	_next_can_t = world.time


## Every tick: each team's treasury change, as income or spending.
func tick(world: World) -> void:
	var late := world.time >= LATE_T
	for t in 2:
		var now_tr := world.teams[t].treasury
		var delta := now_tr - float(_tr_last[t])
		_tr_last[t] = now_tr
		if delta > 0.0:
			inc_all[t] = float(inc_all[t]) + delta
			if late:
				inc_late[t] = float(inc_late[t]) + delta
		elif delta < 0.0:
			spent_all[t] = float(spent_all[t]) - delta
			if late:
				spent_late[t] = float(spent_late[t]) - delta
	_watch_drones(world)
	_watch_money(world)
	_watch_waits(world)


## A unit was shot down (Events.unit_killed, sent before it leaves the world): a watched drone that had just unloaded
## delivered. One shot down with its ore still aboard did not.
func _on_unit_killed(unit: Node, _info: RefCounted) -> void:
	if not (unit is MiningDrone):
		return
	var d := unit as MiningDrone
	if not _watched.has(d.uid):
		return
	var rec: Dictionary = _watched[d.uid]
	if float(rec["cargo"]) > 0.0 and d.cargo == 0.0:
		_count_delivery(d, rec)
		rec["cargo"] = 0.0


## Drone `d` handed over the ore its record `rec` holds: count it, note it for the escort pay and start its next trip.
func _count_delivery(d: MiningDrone, rec: Dictionary) -> void:
	deliveries[d.team] = int(deliveries[d.team]) + 1
	probe_ore[d.team] = float(probe_ore[d.team]) + float(rec["cargo"])
	_delivered.append({"team": d.team, "uid": d.uid, "trip": _world.time - float(rec["since"]), "near": rec["near"]})
	rec["since"] = _world.time
	rec["near"] = {}


## Watch the mining drones for one tick (it only reads): count deliveries and the ore handed over, the seconds drones
## stand waiting and which AI pilots are near each drone, then split this tick's escort pay (on_credits() kept it).
func _watch_drones(world: World) -> void:
	var dt := world.time - _last_t
	_last_t = world.time
	var seen := {}
	for d: MiningDrone in world.mining_drones:
		if not d.alive:
			continue
		seen[d.uid] = true
		if not _watched.has(d.uid):
			_watched[d.uid] = {"cargo": d.cargo, "since": world.time, "near": {}}
		var rec: Dictionary = _watched[d.uid]
		# A hold that had ore and is empty now was delivered (a shot-down drone keeps its cargo).
		if float(rec["cargo"]) > 0.0 and d.cargo == 0.0:
			_count_delivery(d, rec)
		rec["cargo"] = d.cargo
		if d.state == "idle":
			idle_s[d.team] = float(idle_s[d.team]) + dt
		elif d.state == "out" and d.rock < 0:
			var n := world.node_by_id(d.node_id)
			if n != null and n.best_rock(d.global_position) < 0:
				if world.drop_off_dist(d.team, d.global_position) < HOME_REACH:
					dry_home_s[d.team] = float(dry_home_s[d.team]) + dt
				else:
					stall_s[d.team] = float(stall_s[d.team]) + dt
		var near: Dictionary = rec["near"]
		for p: PilotProfile in world.profiles:
			if p.is_ai_pilot() and p.team == d.team and p.ship != null and is_instance_valid(p.ship) and p.ship.alive and p.ship.global_position.distance_to(d.global_position) < Rules.ESCORT_RANGE:
				near[p] = float(near.get(p, 0.0)) + dt
	for uid in _watched.keys():
		if not seen.has(uid):
			_watched.erase(uid)
	_settle_escort_pay()


## Put each escort payment since the last tick in the bin of the share of the trip the paid pilot was near the paying
## drone: the first of the payment's drones that delivered this tick. With none, the payment is "unmatched".
func _settle_escort_pay() -> void:
	for pair: Array in _escort_pending:
		var p: PilotProfile = pair[0]
		var paying := {}
		for uid: int in pair[2]:
			for rec: Dictionary in _delivered:
				if int(rec["uid"]) == uid:
					paying = rec
					break
			if not paying.is_empty():
				break
		var bin := "unmatched"
		if not paying.is_empty() and float(paying["trip"]) > 0.0:
			var f := float((paying["near"] as Dictionary).get(p, 0.0)) / float(paying["trip"])
			bin = "lt25" if f < 0.25 else ("to50" if f < 0.5 else ("to75" if f < 0.75 else "ge75"))
		escort_pay[bin] = float(escort_pay[bin]) + float(pair[1])
	_escort_pending.clear()
	_delivered.clear()


## Watch the AI pilots' money for one tick: credits that fell though pay came in are a debit. A pilot seen for the
## first time is only remembered.
func _watch_money(world: World) -> void:
	for p: PilotProfile in world.profiles:
		if not p.is_ai_pilot():
			continue
		if _money_last.has(p):
			var old: Array = _money_last[p]
			var paid := (p.earned - float(old[0])) - (p.credits - float(old[1]))
			if paid > DEBIT_MIN:
				_count_debit(p, paid, world.time)
		_money_last[p] = [p.earned, p.credits]


## Count a debit of `paid` credits of pilot `p` at match second `now`, and close its wait if it could pay before.
func _count_debit(p: PilotProfile, paid: float, now: float) -> void:
	var t := p.team
	debit_visits[t] = int(debit_visits[t]) + 1
	debit_credits[t] = float(debit_credits[t]) + paid
	_can_seen.erase(p)
	if not _can_since.has(p):
		return
	var waited := now - float(_can_since[p])
	debit_timed[t] = int(debit_timed[t]) + 1
	debit_wait_s[t] = float(debit_wait_s[t]) + waited
	debit_longest_s[t] = maxf(float(debit_longest_s[t]), waited)
	_can_since.erase(p)


## Every tick: note since when each AI pilot could pay for something. The "saving" row (it makes new values) is worked
## out about once a second, after a debit, and when the pilot's hull, state or team unlocks changed; on every other tick
## each seat is only read.
func _watch_waits(world: World) -> void:
	var all := world.time >= _next_can_t
	if all:
		_next_can_t = world.time + CAN_EVERY
	for p: PilotProfile in world.profiles:
		if not p.is_ai_pilot():
			continue
		var ts: TeamState = world.teams[p.team]
		var unlocks := ts.facilities.size() + ts.done.size()
		var stale := all or not _can_seen.has(p)
		if not stale:
			var seen: Array = _can_seen[p]
			stale = seen[0] != p.hull_id or seen[1] != p.state or int(seen[2]) != unlocks
		if stale:
			_look_at(world, p)
			_can_seen[p] = [p.hull_id, p.state, unlocks]
		elif not _can_since.has(p) and _can_at.has(p) and p.credits >= float(_can_at[p]):
			_can_since[p] = world.time


## Work out the pilot's "saving" row: open or close its wait, and keep the credits at which it could next pay.
func _look_at(world: World, p: PilotProfile) -> void:
	var row := _saving_row(world, p)
	_can_at.erase(p)
	if str(row["can"]) != "":
		if not _can_since.has(p):
			_can_since[p] = world.time
		return
	_can_since.erase(p)
	if str(row["reason"]) in ["hull_price", "kit", "part", "gear"]:
		_can_at[p] = p.credits + float(row["short"])


## The seconds of the waits still open now, summed per team (the finished ones are "wait_s").
func _open_waits(world: World) -> Array:
	var sums: Array = [0.0, 0.0]
	for p: PilotProfile in _can_since:
		sums[p.team] = float(sums[p.team]) + world.time - float(_can_since[p])
	return [snappedf(float(sums[0]), 0.1), snappedf(float(sums[1]), 0.1)]


## The drone figures right now, as copies (a mark is kept and must not change later).
func _drone_reading(world: World) -> Dictionary:
	var split := {}
	for k: String in ESCORT_BINS:
		split[k] = int(roundf(float(escort_pay[k])))
	return {
		"deliveries": deliveries.duplicate(),
		"probe_ore": [snappedf(float(probe_ore[0]), 0.1), snappedf(float(probe_ore[1]), 0.1)],
		"delivered_ore": [snappedf(world.teams[0].ore_delivered, 0.1), snappedf(world.teams[1].ore_delivered, 0.1)],
		"idle_s": [snappedf(float(idle_s[0]), 0.1), snappedf(float(idle_s[1]), 0.1)],
		"stall_s": [snappedf(float(stall_s[0]), 0.1), snappedf(float(stall_s[1]), 0.1)],
		"dry_home_s": [snappedf(float(dry_home_s[0]), 0.1), snappedf(float(dry_home_s[1]), 0.1)],
		"escort_pay": split,
	}


## One row per AI pilot (world.profiles order): why it holds money and what it wants. It only reads.
func _saving(world: World) -> Array:
	var rows: Array = []
	for p: PilotProfile in world.profiles:
		if p.is_ai_pilot():
			rows.append(_saving_row(world, p))
	return rows


## The "saving" row of AI pilot `p`: the shop's rules (pilot_shopping.gd shop()) read without calling the shop. With
## something to pay for now the reason is "trip", "dock", "dead" or "other"; else the smallest gap says it
## ("hull_price", "kit", "part", "gear"), then "hull_locked" or "nothing" (the header holds what each means).
func _saving_row(world: World, p: PilotProfile) -> Dictionary:
	var row := {"team": p.team, "seat": p.slot, "role": p.role, "temper": "", "hull": p.hull_id, "state": p.state,
		"credits": int(p.credits), "earned": int(p.earned), "reason": "other", "also": "", "want": "", "short": 0,
		"can": "", "home": false, "bank": false, "why": "", "wait_s": 0.0, "hull_short": 0}
	if _can_since.has(p):
		row["wait_s"] = snappedf(world.time - float(_can_since[p]), 0.1)
	var brain: PilotAI = world.pilot_ai.get(p)
	if brain == null:
		row["why"] = "no brain"
		return row
	row["temper"] = brain.temperament
	row["home"] = brain.state == "home"
	var ts: TeamState = world.teams[p.team]
	var shopping: PilotShopping = brain.shopping
	var target := Game.pilot_save_target(p.slot)
	# The hulls it wants more than its own, best first; the unlocked ones, and the first of those it can pay for.
	var wanted: Array = []
	var corvette := ""
	if target != "":
		if p.hull_id != target:
			wanted = [target]
	else:
		var wl: Array = shopping.wish_list()
		var at := wl.find(p.hull_id)
		wanted = wl if at < 0 else wl.slice(0, at)
		corvette = _short_of_corvette(brain, p, ts, wl)
	var cash: float = p.credits + (p.hull_value() * Rules.HULL_TRADE_IN if p.hull_id != "" else 0.0)
	var unlocked: Array = []
	var can := ""
	for h: String in wanted:
		if ts.ship_unlocked(h):
			unlocked.append(h)
			if can == "" and cash >= float(Ships.HULLS[h]["price"]) + SHOP_RESERVE:
				can = "hull:" + h
	# With no hull and nothing on the list payable, the shop buys a Fighter.
	if can == "" and p.hull_id == "" and target == "" and p.credits >= FIGHTER_COST + SHOP_RESERVE:
		can = "hull:" + Ships.DEFAULT_HULL
	# Repair kits, parts and gear (a saving pilot buys none).
	var missing: Array = []
	if target == "":
		var items := _item_wants(world, brain, p)
		missing = items["missing"]
		if can == "":
			can = items["can"]
	row["can"] = can
	var trip := _trip_item(world, brain, p, target)
	row["bank"] = trip != ""
	# The better hulls that are open to it, best first, and the jungler's corvette.
	var open: Array = unlocked.duplicate()
	if corvette != "":
		open.append(corvette)
	row["hull_short"] = _hull_gap(open, cash)
	if can != "":
		row["want"] = can
		if p.state == "dead":
			row["reason"] = "dead"
		elif p.state == "docked" or p.state == "spooling":
			row["why"] = p.state
		elif brain.state == "home" or trip != "":
			row["reason"] = "trip"
			row["why"] = trip if trip != "" else "going home"
		else:
			row["reason"] = "dock"
		if not open.is_empty() and cash < float(Ships.HULLS[open[0]]["price"]) + SHOP_RESERVE:
			row["also"] = "hull_price"
		elif open.is_empty() and not wanted.is_empty():
			row["also"] = "hull_locked"
		return row
	# It can pay nothing: the smallest gap wins, a tie goes to the earlier (hulls, the Fighter, then the items).
	var gaps: Array = []
	for h: String in open:
		gaps.append({"reason": "hull_price", "want": h, "short": _short(float(Ships.HULLS[h]["price"]) + SHOP_RESERVE, cash, false)})
	if p.hull_id == "" and target == "":
		gaps.append({"reason": "hull_price", "want": Ships.DEFAULT_HULL, "short": _short(FIGHTER_COST + SHOP_RESERVE, p.credits, false)})
	for item: Dictionary in missing:
		gaps.append({"reason": item["kind"], "want": item["want"], "short": _short(float(item["need"]), p.credits, true)})
	var best := {}
	for gap: Dictionary in gaps:
		if best.is_empty() or int(gap["short"]) < int(best["short"]):
			best = gap
	if not best.is_empty():
		row["reason"] = best["reason"]
		row["want"] = best["want"]
		row["short"] = best["short"]
		if best["reason"] == "hull_price":
			if not missing.is_empty():
				row["also"] = missing[0]["kind"]
		elif not open.is_empty():
			row["also"] = "hull_price"
		elif not wanted.is_empty():
			row["also"] = "hull_locked"
	elif not wanted.is_empty():
		row["reason"] = "hull_locked"
		row["want"] = wanted[0]
		row["short"] = maxi(0, ceili(float(Ships.HULLS[wanted[0]]["price"]) + SHOP_RESERVE - cash))
		row["why"] = str(Ships.HULLS[wanted[0]]["unlock"])
	else:
		row["reason"] = "nothing"
	return row


## The smallest whole number of extra credits with which the shop's test passes, `have` against `need`: a hull is
## bought with at least its figure; a kit, a part, gear or a Mk II upgrade only with strictly more (`strict`).
static func _short(need: float, have: float, strict: bool) -> int:
	return floori(need - have) + 1 if strict else maxi(1, ceili(need - have))


## The smallest gap to a hull of `open` for a pilot with `cash` (credits plus trade-in): 0 when there is none, or when
## one is payable.
func _hull_gap(open: Array, cash: float) -> int:
	var least := 0
	for h: String in open:
		var need := float(Ships.HULLS[h]["price"]) + SHOP_RESERVE
		if cash >= need:
			return 0
		var gap := _short(need, cash, false)
		if least == 0 or gap < least:
			least = gap
	return least


## The jungle pilot's corvette while it is short of it (pilot_shopping.gd _corvette_first(), read here): the shop's
## list holds it only once it can pay. Its hull id, else "". `wl` is the wish list as the shop gives it.
func _short_of_corvette(brain: PilotAI, p: PilotProfile, ts: TeamState, wl: Array) -> String:
	if wl != Ships.HULL_PREF[brain.temperament] or not JungleBigFeature.new_map_levels() or p.role != "jungle":
		return ""
	var hull := PilotShopping.jungle_corvette(ts)
	if hull == "" or hull == p.hull_id or p.monster_kills < CORVETTE_KILLS:
		return ""
	return hull


## The repair kit, part, gear item and Mk II upgrade the pilot lacks, in the shop's order: "missing" (each {"kind",
## "want", "need": the figure its credits must be above; of the parts and of the upgrades the cheapest) and "can" (the
## first the shop would buy now, "" for none).
func _item_wants(world: World, brain: PilotAI, p: PilotProfile) -> Dictionary:
	var shopping: PilotShopping = brain.shopping
	var missing: Array = []
	var can := ""
	# Repair kits. The blocker tests money first, so "short of money" says nothing about room.
	var blocker := p.kit_blocker()
	var poor := blocker.begins_with("Not enough credits")
	if p.kit_count() < 2 and (blocker == "" or (poor and (p.kit_count() > 0 or p.free_slots() > 0))):
		missing.append({"kind": "kit", "want": "kit", "need": KIT_FLOOR})
		if blocker == "" and p.credits > KIT_FLOOR:
			can = "kit"
	# Parts for the hull.
	if p.hull_id != "":
		var order: Array = shopping.cpu_order(p.hull_id) if PilotShopping.cpu_templates_on(p.team) else PilotShopping.sale_order(p.hull_id, brain.temperament)
		var lacked := ""
		var payable := ""
		for m: String in order:
			if p.modules.has(m):
				continue
			var no := p.module_blocker(m)
			if (no == "" or no.begins_with("Not enough credits")) and (lacked == "" or Parts.price_for(m, p.hull_id) < Parts.price_for(lacked, p.hull_id)):
				lacked = m
			if payable == "" and no == "" and p.credits - Parts.price_for(m, p.hull_id) > SHOP_RESERVE:
				payable = m
		if lacked != "":
			missing.append({"kind": "part", "want": "part:" + lacked, "need": Parts.price_for(lacked, p.hull_id) + SHOP_RESERVE})
		if can == "" and payable != "":
			can = "part:" + payable
	# The next gear item, or else (with gear_mk2) the next upgrade.
	var g := shopping.next_gear()
	if g != "":
		var price := float(Items.ITEMS[g]["price"])
		missing.append({"kind": "gear", "want": "gear:" + g, "need": price + SHOP_RESERVE})
		if can == "" and p.credits - price > SHOP_RESERVE:
			can = "gear:" + g
	elif FeatureRegistry.active_for(world, p.team, "gear_mk2"):
		var list: Array = PilotShopping.GEAR_SMALL if p.hull_id == "" or Ships.size_of(p.hull_id) == Rules.SIZE_SMALL else PilotShopping.GEAR_BIG
		var lacked_mk := ""
		var payable_mk := ""
		for item: String in list:
			var i := GearMk2Feature.slot_of(p, item)
			if i < 0 or (p.inventory[i] as Dictionary).has("mk"):
				continue
			if lacked_mk == "" or GearMk2Feature.upgrade_price(item) < GearMk2Feature.upgrade_price(lacked_mk):
				lacked_mk = item
			if payable_mk == "" and p.credits - GearMk2Feature.upgrade_price(item) > SHOP_RESERVE:
				payable_mk = item
		if lacked_mk != "":
			missing.append({"kind": "gear", "want": "mk2:" + lacked_mk, "need": GearMk2Feature.upgrade_price(lacked_mk) + SHOP_RESERVE})
		if can == "" and payable_mk != "":
			can = "mk2:" + payable_mk
	return {"missing": missing, "can": can}


## The thing a trip home is worth to pilot `p` by its money (the money tests of wants_shopping() in pilot_shopping.gd,
## copied here in its order, never called, but for a bomber's, which is the pilot's own _can_pay()): "hull:<id>", "part:<id>" or "gear:<id>", else "". Only for a pilot with a
## ship; no trip is made for repair kits, and a saving pilot (`target`) only flies home for its hull.
func _trip_item(world: World, brain: PilotAI, p: PilotProfile, target: String) -> String:
	if p.ship == null or not is_instance_valid(p.ship):
		return ""
	var shopping: PilotShopping = brain.shopping
	var ts: TeamState = world.teams[p.team]
	for h: String in shopping.wish_list():
		if h == p.ship.hull_id:
			break
		if target != "" and h != target:
			continue
		if brain.temperament == "striker" and PilotShopping._is_bomber(h):
			if shopping._can_pay(h):
				return "hull:" + h
			continue
		if ts.ship_unlocked(h) and p.credits + p.ship.bounty_value() * Rules.HULL_TRADE_IN >= float(Ships.HULLS[h]["price"]) + TRIP_HULL_SPARE:
			return "hull:" + h
	if target != "":
		return ""
	if PilotShopping.cpu_templates_on(p.team):
		var part := PilotShopping.missing_part(p, shopping.cpu_order(p.ship.hull_id))
		if part != "" and p.credits >= maxf(PilotShopping.PART_TRIP_BANK, Parts.price_for(part, p.ship.hull_id) * 2.0 + TRIP_GEAR_SPARE):
			return "part:" + part
	var g := shopping.next_gear()
	if g == "":
		if FeatureRegistry.active_for(world, p.team, "gear_mk2"):
			return GearMk2Feature.ai_trip_reason(p, p.ship, PilotShopping.GEAR_SMALL if p.ship.is_small() else PilotShopping.GEAR_BIG)
		return ""
	var price := float(Items.ITEMS[g]["price"])
	if p.credits >= maxf(TRIP_GEAR_BANK, price * 2.0 + TRIP_GEAR_SPARE) or (p.ship.hull_frac() < LOW_HULL and p.credits >= price + TRIP_GEAR_LOW):
		return "gear:" + g
	return ""


## Every 30 s: from 30:00 on, the mean treasury of both teams.
func sample_30s(world: World) -> void:
	if world.time >= LATE_T:
		tr_late.append((world.teams[0].treasury + world.teams[1].treasury) * 0.5)


## Once a minute (v1): the money snapshot at 30:00.
func sample_minute(world: World) -> void:
	_take_marks(world)
	if not money_30.has("t") and world.time >= LATE_T:
		money_30 = money(world)
		money_30["t"] = int(world.time)


## Take the next mark when the match clock has reached it (once a minute, from sample_minute()). A mark before the start
## of the watch (a --late match) is skipped, never taken.
func _take_marks(world: World) -> void:
	while _next_mark < mark_secs.size() and _start_t > float(mark_secs[_next_mark]):
		_next_mark += 1
	if _next_mark >= mark_secs.size() or world.time + 0.05 < float(mark_secs[_next_mark]):
		return
	var m := _snapshot(world)
	m["mark"] = int(mark_secs[_next_mark])
	m["t"] = int(world.time)
	marks.append(m)
	_next_mark += 1


## What every economy reading holds, right now: the three fields of money(), "pilots" (the AI pilots), "capital_pilots" (of
## them, the ones flying a capital ship now) and "capital_share" (their ratio). A mark adds "mark" and "t" to it;
## econ_report() adds "t" for its "end" reading.
func _snapshot(world: World) -> Dictionary:
	var m := money(world)
	var pilots := 0
	var capital := 0
	for p: PilotProfile in world.profiles:
		if p.is_ai_pilot():
			pilots += 1
			if p.ship != null and is_instance_valid(p.ship) and p.ship.size_class == Rules.SIZE_CAPITAL:
				capital += 1
	m["pilots"] = pilots
	m["capital_pilots"] = capital
	m["capital_share"] = FunStats.snap(FunStats.ratio(float(capital), float(pilots)), 0.001)
	m["pay"] = _pay(world, pilots)
	m["saving"] = _saving(world)
	m["drones"] = _drone_reading(world)
	m["treasury_spent"] = [snappedf(world.teams[0].spent, 0.1), snappedf(world.teams[1].spent, 0.1)]
	m["debits"] = {
		"visits": debit_visits.duplicate(),
		"credits": [snappedf(float(debit_credits[0]), 0.1), snappedf(float(debit_credits[1]), 0.1)],
		"timed": debit_timed.duplicate(),
		"wait_s": [snappedf(float(debit_wait_s[0]), 0.1), snappedf(float(debit_wait_s[1]), 0.1)],
		"longest_s": [snappedf(float(debit_longest_s[0]), 0.1), snappedf(float(debit_longest_s[1]), 0.1)],
		"untimed": [int(debit_visits[0]) - int(debit_timed[0]), int(debit_visits[1]) - int(debit_timed[1])],
		"open_s": _open_waits(world),
	}
	return m


## A team finished a research (Events.research_done): keep the first time it did.
func on_research(world: World, team: int, id: String) -> void:
	if team < 0 or team > 1:
		return
	var seen: Dictionary = research_secs[team]
	if not seen.has(id):
		seen[id] = int(world.time)


## Everything E1 measures, for the one line ECON_E1: the three ore numbers in effect, the marks, the research times and the
## capital share at the last mark, and "end": the reading at the match's end, taken when this runs.
func econ_report(world: World) -> Dictionary:
	var at_end := _snapshot(world)
	at_end["t"] = int(world.time)
	var last: Variant = null
	if not marks.is_empty():
		last = (marks[marks.size() - 1] as Dictionary).get("capital_share", null)
	return {
		"version": 1,
		"seed": int(Game.opt("seed", -1)),
		"minutes": snappedf(world.time / 60.0, 0.01),
		"tune": {
			"ore_per_rock": float(Rules.tune("ore_per_rock", MapLayout.ORE_PER_ROCK)),
			"ore_regen": float(Rules.tune("ore_regen", MapLayout.ORE_REGEN)),
			"node_value_scale": float(Rules.tune("node_value_scale", 1.0)),
		},
		"marks": marks,
		"end": at_end,
		"research_secs": research_secs,
		"capital_share_last": last,
	}


## Average unspent credits per AI pilot and each team's treasury, right now
## (v1).
func money(world: World) -> Dictionary:
	var total := 0.0
	var n := 0
	for p: PilotProfile in world.profiles:
		if p.is_ai_pilot():
			total += p.credits
			n += 1
	return {"pilot_credits_avg": int(total / maxf(1.0, float(n))), "treasury_h": int(world.teams[0].treasury), "treasury_c": int(world.teams[1].treasury)}


## E4 (the economy's sources): where the AI pilots' credits came from so far, for every reading (each mark and "end"),
## as an average per AI pilot in whole credits: "earned" (PilotProfile.earned: all pay, with or without a message),
## "paid" (the paid messages per reason, from earned_by_reason), "quiet" (earned minus the messages: the passive trickle
## and the quiet running pay of feature modules), "passive_base" (the tuned passive income times the seconds watched:
## the trickle's base alone, without gear or income_mult) and "credits_less_earned" (unspent credits minus earned: its
## change between two readings is the money that came in without pay, such as insurance, refunds and sales, minus what
## was spent). `pilots` is the count of AI pilots that _snapshot() made. It only reads.
func _pay(world: World, pilots: int) -> Dictionary:
	var n := maxf(1.0, float(pilots))
	var earned := 0.0
	var credits := 0.0
	for p: PilotProfile in world.profiles:
		if p.is_ai_pilot():
			earned += p.earned
			credits += p.credits
	var paid := {}
	var messaged := 0.0
	for r: String in earned_by_reason:
		var v := float(earned_by_reason[r])
		paid[r] = int(v / n)
		messaged += v
	var base := float(Rules.tune("passive_income", Rules.PASSIVE_INCOME))
	return {
		"earned": int(earned / n),
		"paid": paid,
		"quiet": int((earned - messaged) / n),
		"passive_base": int(base * (world.time - _start_t)),
		"credits_less_earned": int((credits - earned) / n),
	}


## An AI pilot `p` was paid `amount` credits for `reason`.
func on_credits(p: PilotProfile, amount: float, reason: String) -> void:
	if not p.is_ai_pilot():
		return
	earned_by_reason[reason] = float(earned_by_reason.get(reason, 0.0)) + amount
	if reason == "escort":
		# The drones that could be paying: the paying one still holds its ore and its escorts (scripts/entities/mining_drone.gd:238-248).
		var uids: Array = []
		if _world != null:
			for d: MiningDrone in _world.mining_drones:
				if d.team == p.team and d.cargo > 0.0 and d.escorts.has(p):
					uids.append(d.uid)
		_escort_pending.append([p, amount, uids])


## Is `reason` pay for playing (see PLAY_REASONS)?
static func is_play(reason: String) -> bool:
	return reason in PLAY_REASONS or reason.contains("bounty")


## An admiral order finished (Events.admiral_result): count it as a late
## decision if it worked, is a counted type, and is the first of its type
## for this team in this 30-s block.
func on_admiral_result(world: World, team: int, action: String, ok: bool) -> void:
	if not ok or world.time < LATE_T or action in NOT_DECISIONS:
		return
	var key := "%d:%s:%d" % [team, action, int(world.time / DECISION_BLOCK)]
	if not _decided.has(key):
		_decided[key] = true
		decisions_late += 1


## Everything this part measured, for FUN_JSON. `pilots` = the AI pilots,
## `skills` = their PilotAI.skill (same order), `late_min` = minutes
## watched from 30:00 on.
func results(world: World, pilots: Array, skills: Array, late_min: float) -> Dictionary:
	# Step 1: what the pilots earned, in all and for playing.
	var earned: Array = []
	var total := 0.0
	for p: PilotProfile in pilots:
		earned.append(p.earned)
		total += p.earned
	var play := 0.0
	var reasons := {}
	for r: String in earned_by_reason:
		reasons[r] = int(earned_by_reason[r])
		if is_play(r):
			play += float(earned_by_reason[r])
	# Step 2: the earning spread, p75 / p25 of the pilots' earned.
	var p25: Variant = FunStats.percentile(earned, 0.25)
	var p75: Variant = FunStats.percentile(earned, 0.75)
	var spread: Variant = null
	if typeof(p25) != TYPE_NIL and float(p25) > 0.0:
		spread = float(p75) / float(p25)
	# Step 3: the late treasury: income, spending, and decisions per
	# team-minute.
	var inc := float(inc_late[0]) + float(inc_late[1])
	var spent := float(spent_late[0]) + float(spent_late[1])
	return {
		"money_30": money_30,
		"money_end": money(world),
		"earned_by_reason": reasons,
		"earned_total": int(total),
		"play_income_share": FunStats.snap(FunStats.ratio(play, total), 0.001),
		"earn_spread": FunStats.snap(spread, 0.001),
		"pilot_float_30": money_30.get("pilot_credits_avg", null),
		"treasury_float_late": FunStats.snap(FunStats.mean(tr_late), 1.0),
		"skill_earned_rho": FunStats.snap(FunStats.spearman(skills, earned), 0.001),
		"treasury_all": {"income": [int(inc_all[0]), int(inc_all[1])], "spent": [int(spent_all[0]), int(spent_all[1])]},
		"treasury_late": {"income": int(inc), "spent": int(spent)},
		"late_spend_ratio": FunStats.snap(FunStats.ratio(spent, inc), 0.001),
		"admiral_decisions_late": decisions_late,
		"admiral_decisions_per_min_late": FunStats.snap(FunStats.ratio(float(decisions_late), 2.0 * late_min), 0.001),
	}
