extends Node
## WHAT THIS IS: the check of the hangar's Parts tab (stage D of the parts rework): seven of its
## eight cards are dimmed with the note "Being redesigned" and cannot be clicked, the PD Module
## card is the one that can be bought (on corvettes and larger), a part already fitted still reads
## fitted, the tab button reads "Parts", and the slot lines show the utility slots. The seven ids
## are typed in this file as the check's answer. The PD Module's answers are compared with the
## old module list (Modules), never with Parts.
##
## HOW IT WORKS: groups (h) to (k), (n), (o) and (r), and the first two checks of (p), call the pure functions HangarParts.row_state and
## HangarParts.slot_lines with no hangar. Groups (l) and (m), and the last two checks of (p), need the real hangar of the human's
## HUD (the row passes --force-hud): they open the Parts tab and read its cards and tab buttons.
## It compares state, dim, price and reason, never a whole footer, except group (r), which compares the whole answer with the old rule, and the note of a dimmed
## card, which it compares with Parts.RETURNING_NOTE. Groups: (h) the seven returning rows, 70;
## (i) the PD Module row per hull, 10; (j) a fitted dimmed part, 4; (k) the other states, 4;
## (l) the built tab, 9 + 7 + 1 (the core note line) = 17; (m) the four tab buttons, 4; (n) the slot lines per hull, 10;
## (o) the slot lines of fitted parts per hull, 10; (p) no part changes in a repair bay's range (the bay swap is gone, CS2), 4;
## (q) no repair-bay mode in the hangar and no swap command (CS2 S12b1), 2; (r) row_state against the old rule typed in this file, 10 (CS1 D2c).
## EXPECTED_CHECKS is 145; a different count is itself a failure.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --bot=input --force-hud --unlock-all --test=parts_tab_check
##
## HOW TO READ THE OUTPUT: a "parts_tab_check: FAIL <what>" line for each difference, then
## "parts_tab_check: N checks, K failures" (and, only when K is 0, "parts_tab_check: 0 failures").
##
## WHO USES IT: main.gd loads it for --test=parts_tab_check; a check list may run it. It changes
## the human pilot's hull for the tab, so it is only for this check.

## How many checks one run must make (counted from this file: 70 + 10 + 4 + 4 + 17 + 4 + 10 + 10 + 4 + 2 + 10).
const EXPECTED_CHECKS := 145
## The seven parts that are not for sale, typed here as the check's answer.
const SEVEN := ["plating", "engines", "weapons", "shield_booster", "capacitor", "boost_cell", "sensor_suite"]
## The credits of the rows that must not be short.
const PURSE := 100000.0

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0


