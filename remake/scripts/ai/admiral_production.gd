class_name AdmiralProduction
extends RefCounted
## WHAT THIS IS: how the computer Admiral buys fleet ships. It buys through the same build
## list and the same orders as a human Admiral, keeps the list funded, fills its fleet
## steadily, saves for a capital ship and never sits on money. Every buy and every hold goes
## into its log with the reason, as one plain line.
##
## HOW IT WORKS: run() is called once a second (step 8 of AdmiralAI's think) with the money
## to spare. It reads only what a player in its seat could see: its own list, its own
## treasury and its own unlocks, never the enemy's units. Its steps:
##   1. Income: the treasury's earnings of the last INCOME_WINDOW_S seconds, kept as a small
##      ring of whole numbers (one per think).
##   2. The fundable head: the item at the head of the list that only lacks ore holds the
##      ore turn. If its price is more than the treasury plus HEAD_WAIT_S seconds of income,
##      it is put on hold (HOLD_ITEM) so the item behind it can start; a held item goes on
##      again (HOLD_ITEM) when it has become fundable. An item a person held or resumed (a
##      deputy beside a human Admiral) is theirs: it is neither held nor let go here.
##   3. A capital ship (a Destroyer, or a Battlecruiser by _capital_hull's rule): once a Capital Ship Facility stands and a capital hull is unlocked,
##      the Admiral saves for one (no other ship is queued meanwhile). The ship is queued only
##      when its price is within the treasury plus HEAD_WAIT_S seconds of income, so it is
##      never an unfunded head. The goal is given up after SAVING_LAPSE_S seconds, so money
##      does not float. Never more than CAPITAL_MAX_PERCENT of the fleet limit are capital ships.
##   4. The fill schedule: while the fleet (living, building and waiting ships) is below the
##      target for the time (RtsHulls.fill_target), the next item is queued if the list has room
##      and what is already waiting, plus the new item, is within the money to spare plus
##      HEAD_WAIT_S seconds of income, less RESERVE. The mix follows what is unlocked: Fighter
##      squadrons until the Corvette Facility; then one corvette per three squadrons; after the
##      Frigate Facility one frigate per two squadrons; one squadron in three a Lance or Bomber
##      squadron when its research is done. New ships gather on the lane being pushed.
##   5. Repeat: Fighter squadrons are kept on repeat while the fleet, counted after the purchase of this think, is
##      below its target (with the cap-full reaction on, not while an item waits for room in the fleet). The computer's
##      own chair keeps them on repeat only while a Fighter squadron is what the mix is due and the money to spare holds
##      the reserve and one squadron (_repeat_due); a squadron the repeat queued counts for the mix like a bought one.
##      A deputy that buys for a human Admiral asks only for the fleet below its target. What the person set on the
##      repeat holds against it: a repeat they turned on stays on, and one they turned off beside it stays off (until
##      they turn it on, or switch the deputy off and on).
##   6. The floor (fleet_floor_pct of the target; 0: off, as every profile has it; the computer's own chair only): while the fleet is under that
##      share of its target, the repeat of step 5 no longer asks what the mix is due or what money there is
##      (_repeat_due is not asked), so the yard queues each finished Fighter squadron again. It still stops at the
##      target and while the Admiral saves for a capital ship. The research plan and the fill schedule stay as they are.
## Every number and switch is a key of the team's AdmiralProfile (AdmiralProfileData).
##
## WHO USES IT: AdmiralAI makes one per computer team (AdmiralAI.production) and calls run()
## in step 8. Its orders are PRODUCE, HOLD_ITEM and SET_REPEAT, sent through the order
## queue's same-tick door, so they are in the match log as the computer's ("a" lines).

