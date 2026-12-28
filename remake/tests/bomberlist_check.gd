extends Node
## WHAT THIS IS: the check of the two bomber hulls on sale. The Light Bomber and the Heavy Bomber are rows of Ships.HULLS that stay
## out of Ships.ORDER and are listed on the hangar's Ships tab through Ships.HANGAR_LIST. The Light Bomber has a research of its own
## (Strike Torpedoes); the Heavy Bomber opens with Steady Sights.
##
## HOW IT WORKS: setup() runs group A (data and words), group B (the real hangar and message feed of the human's HUD), group C (what
## the two computer Admirals would research next), then group D (each bomber is bought, launched and seen to fire), prints the count
## line and quits. New names are reached by name or behind a guard, so the check parses on a game without them and is then red on its
## own FAIL lines. EXPECTED_CHECKS is the number of checks a run must make: 18 data + 10 hangar + 8 Admiral + 4 launch = 40. A
## different count is itself a failure. The "bomberlist_check: WORD" lines are not checks: they print the words a player reads.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/; never with --speed, which
## changes the game step the guns count in):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --bot=input --force-hud --seed=7 --test=bomberlist_check
##
## HOW TO READ THE OUTPUT: a "bomberlist_check: FAIL <what>" line for each difference, then "bomberlist_check: N checks, K failures"
## (and, only when K is 0, "bomberlist_check: 0 failures").
##
## WHO USES IT: main.gd loads it for --test=bomberlist_check; a check list may run it. It changes the human pilot's hull, purse and
## seat and both teams' research and plan, so it is only for this check.

## How many checks one run must make.
const EXPECTED_CHECKS := 40
## The ten hulls of Ships.ORDER, typed here as the check's answer.
const TEN := ["scout", "fighter", "lance", "bomber", "logistics", "support", "flak", "ion", "destroyer", "battlecruiser"]
## The two hulls the listing puts on sale.
const NEW_HULLS := ["bomber_light", "bomber_heavy"]
## The Light Bomber's own research.
const LANCET := "lancetTorps"
## The credits the human holds for each purchase.
const PURSE := 100000.0
## The physics frames each launched bomber has to fire (10 s at the normal step).
const FIRE_FRAMES := 600

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0


## Flies a launched ship at `goal` and holds the trigger 6 s of every 7.
class Drv extends RefCounted:
	var goal := Vector2.ZERO
	var t := 0.0

	func update(s: Ship, dt: float) -> void:
		t += dt
		s.controls.aim_point = goal
		s.controls.face_point = goal
		s.controls.forward = 1.0
		s.controls.fire = fmod(t, 7.0) < 6.0


