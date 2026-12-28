class_name OrderKinds
extends RefCounted
## WHAT THIS IS: the one list of order words. Every order in the game, from the
## Admiral's board to a pilot's wing command, is a small record (see Order) with
## a `kind`; this file names each kind and says what it may carry: which kinds of
## target it takes, which settings, who may send it, which word the toast shows
## for it, and which short code a refusal gets.
##
## HOW IT WORKS: only constants and static functions. TARGETS says which target
## kinds a kind accepts. SETTINGS says which keys its `settings` may hold: each key
## has a type ("str", "int" or "enum"), the allowed values, and whether it must be
## there. A key that is absent means "not given": no -1 and no null are ever
## stored. ACTION is the word the order carries to Events.admiral_result (the
## HUD's toast, the fun probe's decision counter), "none" for orders that make no
## toast. may_send() is the "who may send" rule. REASONS is one table of the
## start of every refusal text and the short code it belongs to, so no place that
## refuses an order has to change its words: reason_code() reads the text and
## gives the code (money, room, unlock, place, time, gone, late, online, seat,
## value, unbuilt, unknown, duplicate). The new refusal texts live here too. MODES, MODE_KINDS, LIST_KINDS, ENDING_KINDS and
## ORDER_LIST_CAP say how an order may line up behind a squadron's standing order (the Shift list).
##
## WHO USES IT: Order (the record), OrderQueue and OrderChecks (the tiers), AdmiralCommand
## (the words), RtsEvents and AlertList (the codes), the screens (to build records),
## and tests/order_check.gd, which walks every table. The squad kinds are
## only named here; the production kinds are registered by ProductionOrders, the practice range's
## switches (PRACTICE) by PracticeOrders, and the team pings and answers (PING, ANSWER) by PingOrders.

# --- the kinds -----------------------------------------------------------------
## The Admiral's orders of today's game.
const DRONE := "DRONE"  # order one more mining drone
const DRONE_SEND := "DRONE_SEND"  # send a mining drone to an ore node
const MODULE := "MODULE"  # build a mothership module
const RESEARCH := "RESEARCH"  # start a research
const TURRET := "TURRET"  # build a turret at a node
const POST := "POST"  # rebuild a lane defense post
const BAY := "BAY"  # send out a repair bay
const WARD := "WARD"  # place a ward
const WAYPOINT := "WAYPOINT"  # set the rally waypoint (may declare a siege)
const MOTHERSHIP_MOVE := "MOTHERSHIP_MOVE"  # move the mothership
## The computer Admiral's siege call (a human declares a siege with a waypoint).
const SIEGE := "SIEGE"  # the computer Admiral's siege state
## Game speed (applied at once, never queued) and the reserved pause.
const GAME_SPEED := "GAME_SPEED"  # change the game speed
const PAUSE := "PAUSE"  # reserved: not built
## The seven squad orders (a pilot's wing, later the Admiral's squadrons).
const ESCORT := "ESCORT"  # a wing follows or defends a ship
const ATTACK := "ATTACK"  # attack a unit
const HOLD := "HOLD"  # hold a point
const MOVE := "MOVE"  # move to a point or to the leader
const GUARD := "GUARD"  # guard a big ship
const SET_FORMATION := "SET_FORMATION"  # choose the formation
const SET_STANCE := "SET_STANCE"  # choose the fire and move stances
## The ship yard's orders.
const PRODUCE := "PRODUCE"  # start building ships
const CANCEL := "CANCEL"  # cancel a build item
const MOVE_ITEM := "MOVE_ITEM"  # move an item up or down the build list
const HOLD_ITEM := "HOLD_ITEM"  # hold or resume a build item
const SET_REPEAT := "SET_REPEAT"  # repeat a hull
const SET_RALLY := "SET_RALLY"  # set a rally point
const FIRST_ORDER := "FIRST_ORDER"  # the first order of a ship item, carried out when its ships launch
## Later kinds: the word exists now, and an order of one of them is refused
## "unbuilt" until its stage registers a handler.
const ATTACK_MOVE := "ATTACK_MOVE"  # later
const PATROL := "PATROL"  # later
const STOP := "STOP"  # a bought squadron stops where it is (the stand-in's Stop); the rest is later
const DEFEND := "DEFEND"  # later
const PUSH_LANE := "PUSH_LANE"  # later
const RETREAT := "RETREAT"  # later
const MERGE := "MERGE"  # later
const PING := "PING"  # a team ping, or an order to a named pilot (PingOrders)
const REQUEST := "REQUEST"  # later
const ANSWER := "ANSWER"  # a pilot accepts or refuses the order waiting for them (PingOrders)
const DEPUTY := "DEPUTY"  # the human seat's switch and preset of the deputy (Deputy.apply_order)
const SET_POSTURE := "SET_POSTURE"  # later: reserved
## The practice range's switches (waves, camps, money, cooldowns): one kind, the switch is a setting.
## Every match has its handler; outside a practice range every such order is refused.
const PRACTICE := "PRACTICE"  # a practice range switch

