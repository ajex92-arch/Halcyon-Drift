extends Node
## WHAT THIS IS: the check of three small mends: a build item the person has touched is not cancelled by the Deputy, a
## refused order of the Deputy pops nothing up on the person's screen, and the tip of a dropped first Attack order does
## not say what became of an enemy the team cannot know about.
##
## HOW IT WORKS: matches in the seat of a human Admiral, stepped by hand, one after the other, with no computer pilots.
## Where a case needs a queued ship that has not started, the person chooses Balanced, the capital yard is unlocked, the
## treasury is full until the Deputy has queued its capital ship and empty from then on. Every act of the person goes
## through the screen's door (the order queue's submit). A pop-up is read off the HUD: a mark is put in its box as each
## Events.admiral_result goes out, and the box is read again once the screens have heard it. The first order's tip is
## read off the event stream.
##   a1  the person holds the capital ship the Deputy queued: 200 seconds later it stands, held
##   a2  the person gives it a first order instead, with a little coming in: it stands with its order, and the Deputy does
##       not hold it
##   a3  after a1 the Deputy, then the same Deputy switched off and on, has money for 200 seconds: no second capital ship
##   a3b the person removes the held one: the Deputy saves for a capital ship again
##   a4  nobody touched it: it is cancelled at the lapse (a guard)
##   a5  a first order taken back with Stop, then a move in the list: it is still the Deputy's to cancel (a guard)
##   a6  nothing coming in, a squadron the person bought and gave a first order, a drone behind it: the Deputy holds the
##       squadron and the drone starts
##   a7  the person holds it and lets it go on before the lapse: 200 seconds later it stands, not held
##   b1  an order of the Deputy under way when the person comes back is refused: the signal, the event and the count are
##       as before, and nothing pops up; b1s the same for an order refused as it is given; b1d for one refused at the
##       built-in orders' door
##   b2  the person's own refused order pops up (a guard)
##   b3  an order of the Deputy that is carried out is told (a guard)
##   b4  the person's own refused special order right after a refused one of the Deputy pops up (a guard)
##   c1  first order Attack on an enemy ship that died unseen: "out of sight"; c2 the same, the ship docked
##   c3  the ship lives unseen: "out of sight" (a guard)
##   c4  an own ship to escort died: "gone" (a guard); c5 the same for a ship to defend (a guard)
## Each case prints a REACHED line with what the match did to get there.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --seed=1 --no-jungle --force-hud --test=freeze3_check
## It prints "freeze3_check: <n> checks, <k> failures" and, only when k is 0, "freeze3_check: 0 failures".
##
## WHO USES IT: main.gd loads it for --test=freeze3_check (it calls setup()); run_checks has one row for it.

## The scene a match is built from.
const WORLD_SCENE := "res://scenes/world/world.tscn"
## The scene the screens are built from.
const HUD_SCENE := "res://scenes/ui/hud.tscn"
## A treasury that pays anything.
const HIGH := 100000.0
## 200 seconds of the match, in ticks: longer than the Deputy saves for a capital ship (180 s).
const PAST_LAPSE := 12000
## 70 seconds, in ticks: longer than the Deputy measures the income over (60 s), shorter than it saves for.
const PAST_INCOME := 4200
## What stands in the pop-up's box until a screen writes into it.
const MARK := "-"

## The match main.gd built, left standing and not stepped.
var world: World
## How many checks were made.
var _checks := 0
## How many of them failed.
var _fails := 0
## Every Events.admiral_result since the last clear: [team, action, ok, message, the pop-up box's text].
var _results: Array = []
## The HUD of the match the check built last, or null.
var _hud: Hud = null


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	w.set_physics_process(false)
	_run.call_deferred()


## All cases, then the closing line.
func _run() -> void:
	var hold: Variant = Game.variants.get("order_hold", "")
	Game.variants["order_hold"] = "on"
	# Connected before any match of the check is built, so it runs ahead of that match's screens.
	Events.admiral_result.connect(_before_screens)
	_held_case()
	_removed_case()
	_first_order_case()
	_untouched_case()
	_taken_back_case()
	_stuck_case()
	_resumed_case()
	_refusal_case()
	_tip_cases()
	Events.admiral_result.disconnect(_before_screens)
	Game.variants["order_hold"] = hold
	Game.world = world
	print("freeze3_check: %d checks, %d failures" % [_checks, _fails])
	if _fails == 0:
		print("freeze3_check: 0 failures")
	get_tree().quit()