## main.gd calls this once, right after the World is built. Run the groups, print the verdict and quit.
func setup(w: World) -> void:
	world = w
	_group_data()
	_group_hangar()
	_group_admirals()
	await _group_launch()
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("bomberlist_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("bomberlist_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("bomberlist_check: 0 failures")
	get_tree().quit()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("bomberlist_check: FAIL %s" % what)


## Group A: 18 checks, no hangar. The list and three controls, the unlock research of each hull, the stock builds, the name clash,
## the new research row and the words, the short names and the board's "Unlocks:" lines.
func _group_data() -> void:
	var consts: Dictionary = (load("res://scripts/data/ships.gd") as Script).get_script_constant_map()
	var listed: Array = consts.get("HANGAR_LIST", [])
	var want_list: Array = TEN + NEW_HULLS
	_expect(str(listed) == str(want_list), "list: HANGAR_LIST is %s, want %s" % [str(listed), str(want_list)])
	_expect(str(Ships.ORDER) == str(TEN), "control ORDER: Ships.ORDER is %s, want the ten hulls it was" % str(Ships.ORDER))
	var named: String = str(Ships.HULL_PREF) + str(Ships.WISH_CALL) + str(Ships.WISH_LATE_FIRST) + str(Ships.WISH_CALL_FIRST) + str(Ships.TEST_WING) + str(Ships.MOD_PREF.keys()) + str(RtsHulls.FRIGATE_PAIR) + str(RtsHulls.CORVETTE_PAIR) + str(RtsHulls.SPECIAL_PAIR) + str(Builds.TEMPLATES) + str(Builds.CPU_TEMPLATES) + str(Ships.WING_HULLS) + str(Ships.JUNGLE_CORVETTES)
	_expect(not named.contains("bomber_light"), "control computer lists light: computer pilots now buy it; revisit the rule that only matches with a human pilot research Strike Torpedoes")
	_expect(not named.contains("bomber_heavy"), "control computer lists heavy: a computer list names the Heavy Bomber")
	var light_needs := Tech.ship_unlock_label("bomber_light")
	_expect(light_needs == "Strike Torpedoes research", "unlock light: the Light Bomber needs [%s], want [Strike Torpedoes research]" % light_needs)
	var heavy_needs := Tech.ship_unlock_label("bomber_heavy")
	_expect(heavy_needs == "Steady Sights research", "unlock heavy: the Heavy Bomber needs [%s], want [Steady Sights research]" % heavy_needs)
	var fac := {"fighter": true}
	var shut := not Tech.ship_unlocked("bomber_light", fac, {}) and not Tech.ship_unlocked("bomber_heavy", fac, {})
	var own := Tech.ship_unlocked("bomber_light", fac, {LANCET: true}) and not Tech.ship_unlocked("bomber_light", fac, {"fusionBombs": true, "improvedBombs": true})
	var heavy_open := Tech.ship_unlocked("bomber_heavy", fac, {"improvedBombs": true})
	_expect(shut and own and heavy_open, "unlock open: shut at the start %s, the light with its own research only %s, the heavy with Steady Sights %s" % [str(shut), str(own), str(heavy_open)])
	var light_stock := _stock_problem("bomber_light")
	_expect(light_stock == "", "stock bomber_light: %s" % light_stock)
	var heavy_stock := _stock_problem("bomber_heavy")
	_expect(heavy_stock == "", "stock bomber_heavy: %s" % heavy_stock)
	var hull_name := String(Ships.HULLS["bomber_light"]["label"])
	var minion_name := String(Minions.TYPES["bomber"]["label"])
	var torp_name := String(Weapons.WEAPONS["m_torp"]["label"])
	_expect(minion_name != hull_name and not torp_name.contains(hull_name), "name clash: the minion is [%s] and its torpedo [%s], the hull [%s]" % [minion_name, torp_name, hull_name])
	var row: Dictionary = Tech.TECHS.get(LANCET, {})
	var row_ok: bool = not row.is_empty() and Tech.ORDER[0] == LANCET and row["label"] == "Strike Torpedoes" and row["column"] == "fighter" and (row["req"] as Array).is_empty() and float(row["cost"]) == 250.0 and float(row["time"]) == 20.0 and str(row["effect"]) == str({"unlock_ship": "bomber_light"})
	_expect(row_ok, "research row: first in the order is [%s], the row is %s" % [str(Tech.ORDER[0]), str(row)])
	var words := "%s|%s|%s" % [str(row.get("blurb", "")), str(Tech.TECHS["fusionBombs"]["blurb"]), str(Tech.TECHS["improvedBombs"]["blurb"])]
	_expect(words == "Unlocks the Light Bomber.|Unlocks the Bomber.|The Bomber's fan closes faster: tight in 2 s instead of 3 s. Unlocks the Heavy Bomber.", "research words: [%s]" % words)
	var short_light := Formations.short_hull("bomber_light")
	_expect(short_light == "Light Bomber", "short name light: [%s], want [Light Bomber]" % short_light)
	var short_heavy := Formations.short_hull("bomber_heavy")
	_expect(short_heavy == "Heavy Bomber", "short name heavy: [%s], want [Heavy Bomber]" % short_heavy)
	var effects := load("res://scripts/data/tech_effects.gd") as Script
	var phrases: Array = []
	for m: Dictionary in effects.get_script_method_list():
		if m["name"] == "name_list":
			phrases = [effects.call("name_list", ["A"]), effects.call("name_list", ["A", "B"]), effects.call("name_list", ["A", "B", "C"])]
	_expect(str(phrases) == str(["A", "A and B", "A, B and C"]), "name list: %s" % str(phrases))
	var board_fusion := _unlock_lines("fusionBombs")
	_expect(str(board_fusion) == str(["Unlocks: Bomber"]), "board fusion: %s" % str(board_fusion))
	var board_lancet := _unlock_lines(LANCET)
	_expect(str(board_lancet) == str(["Unlocks: Light Bomber"]), "board lancet: %s" % str(board_lancet))
	var board_heavy := _unlock_lines("improvedBombs")
	_expect(str(board_heavy) == str(["Unlocks: Heavy Bomber"]), "board heavy: %s" % str(board_heavy))
	for id: String in NEW_HULLS:
		print("bomberlist_check: WORD hull %s: [%s] [%s] needs [%s]" % [id, String(Ships.HULLS[id]["label"]), Ships.blurb(id), Tech.ship_unlock_label(id)])
	print("bomberlist_check: WORD minion [%s] and its torpedo [%s]" % [minion_name, torp_name])
	print("bomberlist_check: WORD research [%s] [%s] [%s]" % [String(row.get("label", "")), str(row.get("cost", "")), str(row.get("time", ""))])
	print("bomberlist_check: WORD blurbs [%s]" % words)


## Group B: 10 checks on the real hangar and feed of the human's HUD (the row needs --role=pilot --force-hud): the Ships tab's cards
## and locks, one purchase of each hull after its own research, and the feed's line for the three researches.
func _group_hangar() -> void:
	var hud := get_tree().root.find_child("Hud", true, false) as Hud
	if hud == null or world.human == null:
		print("bomberlist_check: FAIL no HUD or no human seat (the row needs --role=pilot --force-hud)")
		failures += 1
		return
	var h := world.human
	var ts: TeamState = world.teams[h.team]
	var done_was: Dictionary = ts.done.duplicate()
	hud._open_hangar()
	var hg: Hangar = hud.hangar
	_reset(h)
	hg._set_tab("Ships")
	var ids: Array = []
	for key: String in hg._cards:
		if key.begins_with("ship:"):
			ids.append(key.substr(5))
	_expect(ids.size() == 12, "cards count: the Ships tab holds %d ship cards, want 12" % ids.size())
	var old_ids: Array = []
	for cid: String in ids:
		if not NEW_HULLS.has(cid):
			old_ids.append(cid)
	_expect(str(old_ids) == str(TEN), "control cards order: the ten old cards are %s, want the ten hulls of Ships.ORDER in that order" % str(old_ids))
	var foot_light := _foot(hg, "bomber_light")
	_expect(foot_light.begins_with("Locked: needs Strike Torpedoes research"), "cards light locked: the Light Bomber's footer is [%s], want it to start with Locked: needs Strike Torpedoes research" % foot_light)
	var foot_heavy := _foot(hg, "bomber_heavy")
	_expect(foot_heavy.begins_with("Locked: needs Steady Sights research"), "cards heavy locked: the Heavy Bomber's footer is [%s], want it to start with Locked: needs Steady Sights research" % foot_heavy)
	var foot_bomber := _foot(hg, "bomber")
	_expect(foot_bomber.begins_with("Locked: needs Fusion Bombs research"), "control bomber card: the Bomber's footer is [%s], want it to start with Locked: needs Fusion Bombs research" % foot_bomber)
	for id: String in NEW_HULLS:
		print("bomberlist_check: WORD card %s: [%s] footer [%s]" % [id, HangarShips.card_text(id).replace("\n", " / "), _foot(hg, id)])
	h.credits = PURSE
	h.state = "docked" # the shop sells only to a docked (or dead) pilot at a working mothership (Hangar.can_shop)
	ts.done[LANCET] = true
	hg._refresh()
	var price_light := _foot(hg, "bomber_light")
	HangarShips.buy(hg, "bomber_light")
	var got_light := h.hull_id == "bomber_light" and absf(h.credits - (PURSE - 280.0)) < 0.01
	_expect(price_light.begins_with("280 credits") and got_light, "buy light: the card reads [%s], the hull is [%s], the credits %.0f, want 280 credits, bomber_light and %.0f" % [price_light, h.hull_id, h.credits, PURSE - 280.0])
	_reset(h)
	h.credits = PURSE
	ts.done["improvedBombs"] = true
	hg._refresh()
	var price_heavy := _foot(hg, "bomber_heavy")
	HangarShips.buy(hg, "bomber_heavy")
	var got_heavy := h.hull_id == "bomber_heavy" and absf(h.credits - (PURSE - 480.0)) < 0.01
	_expect(price_heavy.begins_with("480 credits") and got_heavy, "buy heavy: the card reads [%s], the hull is [%s], the credits %.0f, want 480 credits, bomber_heavy and %.0f" % [price_heavy, h.hull_id, h.credits, PURSE - 480.0])
	var said_fusion := _feed_line(hud, "fusionBombs")
	_expect(said_fusion == "Research complete: Fusion Bombs. Bomber can now be bought in the hangar.", "feed fusion: [%s]" % said_fusion)
	var said_lancet := _feed_line(hud, LANCET)
	_expect(said_lancet == "Research complete: Strike Torpedoes. Light Bomber can now be bought in the hangar.", "feed lancet: [%s]" % said_lancet)
	var said_heavy := _feed_line(hud, "improvedBombs")
	_expect(said_heavy == "Research complete: Steady Sights. Heavy Bomber can now be bought in the hangar.", "feed heavy: [%s]" % said_heavy)
	print("bomberlist_check: WORD feed [%s] [%s]" % [said_lancet, said_heavy])
	ts.done = done_was
	_reset(h)
	hg._refresh()


## Group C: 8 checks on the two computer Admirals, with no frame in between: the step each would start next, asked the way
## AdmiralAI asks it. With a human pilot seat both take Strike Torpedoes first; without one neither does.
func _group_admirals() -> void:
	if world.human == null or world.admiral_ai[0] == null or world.admiral_ai[1] == null:
		print("bomberlist_check: FAIL no human seat or no two computer Admirals (the row needs --role=pilot)")
		failures += 1
		return
	var kept: Array = []
	for t in 2:
		var ts: TeamState = world.teams[t]
		kept.append({"done": ts.done.duplicate(), "fac": ts.facilities.duplicate(), "over": ts.plan_override, "hook": ts.plan_hook})
		ts.done.clear()
		ts.facilities.erase("research")
		ts.plan_override = []
		ts.plan_hook = Callable()
	var a := _next_id(0, _front(0))
	var b := _next_id(1, _front(1))
	_expect(a == "research" and b == "research", "admirals before module: [%s] and [%s], want [research] twice" % [a, b])
	for t in 2:
		var ts: TeamState = world.teams[t]
		ts.facilities["research"] = true
	a = _next_id(0, _front(0))
	_expect(a == LANCET, "admiral team 0: [%s], want [lancetTorps]" % a)
	b = _next_id(1, _front(1))
	_expect(b == LANCET, "admiral team 1: [%s], want [lancetTorps]" % b)
	for t in 2:
		var ts: TeamState = world.teams[t]
		ts.plan_override = AdmiralPlan.PLAN.duplicate()
		ts.plan_hook = func(_ts: TeamState, plan: Array) -> Array: return plan
	a = _next_id(0, AdmiralProfile.plan_front("attack"))
	b = _next_id(1, AdmiralProfile.plan_front("attack"))
	_expect(a == LANCET and b == LANCET, "admirals override: with a plan override, a plan hook and the attack preset [%s] and [%s], want [lancetTorps] twice" % [a, b])
	for t in 2:
		var ts: TeamState = world.teams[t]
		ts.plan_override = []
		ts.plan_hook = Callable()
		ts.done[LANCET] = true
	a = _next_id(0, _front(0))
	b = _next_id(1, _front(1))
	_expect(a == "fusionBombs" and b == "fusionBombs", "admirals after: [%s] and [%s], want [fusionBombs] twice" % [a, b])
	for t in 2:
		var ts: TeamState = world.teams[t]
		ts.done.clear()
	var role_was := world.human.role
	world.human.role = "admiral"
	a = _next_id(0, _front(0))
	b = _next_id(1, _front(1))
	_expect(a == "fusionBombs" and b == "fusionBombs", "admirals no pilot seat: a human who is only the Admiral gives [%s] and [%s], want [fusionBombs] twice" % [a, b])
	world.human.role = role_was
	var human_was := world.human.is_human
	world.human.is_human = false
	a = _next_id(0, _front(0))
	b = _next_id(1, _front(1))
	_expect(a == "fusionBombs" and b == "fusionBombs", "admirals no human: [%s] and [%s], want [fusionBombs] twice" % [a, b])
	world.human.is_human = human_was
	a = _next_id(0, _front(0))
	b = _next_id(1, _front(1))
	_expect(a == LANCET and b == LANCET, "admirals seat back: asked again [%s] and [%s], want [lancetTorps] twice" % [a, b])
	for t in 2:
		var ts: TeamState = world.teams[t]
		ts.done.clear()
		ts.done.merge(kept[t]["done"])
		ts.facilities.clear()
		ts.facilities.merge(kept[t]["fac"])
		ts.plan_override = kept[t]["over"]
		ts.plan_hook = kept[t]["hook"]


## Group D: 4 checks. Each bomber is bought with only the research that opens it, launched through World.launch, flown at the enemy
## mothership with the trigger held, and the most of its own torpedoes in the air at once is counted.
func _group_launch() -> void:
	var hud := get_tree().root.find_child("Hud", true, false) as Hud
	if hud == null or world.human == null:
		print("bomberlist_check: FAIL no HUD or no human seat for the launches")
		failures += 1
		return
	while world.time < 2.0:
		await get_tree().physics_frame
	var h := world.human
	var ts: TeamState = world.teams[h.team]
	var done_was: Dictionary = ts.done.duplicate()
	for pair: Array in [["bomber_light", 1], ["bomber_heavy", 5]]:
		var id: String = pair[0]
		var want: int = pair[1]
		ts.done.clear()
		ts.done[LANCET] = true
		ts.done["improvedBombs"] = true
		_reset(h)
		h.state = "docked"
		h.credits = PURSE
		hud._open_hangar()
		var hg: Hangar = hud.hangar
		hg._set_tab("Ships")
		hg._refresh()
		HangarShips.buy(hg, id)
		var s: Ship = world.launch(h)
		var flew := s != null and s.hull_id == id
		_expect(flew, "launch %s: %s" % [id, "no ship" if s == null else "the ship is " + s.hull_id])
		var peak := 0
		if s != null:
			var drv := Drv.new()
			drv.goal = world.map.mothership_pos[1 - h.team]
			s.controller = drv
			hg.visible = false
			var frames := 0
			while frames < FIRE_FRAMES and is_instance_valid(s) and s.alive:
				await get_tree().physics_frame
				frames += 1
				var now := 0
				for k: int in world.projectiles.torps:
					if world.projectiles.src_profile[k] == h:
						now += 1
				peak = maxi(peak, now)
			print("bomberlist_check: WORD flight %s: %d frames, torpedoes at most %d" % [id, frames, peak])
			if is_instance_valid(s) and s.alive:
				world.try_dock(s, true)
		_expect(flew and peak == want, "fire %s: at most %d of its torpedoes in the air at once, want %d" % [id, peak, want])
	ts.done.clear()
	ts.done.merge(done_was)


# --- helpers ----------------------------------------------------------------------------

## The id team `t`'s computer Admiral would start next with the steps `front` in front, or "".
func _next_id(t: int, front: Array) -> String:
	var ai: AdmiralAI = world.admiral_ai[t]
	var step: Dictionary = AdmiralPlan.next_step(world.teams[t], ai.profile.i("plan_lookahead"), front)
	return str(step.get("id", ""))


## The front steps of team `t`'s computer Admiral.
func _front(t: int) -> Array:
	var ai: AdmiralAI = world.admiral_ai[t]
	return ai.plan_front


## The board's lines of research `id` that start "Unlocks", or [] for no such research.
func _unlock_lines(id: String) -> Array:
	var out: Array = []
	if not Tech.TECHS.has(id):
		return out
	var ts: TeamState = world.teams[0]
	for l: String in TechEffects.lines(ts, id):
		if l.begins_with("Unlocks"):
			out.append(l)
	return out


## The feed's newest line after the human's team has finished research `id`.
func _feed_line(hud: Hud, id: String) -> String:
	if not Tech.TECHS.has(id):
		return "no research row"
	var ts: TeamState = world.teams[world.human.team]
	ts.done[id] = true
	hud.feed.on_research_done(world.human.team, id)
	return (hud.feed.get_child(hud.feed.get_child_count() - 1) as Label).text


## Put the human's pilot record back to a clean start: the start purse, no hull, no parts.
func _reset(p: PilotProfile) -> void:
	p.credits = Rules.START_CREDITS
	p.hull_id = ""
	p.modules.clear()


## The footer text of hull `id`'s card on hangar `hg`, or "no card".
func _foot(hg: Hangar, id: String) -> String:
	var c := hg._cards.get("ship:" + id) as CardButton
	return "no card" if c == null else c.foot.text


## Why the stock build of hull `id` is not as it must be, or "": it is a row of Builds.STOCK with no parts (a stock build is empty by
## rule), valid, worth the hull's price, and gives the hull's own guns.
func _stock_problem(id: String) -> String:
	if not Builds.STOCK.has(id):
		return "no stock row"
	var b: Dictionary = Builds.STOCK[id]
	if not (b.get("parts", {}) as Dictionary).is_empty():
		return "parts %s, want none (a stock build is empty by rule)" % str(b.get("parts", {}))
	var errs: Array = Fit.validate(b)["errors"]
	if not errs.is_empty():
		return "%d errors" % errs.size()
	var price := float(Ships.HULLS[id]["price"])
	var worth: float = Fit.value(b)
	if worth != price:
		return "worth %s, the price is %s" % [str(worth), str(price)]
	var mounts: Array = Fit.apply(b)["mounts"]
	var own: Array = Ships.HULLS[id]["mounts"]
	if mounts.size() != own.size():
		return "%d guns, the hull has %d" % [mounts.size(), own.size()]
	return ""