## main.gd calls this once, right after the World is built. Run every group and quit.
func setup(w: World) -> void:
	world = w
	_group_returning()
	_group_pd()
	_group_fitted()
	_group_states()
	_group_slot_lines()
	_group_slot_fill()
	_group_hangar()
	_group_bay()
	_group_bay_gone()
	_group_old_rule()
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("parts_tab_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("parts_tab_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("parts_tab_check: 0 failures")
	get_tree().quit()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("parts_tab_check: FAIL %s" % what)


## Group (h): 10 hulls x 7 ids = 70 checks. A dimmed row, whatever the hull.
func _group_returning() -> void:
	for hid: String in Ships.ORDER:
		for id: String in SEVEN:
			var r := HangarParts.row_state(hid, [], id, "dock", PURSE, false)
			_expect(r["state"] == "returning" and r["dim"] == true and r["foot"] == Parts.RETURNING_NOTE, "%s on %s: state %s, dim %s, foot '%s'" % [id, hid, r["state"], str(r["dim"]), r["foot"]])


## Group (i): 10 checks. The PD Module row against the old module list.
func _group_pd() -> void:
	for hid: String in Ships.ORDER:
		var r := HangarParts.row_state(hid, [], "pd_module", "dock", PURSE, false)
		var fit := Modules.fit_blocker("pd_module", hid)
		var want := "open" if fit == "" else "blocked"
		_expect(r["state"] == want and r["price"] == Modules.price_for("pd_module", hid) and r["reason"] == fit, "pd_module on %s: state %s (wanted %s), price %.1f, reason '%s' (wanted '%s')" % [hid, r["state"], want, r["price"], r["reason"], fit])


## Group (j): 4 checks. A fitted plating on the fighter and the destroyer: fitted and clickable
## when docked; fitted and dim while flying.
func _group_fitted() -> void:
	for hid: String in ["fighter", "destroyer"]:
		var d := HangarParts.row_state(hid, ["plating"], "plating", "dock", 0.0, false)
		_expect(d["state"] == "fitted" and d["dim"] == false, "docked fitted plating on %s: state %s, dim %s" % [hid, d["state"], str(d["dim"])])
		var f := HangarParts.row_state(hid, ["plating"], "plating", "flying", 0.0, false)
		_expect(f["state"] == "fitted" and f["dim"] == true, "flying fitted plating on %s: state %s, dim %s" % [hid, f["state"], str(f["dim"])])


## Group (k): 4 checks. The other states of the PD Module on the destroyer.
func _group_states() -> void:
	var fitted := HangarParts.row_state("destroyer", ["pd_module"], "pd_module", "dock", 0.0, false)
	_expect(fitted["state"] == "fitted", "a fitted pd_module reads %s" % fitted["state"])
	var full: Array = []
	for id: String in Parts.ORDER:
		if id != "pd_module" and full.size() < Fit.MODULE_SLOTS.size():
			full.append(id)
	var full_row := HangarParts.row_state("destroyer", full, "pd_module", "dock", PURSE, false)
	_expect(full_row["state"] == "blocked", "a full ship's pd_module reads %s" % full_row["state"])
	var short := HangarParts.row_state("destroyer", [], "pd_module", "dock", 1.0, false)
	_expect(short["state"] == "blocked", "a pd_module with 1 credit reads %s" % short["state"])
	var flying := HangarParts.row_state("destroyer", [], "pd_module", "flying", PURSE, false)
	_expect(flying["dim"] == true, "a pd_module while flying has dim %s" % str(flying["dim"]))


## Group (n): 10 checks. The slot lines of every hull: one line per utility slot that its
## data holds, with that slot's kind and size.
func _group_slot_lines() -> void:
	for hid: String in Ships.ORDER:
		var slots: Array = []
		for s: Dictionary in Ships.HULLS[hid]["slots"]:
			if Fit.MODULE_SLOTS.has(String(s["id"])):
				slots.append(s)
		var lines := HangarParts.slot_lines(hid, [])
		var ok := lines.size() == slots.size()
		if ok:
			for i in slots.size():
				var head := "%s slot, size %d: " % [String(slots[i]["kind"]).capitalize(), int(slots[i]["size"])]
				if not String(lines[i]).begins_with(head):
					ok = false
		_expect(ok, "slot lines of %s: %s, wanted %d lines" % [hid, str(lines), slots.size()])


## Group (o): 10 checks. The slot lines of fitted parts on every hull: the first part named
## fills the first utility line and the second part the second, whatever the parts' kinds,
## and a hull with one part shows it on the first line and "empty" on the second. The labels
## are typed here as the check's answer, never read from Parts.
func _group_slot_fill() -> void:
	for hid: String in Ships.ORDER:
		var heads: Array = []
		for sid: String in Fit.MODULE_SLOTS:
			for s: Dictionary in Ships.HULLS[hid]["slots"]:
				if String(s["id"]) == sid:
					heads.append("%s slot, size %d: " % [String(s["kind"]).capitalize(), int(s["size"])])
		var pair: Array = HangarParts.slot_lines(hid, ["plating", "engines"])
		var back: Array = HangarParts.slot_lines(hid, ["engines", "plating"])
		var one: Array = HangarParts.slot_lines(hid, ["pd_module"])
		var ok: bool = heads.size() == 2
		if ok:
			ok = pair == [String(heads[0]) + "Plating", String(heads[1]) + "Engines"]
			ok = ok and back == [String(heads[0]) + "Engines", String(heads[1]) + "Plating"]
			ok = ok and one == [String(heads[0]) + "Point defense", String(heads[1]) + "empty"]
		_expect(ok, "slot lines filled %s: %s %s %s" % [hid, str(pair), str(back), str(one)])


## Group (p): 4 checks (CS2 S12a: the repair-bay swap is gone from the screen). In a repair bay's range ("bay" mode) the
## PD Module card is blocked and dim as in flight, a fitted part there is dim and its footer offers no sale, and the hangar's
## status line offers no swap, in a bay or in flight. The two status lines are read from the real hangar of the human's HUD
## ("nohud" when it is missing).
func _group_bay() -> void:
	var open_row := HangarParts.row_state("destroyer", [], "pd_module", "bay", PURSE, false)
	_expect(open_row["state"] == "blocked" and open_row["dim"] == true, "(p) a pd_module in a bay reads %s, dim %s" % [open_row["state"], str(open_row["dim"])])
	var held_row := HangarParts.row_state("destroyer", ["pd_module"], "pd_module", "bay", PURSE, false)
	var sale_offered: bool = str(held_row["foot"]).contains("sell")
	_expect(held_row["state"] == "fitted" and held_row["dim"] == true and not sale_offered, "(p) a fitted pd_module in a bay reads %s, dim %s, sale offered %s" % [held_row["state"], str(held_row["dim"]), str(sale_offered)])
	var hud := get_tree().root.find_child("Hud", true, false) as Hud
	var bay_text := "nohud"
	var fly_text := "nohud"
	if hud != null and world.human != null:
		bay_text = HangarLaunch.status_text(hud.hangar, "bay")
		fly_text = HangarLaunch.status_text(hud.hangar, "flying")
	_expect(bay_text.begins_with("In flight: dock at the mothership (F) to shop.") and not bay_text.contains("swap"), "(p) the status line in a bay: [%s]" % bay_text)
	_expect(fly_text.begins_with("In flight: dock at the mothership (F) to shop.") and not fly_text.contains("swap"), "(p) the status line in flight: [%s]" % fly_text)


## Group (q): 2 checks (CS2 S12b1: the repair-bay swap is gone, the command half). A pilot flying inside a working repair
## bay of its own team is "flying" to the hangar (mode() has no bay answer), and the human's swap_module command through
## HumanCmd is an unknown command. The flying pilot is a stand-in record put into the real hangar of the human's HUD for one
## mode() call, put back at once ("nohud" when no HUD); the bay is real and anchored; the stand-in leaves world.profiles at the end.
func _group_bay_gone() -> void:
	var hud := get_tree().root.find_child("Hud", true, false) as Hud
	var mode_now := "nohud"
	var in_bay := false
	if hud != null and world.human != null:
		var hg: Hangar = hud.hangar
		var p := PilotProfile.new("bayq", world.human.team, 30 + world.profiles.size(), false)
		p.hull_id = "fighter"
		world.profiles.append(p)
		var at := Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
		var s := world.spawner.spawn_pilot_ship(p, at, 0.0)
		s.controller = null
		p.ship = s
		p.state = "flying"
		var bay := world.spawn_bay(p.team, at)
		bay.state = "anchored"
		bay.velocity = Vector2.ZERO
		bay.global_position = at
		in_bay = world.bay_at(p.team, s.global_position) != null
		var keep: PilotProfile = hg.profile
		hg.profile = p
		mode_now = hg.mode()
		hg.profile = keep
		bay.global_position = Vector2(-5000.0, -5000.0)
		bay.alive = false
		s.global_position = Vector2(-5000.0, -5000.0)
		s.alive = false
		p.ship = null
		p.state = "docked"
		world.profiles.erase(p)
	_expect(in_bay and mode_now == "flying", "(q) a pilot flying inside our repair bay: mode %s, in bay %s" % [mode_now, str(in_bay)])
	var got := HumanCmd.run(world, "swap_module", ["pd_module"])
	_expect(got == "Unknown command swap_module", "(q) the swap_module command: got [%s]" % got)


## Group (r): 10 checks (CS1 D2c). HangarParts.row_state against the rule it had before its size rule was asked of Fit.validate, typed
## below as _old_row_state (the check's answer): for each hull, the PD Module with 4 held lists x 4 modes x 2 purses x 2 pilots (64 asks);
## the answers must be the same in every key. The held lists include two held utility parts, so a card whose size rule were
## decided with the held parts would read a different footer on the four small hulls.
func _group_old_rule() -> void:
	var helds: Array = [[], ["plating"], ["weapons", "sensor_suite"], ["plating", "engines"]]
	var modes: Array = ["dock", "dead", "flying", "bay"]
	var purses: Array = [PURSE, 1.0]
	for hid: String in Ships.ORDER:
		var first_bad := ""
		var asks := 0
		for held: Array in helds:
			for mode: String in modes:
				for purse: float in purses:
					for unpaid: bool in [false, true]:
						asks += 1
						var got: Dictionary = HangarParts.row_state(hid, held, "pd_module", mode, purse, unpaid)
						var want: Dictionary = _old_row_state(hid, held, "pd_module", mode, purse, unpaid)
						if first_bad == "" and str(got) != str(want):
							first_bad = "held %s, %s, purse %s, unpaid %s: got %s, wanted %s" % [str(held), mode, str(purse), str(unpaid), str(got), str(want)]
		_expect(first_bad == "" and asks == 64, "(r) row_state against the old rule on %s: %s (%d asks)" % [hid, first_bad, asks])


## The rule of HangarParts.row_state as it was before its size rule was asked of Fit.validate (CS1 D2c), typed here as the
## check's answer for group (r). It reads Parts.fit_blocker for the size rule, as the old code did.
func _old_row_state(hull: String, mods: Array, id: String, mode: String, credits: float, unpaid: bool) -> Dictionary:
	var price := Parts.price_for(id, hull)
	var pay := 0.0 if unpaid else price
	var out := {"state": "open", "dim": false, "foot": "", "reason": "", "delta": Parts.ROWS[id]["stats"], "price": price, "pay": pay}
	var installed := mods.has(id)
	var editable := mode == "dock" or mode == "dead"
	# Fitted: kept and sellable where parts can be changed, whether or not it is
	# still for sale.
	if installed:
		out["state"] = "fitted"
		out["foot"] = "Installed"
		if editable:
			out["foot"] = "Installed  ·  click to sell for %d" % int(floorf(price * Rules.MODULE_TRADE_IN))
		out["dim"] = not editable
		return out
	# One of the seven dimmed parts: the note alone, no price.
	if not Parts.for_sale(id):
		out["state"] = "returning"
		out["dim"] = true
		out["foot"] = Parts.RETURNING_NOTE
		out["reason"] = Parts.RETURNING_NOTE
		return out
	# For sale: a "blocker" is a reason it can't be fitted ("" = none).
	var blocked := not editable
	var foot := ""
	var fit := Parts.fit_blocker(id, hull)
	if fit != "":
		foot = fit
		out["reason"] = fit
		blocked = true
	elif mods.size() >= Fit.MODULE_SLOTS.size():
		foot = "%d credits  ·  ship already has %d parts" % [int(pay), Fit.MODULE_SLOTS.size()]
		blocked = true
	else:
		# The price (0 for an unlocked pilot), plus the shortfall if we can't pay.
		foot = "%d credits" % int(pay)
		if credits < pay:
			foot += "  ·  %d short" % int(ceil(pay - credits))
			blocked = true
	out["state"] = "blocked" if blocked else "open"
	out["dim"] = blocked
	out["foot"] = foot
	return out


## Groups (l) and (m): 17 + 4 checks on the real hangar (needs --force-hud).
func _group_hangar() -> void:
	var hud := get_tree().root.find_child("Hud", true, false) as Hud
	if hud == null or world.human == null:
		print("parts_tab_check: FAIL no HUD or no human seat (the row needs --role=pilot --force-hud)")
		failures += 1
		return
	var h := world.human
	var hg: Hangar = hud.hangar
	h.hull_id = "destroyer"
	hg._set_tab("Parts")
	var count := 0
	for key: String in hg._cards:
		if key.begins_with("part:"):
			count += 1
	for id: String in Parts.ORDER:
		_expect(hg._cards.has("part:" + id), "the Parts tab has no card part:%s" % id)
	var has_mod := false
	for key: String in hg._cards:
		if key.begins_with("mod:"):
			has_mod = true
	_expect(count == Parts.ORDER.size() and not has_mod, "the Parts tab has %d part: cards, an old mod: key %s" % [count, str(has_mod)])
	var core_note := hg._cards.get("core_note") as Label
	var core_text: String = "" if core_note == null else core_note.text
	print("parts_tab_check: REACHED the core note line [%s]" % core_text)
	var core_in_tab: bool = core_note != null and core_note.get_parent() == hg._content
	_expect(core_in_tab and core_text == "One part per core: engine, reactor, shield, armour.", "(l) the Parts tab core note line reads [%s]" % core_text)
	for id: String in SEVEN:
		var card := hg._cards["part:" + id] as CardButton
		_expect(card.disabled and card.foot.text.begins_with(Parts.RETURNING_NOTE), "the %s card: disabled %s, foot '%s'" % [id, str(card.disabled), card.foot.text])
	var keys := ["Ships", "Parts", "Gear", "Kits"]
	var shown := ["Ships", "Parts", "Pilot Gear", "Kits"]
	for i in 4:
		var b: Button = hg._tab_buttons[i]
		_expect(String(b.name) == keys[i] and b.text == shown[i], "tab button %d: key %s, text '%s'" % [i, String(b.name), b.text])