## The game world.
var world: World
## What our team knows (our own ships exactly: TeamView).
var view: TeamView
## Our team: 0 = Aurelian, 1 = Vhorr.
var team := 0
## The lane helper (for the lane we are pushing); the rally "lane" of a bought squadron uses it
## through Production.
var lanes: AdmiralLanes
## This admiral's numbers and switches (AdmiralProfile).
var prof: AdmiralProfile
## The earnings of the last think by think: [match second, credits earned] pairs, whole numbers.
var _earn: Array = []
## The treasury and the credits spent at the last think (to tell earnings from spending).
var _last_treasury := -1.0
var _last_spent := 0.0  # the credits the team had spent as of the last think
## The ids of the items this part put on hold.
var _held := {}
## Squadrons bought since the last corvette, the last frigate and the last special squadron.
var _since_corvette := 0
var _since_frigate := 0  # squadrons bought since the last frigate
var _since_special := 0  # squadrons bought since the last special squadron
## Flips between the two corvettes, the two frigates and the two special squadrons.
var _flip_corvette := 0
var _flip_frigate := 0  # which of the two frigates comes next
var _flip_special := 0  # which of the two special squadrons comes next
## The match second the saving goal began, or -1 for none; and the second before which no new
## goal starts (after one was given up).
var _saving_since := -1.0
var _no_saving_until := 0.0  # no saving goal starts before this match second
## Capital ships this admiral has bought (the Battlecruiser turn), the hull of the running saving goal (kept until
## it is bought or given up), and whether the last Battlecruiser goal was given up (the next goal is then a Destroyer).
var _capitals_bought := 0
var _goal_hull := ""  # the hull of the running saving goal
var _bc_lapsed := false  # the last Battlecruiser goal was given up
## Combat squadrons bought so far (no Scout before the first), the Scouts alive at the last think, and the match second the last Scout squadron was seen gone.
var _squadrons_bought := 0
var _scouts_alive := 0  # the Scouts alive at the last think
var _scout_lost_at := -1000000.0  # the match second the last Scout squadron was seen gone
var _born := 0  # the world tick this admiral took the chair
var _ordered := ""  # the queued capital item not yet paid, or ""
var _displaced: Array = []  # the items taken out of a full list, to queue again
var _floored := false  # the fleet was under its floor at the last think
## Every line this part has logged (the last 200), for tests.
var log: Array[String] = []
## The reading counter of --yard-why (tests and measuring only), or null.
var _why: RefCounted = load("res://scripts/ai/yard_why.gd").new() if Game.options.has("yard-why") else null


## Remember the world, our team and the lane helper. AdmiralAI makes this part once.
func _init(w: World, t: int, l: AdmiralLanes, p: AdmiralProfile = null) -> void:
	world = w
	team = t
	lanes = l
	prof = p if p != null else AdmiralProfile.for_team(t, Game.options)
	view = TeamView.of(w, t, prof)
	_born = w.tick_count
	Events.unit_killed.connect(_on_unit_killed)


