class_name RemoteOrders
extends RefCounted
## WHAT THIS IS: the holder of orders that come from outside the match, in the form of ReplayPlayer: orders
## are filed by the tick they are carried out on and handed back once, when that tick comes. The lockstep
## pair files every order of the match here, both its own team's and the other copy's, so both copies take
## every order from the one path and in the one order.
##
## HOW IT WORKS: add() files an order record under its apply tick; the filer sets o["seq"], the line's index
## among the lines of its bundle (it is never on the wire). due(tick) returns that tick's orders once, sorted
## by (team, seq), each with o["id"] NOT yet set. THE ID RULE (the hazard of this design): the queue breaks
## ties of (apply_tick, seat) by id, both teams use the Admiral seat, and each copy's own id counter also moves
## with computer orders, so ids must never travel on the wire; OrderQueue gives o["id"] = take_id() at the moment
## it takes the orders from due(), in the (team, seq) order, which is the same moment and the same order in both
## copies whatever order the packets arrived in.
##
## WHO USES IT: OrderQueue (OrderQueue.remote, run_due); NetLockstep files into it; tests/net_lockstep_check.gd checks it.

## The orders to carry out, by apply tick: tick -> Array of records.
var _by_tick := {}


## File order record `o` under its apply tick (o["seq"] is its place among its bundle's lines; 0 when not set).
func add(o: Dictionary) -> void:
	var tick := int(o["apply_tick"])
	if not _by_tick.has(tick):
		_by_tick[tick] = []
	(_by_tick[tick] as Array).append(o)


## The orders to carry out on `tick`, sorted by (team, seq); each is returned once, its id not yet set.
func due(tick: int) -> Array:
	if not _by_tick.has(tick):
		return []
	var list: Array = _by_tick[tick]
	_by_tick.erase(tick)
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["team"]) != int(b["team"]):
			return int(a["team"]) < int(b["team"])
		return int(a.get("seq", 0)) < int(b.get("seq", 0)))
	return list


## How many filed orders have not been handed back yet.
func left_over() -> int:
	var n := 0
	for tick in _by_tick:
		n += (_by_tick[tick] as Array).size()
	return n