## Every kind there is.
const ALL := [
	DRONE, MODULE, RESEARCH, TURRET, POST, BAY, WARD, WAYPOINT, MOTHERSHIP_MOVE,
	SIEGE, GAME_SPEED, PAUSE,
	ESCORT, ATTACK, HOLD, MOVE, GUARD, SET_FORMATION, SET_STANCE,
	PRODUCE, CANCEL, MOVE_ITEM, HOLD_ITEM, SET_REPEAT, SET_RALLY,
	ATTACK_MOVE, PATROL, STOP, DEFEND, PUSH_LANE, RETREAT, MERGE, PING, REQUEST, ANSWER, DEPUTY, SET_POSTURE,
	PRACTICE,
	DRONE_SEND, FIRST_ORDER,
]
## The squad orders.
const SQUADRON_KINDS := [ESCORT, ATTACK, HOLD, MOVE, GUARD, SET_FORMATION, SET_STANCE]
## The orders a BOUGHT squadron (the Admiral's, made by the yard) takes: Move, Hold and Stop on a point, Attack on an enemy
## unit (the smart right-click, the mothership included), the goals Defend (a point, one of our units or a lane), Escort (a
## friendly ship) and Push lane, Merge into a host squadron, Retreat (no target: fly home and dock, or the cancel setting),
## and the stance and formation orders. Every other kind sent to one is refused "Unavailable". The command
## card lights a cell only when its kind is in this list; a later stage widens it.
const BOUGHT_KINDS := [MOVE, HOLD, STOP, ATTACK, DEFEND, ESCORT, PUSH_LANE, MERGE, RETREAT, SET_STANCE, SET_FORMATION]
## The ship yard's orders.
const PRODUCTION_KINDS := [PRODUCE, CANCEL, MOVE_ITEM, HOLD_ITEM, SET_REPEAT, SET_RALLY, FIRST_ORDER]
## The kinds that AdmiralCommand carries out (the queue calls its functions).
const BUILT_IN := [DRONE, MODULE, RESEARCH, TURRET, POST, BAY, WARD, WAYPOINT, MOTHERSHIP_MOVE, SIEGE, DRONE_SEND]
## The modes an order record may carry: "replace" (today's rule: the order stands now and the waiting list is emptied), "append"
## (the order is added to the end of the list of waiting orders) and "front" (the order stands now and the old standing order goes
## to the front of the list).
const MODES := ["replace", "append", "front"]
## The kinds that may carry a mode other than "replace". The two settings kinds ignore it (they apply at once), a goal kind sent
## in a list mode only sets the goal, and STOP and MERGE are refused in a list mode ("Not in an order list").
const MODE_KINDS := [MOVE, ATTACK, HOLD, RETREAT, DEFEND, ESCORT, PUSH_LANE, SET_STANCE, SET_FORMATION, STOP, MERGE]
## The kinds that may stand in a squadron's list of waiting orders. ATTACK_MOVE and PATROL join when they are built (a patrol ends).
const LIST_KINDS := [MOVE, ATTACK, HOLD, RETREAT]
## The kinds that end a list: nothing may be added behind one. A Retreat is not one (an order given while the squadron is inside the
## mothership is kept and carried out after the launch).
const ENDING_KINDS := [HOLD]
## How many orders may wait in a list beside the standing one (the standing order and the goal are not counted). Six waiting
## orders and the one running make seven in all.
const ORDER_LIST_CAP := 6
## Kinds that take effect the moment they are submitted, never queued.
const AT_ONCE := [GAME_SPEED]
## The game speeds an order may name, in whole hundredths of normal.
const SPEEDS := [50, 75, 100, 150, 200]

