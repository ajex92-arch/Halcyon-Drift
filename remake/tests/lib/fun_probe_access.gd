extends RefCounted
## WHAT THIS IS: the fun probe's capital-access part. It can give one team a fixed build order for its computer Admiral
## (--plan-order=<0|1>:<rush|balanced>) and, with --cap-readings, prints what each team and pilot waited for on the way
## to a capital ship (lines that start CAPA_).
##
## HOW IT WORKS: start() reads the two options. With neither it does nothing at all. Apart from the one write of
## TeamState.plan_override for --plan-order it only reads the match, and it draws no random number. A pilot's launch and
## purchase have no event, so tick() reads every seat once a physics tick (nothing is made unless a line is written);
## what a team unlocks is read on Events.facility_done and research_done. The Admiral's seat has its own lines.
##
## WHO USES IT: tests/fun_probe.gd; tests/capruns_check.gd.

## The two orders, as AdmiralPlan steps.
const ORDERS := {
	"rush": [["f", "research"], ["t", "corvetteChassis"], ["t", "frigateChassis"], ["f", "frigate"], ["f", "capital"], ["t", "destroyerChassis"]],
	"balanced": [["f", "research"], ["t", "repairBays"], ["t", "corvetteChassis"], ["f", "platform"], ["f", "corvette"], ["t", "platformMissiles"], ["t", "frigateChassis"], ["f", "frigate"], ["f", "capital"], ["t", "destroyerChassis"]],
}
## The capital hull the readings are keyed to.
const HULL := "destroyer"
## The credits the shop keeps over its price.
const RESERVE := 120.0
## A CAPA_TEAM line is written again after this many match seconds without a change.
const REPEAT_S := 30.0
## A fall of more than this many credits that pay does not explain is a purchase.
const DEBIT_MIN := 0.5

## True with --cap-readings (bare or =on).
var on := false
## The --plan-order text in use, "" for none.
var order_text := ""
## Every line printed, for the check.
var lines: Array[String] = []
## Each team's last CAPA_TEAM key (step, reason, next step and queues).
var _last: Array = ["", ""]
## The match second of each team's last CAPA_TEAM line.
var _last_s: Array = [0.0, 0.0]
## The keys of the lines already printed once: key -> true.
var _seen := {}
## The match seconds of the marks (the accountant's).
var _marks: Array = []
## The index of the next mark.
var _next_mark := 0
## What the money reading remembers of each AI pilot: profile -> Dictionary.
var _money := {}
## The seats that have flown a capital ship: profile -> true.
var _flown := {}
## The match the readings watch (start() sets it).
var _world: World


## Read the two options, give the order, and listen for the unlocks. `marks` are the match seconds of the marks.
func start(world: World, marks: Array) -> void:
	_world = world
	var v: Variant = Game.opt("cap-readings")
	if v is bool:
		on = v
	elif v is String:
		on = v == "on"
	if v != null and not on:
		print("warning: --cap-readings takes no value or on; ignored")
	_marks = marks
	var asked := str(Game.opt("plan-order", ""))
	if asked != "":
		if apply_order(world, asked):
			order_text = asked
		else:
			print("warning: --plan-order needs <0|1>:<rush|balanced>; ignored")
	if on:
		Events.facility_done.connect(_on_facility.bind(world))
		Events.research_done.connect(_on_research.bind(world))


## A copy of the order `name`, [] when there is none.
static func order_steps(name: String) -> Array:
	return (ORDERS.get(name, []) as Array).duplicate(true)


## Give the team of "<0|1>:<name>" that order. False (and nothing changed) for any other text.
func apply_order(world: World, text: String) -> bool:
	var kv := text.split(":")
	if kv.size() != 2 or (kv[0] != "0" and kv[0] != "1") or not ORDERS.has(kv[1]):
		return false
	world.teams[int(kv[0])].plan_override = order_steps(kv[1])
	return true


## The first unfinished step of team `t`'s order and why it is not finished.
func step_state(world: World, t: int) -> Dictionary:
	var ts: TeamState = world.teams[t]
	var plan: Array = AdmiralPlan.PLAN if ts.plan_override.is_empty() else ts.plan_override
	for s: Array in plan:
		var id: String = s[1]
		var fac: bool = s[0] == "f"
		if (ts.facilities if fac else ts.done).has(id):
			continue
		var cost := float(Tech.FACILITIES[id]["cost"]) if fac else float(Tech.TECHS[id]["cost"])
		var why := ""
		var running: Array = ts.building if fac else ts.research
		for e: Dictionary in running:
			if str(e["id"]) == id:
				why = "building"
		if why == "":
			for it: Dictionary in ts.production.items:
				if str(it["what"]) == id and not bool(it["running"]):
					why = "queued:" + str(it["why"])
		if why == "":
			var no: String = ts.facility_blocker(id) if fac else ts.tech_blocker(id)
			if no != "":
				why = "blocked:" + no
			elif ts.treasury < cost:
				why = "money"
			else:
				why = "open"
		return _with_queues(world, t, {"step": id, "why": why, "cost": int(cost), "treasury": int(ts.treasury)})
	return _with_queues(world, t, {"step": "", "why": "done", "cost": 0, "treasury": int(ts.treasury)})


