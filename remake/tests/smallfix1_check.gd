extends Node
## WHAT THIS IS: the check of small faults a player can see: the article in the shop's refusal, the open Hangar over the
## hull bar in flight, the income number after a panel and the minute report's line with the fleet sizes.
## HOW IT WORKS: it waits for the HUD and a match being played, then runs the cases of its seat once. Each group of cases
## is one function named in PARTS; a function a build lacks the group of is simply not run. New members of the game are
## looked up by name, so the check also runs (and says FAIL) on a game without them.
## HOW TO RUN IT, once for each seat: godot --headless --path remake --fixed-fps 60 -- --force-hud --seed=7
##   --test=smallfix1_check, with --auto --role=pilot --bot=input --variant=wing_shop:on, or with
##   --auto --role=admiral --bot=input --no-pilots --no-admiral-ai.
## OUTPUT: "REACHED" and "FAIL" lines, then "smallfix1_check: N checks, K failures" (and "0 failures" alone). main.gd
## loads it.

## The case groups of each seat, run in this order when the function exists.
const PARTS := {"pilot": ["_a_cases", "_h_cases"], "admiral": ["_i_cases", "_p_cases", "_f_cases"]}

## The running match (set by setup()).
var world: World
## The HUD, once found.
var hud: Hud
## How many cases were made.
var checks := 0
## How many cases failed.
var fails := 0
## Frames seen so far.
var _seen := 0
## True once the cases have started.
var _started := false
## The most frames outside a pause the check may take. The Admiral's cases need about 22,500 (371 s of match time at 60 a second).
const MAX_FRAMES := 45000
## Frames seen outside a pause, for that limit (i3 waits real time in a pause; a pause that stuck is ended by the runner's wait).
var _frame := 0


## main.gd calls this once, right after the World is built. Stop the minion waves.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.minion_director.next_wave = INF
	get_tree().root.size = Vector2i(1280, 720)


## Wait for the HUD (and, for the Admiral, its command view), then run the cases once.
func _process(_dt: float) -> void:
	if world == null:
		return
	if not get_tree().paused:
		_frame += 1
	if _frame > MAX_FRAMES:
		print("smallfix1_check: FAIL timeout: the cases did not finish")
		get_tree().quit()
		return
	if hud == null:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
	if _started or hud == null or world.phase != "play" or world.human == null:
		return
	if world.human_role == "admiral" and hud.command_view == null:
		return
	_seen += 1
	if _seen < 20:
		return
	_started = true
	_run()


## Run the groups of the seat, print the count and quit.
func _run() -> void:
	var seat := "admiral" if world.human_role == "admiral" else "pilot"
	print("smallfix1_check: seat %s" % seat)
	for part: String in PARTS[seat]:
		if has_method(part):
			await call(part)
	print("smallfix1_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("smallfix1_check: 0 failures")
	get_tree().quit()


## Count one case; print a FAIL line when `ok` is false.
func _expect(ok: bool, id: String, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("smallfix1_check: FAIL %s %s" % [id, what])


## One group's line of numbers from the match.
func _reached(group: String, numbers: String) -> void:
	print("smallfix1_check REACHED %s: %s" % [group, numbers])


## Wait `n` frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


# --- a: "a" and "an" -------------------------------------------------------------------------------

## a1: the refusal of a second item of a category names it with the right article.
func _a_cases() -> void:
	var p := world.human
	var was: Array = p.inventory.duplicate(true)
	var said: Array[String] = []
	for row: Array in [["impl_reflex", "impl_stim"], ["helm_visor", "helm_target"]]:
		for i in p.inventory.size():
			p.inventory[i] = {}
		p.inventory[0] = {"id": row[0], "count": 1}
		said.append(p.gear_blocker(row[1]))
	p.inventory = was
	_expect(said[0] == "You already have an Implant; sell it first", "a1", "a second implant: '%s'" % said[0])
	_expect(said[1] == "You already have a Helmet; sell it first", "a1", "a second helmet: '%s'" % said[1])
	_reached("a", "%s | %s" % [said[0], said[1]])


# --- h: the open Hangar over the hull bar ----------------------------------------------------------

## The window sizes of the Hangar cases.
const SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1366, 657), Vector2i(1920, 1080), Vector2i(2000, 745)]
## The Hangar's tabs.
const TABS: Array[String] = ["Ships", "Parts", "Gear", "Kits", "Wing"]
## h4: docked, the Hangar's rectangle, the list's height and the list's least height as printed on the base (every tab
## has the same), by window size.
const DOCK_RECTS := {
	"1280x720": "[P: (70.0, 136.0), S: (1140.0, 489.0)] 261 240",
	"1366x657": "[P: (70.0, 136.0), S: (1356.0, 489.0)] 261 240",
	"1920x1080": "[P: (70.0, 136.0), S: (1140.0, 489.0)] 261 240",
	"2000x745": "[P: (70.0, 136.0), S: (1792.0, 489.0)] 261 240",
}