# --- who sends -----------------------------------------------------------------
## The deputy's seat (a later stage's computer helper).
const DEPUTY_SEAT := -1
## A test script's seat: it may send any kind.
const TEST_SEAT := -2

# --- what each kind carries ----------------------------------------------------
## The target kinds each order kind accepts. A point is a Vector2i for a human and
## a Vector2 for the computer Admiral; a unit or squadron target is an id number;
## a lane, node, item or id target is a String; "none" has the target 0.
const TARGETS := {
	DRONE: ["none"], MODULE: ["id"], RESEARCH: ["id"], TURRET: ["node"], POST: ["lane"],
	BAY: ["point"], WARD: ["point"], WAYPOINT: ["point"], MOTHERSHIP_MOVE: ["point"],
	SIEGE: ["lane", "none"], GAME_SPEED: ["none"], PAUSE: ["none"],
	ESCORT: ["unit"], ATTACK: ["unit"], HOLD: ["point"], MOVE: ["point", "unit"], GUARD: ["unit"],
	SET_FORMATION: ["none"], SET_STANCE: ["none"],
	PRODUCE: ["none"], CANCEL: ["item"], MOVE_ITEM: ["item"], HOLD_ITEM: ["item"], SET_REPEAT: ["id"],
	SET_RALLY: ["item", "squadron"], FIRST_ORDER: ["item"],
	ATTACK_MOVE: ["point"], PATROL: ["point"], STOP: ["none"], DEFEND: ["point", "unit", "lane"], PUSH_LANE: ["lane"],
	RETREAT: ["none"], MERGE: ["squadron"], PING: ["point"], REQUEST: ["none"], ANSWER: ["none"],
	DEPUTY: ["none"], SET_POSTURE: ["none"], PRACTICE: ["none", "id"],
	DRONE_SEND: ["unit"],
}
## The settings each kind may carry: key -> [type, allowed, required]. Type "str"
## is a short word with no space or quote; "int" is a whole number inside the
## [low, high] range; "enum" is one of the listed values. A key that is not here
## for the kind is refused, and so is a missing required key.
const SETTINGS := {
	DRONE: {"node": ["str", [], true]},
	MODULE: {}, RESEARCH: {},
	TURRET: {"ttype": ["enum", ["pd", "torp"], true]},
	POST: {}, BAY: {}, WARD: {},
	WAYPOINT: {"siege": ["enum", [0, 1], true]},
	MOTHERSHIP_MOVE: {},
	SIEGE: {"phase": ["enum", ["gather", "assault", ""], true]},
	GAME_SPEED: {"hundredths": ["enum", [50, 75, 100, 150, 200], true]},
	PAUSE: {},
	ESCORT: {"role": ["enum", ["follow", "defend"], false]},
	ATTACK: {"unpark": ["enum", [1], false]},
	HOLD: {"heading": ["int", [0, 359], false]},
	MOVE: {"mass": ["enum", [0, 1], false]}, GUARD: {},
	SET_FORMATION: {"formation": ["enum", [0, 1, 2, 3], true]},
	SET_STANCE: {"fire": ["enum", [0, 1, 2], false], "move": ["enum", [0, 1, 2], false]},
	PRODUCE: {"hull": ["str", [], true], "count": ["int", [1, 3], true], "repeat": ["enum", [0, 1], false],
		"rally": ["enum", ["mothership", "lane", "point"], false], "rx": ["int", [-1000000, 1000000], false],
		"ry": ["int", [-1000000, 1000000], false], "fire": ["enum", [0, 1, 2], false], "move": ["enum", [0, 1, 2], false]},
	CANCEL: {},
	MOVE_ITEM: {"dir": ["enum", [-1, 1], true]},
	HOLD_ITEM: {"hold": ["enum", [0, 1], true]},
	SET_REPEAT: {"repeat": ["enum", [0, 1], true]},
	SET_RALLY: {"rally": ["enum", ["mothership", "lane", "point"], true], "rx": ["int", [-1000000, 1000000], false],
		"ry": ["int", [-1000000, 1000000], false]},
	# A first order: what ("order") and at what ("at"); value_check() asks for exactly the fields of that shape.
	FIRST_ORDER: {"order": ["enum", [MOVE, ATTACK, DEFEND, ESCORT, PUSH_LANE, STOP], true], "at": ["enum", ["none", "point", "unit", "lane"], true],
		"x": ["int", [-1000000, 1000000], false], "y": ["int", [-1000000, 1000000], false], "uid": ["int", [0, 2000000000], false], "lane": ["str", [], false]},
	ATTACK_MOVE: {}, PATROL: {}, STOP: {"entry": ["int", [0, ORDER_LIST_CAP], false]}, DEFEND: {},
	PUSH_LANE: {"mass": ["enum", [0, 1], false]}, RETREAT: {"cancel": ["enum", [0, 1], false], "mass": ["enum", [0, 1], false]}, MERGE: {},
	PING: {"what": ["enum", PingData.KINDS, false], "to": ["int", [0, 4], false]}, REQUEST: {},
	ANSWER: {"answer": ["enum", [PingData.ANSWER_ACCEPT, PingData.ANSWER_REFUSE], true]},
	DEPUTY: {"preset": ["str", [], true]},
	SET_POSTURE: {},
	PRACTICE: {"switch": ["enum", PracticeSwitches.WORDS, true], "on": ["enum", [0, 1], false]},
	DRONE_SEND: {"node": ["str", [], true]},
}
## When each kind takes effect: "next" = a screen's order at the start of the next
## tick and the computer's in its think; "once" = at once (never queued); "same" =
## the computer's, in its think; "later" = reserved, no handler yet.
const APPLIES := {
	DRONE: "next", MODULE: "next", RESEARCH: "next", TURRET: "next", POST: "next", BAY: "next", WARD: "next",
	WAYPOINT: "next", MOTHERSHIP_MOVE: "next",
	SIEGE: "same", GAME_SPEED: "once", PAUSE: "later",
	ESCORT: "next", ATTACK: "next", HOLD: "next", MOVE: "next", GUARD: "next", SET_FORMATION: "next", SET_STANCE: "next",
	PRODUCE: "next", CANCEL: "next", MOVE_ITEM: "next", HOLD_ITEM: "next", SET_REPEAT: "next", SET_RALLY: "next",
	ATTACK_MOVE: "later", PATROL: "later", STOP: "next", DEFEND: "next", PUSH_LANE: "next", RETREAT: "next",
	MERGE: "next", PING: "next", REQUEST: "later", ANSWER: "next", DEPUTY: "next", SET_POSTURE: "later",
	PRACTICE: "next",
	DRONE_SEND: "next", FIRST_ORDER: "next",
}
## The word Events.admiral_result carries for each kind ("none": no toast). The
## first nine are the words the HUD, the fun probe and the audits already read.
## A pilot's squad order sends no toast word (see action_word).
const ACTION := {
	DRONE: "drone", MODULE: "facility", RESEARCH: "research", TURRET: "turret", POST: "post", BAY: "bay",
	WARD: "ward", WAYPOINT: "waypoint", MOTHERSHIP_MOVE: "move",
	SIEGE: "none", GAME_SPEED: "none", PAUSE: "none",
	ESCORT: "squad_escort", ATTACK: "squad_attack", HOLD: "squad_hold", MOVE: "squad_move", GUARD: "squad_guard",
	SET_FORMATION: "squad_formation", SET_STANCE: "squad_stance",
	PRODUCE: "produce", CANCEL: "yard", MOVE_ITEM: "yard", HOLD_ITEM: "yard", SET_REPEAT: "yard", SET_RALLY: "yard",
	ATTACK_MOVE: "none", PATROL: "none", STOP: "none", DEFEND: "none", PUSH_LANE: "none", RETREAT: "none",
	MERGE: "none", PING: "none", REQUEST: "none", ANSWER: "none", DEPUTY: "none", SET_POSTURE: "none",
	PRACTICE: "none",
	DRONE_SEND: "drone_send", FIRST_ORDER: "yard",
}