## `st` with both queue lengths and the step the Admiral would take now ("" for none).
func _with_queues(world: World, t: int, st: Dictionary) -> Dictionary:
	var ts: TeamState = world.teams[t]
	st["queue_f"] = ts.building.size() + ts.production.idle_count("module")
	st["queue_r"] = ts.research.size() + ts.production.idle_count("research")
	var ai := world.admiral_ai[t] as AdmiralAI
	var next: Dictionary = AdmiralPlan.next_step(ts) if ai == null else AdmiralPlan.next_step(ts, ai.profile.i("plan_lookahead"), ai.plan_front)
	st["next"] = str(next.get("id", ""))
	return st


## Once at setup and then every second: a CAPA_TEAM line for a team whose step, reason, queues or next step changed,
## and again after REPEAT_S without a change.
func sample(world: World) -> void:
	if not on:
		return
	for t in 2:
		var st := step_state(world, t)
		var key := "%s/%s/%s/%d/%d" % [st["step"], st["why"], st["next"], st["queue_f"], st["queue_r"]]
		if key != _last[t] or world.time - float(_last_s[t]) >= REPEAT_S - 0.01:
			_last[t] = key
			_last_s[t] = world.time
			st["s"] = int(world.time)
			st["t"] = t
			_line("CAPA_TEAM", st)


## Every physics tick: the launches of capital ships and each AI pilot's money.
func tick(world: World) -> void:
	if not on:
		return
	for p: PilotProfile in world.profiles:
		if p.ship != null and is_instance_valid(p.ship) and p.ship.alive and p.ship.size_class == Rules.SIZE_CAPITAL and not _flown.has(p):
			_note_launch(world, p)
		if _money.has(p):
			_read_money(world, p, _money[p])


## A seat's first capital launch: CAPA_FIRST for a team's first by a pilot and by the Admiral; a pilot also its row.
func _note_launch(world: World, p: PilotProfile) -> void:
	var who := "admiral" if p.role == "admiral" else "pilot"
	if p.is_crew or (who == "pilot" and not p.is_ai_pilot()):
		return
	_flown[p] = true
	_once("%s/%d" % [who, p.team], "CAPA_FIRST", {"s": int(world.time), "t": p.team, "who": who, "seat": p.slot, "hull": p.ship.hull_id})
	if who == "pilot":
		_event(world, p, "capital")


## The pilot's money this tick against the record `m` of the last one: the highest credits plus trade-in, the first time
## the price was in reach, a purchase made while it was (CAPA_BUY) and every time it was lost again (CAPA_LOST). Buying a
## capital hull is the wanted purchase, never a loss.
func _read_money(world: World, p: PilotProfile, m: Dictionary) -> void:
	var price := float(Ships.HULLS[HULL]["price"]) + RESERVE
	var trade: float = m["trade"]
	if p.hull_id != str(m["hull"]) or p.modules.size() != int(m["mods"]):
		trade = p.hull_value() * Rules.HULL_TRADE_IN if p.hull_id != "" else 0.0
	var cash: float = p.credits + trade
	var pay: float = p.earned - float(m["earned"])
	var paid: float = pay - (p.credits - float(m["credits"]))
	var bought: bool = paid > DEBIT_MIN or (p.hull_id != str(m["hull"]) and p.hull_id != "")
	var before: float = float(m["cash"]) + (pay if bought else 0.0)
	m["high"] = maxf(float(m["high"]), maxf(cash, before))
	if not m["afforded"] and maxf(cash, before) >= price:
		m["afforded"] = true
		_event(world, p, "afford")
	var capital: bool = p.hull_id != "" and Ships.size_of(p.hull_id) == Rules.SIZE_CAPITAL
	if before >= price and not capital and (bought or cash < price):
		var by := _what(p, m) if bought else ("death" if p.state == "dead" else "other")
		var row := {"s": int(world.time), "t": p.team, "seat": p.slot, "by": by, "paid": int(paid), "before": int(before), "after": int(cash)}
		if bought:
			_line("CAPA_BUY", row)
		if cash < price:
			_line("CAPA_LOST", row)
	m["credits"] = p.credits
	m["earned"] = p.earned
	m["cash"] = cash
	m["trade"] = trade
	m["hull"] = p.hull_id
	m["mods"] = p.modules.size()
	m["kits"] = p.kit_count()