## One think. `spare` is the credits the Admiral has to spare after its plan and its drones.
func run(ts: TeamState, spare: float) -> void:
	if not prof.on("buys"):
		return
	var prod := ts.production
	var listed := prod.items.map(func(it: Dictionary) -> String: return str(it["id"])) if _why != null else []
	_note_income(ts)
	_note_scouts()
	var income := _income_per_second()
	for r: Dictionary in prod.take_requeued():
		_note_bought(str(r["hull"]))
		_say("repeats %s x%d (%d): Fighter squadrons are on repeat while the fleet is below its target" % [str(Ships.HULLS[str(r["hull"])]["label"]), int(r["count"]), int(r["price"])], "yard.repeat")
	if prof.on("holds_head"):
		_head_rule(ts, prod, income)
	# A repeat taken out of a full list comes back once no capital ship is listed or saved for and there is room.
	if not _displaced.is_empty() and _saving_since < 0.0 and prod.ship_items() < RtsHulls.DEPTH_SHIPS and prod.capacity.alive() + prod.ships_in_list() + int(_displaced[0]["count"]) <= prod.capacity.limit() and not prod.items.any(func(it: Dictionary) -> bool: return it["kind"] == Production.SHIP and RtsHulls.is_capital(str(it["what"]))):
		if _send(OrderKinds.PRODUCE, {"hull": _displaced[0]["what"], "count": _displaced[0]["count"], "rally": "lane"}, "none", 0) == "":
			_say("queues again the %s it took out of the full list" % str(Ships.HULLS[str(_displaced.pop_front()["what"])]["label"]), "yard.room")
	var saving := false
	if prof.on("saves_capital"):
		saving = _capital_goal(ts, prod, income)
	var target := _target(prod)
	var total := prod.capacity.alive() + prod.ships_in_list()
	var floored := under_floor(ts)
	if floored != _floored:
		_floored = floored
		_say("finds its fleet %s its floor (%d of %d wanted, floor %d%%): %s" % ["under" if floored else "back at", total, target, roundi(prof.f("fleet_floor_pct")), "the Fighter repeat may run whatever ship the mix is due, with no money held back for it" if floored else "the Fighter repeat runs again only while a Fighter squadron is due and the money holds it"], "yard.fill")
	if not _scout_goal(ts, prod, total, saving) and not saving:
		_fill(ts, prod, income, spare, target, total)
	if prof.on("repeats"):
		var own: bool = world.teams[team].admiral != "human"  # a deputy keeps the plain rule
		var fleet := prod.capacity.alive() + prod.ships_in_list() if own else total  # own: with this think's purchase
		_repeat(prod, fleet < target and (not own or _saving_since < 0.0 or _ordered != "") and (not own or under_floor(ts) or _repeat_due(ts, prod, spare)))  # a computer Admiral: off while it saves
	if _why != null:
		_why.note(self, ts, spare, income, target, prod.items.any(func(it: Dictionary) -> bool: return it["kind"] == Production.SHIP and not listed.has(str(it["id"]))))


# --- income ------------------------------------------------------------------------------

## Write down what the treasury earned since the last think: its change plus what was spent.
func _note_income(ts: TeamState) -> void:
	if _last_treasury >= 0.0:
		var gained := (ts.treasury - _last_treasury) + (ts.spent - _last_spent)
		_earn.append([int(world.time), maxi(0, roundi(gained))])
	_last_treasury = ts.treasury
	_last_spent = ts.spent
	while not _earn.is_empty() and world.time - float((_earn[0] as Array)[0]) > prof.f("income_window_s"):
		_earn.pop_front()


## The earnings a second over the window (the match's age when it is younger than the window).
func _income_per_second() -> float:
	var sum := 0
	for e: Array in _earn:
		sum += int(e[1])
	return float(sum) / maxf(1.0, minf(prof.f("income_window_s"), world.time))


## Can an item of `price` be paid within HEAD_WAIT_S seconds, from the money `have` and the income?
func _fundable(price: float, have: float, income: float) -> bool:
	return price <= have + income * prof.f("head_wait_s")


# --- the fundable head -----------------------------------------------------------------------

## Let every item this Admiral put on hold itself go on again, and put the Fighter repeat back to what the person set
## (a deputy that hands the seat back to a person takes its habits with it). An item that is gone or no longer held (the
## person cancelled it, say) is passed over: an order for it would be refused. So is an item the person has since held
## or resumed: it is theirs.
func release_holds() -> void:
	var list := (world.teams[team] as TeamState).production
	for id: String in _held:
		var it := list.find(id)
		if bool(it.get("held", false)) and not it.has("person"):
			_send(OrderKinds.HOLD_ITEM, {"hold": 0}, "item", id)
	_held.clear()
	var wish := int(list.repeat_person.get(Ships.DEFAULT_HULL, 0))  # off until the person said otherwise
	if int(list.repeat.get(Ships.DEFAULT_HULL, 0)) != wish:
		_send(OrderKinds.SET_REPEAT, {"repeat": wish}, "id", Ships.DEFAULT_HULL)


