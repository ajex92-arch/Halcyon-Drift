class_name PingBook
extends RefCounted
## WHAT THIS IS: the list of one team's pings. The team wheel, the computer pilots and the
## order line all read it; only the ping handler writes new pings into it.
##
## HOW IT WORKS: `pings` holds the records, oldest first. live(tick) gives the ones still alive
## on that tick (a ping's life is counted in ticks: Ping.alive_at). The counting questions the
## flood limits ask (how many live, how many recent) are read from the list every time and kept
## nowhere else. add() and renew() are called only by the PING handler (PingOrders.handle);
## set_state() only by the ANSWER handler and by the computer pilots' hook (PilotPings).
## Expired pings are dropped when a new one is added, so the list stays short.
##
## WHO USES IT: World (one book per team: World.pings), PingOrders, Flood, PilotPings, PingDraw,
## TeamWheel, tests/ping_check.gd.

## Every ping of the team that has not been dropped yet, oldest first.
var pings: Array[Ping] = []


## Has the book no ping at all (alive or not)? The computer pilots' hook asks this first, so a
## match where nobody pings does no work and uses no random number.
func is_empty() -> bool:
	return pings.is_empty()


## The pings still alive on tick `tick`, oldest first.
func live(tick: int) -> Array[Ping]:
	var out: Array[Ping] = []
	for p: Ping in pings:
		if p.alive_at(tick):
			out.append(p)
	return out


## Put ping `p` into the book (the handler's door) and drop the pings that are gone by its tick.
func add(p: Ping) -> void:
	var i := pings.size() - 1
	while i >= 0:
		if not pings[i].alive_at(p.born):
			pings.remove_at(i)
		i -= 1
	pings.append(p)


## Renew ping `p` for a merged repeat: born on `tick`, pointing at `point`, waiting for an answer
## again (the handler's door).
func renew(p: Ping, tick: int, point: Vector2) -> void:
	p.born = tick
	p.point = point
	p.state = PingData.STATE_SENT
	p.reason = ""


## How many pings seat `seat` has alive on tick `tick`, not counting "danger" (which no limit touches).
func live_count(seat: int, tick: int) -> int:
	var n := 0
	for p: Ping in pings:
		if p.seat == seat and p.what != PingData.KIND_DANGER and p.alive_at(tick):
			n += 1
	return n


## How many pings seat `seat` sent less than `window` ticks before tick `tick` (not "danger").
func recent_count(seat: int, tick: int, window: int) -> int:
	var n := 0
	for p: Ping in pings:
		if p.seat == seat and p.what != PingData.KIND_DANGER and tick - p.born < window:
			n += 1
	return n


## The newest live ping of seat `seat` with the same kind and the same `to` that was born at most
## `window` ticks before tick `tick`, or null. This is the ping a repeat is merged into.
func merge_target(seat: int, what: String, to: int, tick: int, window: int) -> Ping:
	for i in range(pings.size() - 1, -1, -1):
		var p: Ping = pings[i]
		if p.seat == seat and p.what == what and p.to == to and p.alive_at(tick) and tick - p.born <= window:
			return p
	return null


## The newest live order (a ping with `to`) for the pilot of seat `seat` that is still "sent" or
## "accepted" on tick `tick`, or null.
func newest_order_to(seat: int, tick: int) -> Ping:
	for i in range(pings.size() - 1, -1, -1):
		var p: Ping = pings[i]
		if p.to == seat and p.alive_at(tick) and p.state != PingData.STATE_REFUSED:
			return p
	return null


## The newest live order for the pilot of seat `seat` that waits for an answer ("sent"), or null.
func newest_sent_to(seat: int, tick: int) -> Ping:
	for i in range(pings.size() - 1, -1, -1):
		var p: Ping = pings[i]
		if p.to == seat and p.state == PingData.STATE_SENT and p.alive_at(tick):
			return p
	return null


## Set the state of ping number `id` ("sent", "accepted" or "refused") and its reason text. Only
## the ANSWER handler and the computer pilots' hook call it. Returns false when no such ping is here.
func set_state(id: int, state: String, reason: String = "") -> bool:
	for p: Ping in pings:
		if p.id == id:
			p.state = state
			p.reason = reason
			return true
	return false