# --- refusal texts and codes ----------------------------------------------------
## The new refusal texts (today's texts stay where they are and are mapped below).
const TEXT_LATE := "Too late"
const TEXT_ONLINE := "Against the computer only"  # refusal text
const TEXT_SEAT := "Not yours to order"  # refusal text
const TEXT_VALUE := "That order is not valid"  # refusal text
const TEXT_SPEED := "Not a speed we have"  # refusal text
const TEXT_NO_ITEM := "No such order"  # refusal text
const TEXT_UNBUILT := "Unavailable"  # refusal text
const TEXT_UNKNOWN := "Unknown order"  # refusal text
const TEXT_REPLAY := "Replaying a recorded match"  # refusal text
const TEXT_GONE_UNIT := "That unit is gone"  # refusal text
const TEXT_GONE_SQUAD := "That squadron is gone"  # refusal text
const TEXT_DUPLICATE := "Same order again"  # refusal text
## A Retreat or a plain order for a squadron that already has ships inside the mothership.
const TEXT_DOCKED := "Already docked"  # refusal text
## A Retreat when the team has no mothership to dock at.
const TEXT_NO_HOME := "No mothership to dock at"  # refusal text
## Cancel retreat for a squadron that is not retreating.
const TEXT_NOT_RETREATING := "Not retreating"  # refusal text
## An append or a put-first when the squadron's list already holds ORDER_LIST_CAP waiting orders.
const TEXT_LIST_FULL := "The order list is full"  # refusal text
## An append behind a Hold (nothing runs after a Hold).
const TEXT_AFTER_END := "Nothing runs after that order"  # refusal text
## A Stop or a Merge sent in a list mode.
const TEXT_NOT_LISTED := "Not in an order list"  # refusal text
## A mass order that no squadron in the field can take.
const TEXT_NONE_JOIN := "No squadron can take that"  # refusal text
## Every refusal text by its start, in the order they are tried: [prefix, code].
## One table, so no place that refuses an order needs to change its words.
const REASONS := [
	["Not enough team funds", "money"],
	["Drone limit reached", "room"], ["Drone build queue is full", "room"], ["Build queue is full", "room"],
	["Research queue is full", "room"], ["You already have", "room"],
	["Every turret slot here is taken", "room"],
	["Needs ", "unlock"], ["Already built or being built", "unlock"], ["Already researched or queued", "unlock"],
	["That spot is inside an asteroid", "place"], ["The bay can't reach that spot", "place"],
	["Wards can only go where", "place"], ["No such node", "place"], ["No such post", "place"],
	["That turret site belongs", "place"], ["That jungle node belongs", "place"],
	["Torpedo turrets only go", "place"], ["The enemy has turrets here", "place"],
	["The mothership is too big for the jungle", "place"], ["Too big for the jungle", "place"],
	["The mothership can't find a way there", "place"], ["Too far for the wing", "place"],
	["The mothership's engines come online", "time"], ["The admiral must be docked", "time"],
	["The mothership can't move right now", "time"], ["The post stands", "time"],
	["The post is being rebuilt", "time"], ["The post was destroyed", "time"],
	["Enemy ships are too close", "time"], ["A turret was just destroyed here", "time"],
	[TEXT_GONE_UNIT, "gone"], [TEXT_GONE_SQUAD, "gone"], ["You have no wingmen", "gone"], ["Target not in sight", "gone"],
	[TEXT_NO_HOME, "gone"], [TEXT_DOCKED, "time"], [TEXT_NONE_JOIN, "gone"], [TEXT_LIST_FULL, "room"],
	# The merge text of a docked squadron (the words are SquadOrders.TEXT_MERGE_DOCKED; this file does not read that one).
	["Not while docked", "time"],
	[TEXT_SPEED, "value"], [TEXT_VALUE, "value"], [TEXT_NO_ITEM, "value"], [TEXT_NOT_RETREATING, "value"],
	[TEXT_AFTER_END, "value"], [TEXT_NOT_LISTED, "value"],
	["No target under the reticle", "value"], ["No big ship under the reticle", "value"],
	[TEXT_LATE, "late"], [TEXT_ONLINE, "online"], [TEXT_SEAT, "seat"], [TEXT_REPLAY, "seat"],
	[TEXT_UNBUILT, "unbuilt"], [TEXT_UNKNOWN, "unknown"], [TEXT_DUPLICATE, "duplicate"],
	# The practice range's switches (the words are in PracticeSwitches, the codes are the old ones).
	[PracticeSwitches.TEXT_ONLY_RANGE, "seat"],
	[PracticeSwitches.TEXT_PURSE_FULL, "room"], [PracticeSwitches.TEXT_TREASURY_FULL, "room"],
	[PracticeSwitches.TEXT_WAVES_FULL, "room"], [PracticeSwitches.TEXT_WAIT, "time"],
	[PracticeSwitches.TEXT_NO_CAMP, "place"], [PracticeSwitches.TEXT_NO_JUNGLE, "gone"],
	[PracticeSwitches.TEXT_NOTHING_TO_RESET, "gone"],
	# The team pings (the words are in PingData; the computer pilots add the pilot number after the start).
	[PingData.TEXT_HELD, "room"], [PingData.RETREAT_START, "time"], [PingData.FAR_START, "place"],
]
## Every code a refusal can have ("ok" is a success).
const CODES := ["money", "room", "unlock", "place", "time", "gone", "late", "online", "seat", "value", "unbuilt", "unknown", "duplicate"]