## Put the head of the list on hold when it cannot be paid within HEAD_WAIT_S seconds and some
## other item waits behind it (so that one may start), and let a held item go on when the
## treasury can pay it now or nothing waits behind it any more. An item the person has held or
## resumed is left alone, and so is one with a first order while the team earns anything: this
## Admiral's own hold on such an item ends.
func _head_rule(ts: TeamState, prod: Production, income: float) -> void:
	var waiting := 0
	for it: Dictionary in prod.items:
		if not it["started"] and not it["held"]:
			waiting += 1
	for id: String in _held.keys():
		var it := prod.find(id)
		if it.is_empty() or not it["held"] or it.has("person"):
			_held.erase(id)
		elif float(it["price"]) <= ts.treasury or waiting == 0 or (it.has("first") and roundi(income) > 0):
			var reason := "it has a first order" if it.has("first") else "the treasury %d pays it now or nothing else waits" % int(ts.treasury)
			AdmiralLog.of(world).expect(team, "HOLD_ITEM", "yard.head", "goes on with %s (%d)" % [prod.label(it), int(it["price"])], "keeping it on hold", reason)
			if _send(OrderKinds.HOLD_ITEM, {"hold": 0}, "item", id) == "":
				_say("goes on with %s (%d): %s" % [prod.label(it), int(it["price"]), reason])
				_held.erase(id)
	for it: Dictionary in prod.items:
		if it["running"] or it["held"] or it["started"] or it["why"] != "ore" or str(it["id"]) == _ordered:
			continue
		if waiting > 1 and not (it.has("person") or (it.has("first") and roundi(income) > 0)) and not _fundable(float(it["price"]), ts.treasury, income):
			AdmiralLog.of(world).expect(team, "HOLD_ITEM", "yard.head", "holds %s (%d)" % [prod.label(it), int(it["price"])], "letting the next item start", "the treasury %d and the income %d a second do not pay it within %d seconds" % [int(ts.treasury), roundi(income), int(prof.f("head_wait_s"))])
			if _send(OrderKinds.HOLD_ITEM, {"hold": 1}, "item", str(it["id"])) == "":
				_held[str(it["id"])] = true
				_say("holds %s (%d): the treasury %d and the income %d a second do not pay it within %d seconds, so the next item may start" % [prod.label(it), int(it["price"]), int(ts.treasury), roundi(income), int(prof.f("head_wait_s"))])
		break


# --- a capital ship ---------------------------------------------------------------------------

## The capital hull the Admiral wants now ("" for none): a Battlecruiser, once unlocked, for one capital in
## "bc_every" and whenever it knows more enemy Destroyers than it has (both sides counted with their pilots'
## own): that counter wins over the turn. After a lapsed Battlecruiser goal the next goal, the counter's too, is
## a Destroyer. A goal already being saved for keeps its hull (_capital_goal). Else the Destroyer.
func _capital_hull(ts: TeamState) -> String:
	if not ts.facilities.has("capital"):
		return ""
	var first: String = RtsHulls.CAPITAL_PAIR[0]
	var second: String = RtsHulls.CAPITAL_PAIR[1]
	if prof.on("battlecruisers") and not _bc_lapsed and ts.ship_unlocked(second):
		var every := prof.i("bc_every")
		if _capitals_bought % every == every - 1 or view.enemy_hull_count(first) > view.own_hull_count(first, true):
			return second
	for hull: String in RtsHulls.CAPITAL_PAIR:
		if ts.ship_unlocked(hull):
			return hull
	return ""


