extends Node
## WHAT THIS IS: the check of the wing shop's rules (stage 4 part 2, slice 1). A pilot buys a wingman at the
## mothership: the stock build of the Scout, the Fighter, the Lance or the Bomber, for the build's value (the Scout
## free). A pilot has one wingman (the Wing Command research comes in a later slice). A wingman sells back for all it
## cost until its first launch and for half once it has flown. And the refusals: away from the mothership, the
## mothership out of action, a hull that is no wingman, a locked hull, too few credits, a full wing, an empty place
## and a wingman that is out. It buys and sells through the human's command door (HumanCmd, the commands buy_wing
## and sell_wing), the code a recording replays.
##
## HOW IT WORKS: it builds the normal match with no pilots and freezes it (no physics), then makes one pilot record
## of its own (team 0, seat 3, a Fighter, 1,000 credits) and calls HumanCmd._do() for that record, the call that
## HumanCmd.run() makes for the human. It launches the pilot once (World.launch(), so the wingman launches with it)
## and docks both again (World.try_dock()). It reads the wing through Squads (lead_record(), crew_of()) and the
## record's `paid` and `flown` by name (get()), and it writes every answer it expects as text, so the check parses
## on a game without the wing shop and is then red on its own FAIL lines. Three controls pass on any game: the
## Fighter's stock value, an unknown command refused, and a test wing made by Squads.make_wing() (the path of
## --wingmen). It uses no randomness and no timing. EXPECTED_CHECKS is the number of checks the run must make:
## 10 buying + 5 flown + 1 shot down + 6 refusals + 2 switch + 3 controls = 27 (the check turns the wing_shop switch on itself). A different count is itself a failure, so a check that
## quietly stops running cannot pass.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=wing_shop_check
##
## HOW TO READ THE OUTPUT: a "wing_shop_check: FAIL <what>" line for each difference, then
## "wing_shop_check: N checks, K failures" (and, only when K is 0, "wing_shop_check: 0 failures").
##
## WHO USES IT: main.gd loads it for --test=wing_shop_check; a check list may run it. It adds pilot records and
## launches ships into the match it builds, so it is only for this check.

## How many checks one run must make (10 buying + 5 flown + 1 shot down + 6 refusals + 2 switch + 3 controls).
const EXPECTED_CHECKS := 27
## The seat of the check's own pilot record (team 0).
const SEAT := 3
## The record's credits at the start of each group that pays.
const START := 1000.0

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0
## The check's own pilot record (made by _run()).
var _p: PilotProfile = null
## The Fighter's stock value in whole credits (read by _run()).
var _fighter := 0


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	# The wing shop is off by default (Rules.VARIANT_DEFAULTS): the check turns it on for its own run.
	Game.variants["wing_shop"] = "on"
	_run.call_deferred()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("wing_shop_check: FAIL %s" % what)