## The short code of a result text: "ok" for "" (the order worked), else the code
## of the first REASONS entry the text starts with. A text nothing maps counts as
## "value" (tests/order_check.gd proves every text the game has is mapped).
static func reason_code(msg: String) -> String:
	if msg == "":
		return "ok"
	for row: Array in REASONS:
		if msg.begins_with(str(row[0])):
			return str(row[1])
	return "value"


## The word Events.admiral_result carries for `kind` sent from `seat`: a pilot's
## squad order (seats 0-4) sends none, any other order its ACTION word.
static func action_word(kind: String, seat: int) -> String:
	if SQUADRON_KINDS.has(kind) and seat >= 0 and seat < Rules.PILOTS_PER_TEAM:
		return "none"
	return str(ACTION.get(kind, "none"))


## May `seat` send an order of `kind`? `squad` is the squadron the order is for (a
## squad record or a Dictionary with `owner_seat` and `kind`), or null. The Admiral
## (Rules.ADMIRAL_SEAT) sends the Admiral kinds, the deputy the ones marked for it,
## a pilot sends orders for their own wing and the game speed, a test script
## (TEST_SEAT) any kind. The game speed may be changed from every seat.
static func may_send(kind: String, seat: int, squad = null) -> bool:
	if not ALL.has(kind):
		return false
	if seat == TEST_SEAT or kind == GAME_SPEED:
		return true
	var admiral := seat == Rules.ADMIRAL_SEAT
	var deputy := seat == DEPUTY_SEAT
	if SQUADRON_KINDS.has(kind):
		if squad != null and str(_squad_field(squad, "kind", "")) == "wing":
			return int(_squad_field(squad, "owner_seat", -99)) == seat
		return admiral or deputy
	match kind:
		MOTHERSHIP_MOVE, DEPUTY, FIRST_ORDER:
			return admiral
		SIEGE, WAYPOINT:
			return admiral or deputy
		PING, REQUEST, ANSWER, PRACTICE:
			return seat >= 0 and seat <= Rules.ADMIRAL_SEAT
		PAUSE, SET_POSTURE:
			return true
	return admiral or deputy