## The saving goal for a capital ship. Returns true while the Admiral is saving (so it queues no
## other ship). Queues the ship when it is fundable within HEAD_WAIT_S seconds.
func _capital_goal(ts: TeamState, prod: Production, income: float) -> bool:
	# A queued capital ship counts when it is paid; the deadline stays until then.
	if _ordered != "":
		var queued := prod.find(_ordered)
		if not queued.is_empty() and not queued["started"]:
			if world.time - _saving_since <= prof.f("saving_lapse_s"):
				return true
			if queued.has("person") or queued.has("first"):  # held, resumed or given a first order: the person's now
				_saving_since = -1.0
			else:
				_send(OrderKinds.CANCEL, {}, "item", _ordered)  # not paid by the deadline: given up below
		else:
			_capitals_bought += 0 if queued.is_empty() else 1
			_bc_lapsed = _bc_lapsed and queued.is_empty()
			_saving_since = -1.0
		_ordered = ""
	var hull := _capital_hull(ts)
	if _saving_since >= 0.0 and _goal_hull != "" and hull != "":
		hull = _goal_hull
	if hull == "" or world.time < _no_saving_until:
		_saving_since = -1.0
		return false
	# One at a time, and not past the share of the fleet limit.
	var capitals := view.own_capitals()
	var listed := 0
	for it: Dictionary in prod.items:
		if it["kind"] == Production.SHIP and RtsHulls.is_capital(str(it["what"])):
			capitals += 1
			listed += 1
	var most := maxi(1, floori(float(prod.capacity.limit()) * prof.f("capital_max_pct") / 100.0))
	if capitals >= most or listed > 0:
		_saving_since = -1.0
		return false
	if not prod.capacity.room_for(1 + prod.ships_in_list() - _building_ships(prod)) or (prod.ship_items() >= RtsHulls.DEPTH_SHIPS and _spare_repeat(prod).is_empty()):
		_saving_since = -1.0
		return false
	var price := float(RtsHulls.price_of(hull, 1))
	if _saving_since < 0.0:
		_saving_since = world.time
		_goal_hull = hull
		_say("saves for %s (%d): the treasury %d" % [PilotLog._with_article(str(Ships.HULLS[hull]["label"])), int(price), int(ts.treasury)], "yard.save")
		AdmiralLog.feed(world, team, "The %s Admiral is saving for %s." % [Rules.TEAM_DISPLAY[team], PilotLog._with_article(str(Ships.HULLS[hull]["label"]))])
		if prof.on("battlecruisers") and hull == RtsHulls.CAPITAL_PAIR[1]:
			_say("picks a Battlecruiser over a Destroyer: %d enemy Destroyers known against %d of its own, %d capital ships bought so far" % [view.enemy_hull_count(RtsHulls.CAPITAL_PAIR[0]), view.own_hull_count(RtsHulls.CAPITAL_PAIR[0], true), _capitals_bought], "yard.battlecruiser")
	if _fundable(price + _claims(prod), ts.treasury, income) and world.time - _saving_since <= prof.f("saving_lapse_s"):
		if not _make_room(prod):
			return true
		AdmiralLog.of(world).expect(team, "PRODUCE", "yard.capital", "buys %s (%d)" % [PilotLog._with_article(str(Ships.HULLS[hull]["label"])), int(price)], "more fleet filling", "the treasury %d and the income %d a second pay it within %d seconds" % [int(ts.treasury), roundi(income), int(prof.f("head_wait_s"))])
		if _send(OrderKinds.PRODUCE, {"hull": hull, "count": 1, "rally": "lane"}, "none", 0) == "":
			_say("buys %s (%d): the treasury %d and the income %d a second pay it within %d seconds" % [PilotLog._with_article(str(Ships.HULLS[hull]["label"])), int(price), int(ts.treasury), roundi(income), int(prof.f("head_wait_s"))])
			_ordered = str(prod.items.back()["id"])
			return true
	if world.time - _saving_since > prof.f("saving_lapse_s"):
		_say("gives up saving for %s after %d seconds: the money goes to the fleet" % [PilotLog._with_article(str(Ships.HULLS[hull]["label"])), int(prof.f("saving_lapse_s"))], "yard.save")
		_bc_lapsed = hull == RtsHulls.CAPITAL_PAIR[1]
		_saving_since = -1.0
		_no_saving_until = world.time + prof.f("saving_lapse_s")
		return false
	return true


## Our own ship item that may give its place up, with the least progress (a tie: the last), or {}: one on repeat, or a
## Fighter squadron. Only the computer's own chair takes one (never a deputy), only of items queued since it took the
## chair (never a human's).
func _spare_repeat(prod: Production) -> Dictionary:
	var best := {}
	for it: Dictionary in prod.items:
		var repeating := int(prod.repeat.get(str(it["what"]), 0)) == 1 or str(it["what"]) == Ships.DEFAULT_HULL
		if it["kind"] == Production.SHIP and not bool(it.get("refit", false)) and repeating and world.teams[team].admiral != "human" and int(it["seat"]) == Rules.ADMIRAL_SEAT and int(it["queued"]) >= _born:
			if best.is_empty() or float(it["done"]) / maxf(1.0, float(it["ticks"])) <= float(best["done"]) / maxf(1.0, float(best["ticks"])):
				best = it
	return best


