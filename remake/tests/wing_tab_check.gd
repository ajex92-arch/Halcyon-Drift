extends Node
## WHAT THIS IS: the check of the hangar's Wing tab, the wing shop's screen (stage 4 part 2, slice 2). With the rule variant
## wing_shop on, the hangar has a fifth tab button, Wing, and its tab shows the pilot's wing places and a card for each hull
## a pilot may buy as a wingman (Squads.WING_HULLS); a click on a hull card buys that wingman and a click on a place that
## holds a docked wingman sells it, both through the human's command door (HumanCmd: buy_wing and sell_wing); a refusal
## shows on the card: a card that cannot be bought is dim and its footer gives the reason (a shortfall in the Ships tab's
## form); the command's own refusal shows as a toast. With the switch off the button is hidden and the tab cannot be opened.
##
## HOW IT WORKS: it reads the new code only by name, through the script (ResourceLoader.exists, then load) and its method
## list, so it parses on a game without the Wing tab and is then red on its own FAIL lines. It needs the real hangar of the
## human's HUD (the row passes --role=pilot --bot=input --force-hud, which leaves the human docked with no hull): it sets the
## wing_shop switch itself (Game.variants), first off and then on, opens the hangar and the Wing tab, clicks a card by
## sending its `pressed` signal, and reads the cards' footers, the pilot's credits and the pilot's wing. It reads no picture
## and uses no timing. Two controls pass on any game (the real Ships tab keeps its cards; Squads.WING_HULLS holds the four
## hulls). EXPECTED_CHECKS is the number of checks the run must make: 2 controls + 1 api + 2 switch + 9 tab = 14. A
## different count is itself a failure, so a check that quietly stops running cannot pass.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --role=pilot --bot=input --force-hud --test=wing_tab_check
##
## HOW TO READ THE OUTPUT: a "wing_tab_check: FAIL <what>" line for each difference, then
## "wing_tab_check: N checks, K failures" (and, only when K is 0, "wing_tab_check: 0 failures").
##
## WHO USES IT: main.gd loads it for --test=wing_tab_check; a check list may run it. It buys and sells a wingman for the
## human pilot and puts the pilot's credits at 1,000, so it is only for this check.

## How many checks one run must make (2 controls + 1 api + 2 switch + 9 tab).
const EXPECTED_CHECKS := 14
## The pilot's credits at the start of the run (enough for any wingman).
const START := 1000.0
## The functions of HangarWing this check needs.
const WING_API := ["build", "refresh_card", "places", "wingman_at", "buy", "sell"]

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0
## The script of HangarWing (null on a game without it).
var _wing: Script = null
## The script of Squads.
var _squads: Script = null
## The Fighter's stock value in whole credits (read by _run()).
var _fighter := 0
## The text of the last toast (set by _on_toast()).
var _toast := ""