## Open the Hangar on `tab` as a player does (shut it, set the tab, open it) and let one frame go by.
func _hangar_at(tab: String) -> void:
	hud._open_hangar()
	hud.hangar._set_tab(tab)
	hud._close_others(null)
	await _frames(3)
	hud._open_hangar()
	await _frames(1)


## Every card of the Hangar's list, in the order they are drawn.
func _cards_of(node: Node, out: Array) -> void:
	for c: Node in node.get_children():
		if c is CardButton and (c as CardButton).is_visible_in_tree():
			out.append(c)
		_cards_of(c, out)


## h4 (docked), h3 (launch and open again), h1 and h2 (in flight).
func _h_cases() -> void:
	var p := world.human
	_expect(p.state == "docked", "h setup", "the pilot starts docked (%s)" % p.state)
	for size: Vector2i in SIZES:
		get_tree().root.size = size
		await _frames(10)
		for tab: String in TABS:
			await _hangar_at(tab)
			await _frames(30)
			var rect := hud.hangar.get_global_rect()
			var got := "%s %.0f %.0f" % [rect, hud.hangar._card_scroll.size.y, hud.hangar._card_scroll.custom_minimum_size.y]
			var key := "%dx%d %s" % [size.x, size.y, tab]
			var base: String = str(DOCK_RECTS.get("%dx%d" % [size.x, size.y], "none"))
			print("smallfix1_check: DOCK %s | %s" % [key, got])
			_expect(hud.hangar.tab == tab, "h4", "%s: the tab is open (%s)" % [key, hud.hangar.tab])
			_expect(base == got, "h4", "%s: docked the rectangle and the list are the base's (%s, the base %s)" % [key, got, base])
	# h3: the Kits tab open, launch, open again at once.
	get_tree().root.size = Vector2i(1280, 720)
	await _frames(10)
	await _hangar_at("Kits")
	await _frames(5)
	hud.hangar.launch()
	hud._open_hangar()
	await _frames(1)
	var limit := get_viewport().get_visible_rect().size.y - HudLayout.GAP - ShipStatus.H
	var end := hud.hangar.get_global_rect().end.y
	_expect(p.state == "flying", "h3", "the pilot launched (%s)" % p.state)
	_expect(hud.hangar.visible and hud.hangar.tab == "Kits", "h3", "the Kits tab (%s)" % hud.hangar.tab)
	_expect(not hud.hangar._launch.visible and hud.hangar._card_scroll.custom_minimum_size.y < 200.0, "h3", "the flying look at frame one (Launch shown %s, list least %.0f)" % [hud.hangar._launch.visible, hud.hangar._card_scroll.custom_minimum_size.y])
	_expect(end <= limit + 0.5, "h3", "right at frame one: the Hangar ends %.0f, the readout's top %.0f" % [end, limit])
	_reached("h3", "state %s, Hangar end %.0f, limit %.0f, readout shown %s" % [p.state, end, limit, hud.status.visible])
	await _frames(20)
	# h1: in flight, every size and tab, at frame one.
	for size: Vector2i in SIZES:
		get_tree().root.size = size
		hud._close_others(null)
		await _frames(10)
		for tab: String in TABS:
			await _hangar_at(tab)
			var rect := hud.hangar.get_global_rect()
			var top := hud.status.get_global_rect().position.y
			var key := "%dx%d %s" % [size.x, size.y, tab]
			print("smallfix1_check: FLY %s | %s list %.0f, readout top %.0f" % [key, rect, hud.hangar._card_scroll.size.y, top])
			_expect(p.state == "flying" and hud.status.visible and hud.hangar.tab == tab, "h1", "%s: flying with the readout and the tab (%s, %s, %s)" % [key, p.state, hud.status.visible, hud.hangar.tab])
			_expect(rect.end.y <= top + 0.5, "h1", "%s: the Hangar ends %.0f, the readout's top is %.0f" % [key, rect.end.y, top])
			# h2: the last card of the tab can be scrolled whole into the list.
			await _frames(8)
			var cards: Array = []
			_cards_of(hud.hangar._content, cards)
			_expect(cards.size() > 0, "h2", "%s: the tab has cards" % key)
			if cards.is_empty():
				continue
			var last: Control = cards.back()
			hud.hangar._card_scroll.ensure_control_visible(last)
			await _frames(3)
			var view := hud.hangar._card_scroll.get_global_rect()
			_expect(view.grow(1.0).encloses(last.get_global_rect()), "h2", "%s: the last card %s whole in the list %s" % [key, last.get_global_rect(), view])
	hud._close_others(null)