## A place in the list for a capital ship or a Scout squadron: with a full list the item of _spare_repeat gives its
## place up (the CANCEL order; a started build gives back what it paid). It is queued again when there is room.
## False when the list is full and nothing in it may give way, or the order is refused.
func _make_room(prod: Production) -> bool:
	if prod.ship_items() < RtsHulls.DEPTH_SHIPS:
		return true
	var old := _spare_repeat(prod)
	if old.is_empty():
		return false
	var text := "takes %s out of the full list: it is queued again when there is room" % prod.label(old)
	AdmiralLog.of(world).expect(team, "CANCEL", "yard.room", text, "", "the list holds %d ship items and another ship is due" % RtsHulls.DEPTH_SHIPS)
	if _send(OrderKinds.CANCEL, {}, "item", str(old["id"])) != "":
		return false
	_say(text)
	_displaced.append(old)
	return true


## How many ships are being built (not waiting) in the list.
func _building_ships(prod: Production) -> int:
	var n := 0
	for it: Dictionary in prod.items:
		if it["kind"] == Production.SHIP and it["running"]:
			n += int(it["count"])
	return n


## The credits the items that wait for ore will take: the prices of the ones that have not started
## and are not on hold.
func _claims(prod: Production) -> float:
	var sum := 0.0
	for it: Dictionary in prod.items:
		if not it["started"] and not it["held"]:
			sum += float(it["price"])
	return sum


# --- the fill schedule ------------------------------------------------------------------------

## Queue the next item of the mix when the fleet is below its target (see the top of the file).
func _fill(ts: TeamState, prod: Production, income: float, spare: float, target: int, total: int) -> void:
	if total >= target or prod.ship_items() >= RtsHulls.DEPTH_SHIPS:
		return
	var pick := _next_hull(ts)
	var hull: String = pick[0]
	var count: int = pick[1]
	if hull == "" or total + count > prod.capacity.limit():
		return
	var price := float(RtsHulls.price_of(hull, count))
	var money := minf(spare, ts.treasury)
	if _claims(prod) + price > money + income * prof.f("head_wait_s") - prof.f("reserve"):
		return
	AdmiralLog.of(world).expect(team, "PRODUCE", "yard.fill", "buys %s x%d (%d)" % [str(Ships.HULLS[hull]["label"]), count, int(price)],
		"a Fighter squadron" if hull != Ships.DEFAULT_HULL else "a larger ship (none is due or unlocked)",
		"the fleet is %d of %d wanted by %s, the treasury %d, %d to spare, the income %d a second" % [total, target, Util.clock(world.time), int(ts.treasury), int(spare), roundi(income)])
	if _send(OrderKinds.PRODUCE, {"hull": hull, "count": count, "rally": "lane"}, "none", 0) != "":
		return
	_note_bought(hull)
	_say("buys %s x%d (%d): the fleet is %d of %d wanted by %s, the treasury %d, %d to spare, the income %d a second" % [str(Ships.HULLS[hull]["label"]), count, int(price), total, target, Util.clock(world.time), int(ts.treasury), int(spare), roundi(income)])


## Note when our last Scout squadron is gone (its records hold no ship any more): no new one for "scout_again_secs".
func _note_scouts() -> void:
	if not prof.on("scouts"):
		return
	var alive := view.own_hull_count(Ships.FREE_HULL)
	if _scouts_alive > 0 and alive == 0 and world.time - _scout_lost_at > 1.0:  # gone with no death seen
		_scout_lost_at = world.time
	_scouts_alive = alive


## One of our Scouts died (between two thinks too): the pause before the next squadron starts at the last death.
func _on_unit_killed(unit: Node, _info: RefCounted) -> void:
	var s := unit as Ship
	if s != null and s.team == team and s.hull_id == Ships.FREE_HULL and s.profile != null and s.profile.is_crew:
		_scout_lost_at = world.time