## Does the order record `o` carry only what its kind allows? Returns "" when it
## does, else the refusal text (TEXT_SPEED for a bad game speed, TEXT_VALUE for the rest).
static func value_check(o: Dictionary) -> String:
	var kind := str(o.get("kind", ""))
	if not TARGETS.has(kind):
		return TEXT_UNKNOWN
	var bad := TEXT_SPEED if kind == GAME_SPEED else TEXT_VALUE
	var tk := str(o.get("target_kind", ""))
	if not (TARGETS[kind] as Array).has(tk) or not _target_ok(tk, o.get("target")):
		return TEXT_VALUE
	for s in o.get("subjects", []):
		if typeof(s) != TYPE_INT:
			return TEXT_VALUE
	var rows: Dictionary = SETTINGS[kind]
	var settings: Dictionary = o.get("settings", {})
	for key in settings:
		if not rows.has(key) or not _setting_ok(rows[key], settings[key]):
			return bad
	for key in rows:
		if bool((rows[key] as Array)[2]) and not settings.has(key):
			return bad
	if kind == SET_STANCE and not settings.has("fire") and not settings.has("move"):
		return TEXT_VALUE
	if kind == FIRST_ORDER and not _first_shape_ok(settings):
		return TEXT_VALUE
	return ""


## Does a first order's settings Dictionary hold exactly the fields of its "at", and is that a shape its "order" takes?
static func _first_shape_ok(s: Dictionary) -> bool:
	var at := str(s["at"])
	var fields: Array = {"none": [], "point": ["x", "y"], "unit": ["uid"], "lane": ["lane"]}[at]
	if s.size() != 2 + fields.size() or not fields.all(func(k: String) -> bool: return s.has(k)):
		return false
	var takes: Array = {MOVE: ["point"], ATTACK: ["unit"], DEFEND: ["point", "unit", "lane"], ESCORT: ["unit"], PUSH_LANE: ["lane"], STOP: ["none"]}[str(s["order"])]
	return takes.has(at)


