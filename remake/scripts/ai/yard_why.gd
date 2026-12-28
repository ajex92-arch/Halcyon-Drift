extends RefCounted
## WHAT THIS IS: a reading counter for the computer Admiral's yard, for measuring only (the option --yard-why): why a
## think queued no ship while the fleet was under its target, what money there was, the fleet by hull at four times of
## the match and when each piece of research or module was done.
##
## HOW IT WORKS: AdmiralProduction makes one when the option is given and calls note() at the end of each think. It
## writes lines and changes nothing: "YW" one a think (the reason, fleet, target, treasury, money to spare, income, the
## due hull and its price, what already waits for money, the list, the repeat switch), "YF" the fleet by hull at 10, 15,
## 20 and 21:50, "YR" a module or research newly done.
##
## WHO USES IT: AdmiralProduction, and whoever counts the lines of a match log.

## The times (match seconds) of the fleet lines still to come.
var _fleet_at: Array[float] = [600.0, 900.0, 1200.0, 1310.0]
## The finished modules and research already written.
var _seen := {}


## One think of `a`: `queued` is true when this think put a ship item into the list.
func note(a: AdmiralProduction, ts: TeamState, spare: float, income: float, target: int, queued: bool) -> void:
	var prod := ts.production
	var t := int(a.world.time)
	var pick: Array = a._next_hull(ts)
	var hull: String = pick[0]
	var count: int = pick[1]
	var price := float(RtsHulls.price_of(hull, count)) if hull != "" else 0.0
	var claims := a._claims(prod)
	var have := minf(spare, ts.treasury) + income * a.prof.f("head_wait_s")
	var fleet := prod.capacity.alive() + prod.ships_in_list()
	var running := prod._ships_on_line("yard")
	var why := "other"
	if fleet >= target:
		why = "at_target"
	elif queued:
		why = "queued"
	elif a._saving_since >= 0.0:
		why = "saving"
	elif prod.ship_items() >= RtsHulls.DEPTH_SHIPS:
		why = "list_full_yard_busy" if running >= RtsHulls.LINE_YARD else "list_full_yard_free"
	elif hull == "" or fleet + count > prod.capacity.limit():
		why = "room"
	elif price > have:
		why = "due_too_dear"
	elif price + claims > have:
		why = "waiting_items_take_it"
	elif price + claims > have - a.prof.f("reserve"):
		why = "reserve"
	print("YW %d %d %s fleet=%d target=%d tr=%d spare=%d inc=%d hull=%s price=%d claims=%d items=%d run=%d rep=%d" % [t, a.team, why, fleet, target, int(ts.treasury), int(spare), roundi(income), hull, int(price), int(claims), prod.ship_items(), running, int(prod.repeat.get(Ships.DEFAULT_HULL, 0))])
	for id: String in ts.facilities.keys() + ts.done.keys():
		if not _seen.has(id):
			_seen[id] = true
			print("YR %d %d %s" % [t, a.team, id])
	if not _fleet_at.is_empty() and a.world.time >= _fleet_at[0]:
		var by := {}
		for sq_id: int in a.world.squads:
			var sq: Squad = a.world.squads[sq_id] as Squad
			if sq != null and sq.team == a.team and sq.kind != "wing":
				by[sq.hull_id] = int(by.get(sq.hull_id, 0)) + sq.member_uids.size() + sq.aboard
		for s: Ship in a.world.ships:
			if s.team == a.team and s.alive and s.profile != null and not s.profile.is_crew:
				by["pilot"] = int(by.get("pilot", 0)) + 1
		print("YF %d %d %s" % [int(_fleet_at[0]), a.team, JSON.stringify(by)])
		_fleet_at.remove_at(0)
