class_name Ping
extends RefCounted
## WHAT THIS IS: one ping, a mark a player puts on the map for their team: what it is about, who
## sent it, where it is, when it was born and how long it lives. An order to a named pilot is a
## ping with `to` set: it has a state ("sent" until the pilot answers, then "accepted" or
## "refused") and, for a refusal, the reason text.
##
## HOW IT WORKS: a plain object with fields and two small questions. Its life is counted in game
## ticks (born plus life), never in seconds, so a recorded match replays it the same.
##
## WHO USES IT: PingBook (keeps the live ones), PingOrders (makes and merges them), PilotPings
## (answers an order), PingDraw (draws the order line), tests/ping_check.gd.

## The ping's number (the order record's id).
var id := 0
## What it is about: a word of PingData.KINDS.
var what := PingData.KIND_DEFAULT
## The team it was sent for (0 or 1).
var team := 0
## The seat that sent it (a pilot 0 to 4, the Admiral 5).
var seat := 0
## Where it points, in world units.
var point := Vector2.ZERO
## The tick it was born (or last renewed by a merge).
var born := 0
## How many ticks it lives from `born`.
var life := PingData.LIFE_TICKS
## The seat of the pilot it orders, or -1 for a plain ping.
var to := -1
## "sent", "accepted" or "refused" (PingData.STATE_*).
var state := PingData.STATE_SENT
## The reason text of a refusal, "" otherwise.
var reason := ""


## Is the ping still alive on tick `tick`? It lives through born + life and is gone one tick later.
func alive_at(tick: int) -> bool:
	return tick - born <= life


## Is this an order to a named pilot (not a plain ping)?
func is_order() -> bool:
	return to >= 0