## One Scout squadron when the team sees too little of the lanes and has no Scout alive or listed, never before the
## first combat squadron, nor within "scout_again_secs" of a loss. It is bought when the treasury holds what already
## waits, its price and the reserve once. While a capital ship is saved for (`saving`) it waits, unless the sight share
## is under half of "scout_sight_pct". True when it queued one (the fill waits for the next think).
func _scout_goal(ts: TeamState, prod: Production, total: int, saving: bool) -> bool:
	if not prof.on("scouts") or _squadrons_bought < 1 or world.time - _scout_lost_at < prof.f("scout_again_secs"):
		return false
	var hull: String = Ships.FREE_HULL
	var count := RtsHulls.SQUADRON_SIZE
	if total + count > prod.capacity.limit() or view.own_hull_count(hull) > 0:
		return false
	for it: Dictionary in prod.items:
		if it["kind"] == Production.SHIP and str(it["what"]) == hull:
			return false
	var sight := view.lane_sight_pct(prof.i("scout_lane_samples"))
	var bar := prof.f("scout_sight_pct") * (0.5 if saving else 1.0)
	if sight >= bar:
		return false
	var price := float(RtsHulls.price_of(hull, count))
	if _claims(prod) + price + prof.f("reserve") > ts.treasury or not _make_room(prod):
		return false
	var why := "its team sees %d%% of the lanes (under %d%%) and has no Scout" % [roundi(sight), int(bar)]
	AdmiralLog.of(world).expect(team, "PRODUCE", "yard.scout", "buys %s x%d (%d)" % [str(Ships.HULLS[hull]["label"]), count, int(price)], "more fleet filling", why)
	if _send(OrderKinds.PRODUCE, {"hull": hull, "count": count, "rally": "lane"}, "none", 0) != "":
		return false
	_say("buys %s x%d (%d): %s" % [str(Ships.HULLS[hull]["label"]), count, int(price), why])
	return true


## The next hull of the mix and how many ships it has: ["", 0] when nothing can be bought.
func _next_hull(ts: TeamState) -> Array:
	if ts.facilities.has("frigate") and _since_frigate >= prof.i("per_frigate"):
		var frigate: String = RtsHulls.FRIGATE_PAIR[0] if (_flip_frigate % 2 == 0 and ts.ship_unlocked(RtsHulls.FRIGATE_PAIR[0])) else RtsHulls.FRIGATE_PAIR[1]
		if ts.ship_unlocked(frigate):
			return [frigate, 1]
	if ts.facilities.has("corvette") and _since_corvette >= prof.i("per_corvette"):
		var corvette: String = RtsHulls.CORVETTE_PAIR[0] if (_flip_corvette % 2 == 1 and ts.ship_unlocked(RtsHulls.CORVETTE_PAIR[0])) else RtsHulls.CORVETTE_PAIR[1]
		if ts.ship_unlocked(corvette):
			return [corvette, 1]
	if _since_special >= prof.i("special_one_in") - 1:
		var special: String = RtsHulls.SPECIAL_PAIR[0] if _flip_special % 2 == 0 else RtsHulls.SPECIAL_PAIR[1]
		if not ts.ship_unlocked(special):
			special = RtsHulls.SPECIAL_PAIR[1] if special == RtsHulls.SPECIAL_PAIR[0] else RtsHulls.SPECIAL_PAIR[0]
		if ts.ship_unlocked(special):
			return [special, 3]
	return [Ships.DEFAULT_HULL, 3]


## Remember that a ship of `hull` was bought, for the mix.
func _note_bought(hull: String) -> void:
	match RtsHulls.class_of(hull):
		"squadron":
			_squadrons_bought += 1
			_since_corvette += 1
			_since_frigate += 1
			if hull == Ships.DEFAULT_HULL:
				_since_special += 1
			else:
				_since_special = 0
				_flip_special += 1
		"corvette":
			_since_corvette = 0
			_flip_corvette += 1
		"frigate":
			_since_frigate = 0
			_flip_frigate += 1