# --- i: the income number --------------------------------------------------------------------------

## The test's own income history: [match time, ore gained] for each tick.
var _log: Array = []
## The treasury at the last tick the test looked at.
var _money := 0.0
## The spent total at that tick.
var _spent := 0.0
## The last tick looked at.
var _tick := -1
## True while the test keeps its own history and adds its 10 ore a second.
var _keeping := false
## Ore added in one tick.
var _spike := 0.0
## The match time of the next whole-second look.
var _next := 0.0


## The test's own sum: add 10 ore a second in equal parts and note what treasury plus spent gained.
func _physics_process(_dt: float) -> void:
	if not _keeping or world.tick_count == _tick:
		return
	_tick = world.tick_count
	var ts: TeamState = world.teams[world.human_team]
	ts.treasury += 10.0 / 60.0 + _spike
	_spike = 0.0
	_log.append([world.time, ts.treasury - _money + ts.spent - _spent])
	_money = ts.treasury
	_spent = ts.spent


## Is the strip's number right: the last 60 s summed, give or take what was earned within half a second of 60 s ago and in the
## last half second? The strip stamps ore when it samples (four times a second), so ore a little over 60 s old can still be in it.
func _income_right() -> Dictionary:
	var now := world.time
	var sum := 0.0
	var edge := 0.0
	for e: Array in _log:
		var age := now - float(e[0])
		if age > 60.5:
			continue
		if age <= 60.0:
			sum += float(e[1])
		if age >= 59.5 or age <= 0.5:
			edge += float(e[1])
	var rate := 60.0 / maxf(1.0, minf(60.0, now))
	var want := maxf(0.0, sum) * rate
	var shown: float = hud.command_view.strip.income
	return {"ok": absf(shown - want) <= absf(edge) * rate + 0.5, "text": "strip %.1f, the test's %.1f, allowance %.1f" % [shown, want, absf(edge) * rate]}


## Run to match time `until`, looking once a second; the looks that are wrong go into `bad`.
func _watch(until: float, bad: Array) -> void:
	while world.time < until:
		await get_tree().physics_frame
		if world.time >= _next:
			_next = floorf(world.time) + 1.0
			var r := _income_right()
			if not r["ok"]:
				bad.append("%.0f s: %s" % [world.time, r["text"]])


## One look, printed and counted.
func _look(id: String, what: String) -> void:
	var r := _income_right()
	print("smallfix1_check: INCOME %s %s at %.1f s: %s" % [id, what, world.time, r["text"]])
	_expect(r["ok"], id, "%s: %s" % [what, r["text"]])


## i1 (40 s hidden under the Help) and i2 (200 s hidden, ore in one tick, the queue's waits).
func _i_cases() -> void:
	var ts: TeamState = world.teams[world.human_team]
	var view := hud.command_view
	hud._close_others(null)
	await _frames(3)
	_money = ts.treasury
	_spent = ts.spent
	_keeping = true
	# The warm up: the test's history fills the 60 s window, so only the look at its end counts.
	var warm: Array = []
	await _watch(world.time + 61.0, warm)
	var warmed := _income_right()
	_expect(view.is_showing() and warmed["ok"], "i1", "after the warm up the view shows and the number is right (%s)" % warmed["text"])
	var bad: Array = []
	await _frames(1)
	hud._toggle_help()
	await _frames(1)
	var hidden := not view.is_showing()
	await _watch(world.time + 40.0, bad)
	await _frames(1)
	hud._toggle_help()
	await _frames(1)
	_look("i1", "at frame one after closing")
	await _watch(world.time + 70.0, bad)
	_expect(hidden and bad.is_empty(), "i1", "right at every second, also while hidden (%d wrong, first %s)" % [bad.size(), str(bad.slice(0, 3))])
	_reached("i1", "hidden %s, match time %.1f, %d ticks kept, treasury %.0f" % [hidden, world.time, _log.size(), ts.treasury])
	# i2
	await _frames(1)
	hud._toggle_help()
	var from := world.time
	var quiet: Array = []
	await _watch(from + 199.0, quiet)
	_spike = 300.0
	await _watch(from + 200.0, quiet)
	_expect(quiet.is_empty(), "i2", "right at every second of the 200 s hidden (%d wrong, first %s)" % [quiet.size(), str(quiet.slice(0, 3))])
	var prod := ts.production
	prod.items.clear()
	var item: Dictionary = prod.add_ship("fighter", 3)
	item["price"] = int(ts.treasury) + 5000
	await _frames(1)
	hud._toggle_help()
	await _frames(1)
	_look("i2", "at frame one after 200 s hidden and 300 ore in one tick")
	await _frames(30)
	_look("i2", "half a second later")
	view.prod.set_folded(false)
	view.refresh()
	var unpaid := 0.0
	for it: Dictionary in prod.items:
		if not bool(it["started"]):
			unpaid += float(it["price"])
	var income: float = view.strip.income
	var strip_text: String = (view.strip._b["list"] as Button).text
	var want := "Queue short %s  about %s" % [Util.money(unpaid - ts.treasury), Util.clock((unpaid - ts.treasury) / maxf(0.5001, income) * 60.0)]
	_expect(strip_text == want, "i2", "the strip's wait is what is missing divided by the number ('%s', wanted '%s')" % [strip_text, want])
	var row_want := "needs %s funds in %s" % [Util.money(float(item["need"])), Util.clock(float(item["need"]) / maxf(0.01, income / 60.0))]
	var seen: Array[String] = []
	for l: Node in view.prod.find_children("*", "Label", true, false):
		if (l as Label).text.contains("funds in"):
			seen.append((l as Label).text)
	_expect(seen.has(row_want), "i2", "the production panel's wait ('%s', wanted '%s')" % [", ".join(seen), row_want])
	_reached("i2", "%s | row %s | why %s, unpaid %.0f, treasury %.0f" % [strip_text, ", ".join(seen), item["why"], unpaid, ts.treasury])
	_keeping = false
	prod.items.clear()


