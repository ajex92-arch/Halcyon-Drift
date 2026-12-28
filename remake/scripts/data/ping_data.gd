class_name PingData
extends RefCounted
## WHAT THIS IS: every number and every word of the team pings and of the orders to a named
## pilot, in one place: how long a ping lives, the limits that keep a player from flooding the
## screen, the eight slices of the team wheel and the words a computer pilot gives when it
## says no. Nothing else in the game holds these values.
##
## HOW IT WORKS: only constants and small static functions. Times are in ticks (a tick is one
## step of the game clock, 60 to the second), so a ping never depends on the frame rate. The
## two reach numbers are not copied here: reach() reads the same two constants the computer
## pilots use to answer the base alarm (PilotGoals), so the order reach and the alarm reach can
## never drift apart. The two refusal texts are a fixed START (which OrderKinds lists in its
## REASONS table) plus the pilot's number, so one table entry covers every number.
##
## WHO USES IT: Ping, PingBook, Flood and PingOrders (the rules), PilotPings (the computer pilots'
## answers), TeamWheel (the labels), OrderKinds (the setting words and the refusal starts), and
## tests/ping_check.gd.

# --- how long and how often -----------------------------------------------------------
## How long a ping lives, in ticks (20 seconds at 60 ticks to the second).
const LIFE_TICKS := 1200
## At most one ping per seat in this many ticks (3 seconds). The "danger" ping is never limited.
const GAP_TICKS := 180
## At most this many live pings per seat at one time. The "danger" ping is never limited.
const MAX_LIVE := 4
## A repeat of the same kind from the same seat to the same pilot within this many ticks (1 second)
## is merged into the live ping instead of being a new one.
const MERGE_TICKS := 60

# --- the kinds ------------------------------------------------------------------------
## The kind of a ping that names none: the tap's "Look here" ping.
const KIND_DEFAULT := "look"
## The one kind no limit ever touches.
const KIND_DANGER := "danger"
## Every kind a PING order may carry in its `what` setting.
const KINDS := ["look", "attack", "defend", "retreat", "danger"]
## The two words an ANSWER order carries in its `answer` setting.
const ANSWER_ACCEPT := "accept"
## The refusing answer (a pilot may say no with no reward and no lockout).
const ANSWER_REFUSE := "refuse"
## The states a ping can be in: sent (waiting for the pilot), accepted, refused.
const STATE_SENT := "sent"
## The pilot took the order.
const STATE_ACCEPTED := "accepted"
## The pilot said no (the reason text is kept in the ping).
const STATE_REFUSED := "refused"

# --- the words ------------------------------------------------------------------------
## Shown when a ping is held back by the flood limits.
const TEXT_HELD := "Wait a moment before pinging again"
## The start of a computer pilot's "I am retreating" refusal; the pilot's number follows.
const RETREAT_START := "Retreating: pilot"
## The start of a computer pilot's "too far" refusal; the pilot's number follows.
const FAR_START := "Too far: pilot"

# --- the team wheel's eight slices ----------------------------------------------------
## The eight slices, clockwise from the top, as [label, what the slice sends, dim].
## What it sends: a PING kind ("attack", "defend", "retreat", "danger"), "accept" or "refuse" (an
## ANSWER) or "" (nothing: the two Need slices come with a later stage and are dim).
const SLICES := [
	["Attack here", "attack", false],
	["Defend here", "defend", false],
	["On my way", "accept", false],
	["Can't (refuse)", "refuse", false],
	["Retreat or regroup", "retreat", false],
	["Need repair", "", true],
	["Need support", "", true],
	["Danger", "danger", false],
]
## The index of the Attack slice (it and the Defend slice are reworded over a named pilot).
const SLICE_ATTACK := 0
## The index of the Defend slice.
const SLICE_DEFEND := 1


## The pilot number the screens show for profile `p`: its seat number plus one.
static func pilot_number(p: PilotProfile) -> int:
	return p.slot + 1


## The refusal text "Retreating: pilot N" for pilot number `n`.
static func retreat_text(n: int) -> String:
	return RETREAT_START + " " + str(n)


## The refusal text "Too far: pilot N" for pilot number `n`.
static func far_text(n: int) -> String:
	return FAR_START + " " + str(n)


## How far (world units) from the ping's point a pilot still takes an order: the base-alarm
## reach, read from PilotGoals (strike craft or big ships).
static func reach(small: bool) -> float:
	return PilotGoals.DEFEND_REACH_SMALL if small else PilotGoals.DEFEND_REACH_BIG


## The label of slice `i`. Over a named pilot of the Admiral's team (`pilot_n` above 0, the
## pilot's number) the Attack and Defend slices read "Order pilot N: attack here" and
## "Order pilot N: defend here"; every other slice keeps its words.
static func slice_label(i: int, pilot_n: int = 0) -> String:
	if pilot_n > 0 and i == SLICE_ATTACK:
		return "Order pilot %d: attack here" % pilot_n
	if pilot_n > 0 and i == SLICE_DEFEND:
		return "Order pilot %d: defend here" % pilot_n
	return str((SLICES[i] as Array)[0])


## Is slice `i` one of the dim ones (it comes with a later stage and sends nothing)?
static func slice_dim(i: int) -> bool:
	return bool((SLICES[i] as Array)[2])


## What slice `i` sends: a PING kind, "accept", "refuse" or "" (nothing).
static func slice_sends(i: int) -> String:
	return str((SLICES[i] as Array)[1])