## main.gd calls this once, right after the World is built. Run every group, print the verdict and quit.
func setup(w: World) -> void:
	world = w
	if ResourceLoader.exists("res://scripts/ui/hangar_wing.gd"):
		_wing = load("res://scripts/ui/hangar_wing.gd") as Script
	_squads = load("res://scripts/rts/squads.gd") as Script
	Events.toast.connect(_on_toast)
	_run()
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("wing_tab_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("wing_tab_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("wing_tab_check: 0 failures")
	get_tree().quit()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("wing_tab_check: FAIL %s" % what)


## Remember the text of the last toast (the hangar shows a refused command as one).
func _on_toast(text: String) -> void:
	_toast = text


## Find the HUD's hangar, run every group and put the switch and the tab back.
func _run() -> void:
	var hud := get_tree().root.find_child("Hud", true, false) as Hud
	if hud == null or world.human == null:
		print("wing_tab_check: FAIL no HUD or no human seat (the row needs --role=pilot --force-hud)")
		failures += 1
		return
	var was: Variant = Game.variants.get("wing_shop", "off")
	world.human.credits = START
	_fighter = int(floorf(Fit.value(Builds.STOCK["fighter"])))
	hud._open_hangar()
	var hg: Hangar = hud.hangar
	_group_controls(hg)
	_group_api()
	_group_switch(hg)
	_group_tab(hg)
	Game.variants["wing_shop"] = was
	hg._set_tab("Ships")
	hud._close_others(null)


## The two controls, which pass on any game: with the switch off the real Ships tab still has its cards, and the wing
## shop's hulls are the four of Squads.WING_HULLS.
func _group_controls(hg: Hangar) -> void:
	Game.variants["wing_shop"] = "off"
	hg._set_tab("Ships")
	_expect(hg._cards.has("ship:scout") and hg._cards.has("ship:fighter") and hg._cards.has("ship:battlecruiser"), "control ships tab: the real Ships tab lacks a card of scout, fighter or battlecruiser")
	_expect(Squads.WING_HULLS.size() == 4 and Squads.WING_HULLS.has("fighter"), "control wing hulls: %s" % str(Squads.WING_HULLS))


## Group (a), 1 check: HangarWing has the functions the tab is made of and Squads has shop_on().
func _group_api() -> void:
	var missing: Array = []
	for fn: String in WING_API:
		if not _has(_wing, fn):
			missing.append("HangarWing." + fn)
	if not _has(_squads, "shop_on"):
		missing.append("Squads.shop_on")
	_expect(missing.is_empty(), "api: missing %s" % str(missing))


## Group (b), 2 checks: with the switch off the Wing button is hidden and a request for the tab opens the Ships tab; with
## the switch on the button is shown and reads Wing.
func _group_switch(hg: Hangar) -> void:
	Game.variants["wing_shop"] = "off"
	hg._set_tab("Wing")
	var btn := hg.get_node_or_null("Col/Tabs/Wing") as Button
	_expect(hg.tab == "Ships" and btn != null and not btn.visible, "switch off: tab %s, Wing button %s, want Ships and a hidden button" % [hg.tab, _shown(btn)])
	Game.variants["wing_shop"] = "on"
	hg._set_tab("Ships")
	btn = hg.get_node_or_null("Col/Tabs/Wing") as Button
	_expect(btn != null and btn.visible and btn.text == "Wing", "switch on: Wing button %s, want a visible button reading Wing" % _shown(btn))


## Group (c), 9 checks on the Wing tab with the switch on: the tab's cards; the footers; a click on the Fighter card buys the
## wingman; the place card and the other cards after the buy; a click on the place sells it; places() of an empty wing; a
## click with too few credits (the toast and the unchanged credits); the footer's shortfall; and every hull card's footer
## while the mothership is out of action.
func _group_tab(hg: Hangar) -> void:
	var h := world.human
	hg._set_tab("Wing")
	var keys: Array = ["place:0"]
	for hull: String in Squads.WING_HULLS:
		keys.append("wing:" + hull)
	var missing: Array = []
	for k: String in keys:
		if not hg._cards.has(k):
			missing.append(k)
	var stray := 0
	for key: String in hg._cards:
		if key.begins_with("ship:"):
			stray += 1
	_expect(hg.tab == "Wing" and missing.is_empty() and stray == 0 and hg._cards.size() == keys.size(), "tab cards: tab %s, missing %s, %d ship cards, %d cards, want %d" % [hg.tab, str(missing), stray, hg._cards.size(), keys.size()])
	var place := _card(hg, "place:0")
	var scout := _card(hg, "wing:scout")
	var fighter := _card(hg, "wing:fighter")
	var lance := _card(hg, "wing:lance")
	var sf := _foot(scout)
	var ff := _foot(fighter)
	var lf := _foot(lance)
	_expect(sf.begins_with("Free") and ff.begins_with("%d credits" % _fighter) and lf.begins_with("Locked: needs"), "footers: scout [%s], fighter [%s], lance [%s], want Free, %d credits and Locked: needs" % [sf, ff, lf, _fighter])
	var before := h.credits
	if fighter != null:
		fighter.pressed.emit()
	var crew := _crew()
	_expect(h.credits == before - float(_fighter) and crew != null and crew.state == "docked", "click buys: credits %.1f, want %.1f; wingman %s" % [h.credits, before - float(_fighter), _state(crew)])
	hg._refresh()
	var label := String(Ships.HULLS["fighter"]["label"])
	var sub := _sub(place)
	var full := _foot(scout)
	_expect(place != null and not place.disabled and sub.contains(label) and full == Squads.TEXT_WING_FULL, "after the buy: place card %s [%s], scout footer [%s], want an enabled card naming %s and [%s]" % ["none" if place == null else ("dim" if place.disabled else "enabled"), sub, full, label, Squads.TEXT_WING_FULL])
	if place != null:
		place.pressed.emit()
	crew = _crew()
	_expect(h.credits == before and crew == null and _is_disabled(place), "click sells: credits %.1f, want %.1f; wingman %s; place card dim %s, want true" % [h.credits, before, _state(crew), str(_is_disabled(place))])
	var n := -1
	if _has(_wing, "places"):
		n = int(_wing.call("places", world, h))
	_expect(n == 1, "places: %d for an empty wing, want 1" % n)
	h.credits = 10.0
	_toast = ""
	if fighter != null:
		fighter.pressed.emit()
	var short := "Not enough credits (%d short)" % (_fighter - 10)
	_expect(_toast == short and h.credits == 10.0 and _crew() == null, "click refused: toast [%s], credits %.1f, wingman %s, want [%s], 10.0 and none" % [_toast, h.credits, _state(_crew()), short])
	_expect(_foot(fighter).contains("%d short" % (_fighter - 10)), "short footer: fighter footer [%s], want it to say %d short" % [_foot(fighter), _fighter - 10])
	h.credits = START
	var ms := world.mothership(h.team)
	var was_t: float = ms.failure_t
	ms.failure_t = 30.0
	hg._refresh()
	var bad: Array = []
	for hull: String in Squads.WING_HULLS:
		var f := _foot(_card(hg, "wing:" + hull))
		if f != Squads.TEXT_MS_DOWN:
			bad.append("%s [%s]" % [hull, f])
	ms.failure_t = was_t
	hg._refresh()
	_expect(bad.is_empty(), "mothership out of action: footers %s, want [%s] on every hull card" % [str(bad), Squads.TEXT_MS_DOWN])


# --- helpers ----------------------------------------------------------------------------

## True when script `s` (null counts as none) has a function called `fn`.
func _has(s: Script, fn: String) -> bool:
	if s == null:
		return false
	for m: Dictionary in s.get_script_method_list():
		if String(m["name"]) == fn:
			return true
	return false


## The card of the hangar's current tab with key `key`, or null.
func _card(hg: Hangar, key: String) -> CardButton:
	return hg._cards.get(key) as CardButton


## A card's footer text, or "none" for no card.
func _foot(c: CardButton) -> String:
	return c.foot.text if c != null else "none"


## A card's description text, or "none" for no card.
func _sub(c: CardButton) -> String:
	return c.sub.text if c != null else "none"


## True when the card exists and is dim (it ignores clicks).
func _is_disabled(c: CardButton) -> bool:
	return c != null and c.disabled


## The crew of the human pilot's first wingman while it exists, or null.
func _crew() -> PilotProfile:
	var h := world.human
	var lead := Squads.lead_record(world, h.team, h.slot)
	if lead == null:
		return null
	return Squads.crew_of(world, lead)


## A crew's state as text, or "none".
func _state(crew: PilotProfile) -> String:
	return crew.state if crew != null else "none"


## The Wing button's state as text: "none", "hidden" or "visible '<text>'".
func _shown(btn: Button) -> String:
	if btn == null:
		return "none"
	return ("visible '%s'" % btn.text) if btn.visible else "hidden"