# --- p: the pause behind a panel -------------------------------------------------------------------

## i3: with the pause menu up (a big panel, the tree paused) for 3 seconds of real time, the strip takes no sample, and the
## income shown after it is the one shown before it.
func _p_cases() -> void:
	var view := hud.command_view
	hud._close_others(null)
	await _frames(30)
	var shown: float = view.strip.income
	hud._toggle_pause_menu()
	await _frames(2)
	var held := get_tree().paused and not view.is_showing()
	var kept: int = view.strip._earn.size()
	var from := Time.get_ticks_msec()
	while Time.get_ticks_msec() - from < 3000:
		await get_tree().process_frame
	var after: int = view.strip._earn.size()
	hud._toggle_pause_menu()
	await _frames(1)
	var back: float = view.strip.income
	_expect(held and view.is_showing() and not get_tree().paused, "i3", "the pause menu held the match with the view hidden, then gave it back (%s)" % held)
	_expect(after == kept, "i3", "no sample while paused (%d samples before the 3 s, %d after)" % [kept, after])
	_expect(absf(back - shown) <= maxf(1.0, shown * 0.03), "i3", "the income after the pause is the one before it (%.1f, before %.1f)" % [back, shown])
	_reached("i3", "samples %d then %d, income %.1f then %.1f" % [kept, after, shown, back])


# --- f: the fleet line -----------------------------------------------------------------------------

## f1: with a squadron docked, the report's FLEET line counts the Admiral's ships in space and aboard, counted by hand.
func _f_cases() -> void:
	var rounds := 0
	while FleetFill.apply(world) > 0 and rounds < 6:
		rounds += 1
	await _frames(3)
	var picked: Squad = null
	for rec: Squad in RtsSelect.our_squads(world, world.human_team):
		if rec.kind == "squadron" and not RtsHulls.is_capital(rec.hull_id):
			picked = rec
			break
	if picked != null:
		for ship: Ship in RtsSelect.ships_of(world, picked):
			DockRefit.dock_ship(world, picked, ship)
		DockRefit.complete_dock(world, picked)
	_expect(picked != null and picked.aboard > 0, "f1 setup", "a squadron is docked (%s aboard)" % (picked.aboard if picked != null else 0))
	var by_hand := [0, 0]
	var aboard := [0, 0]
	var flying := [0, 0]
	for id: int in world.squads:
		var s: Squad = world.squads[id]
		if s == null or s.kind == "wing":
			continue
		for uid: int in s.member_uids:
			if world.by_uid.get(uid) != null:
				flying[s.team] += 1
		aboard[s.team] += s.aboard
	for t in 2:
		by_hand[t] = flying[t] + aboard[t]
	var report: Script = load("res://scripts/main_report.gd")
	var has := report.get_script_method_list().any(func(m: Dictionary) -> bool: return str(m["name"]) == "fleet_line")
	var line: String = str(report.call("fleet_line", world)) if has else ""
	var data: Variant = JSON.parse_string(line.trim_prefix("FLEET ")) if line.begins_with("FLEET ") else null
	var got: Array = [int(data["fleet"][0]), int(data["fleet"][1])] if data != null else []
	_expect(got == by_hand and int(data["s"]) == roundi(world.time) if data != null else false, "f1", "the line '%s', counted by hand %s (in space %s, aboard %s), at %.1f s" % [line, by_hand, flying, aboard, world.time])
	_reached("f1", "%s | by hand %s, in space %s, aboard %s, ships in the world %d" % [line, by_hand, flying, aboard, world.ships.size()])