## Does target `t` have the type that target kind `tk` needs?
static func _target_ok(tk: String, t) -> bool:
	match tk:
		"none":
			return typeof(t) == TYPE_INT and int(t) == 0
		"point":
			return t is Vector2i or t is Vector2
		"unit", "squadron":
			return typeof(t) == TYPE_INT
		"lane", "node", "item", "id":
			return typeof(t) == TYPE_STRING
	return false


## Is value `v` allowed by settings row `row` ([type, allowed, required])?
static func _setting_ok(row: Array, v) -> bool:
	var allowed: Array = row[1]
	match str(row[0]):
		"str":
			return typeof(v) == TYPE_STRING and not (" " in v or "\"" in v or "\n" in v)
		"int":
			return typeof(v) == TYPE_INT and int(v) >= int(allowed[0]) and int(v) <= int(allowed[1])
		"enum":
			if allowed.is_empty() or typeof(v) != typeof(allowed[0]):
				return false
			return allowed.has(v)
	return false


## Field `key` of a squad record that may be a Dictionary or an object, else `fallback`.
static func _squad_field(squad, key: String, fallback):
	if squad is Dictionary:
		return (squad as Dictionary).get(key, fallback)
	if squad is Object:
		var v = (squad as Object).get(key)
		return fallback if v == null else v
	return fallback
