class_name Flood
extends RefCounted
## WHAT THIS IS: the limits that keep one player from flooding the screen with pings: a repeat is
## merged, one ping per seat every three seconds, four live pings per seat. "Danger" is never
## limited and never merged. All the numbers are PingData's.
##
## HOW IT WORKS: static functions that only read a team's PingBook; they keep no count of their own
## (a count kept here could drift from the book). They are tried in this order: first a repeat of the
## same kind from the same seat to the same pilot inside the merge window is MERGED into the live ping,
## so a repeat is never refused by the rate limit; else at most one ping per seat inside the gap; else
## at most PingData.MAX_LIVE live pings per seat.
##
## WHO USES IT: PingOrders (the checker asks refusal(); the handler asks merge_into()), tests/ping_check.gd.

## The live ping a new ping would be merged into, or null (a "danger" ping is never merged).
static func merge_into(book: PingBook, seat: int, what: String, to: int, tick: int) -> Ping:
	if what == PingData.KIND_DANGER:
		return null
	return book.merge_target(seat, what, to, tick, PingData.MERGE_TICKS)


## "" when a ping of kind `what` from seat `seat` to pilot `to` may be sent on tick `tick`, else the
## held-back text. A merge passes; "danger" always passes.
static func refusal(book: PingBook, seat: int, what: String, to: int, tick: int) -> String:
	if what == PingData.KIND_DANGER:
		return ""
	if merge_into(book, seat, what, to, tick) != null:
		return ""
	if book.recent_count(seat, tick, PingData.GAP_TICKS) >= 1:
		return PingData.TEXT_HELD
	if book.live_count(seat, tick) >= PingData.MAX_LIVE:
		return PingData.TEXT_HELD
	return ""