## What the purchase was: a hull, a part, a repair kit, or else "other-purchase".
func _what(p: PilotProfile, m: Dictionary) -> String:
	if p.hull_id != str(m["hull"]):
		return "hull:" + p.hull_id
	if p.modules.size() > int(m["mods"]):
		return "part:" + p.modules[p.modules.size() - 1]
	if p.kit_count() > int(m["kits"]):
		return "kit"
	return "other-purchase"


## Every second: each pilot's first wish, and the seat 1 marks.
func watch(world: World) -> void:
	if not on:
		return
	for p: PilotProfile in world.profiles:
		if p.is_ai_pilot() and wants_capital(world, p):
			_event(world, p, "wish")
	while _next_mark < _marks.size() and world.time >= float(_marks[_next_mark]):
		for p: PilotProfile in world.profiles:
			if p.is_ai_pilot() and p.slot == 1:
				_line("CAPA_MARK", {"s": int(_marks[_next_mark]), "t": p.team, "seat": p.slot, "credits": int(p.credits), "hull": p.hull_id, "state": p.state})
		_next_mark += 1


## Does pilot `p` want a capital ship: a saver, or one whose wish list holds a capital hull.
func wants_capital(world: World, p: PilotProfile) -> bool:
	if Game.pilot_save_target(p.slot) != "":
		return true
	var brain: PilotAI = world.pilot_ai.get(p)
	if brain == null:
		return false
	for h: String in brain.shopping.wish_list():
		if Ships.size_of(h) == Rules.SIZE_CAPITAL:
			return true
	return false


## The first lines: the head, every seat, what is already unlocked and the first team reading.
func header() -> void:
	if on:
		_line("CAPA_HEAD", {"seed": int(Game.opt("seed", -1)), "order": order_text, "save": str(Game.opt("pilot-save-for", "")), "seats": str(Game.opt("pilot-save-seats", "")), "secs": int(Game.opt("secs", 3600))})
		_roster(_world)
		for t in 2:
			_unlocked(_world, t)
		sample(_world)


## One CAPA_SEAT line for every seat (the Admiral's too), and a money record for each AI pilot.
func _roster(world: World) -> void:
	for p: PilotProfile in world.profiles:
		if p.is_crew or not (p.is_ai_pilot() or p.role == "admiral"):
			continue
		_line("CAPA_SEAT", {"t": p.team, "seat": p.slot, "who": "admiral" if p.role == "admiral" else "pilot", "hull": p.hull_id, "credits": int(p.credits)})
		if p.is_ai_pilot():
			var trade: float = p.hull_value() * Rules.HULL_TRADE_IN if p.hull_id != "" else 0.0
			_money[p] = {"credits": p.credits, "earned": p.earned, "cash": p.credits + trade, "trade": trade,
				"hull": p.hull_id, "mods": p.modules.size(), "kits": p.kit_count(), "high": p.credits + trade, "afforded": false}


## A CAPA_OPEN line the first time team `t` has the capital hull unlocked.
func _unlocked(world: World, t: int) -> void:
	if world.teams[t].ship_unlocked(HULL):
		_once("open%d" % t, "CAPA_OPEN", {"s": int(world.time), "t": t})


## The end: a last reading (nothing is left unread), each pilot's highest money, then CAPA_END.
func finish(world: World) -> void:
	if on:
		tick(world)
		watch(world)
		for p: PilotProfile in _money:
			_line("CAPA_HIGH", {"t": p.team, "seat": p.slot, "high": int(_money[p]["high"])})
		_line("CAPA_END", {"s": int(world.time), "winner": world.winner if world.phase != "play" else -1})


## One CAPA_PILOT line the first time pilot `p` has event `ev`.
func _event(world: World, p: PilotProfile, ev: String) -> void:
	_once("%s/%d/%d" % [ev, p.team, p.slot], "CAPA_PILOT", {"s": int(world.time), "t": p.team, "seat": p.slot, "ev": ev, "hull": p.hull_id, "credits": int(p.credits)})


## Print the line only the first time `key` comes.
func _once(key: String, tag: String, data: Dictionary) -> void:
	if not _seen.has(key):
		_seen[key] = true
		_line(tag, data)


## Print one line, the tag then the JSON, and keep it.
func _line(tag: String, data: Dictionary) -> void:
	var text := tag + " " + JSON.stringify(data)
	lines.append(text)
	print(text)


## A team finished a facility (Events.facility_done).
func _on_facility(team: int, id: String, world: World) -> void:
	_line("CAPA_FAC", {"s": int(world.time), "t": team, "id": id})
	_unlocked(world, team)


## A team finished a research (Events.research_done).
func _on_research(team: int, id: String, world: World) -> void:
	_line("CAPA_RES", {"s": int(world.time), "t": team, "id": id})
	_unlocked(world, team)