## Put the mark in the pop-up's box before the screens hear of a result.
func _before_screens(_team: int, _action: String, _ok: bool, _message: String) -> void:
	if _hud != null:
		_hud.toast_box.show_text(MARK)


## Keep the result and what the pop-up's box holds once the screens have heard of it.
func _after_screens(team: int, action: String, ok: bool, message: String) -> void:
	var shown: String = MARK if _hud == null else str((_hud.toast_box.get_node("Text") as Label).text)
	_results.append([team, action, ok, message, shown])


## Count one check and print its line.
func _check(what: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("freeze3_check: %s %s %s" % ["PASS" if ok else "FAIL", what, detail])


## What the match did to reach a case.
func _reached(case: String, what: String) -> void:
	print("REACHED %s: %s" % [case, what])


## A new match in the seat of a human Admiral with no computer pilots, stepped by the check.
func _new_world() -> World:
	Game.options["no-pilots"] = true
	seed(7)
	var w := (load(WORLD_SCENE) as PackedScene).instantiate() as World
	add_child(w)
	w.set_physics_process(false)
	Game.world = w
	w.setup("admiral")
	Game.options.erase("no-pilots")
	# main.gd builds the screens for its own match only; this one gets its own, the same way.
	var layer := CanvasLayer.new()
	w.add_child(layer)
	_hud = (load(HUD_SCENE) as PackedScene).instantiate() as Hud
	layer.add_child(_hud)
	_hud.setup(w)
	Events.admiral_result.connect(_after_screens)
	return w


## Free a match the check built.
func _drop(w: World) -> void:
	Events.admiral_result.disconnect(_after_screens)
	_hud = null
	remove_child(w)
	w.free()
	Game.world = world


## `n` ticks of `w`; with `money` 0 or more the team's treasury is set to it before every tick.
func _steps(w: World, n: int, money: float = -1.0) -> void:
	for i in n:
		if money >= 0.0:
			w.teams[w.human_team].treasury = money
		Game.world = w
		w._physics_process(1.0 / 60.0)


## An order of the person in the Admiral's seat, from the screen's door; returns the queue's answer.
func _person(w: World, kind: String, settings: Dictionary, target_kind: String = "none", target = null) -> String:
	return w.orders.submit(Order.make(kind, w.human_team, Rules.ADMIRAL_SEAT, true, settings, [], target_kind, target))


## An order record of the Deputy's.
func _deputys(w: World, kind: String, settings: Dictionary, subjects: Array = [], target_kind: String = "none", target = null) -> Dictionary:
	return Order.make(kind, w.human_team, OrderKinds.DEPUTY_SEAT, false, settings, subjects, target_kind, target)


## The capital ships in the build list of `w`'s person.
func _capital_items(w: World) -> Array:
	return w.teams[w.human_team].production.items.filter(func(it: Dictionary) -> bool:
		return it["kind"] == Production.SHIP and RtsHulls.is_capital(str(it["what"])))


## The capital ships of the team, listed or already a squadron.
func _capitals(w: World) -> int:
	var out := _capital_items(w).size()
	for rec: Squad in w.squads.values():
		if rec.team == w.human_team and RtsHulls.is_capital(rec.hull_id):
			out += 1
	return out


## How many orders of `kind` of `w`'s team were carried out.
func _carried(w: World, kind: String) -> int:
	return int((w.orders.call("_row", {"team": w.human_team, "kind": kind}) as Dictionary)["ok"])


## A match where the person chose Balanced, the capital yard is unlocked and the Deputy has queued its capital ship while
## it could be paid; the funds are taken away before it starts. Returns [the match, the item's id ("" when none came),
## the answer].
func _queued_capital() -> Array:
	var w := _new_world()
	var said := _person(w, OrderKinds.DEPUTY, {"preset": "balanced"})
	var ts := w.teams[w.human_team] as TeamState
	ts.done["destroyerChassis"] = true
	ts.facilities["capital"] = true
	var id := ""
	for i in 1800:
		_steps(w, 1, HIGH)
		var listed := _capital_items(w)
		if not listed.is_empty():
			id = str(listed[0]["id"])
			break
	_steps(w, 2, 0.0)
	return [w, id, said]


## Is item `id` listed and not started?
func _waiting(w: World, id: String) -> bool:
	var it := w.teams[w.human_team].production.find(id)
	return not it.is_empty() and not bool(it["started"])


## a1 and a3: the person holds the Deputy's capital ship.
func _held_case() -> void:
	var s := _queued_capital()
	var w: World = s[0]
	var id: String = s[1]
	var queued := id != "" and _waiting(w, id)
	var said := str(s[2]) + _person(w, OrderKinds.HOLD_ITEM, {"hold": 1}, "item", id)
	_steps(w, 30, 0.0)
	var it := w.teams[w.human_team].production.find(id)
	var held := not it.is_empty() and bool(it["held"]) and it.has("person")
	_steps(w, PAST_LAPSE, 0.0)
	it = w.teams[w.human_team].production.find(id)
	_reached("a1", "the Deputy queued %s %s, the person's hold on it %s, orders cancelled %d" % [id, queued, held, _carried(w, OrderKinds.CANCEL)])
	_check("a1 the capital ship the person held stands, held", queued and held and said == "" and not it.is_empty() and bool(it.get("held", false)),
		"(answers '%s', listed %s, cancels %d)" % [said, not it.is_empty(), _carried(w, OrderKinds.CANCEL)])
	# a3: the same Deputy with money for 200 seconds, then the Deputy switched off and on for 200 more.
	var drones := _carried(w, OrderKinds.DRONE) + _carried(w, OrderKinds.PRODUCE)
	_steps(w, PAST_LAPSE, HIGH)
	var same := _capitals(w)
	said = _person(w, OrderKinds.DEPUTY, {"preset": "off"})
	_steps(w, 5, HIGH)
	said += _person(w, OrderKinds.DEPUTY, {"preset": "balanced"})
	_steps(w, PAST_LAPSE, HIGH)
	var anew := _capitals(w)
	var bought := _carried(w, OrderKinds.DRONE) + _carried(w, OrderKinds.PRODUCE) - drones
	it = w.teams[w.human_team].production.find(id)
	_reached("a3", "the Deputy had money and placed %d buys; capital ships %d with the same Deputy, %d with it switched off and on" % [bought, same, anew])
	_check("a3 no second capital ship is queued, the held one is the one", said == "" and bought > 0 and same == 1 and anew == 1 and not it.is_empty(),
		"(answers '%s', %d and %d, the held one listed %s)" % [said, same, anew, not it.is_empty()])
	_drop(w)


## a3b: the person removes the held capital ship: the Deputy saves for one again.
func _removed_case() -> void:
	var s := _queued_capital()
	var w: World = s[0]
	var id: String = s[1]
	var said := str(s[2]) + _person(w, OrderKinds.HOLD_ITEM, {"hold": 1}, "item", id)
	_steps(w, PAST_LAPSE, 0.0)
	var stood := not w.teams[w.human_team].production.find(id).is_empty()
	said += _person(w, OrderKinds.CANCEL, {}, "item", id)
	_steps(w, 30, 0.0)
	var removed := w.teams[w.human_team].production.find(id).is_empty()
	var next := ""
	for i in 1800:
		_steps(w, 1, HIGH)
		var listed := _capital_items(w)
		if not listed.is_empty():
			next = str(listed[0]["id"])
			break
	_reached("a3b", "item %s stood past the lapse %s, removed by the person %s, then the Deputy queued '%s'" % [id, stood, removed, next])
	_check("a3b the person removes the held one and the Deputy saves again", id != "" and stood and removed and said == "" and next != "" and next != id,
		"(answers '%s', stood %s, next '%s')" % [said, stood, next])
	_drop(w)


## a2: the person gives the Deputy's capital ship a first order, and queues a Fighter squadron behind it.
func _first_order_case() -> void:
	var s := _queued_capital()
	var w: World = s[0]
	var id: String = s[1]
	var queued := id != "" and _waiting(w, id)
	var at := w.mothership(w.human_team).global_position + Vector2(0.0, 2000.0)
	var said := str(s[2]) + _person(w, OrderKinds.FIRST_ORDER, {"order": OrderKinds.MOVE, "at": "point", "x": int(at.x), "y": int(at.y)}, "item", id)
	said += _person(w, OrderKinds.PRODUCE, {"hull": Ships.DEFAULT_HULL, "count": 3, "rally": "lane"})
	_steps(w, 30, 0.0)
	var it := w.teams[w.human_team].production.find(id)
	var ordered := not it.is_empty() and it.has("first") and not it.has("person")
	# A little comes in: the treasury climbs by 6 credits a second to 60 and starts over.
	for i in PAST_LAPSE:
		_steps(w, 1, float(i % 600) * 0.1)
	it = w.teams[w.human_team].production.find(id)
	var behind: int = w.teams[w.human_team].production.items.size() - 1
	_reached("a2", "the Deputy queued %s %s, it took the first order %s, %d items beside it, funds under 60" % [id, queued, ordered, behind])
	_check("a2 the capital ship with a first order stands with it", queued and ordered and said == "" and not it.is_empty() and it.has("first"),
		"(answers '%s', listed %s, cancels %d)" % [said, not it.is_empty(), _carried(w, OrderKinds.CANCEL)])
	_check("a2 and the Deputy does not hold it", not it.is_empty() and behind > 0 and not bool(it.get("held", true)),
		"(held %s)" % it.get("held", "-"))
	_drop(w)


## a4: nobody touches the Deputy's capital ship: it goes at the lapse, as before.
func _untouched_case() -> void:
	var s := _queued_capital()
	var w: World = s[0]
	var id: String = s[1]
	var queued := id != "" and _waiting(w, id)
	_steps(w, PAST_LAPSE, 0.0)
	var it := w.teams[w.human_team].production.find(id)
	_reached("a4", "the Deputy queued %s %s, nothing done with it, orders cancelled %d" % [id, queued, _carried(w, OrderKinds.CANCEL)])
	_check("a4 one nobody touched is cancelled at the lapse", queued and it.is_empty() and _carried(w, OrderKinds.CANCEL) >= 1,
		"(listed %s)" % (not it.is_empty()))
	_drop(w)


## a5: a first order taken back with Stop and a move in the list do not make the item the person's.
func _taken_back_case() -> void:
	var s := _queued_capital()
	var w: World = s[0]
	var id: String = s[1]
	var queued := id != "" and _waiting(w, id)
	var at := w.mothership(w.human_team).global_position + Vector2(0.0, 2000.0)
	var said := str(s[2]) + _person(w, OrderKinds.FIRST_ORDER, {"order": OrderKinds.MOVE, "at": "point", "x": int(at.x), "y": int(at.y)}, "item", id)
	said += _person(w, OrderKinds.PRODUCE, {"hull": Ships.DEFAULT_HULL, "count": 3, "rally": "lane"})
	_steps(w, 30, 0.0)
	said += _person(w, OrderKinds.FIRST_ORDER, {"order": OrderKinds.STOP, "at": "none"}, "item", id)
	said += _person(w, OrderKinds.MOVE_ITEM, {"dir": 1}, "item", id)
	_steps(w, 30, 0.0)
	var items: Array = w.teams[w.human_team].production.items
	var moved := items.size() > 1 and str(items[0]["id"]) != id
	var it := w.teams[w.human_team].production.find(id)
	var bare := not it.is_empty() and not it.has("first") and not it.has("person")
	_steps(w, PAST_LAPSE, 0.0)
	it = w.teams[w.human_team].production.find(id)
	_reached("a5", "the Deputy queued %s %s, the first order taken back %s, moved down the list %s" % [id, queued, bare, moved])
	_check("a5 a first order taken back and a move leave it the Deputy's to cancel", queued and bare and moved and said == "" and it.is_empty(),
		"(answers '%s', listed %s)" % [said, not it.is_empty()])
	_drop(w)


## a6: nothing coming in: a squadron with a first order does not stop the list. The person buys it: the Deputy never
## holds the capital ship it is still saving for, so that one would not reach the rule.
func _stuck_case() -> void:
	var w := _new_world()
	var prod: Production = w.teams[w.human_team].production
	var said := _person(w, OrderKinds.DEPUTY, {"preset": "balanced"})
	_steps(w, 2, 0.0)
	said += _person(w, OrderKinds.PRODUCE, {"hull": Ships.DEFAULT_HULL, "count": 3, "rally": "lane"})
	_steps(w, 2, 0.0)
	var id := "" if prod.items.is_empty() else str(prod.items[0]["id"])
	var at := w.mothership(w.human_team).global_position + Vector2(0.0, 2000.0)
	said += _person(w, OrderKinds.FIRST_ORDER, {"order": OrderKinds.MOVE, "at": "point", "x": int(at.x), "y": int(at.y)}, "item", id)
	_steps(w, PAST_INCOME, 0.0)
	said += _person(w, OrderKinds.DRONE, {"node": ""})
	_steps(w, 180, 0.0)
	var it := prod.find(id)
	var held := not it.is_empty() and it.has("first") and not it.has("person") and bool(it["held"])
	_steps(w, 3, 250.0)  # enough for the drone (200), not for the squadron (450)
	var started := prod.items.filter(func(d: Dictionary) -> bool: return d["kind"] == Production.DRONE and d["started"]).size()
	_reached("a6", "the person bought %s and gave it a first order, 70 seconds with nothing coming in, then a drone; held %s, drones started %d, %d items listed" % [id, held, started, prod.items.size()])
	_check("a6 with nothing coming in the Deputy holds the squadron with a first order", id != "" and said == "" and held,
		"(answers '%s', held %s)" % [said, held])
	_check("a6 and the drone behind it starts", started >= 1, "(drones started %d)" % started)
	_drop(w)


## a7: the person holds the Deputy's capital ship and lets it go on before the lapse: it is theirs.
func _resumed_case() -> void:
	var s := _queued_capital()
	var w: World = s[0]
	var id: String = s[1]
	var said := str(s[2]) + _person(w, OrderKinds.HOLD_ITEM, {"hold": 1}, "item", id)
	_steps(w, 5, 0.0)
	said += _person(w, OrderKinds.HOLD_ITEM, {"hold": 0}, "item", id)
	_steps(w, PAST_LAPSE, 0.0)
	var it := w.teams[w.human_team].production.find(id)
	var stands := not it.is_empty() and it.has("person") and not bool(it["held"])
	_reached("a7", "the Deputy queued %s, held and resumed by the person, listed %s, orders cancelled %d" % [id, not it.is_empty(), _carried(w, OrderKinds.CANCEL)])
	_check("a7 the capital ship the person held and resumed stands", id != "" and said == "" and stands, "(answers '%s', stands %s)" % [said, stands])
	_drop(w)


## The results of `team` that refused with the words `msg`; with `popped` only those that also popped up.
func _refusals(team: int, msg: String, popped: bool) -> int:
	return _results.filter(func(r: Array) -> bool: return r[0] == team and not r[2] and r[3] == msg and (not popped or r[4] != MARK)).size()


## The Deputy's refused orders of `kind` in the count, under the code of the words `msg`.
func _counted(w: World, kind: String, msg: String) -> int:
	var row: Dictionary = w.orders.call("_row", {"team": w.human_team, "kind": kind})
	return int((row["refused"] as Dictionary).get(OrderKinds.reason_code(msg), 0))


## The "order_refused" events of `w`'s team that carry the Deputy's seat and are of `kind`.
func _refused_events(w: World, kind: String) -> int:
	return w.events_rts.read_from(w.human_team, 0).filter(func(e: Dictionary) -> bool:
		return e["kind"] == "order_refused" and int(e["data"].get("seat", 0)) == OrderKinds.DEPUTY_SEAT and str(e["data"].get("kind", "")) == kind).size()


## b1 to b4: the pop-ups of refused orders.
func _refusal_case() -> void:
	var w := _new_world()
	var team := w.human_team
	var made: Dictionary = w.teams[team].production.spawn_now("scout", 1)
	var squad := int(made.get("squad", 0))
	var said := _person(w, OrderKinds.DEPUTY, {"preset": "balanced"})
	var deputy := w.orders.deputy
	for i in Absence.AWAY_TICKS + 600:
		_steps(w, 1, 0.0)
		if deputy.away:
			break
	var away := deputy.away
	# b1: a fleet order of the Deputy, filed while the person is away, is under way when they come back.
	var at := w.mothership(team).global_position + Vector2(0.0, 2000.0)
	var filed := w.orders.apply_later(_deputys(w, OrderKinds.MOVE, {}, [squad], "point", Vector2i(at)), 30)
	_results.clear()
	var counted := _counted(w, OrderKinds.MOVE, OrderKinds.TEXT_LATE)
	var events := _refused_events(w, OrderKinds.MOVE)
	said += _person(w, OrderKinds.DRONE, {"node": ""})
	_steps(w, 60, 0.0)
	counted = _counted(w, OrderKinds.MOVE, OrderKinds.TEXT_LATE) - counted
	events = _refused_events(w, OrderKinds.MOVE) - events
	var heard := _refusals(team, OrderKinds.TEXT_LATE, false)
	var popped := _refusals(team, OrderKinds.TEXT_LATE, true)
	_reached("b1", "HUD %s, squadron %d, the Deputy away %s, its order filed '%s', the person back %s, refused late %d, events %d" % [_hud != null, squad, away, filed, not deputy.away, counted, events])
	_check("b1 a Deputy order refused as the person is back pops nothing up", _hud != null and away and filed == "" and not deputy.away and counted >= 1 and popped == 0,
		"(pop-ups %d)" % popped)
	_check("b1 its signal, event and count stand", heard >= 1 and counted >= 1 and events >= 1, "(signal %d, count %d, events %d)" % [heard, counted, events])
	# b1s: refused as it is given (the Deputy's seat may not move the mothership).
	_results.clear()
	var why := w.orders.apply_now(_deputys(w, OrderKinds.MOTHERSHIP_MOVE, {}, [], "point", Vector2i(at)))
	_reached("b1s", "the Deputy's order was answered '%s', counted %d" % [why, _counted(w, OrderKinds.MOTHERSHIP_MOVE, why)])
	_check("b1s one refused as it is given pops nothing up, its signal stands", why != "" and _refusals(team, why, false) == 1 and _refusals(team, why, true) == 0,
		"(signal %d, pop-ups %d)" % [_refusals(team, why, false), _refusals(team, why, true)])
	# b1d: refused at the door of the built-in orders.
	_results.clear()
	w.command.call("_done", _deputys(w, OrderKinds.DRONE, {"node": ""}), "No room")
	_check("b1d one refused at the built-in orders' door pops nothing up, its signal stands", _refusals(team, "No room", false) == 1 and _refusals(team, "No room", true) == 0,
		"(signal %d, pop-ups %d)" % [_refusals(team, "No room", false), _refusals(team, "No room", true)])
	# b4: the person's own special order, refused right after one of the Deputy's: it is told past the order queue.
	_results.clear()
	w.orders.apply_now(_deputys(w, OrderKinds.MOTHERSHIP_MOVE, {}, [], "point", Vector2i(at)))
	var own := CommandOrders.run(w, "nothing", team, at)
	_check("b4 the person's own refusal right after one of the Deputy's pops up", own != "" and _refusals(team, own, true) == 1,
		"(answer '%s', pop-ups %d)" % [own, _refusals(team, own, true)])
	# b2: the person's own refused order.
	_results.clear()
	said += _person(w, OrderKinds.HOLD_ITEM, {"hold": 1}, "item", "nothing")
	_steps(w, 10, 0.0)
	var told := _results.filter(func(r: Array) -> bool: return r[0] == team and not r[2] and r[4] != MARK).size()
	_check("b2 the person's own refused order pops up", told >= 1, "(pop-ups %d, answer '%s')" % [told, said])
	# b3: an order of the Deputy that is carried out.
	_results.clear()
	w.teams[team].treasury = HIGH
	why = w.orders.apply_now(_deputys(w, OrderKinds.DRONE, {"node": ""}))
	var good := _results.filter(func(r: Array) -> bool: return r[0] == team and r[2] and r[4] != MARK).size()
	_check("b3 an order of the Deputy that is carried out is told", why == "" and good >= 1, "(answer '%s', told %d)" % [why, good])
	_drop(w)


## A ship of `team`'s made for the case: [its squadron record, the ship].
func _ship_of(w: World, team: int) -> Array:
	var made: Dictionary = (w.teams[team] as TeamState).production.spawn_now("scout", 1)
	var rec: Squad = w.squads.get(int(made.get("squad", 0))) as Squad
	if rec == null or rec.member_uids.is_empty():
		return [null, null]
	return [rec, w.by_uid.get(int(rec.member_uids[0])) as Ship]


## Give `rec` the first order `kind` on unit `uid`, as its launch would, and return the tip of the drop ("" when it was carried out).
func _tip(w: World, rec: Squad, kind: String, uid: int) -> String:
	if SquadOrders.give_first(w, rec, {"kind": kind, "target_kind": "unit", "target": uid}):
		return ""
	var tip := ""
	for e: Dictionary in w.events_rts.read_from(rec.team, 0):
		if e["kind"] == "order_refused":
			tip = str(e["data"].get("tip", ""))
	return tip


## c1 to c5: the tip of a dropped first order.
func _tip_cases() -> void:
	var w := _new_world()
	var team := w.human_team
	var foe := Rules.enemy_of(team)
	var rec: Squad = _ship_of(w, team)[0]
	var charge := _ship_of(w, team)
	var ward := _ship_of(w, team)
	var dies := _ship_of(w, foe)
	var docks := _ship_of(w, foe)
	var lives := _ship_of(w, foe)
	if rec == null or charge[1] == null or ward[1] == null or dies[1] == null or docks[1] == null or lives[1] == null:
		_check("c setup: three squadrons of ours and three enemy ships", false)
		_drop(w)
		return
	_steps(w, 30, 0.0)
	var cases := [["c1 an enemy ship that died unseen", dies, "out of sight"], ["c2 an enemy ship that docked", docks, "out of sight"],
		["c3 an enemy ship that lives unseen", lives, "out of sight"]]
	for c: Array in cases:
		var label := str(c[0])
		var ship: Ship = c[1][1]
		var uid := ship.uid
		var unseen := not ship.visible_to(team)
		if label.begins_with("c1"):
			w.combat.kill_silently(ship)
		elif label.begins_with("c2"):
			DockRefit.dock_ship(w, c[1][0], ship)
		var gone := w.orders.unit_by_uid(uid) == null
		var tip := _tip(w, rec, OrderKinds.ATTACK, uid)
		_reached(label.left(2), "unseen %s, gone from the match %s, tip '%s'" % [unseen, gone, tip])
		_check("%s: the tip says %s" % [label, c[2]], unseen and gone == not label.begins_with("c3") and tip.contains(str(c[2])), "('%s')" % tip)
	for c: Array in [["c4", "escort", charge, OrderKinds.ESCORT], ["c5", "defend", ward, OrderKinds.DEFEND]]:
		var own: Ship = c[2][1]
		var own_uid := own.uid
		w.combat.kill_silently(own)
		var own_tip := _tip(w, rec, str(c[3]), own_uid)
		_reached(str(c[0]), "our ship to %s gone from the match %s, tip '%s'" % [c[1], w.orders.unit_by_uid(own_uid) == null, own_tip])
		_check("%s an own ship to %s that died: the tip says gone" % [c[0], c[1]], own_tip.contains("is gone"), "('%s')" % own_tip)
	_drop(w)