# --- repeat ------------------------------------------------------------------------------------

## Is a Fighter squadron from the repeat the computer Admiral's own next buy? Yes while the mix is due a Fighter
## squadron and the money to spare (never the research's money, never more than the treasury), less what already waits
## for ore, holds the reserve and one squadron. The yard pays a repeat as a squadron finishes, not at a think, so two
## squadrons that finish between two thinks may both be queued again, and the money may go under the reserve by one price.
func _repeat_due(ts: TeamState, prod: Production, spare: float) -> bool:
	if _next_hull(ts)[0] != Ships.DEFAULT_HULL:
		return false
	var price := float(RtsHulls.price_of(Ships.DEFAULT_HULL, RtsHulls.SQUADRON_SIZE))
	return minf(spare, ts.treasury) - _claims(prod) >= prof.f("reserve") + price


# --- the floor ---------------------------------------------------------------------------------

## The ships the fill schedule wants by now.
func _target(prod: Production) -> int:
	return RtsHulls.fill_target(world.time, prod.capacity.limit(), [prof.f("fill_t1_s"), prof.f("fill_t2_s"), prof.f("fill_t3_s")], [prof.f("fill_p1_pct"), prof.f("fill_p2_pct"), prof.f("fill_p3_pct")])


## Is the fleet (living, building and waiting) under fleet_floor_pct of its target? Never with the number at 0, and
## never for a human Admiral (a deputy's buying stays as it is).
func under_floor(ts: TeamState) -> bool:
	var share := prof.f("fleet_floor_pct")
	if share <= 0.0 or not prof.on("buys") or world.teams[team].admiral == "human":
		return false
	var prod := ts.production
	return float(prod.capacity.alive() + prod.ships_in_list()) < float(_target(prod)) * share / 100.0


## Keep Fighter squadrons on repeat while `below`, off otherwise.
func _repeat(prod: Production, below: bool) -> void:
	# The cap-full reaction (RT5 build 4a, react_cap_full): while an item waits for room the repeat is not turned back on.
	if below and prof.on("react_cap_full") and AdmiralReactions.waits_for_room(prod):
		below = false
	# A repeat the person turned off beside the deputy stays off; only a human Admiral's list is ever marked.
	if below and world.teams[team].admiral == "human" and prod.repeat_barred.has(Ships.DEFAULT_HULL):
		below = false
	# A repeat the person turned on is theirs too: the deputy keeps it on, at the fleet's target as well. Not under the
	# old rules, so an old recording plays as before.
	var theirs: bool = world.teams[team].admiral == "human" and Game.variant("order_hold") != "off" and int(prod.repeat_person.get(Ships.DEFAULT_HULL, 0)) == 1
	if theirs:
		below = true
	if (int(prod.repeat.get(Ships.DEFAULT_HULL, 0)) == 1) == below:
		return
	var why := "the person turned it on" if theirs else "the fleet is %s its target" % ("below" if below else "at")
	AdmiralLog.of(world).expect(team, "SET_REPEAT", "yard.repeat", "turns the Fighter repeat %s" % ("on" if below else "off"), "", why)
	_send(OrderKinds.SET_REPEAT, {"repeat": 1 if below else 0}, "id", Ships.DEFAULT_HULL)


# --- sending and logging -------------------------------------------------------------------------

## Send an order of the Admiral's seat through the queue's same-tick door. Returns "" or the
## refusal text.
func _send(kind: String, settings: Dictionary, target_kind: String, target) -> String:
	return world.orders.apply_now(Order.make(kind, team, Deputy.computer_seat(world, team), false, settings, [], target_kind, target))


## Write one plain line about a decision: into the log and onto the match's output.
func _say(text: String, rule: String = "") -> void:
	var line := "YARD t=%d team=%d %s" % [int(world.time), team, text]
	log.append(line)
	if log.size() > 200:
		log.pop_front()
	print(line)
	if rule != "":
		AdmiralLog.of(world).note(team, rule, text)