## Make the pilot record, run every group, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_p = PilotProfile.new("Wing shop check", 0, SEAT, false)
	_p.hull_id = "fighter"
	_p.credits = START
	world.profiles.append(_p)
	_fighter = int(floorf(Fit.value(Builds.STOCK["fighter"])))
	_expect(_fighter == 150, "control fighter value: %d, want 150" % _fighter)
	_group_buy()
	_group_flown()
	_group_shot()
	_group_refusals()
	_group_switch()
	_group_controls()
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("wing_shop_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("wing_shop_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("wing_shop_check: 0 failures")
	get_tree().quit()


## Buying and selling at the dock: a Fighter for its stock value; a second wingman refused (one place); the sale
## before any launch gives back all of it and the crew leaves and a second sale of the same place is refused; the Scout is free and sells for nothing.
func _group_buy() -> void:
	var r := _cmd("buy_wing", ["fighter"])
	_expect(r == "", "buy fighter: answered [%s], want []" % r)
	_expect(_p.credits == START - float(_fighter), "buy fighter pays: credits %.1f, want %.1f" % [_p.credits, START - float(_fighter)])
	var lead := _lead()
	var crew := _crew()
	_expect(lead != null and crew != null and crew.state == "docked" and lead.hull_id == "fighter", "buy fighter wing: lead %s, crew %s" % [str(lead != null), _state(crew)])
	_expect(_field("paid") == str(_fighter) and _field("flown") == "false", "buy fighter paid: paid %s, flown %s, want %d and false" % [_field("paid"), _field("flown"), _fighter])
	r = _cmd("buy_wing", ["scout"])
	_expect(r == "Your wing is full", "full wing: answered [%s], want [Your wing is full]" % r)
	r = _cmd("sell_wing", [0])
	_expect(r == "" and _p.credits == START, "sell before launch: answered [%s], credits %.1f, want [] and %.1f" % [r, _p.credits, START])
	_expect(_lead() != null and _crew() == null, "sold crew gone: lead %s, crew %s" % [str(_lead() != null), _state(_crew())])
	r = _cmd("sell_wing", [0])
	_expect(r == "No wingman in that place" and _p.credits == START, "sell twice: answered [%s], credits %.1f, want [No wingman in that place] and %.1f" % [r, _p.credits, START])
	r = _cmd("buy_wing", ["scout"])
	_expect(r == "" and _p.credits == START and _lead() != null and _lead().hull_id == "scout" and _crew() != null, "buy scout free: answered [%s], credits %.1f, crew %s" % [r, _p.credits, _state(_crew())])
	r = _cmd("sell_wing", [0])
	_expect(r == "" and _p.credits == START and _crew() == null, "sell scout: answered [%s], credits %.1f, crew %s" % [r, _p.credits, _state(_crew())])


## A wingman that has flown sells for half: the pilot buys a Fighter wingman and launches; the wingman launches with
## it and its record says flown; a flying pilot cannot buy; with the pilot docked again the flying wingman cannot be
## sold; docked too, it sells for Ledger.refund(value, true), half the Fighter's value.
func _group_flown() -> void:
	_p.credits = START
	var r := _cmd("buy_wing", ["fighter"])
	_expect(r == "", "buy fighter again: answered [%s], want []" % r)
	var s := world.launch(_p)
	var crew := _crew()
	_expect(s != null and crew != null and crew.state == "flying" and _field("flown") == "true", "launch takes the wingman: ship %s, crew %s, flown %s" % [str(s != null), _state(crew), _field("flown")])
	r = _cmd("buy_wing", ["scout"])
	_expect(r == "Wingmen are bought and sold only at the mothership", "buy while flying: answered [%s]" % r)
	if s != null:
		world.try_dock(s, true)
	r = _cmd("sell_wing", [0])
	_expect(r == "That wingman is not docked", "sell a flying wingman: answered [%s]" % r)
	if crew != null and crew.ship != null:
		world.try_dock(crew.ship, true)
	var before := _p.credits
	r = _cmd("sell_wing", [0])
	var want := before + float(Ledger.refund(_fighter, true))
	_expect(r == "" and _p.credits == want, "sell a flown wingman: answered [%s], credits %.1f, want %.1f" % [r, _p.credits, want])


## A place whose wingman was shot down takes a new purchase: the pilot buys a Fighter wingman, the check marks its record as a
## fight in progress with a stale ship id and erases the crew (as match_rules.gd erases a destroyed wingman's), and the next
## buy fills the place again: a new docked crew, the record docked with no ship ids, paid and flown as for a new buy, and the
## lost wingman's price gone for good (two prices paid). It sells that wingman back at the end, so the wing is empty again.
func _group_shot() -> void:
	_p.credits = START
	var r := _cmd("buy_wing", ["fighter"])
	var lead := _lead()
	var gone := false
	if lead != null:
		lead.state = Squads.STATE_FIGHTING
		lead.member_uids.append(777)
		var old := _crew()
		if old != null:
			world.profiles.erase(old)
		gone = _crew() == null
	r = _cmd("buy_wing", ["fighter"])
	lead = _lead()
	var crew := _crew()
	_expect(gone and r == "" and crew != null and crew.state == "docked" and lead != null and lead.state == Squads.STATE_DOCKED and lead.member_uids.is_empty() and _field("paid") == str(_fighter) and _field("flown") == "false" and _p.credits == START - 2.0 * float(_fighter), "buy after a loss: answered [%s], crew %s, record state %s, ship ids %s, paid %s, credits %.1f" % [r, _state(crew), str(lead.state) if lead != null else "none", str(lead.member_uids) if lead != null else "none", _field("paid"), _p.credits])
	r = _cmd("sell_wing", [0])


## The refusals, in the order buy_wingman() and sell_wingman() check them, and a pilot waiting to respawn, who may shop.
func _group_refusals() -> void:
	_p.credits = START
	var r := _cmd("buy_wing", ["destroyer"])
	_expect(r == "That ship cannot fly as a wingman" and _p.credits == START, "not a wing hull: answered [%s], credits %.1f" % [r, _p.credits])
	r = _cmd("buy_wing", ["lance"])
	var locked := "Locked: needs %s" % Tech.ship_unlock_label("lance")
	_expect(r == locked and _p.credits == START, "locked hull: answered [%s], want [%s], credits %.1f" % [r, locked, _p.credits])
	_p.credits = 10.0
	r = _cmd("buy_wing", ["fighter"])
	var short := "Not enough credits (%d short)" % (_fighter - 10)
	_expect(r == short, "too few credits: answered [%s], want [%s]" % [r, short])
	_p.credits = START
	var ms := world.mothership(0)
	var was: float = ms.failure_t
	ms.failure_t = 30.0
	r = _cmd("buy_wing", ["fighter"])
	ms.failure_t = was
	_expect(r == "No shopping while the mothership is out of action" and _p.credits == START and _crew() == null, "mothership out of action: answered [%s], credits %.1f, wingman %s" % [r, _p.credits, _state(_crew())])
	r = _cmd("sell_wing", [2])
	_expect(r == "No wingman in that place" and _p.credits == START, "empty place: answered [%s], credits %.1f" % [r, _p.credits])
	# A pilot waiting to respawn, as a death leaves it (match_rules.gd: the state "dead", no hull, the respawn timer);
	# shop_blocker() reads only the state.
	var was_t: float = _p.respawn_t
	_p.state = "dead"
	_p.hull_id = ""
	_p.respawn_t = 10.0
	r = _cmd("buy_wing", ["fighter"])
	_p.state = "docked"
	_p.hull_id = "fighter"
	_p.respawn_t = was_t
	_expect(r == "" and _crew() != null, "a pilot waiting to respawn may buy: answered [%s], crew %s" % [r, _state(_crew())])
	# Sell it back, so the group leaves the wing empty (not a check).
	r = _cmd("sell_wing", [0])


## The switch: with wing_shop off both commands answer the closed-shop text and change nothing (the check turns the switch off
## for one command at a time and on again at once). It starts from an empty wing, with credits START, and leaves the wing empty.
func _group_switch() -> void:
	_p.credits = START
	Game.variants["wing_shop"] = "off"
	var r := _cmd("buy_wing", ["fighter"])
	var bought := _crew() != null
	Game.variants["wing_shop"] = "on"
	_expect(r == "The wing shop is closed" and not bought and _p.credits == START, "switch off buy: answered [%s], wingman %s, credits %.1f, want [The wing shop is closed], false and %.1f" % [r, str(bought), _p.credits, START])
	if bought:
		r = _cmd("sell_wing", [0])
	_p.credits = START
	r = _cmd("buy_wing", ["fighter"])
	Game.variants["wing_shop"] = "off"
	var closed := _cmd("sell_wing", [0])
	var kept := _crew() != null
	Game.variants["wing_shop"] = "on"
	_expect(r == "" and closed == "The wing shop is closed" and kept and _p.credits == START - float(_fighter), "switch off sell: bought [%s], sale answered [%s], wingman kept %s, credits %.1f, want [], [The wing shop is closed], true and %.1f" % [r, closed, str(kept), _p.credits, START - float(_fighter)])
	r = _cmd("sell_wing", [0])


## Three controls that pass on any game: the Fighter's stock value (in _run()), an unknown command still refused, and
## a test wing made by Squads.make_wing() (the path of --wingmen) with its two places, both crewed.
func _group_controls() -> void:
	var r := HumanCmd._do(world, _p, "nope", [])
	_expect(r == "Unknown command nope", "control unknown command: answered [%s]" % r)
	var q := PilotProfile.new("Wing test control", 0, 2, false)
	world.profiles.append(q)
	var recs := Squads.make_wing(world, q, PackedStringArray(["fighter", "scout"]))
	_expect(recs.size() == 2 and recs[0].slot_index == 0 and recs[1].slot_index == 1 and recs[1].wing_id == recs[0].id and Squads.crew_of(world, recs[0]) != null and Squads.crew_of(world, recs[1]) != null, "control test wing: %d records" % recs.size())


# --- helpers ----------------------------------------------------------------------------

## Give command `kind` with `args` for the check's pilot record through the human's command door, without the
## recording (HumanCmd._do(), the call HumanCmd.run() makes after its two guards). Returns its answer.
func _cmd(kind: String, args: Array) -> String:
	return HumanCmd._do(world, _p, kind, args)


## The lead record of the check pilot's wing, or null (no wing yet).
func _lead() -> Squad:
	return Squads.lead_record(world, 0, SEAT)


## The crew of the check pilot's first wingman while it exists, or null.
func _crew() -> PilotProfile:
	var lead := _lead()
	return Squads.crew_of(world, lead) if lead != null else null


## The lead record's field `key` as text, read by name so the check parses on a game without it ("<null>" then, and
## "none" when there is no wing).
func _field(key: String) -> String:
	var lead := _lead()
	return str(lead.get(key)) if lead != null else "none"


## A crew's state as text, or "none".
func _state(crew: PilotProfile) -> String:
	return crew.state if crew != null else "none"
