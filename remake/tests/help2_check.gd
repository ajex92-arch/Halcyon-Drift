extends Node
## WHAT THIS IS: the check of the three short How to play pages (The match, Flying, Admiral): their words, the numbers
## and keys filled into them, the lines that follow a rule, their layout, and the browser build's line in the note box.
## HOW IT WORKS: it holds its own copy of the pages' words and builds its own value for each mark from the game's
## constants and key map (never from the panel's marks()). It sets the rules it needs, runs cases c1 to c27 (c12 last:
## it ends the match), puts everything back and saves no setting. New functions are looked up by name, so it also runs
## (and says FAIL) on a game without them. It prints the pages as WORD lines, and as WORD-ALT lines where a rule changes them.
## HOW TO RUN IT, once for each seat: godot --headless --path remake --fixed-fps 60 -- --auto --force-hud --seed=7
##   --test=help2_check, with --role=pilot, or with --role=admiral --bot=input.
## WHO USES IT: main.gd loads it for --test=help2_check; the last line is "help2_check: N checks, K failures" or, when
## K is 0, "help2_check: 0 failures".

## How many cases one run makes, and the pages the check reads.
const EXPECTED := 27
const PAGE_NAMES := ["The match", "Flying", "Admiral"]
## The line of the note box in the browser build.
const ADVICE := "Screenshot missing? Allow automatic downloads for this site in the browser's site settings."
## The introduction above the kill feed legend.
const WANT_INTRO := "Read kills left to right. Attacker → cause → victim. Marks show teams. Pilots hold {k_board} for scores. Admirals open Board → Pilots."
## The lane speed entry of the Flying page, after "Boost".
const WANT_LANE := ["Lane speed", "Well behind your team's front and in the lane, your ship flies up to {ls_mult} as fast along it, without boost. An enemy ship your team can see within {ls_enemy} ends it, and so does taking or dealing damage."]
## The sentences that only the older damage rules add, and the camps that grow (added to "The jungle").
const WANT_FRIGATES := " Bring frigates and capital ships to attack the mothership."
const WANT_BACKDOOR := " Without a friendly minion within {bd_radius} units, pilots deal only {bd_pct}% of normal damage to turrets and posts."
const WANT_GROWS := " Every {grow_min} minutes, up to {grow_until}, dens pay {grow_pay}% more and their ships have {grow_power}% more hull and gun damage. A den in a fight waits until it has rested. After {gank_from} computer junglers may ambush a hurt pilot near a jungle exit."
## The three pages: page -> [heading, paragraph with marks]. The kill feed paragraph is the panel's own marker.
const WANT := {
	"The match": [
		["Destroy the enemy mothership. Protect yours.", "Each side has {pilots} pilots and {admiral} Admiral. The Admiral leads the fleet and can fly too.{surrender} Bring frigates and capital ships to attack the mothership."], ["Pick a lane","Top, Mid and Bottom link the bases. Follow your minions, the free ships in each wave. Let them reach turrets first. The last hit on an enemy minion pays most."], ["Waves and posts","Waves start at {wave_first} and leave every {wave_every}s. Each side starts with {lane_turrets} turrets and a defense post per lane. Destroy a post to stop its waves. The Admiral can rebuild it after {post_min} min."], ["Turrets","Hit a ship near its turret and the turret may fire at you. Without a friendly minion within {bd_radius} units, pilots deal only {bd_pct}% of normal damage to turrets and posts."],
		["The jungle", "Rocks block sight. Small ships fit through gaps. Scrap and warning lights mark pirate dens. Kill these pirates, the Scum, for credits."], ["Credits and team funds","Earn credits over time and from kills, assists and ore. Spend them in the Hangar. Guard mining drones for extra pay. Destroy loaded enemy drones to steal ore. Team funds pay for the fleet."], ["Catch-up pay","After {cu_from}, a team that stays far behind for {cu_hold} is paid {cu_base} credits plus {cu_step} a turret behind, up to {cu_cap}, for each enemy turret or repair bay it destroys, at most {cu_max} a match. A pilot who keeps earning carries a Bounty for whoever shoots them down."], ["When you die","You lose your ship and parts. You keep gear and kits. Shop while you wait to respawn. The wait grows over time."],
		["Respawn strain", "If {strain_n} pilots respawn within {strain_win}s, your mothership's guns slow and its shields stop recharging for {strain_time}s. The Admiral doesn't count."], ["Team calls","Tap {k_ping} to mark a spot. A pending request changes this to Accept. Hold for more calls or choose {cant} to decline."], ["Kills and scores",""], ["Difficulty","Enemy income is normal up to Hard. Very hard adds {vh}%. {extreme} From Hard up, enemy pilots turn to evade small ships.{skill}"], ["Pause","{k_pause} pauses or resumes. {k_cancel} closes a tool or view, or clears a selection or target. When nothing is left to close, it opens Pause. Choose Look around to move the camera."],
	],
	"Flying": [
		["Launch and fight", "Pick a ship or take the free Scout. Press {k_dock} to launch. Aim with the mouse. Left-click to fire. Right-click or press {k_special} for your ability, if your ship has one.{jump}"], ["Move","{k_fwd} moves forward. {k_back} brakes, then reverses. {k_left} and {k_right} slide small ships. They turn larger ships unless you hold the brake. Hold {k_lock} to keep your heading. Press {k_assist} to turn flight assist off and glide. Press again to restore it."], ["Boost","Hold {k_boost} and {k_fwd} to boost. This uses energy. Scouts, Fighters, Lance Fighters and Light Bombers can boost. Hold {k_fwd} at top speed in a straight line and the boost starts by itself. In a Fighter at speed, hold {k_boost} with {k_fwd} and {k_back} let go to drift."],
		["Aim", "Fixed guns fire straight ahead. Turrets track your aim as far as they can turn. Point defense fires on its own and can stop torpedoes."], ["Pick a target","Press {target_keys} to mark the visible enemy nearest the cursor. Pick it again for your last visible attacker. {k_cancel} clears the mark. If the target dies, the next visible enemy near the cursor takes its place."], ["Read the rings","Blue bars show shields. The arc shows hull. The triangle shows power. On your target's frame, aim for the shortest or missing shield bar."],
		["Dodge", "A plain triangle marks a Bomber aiming at you. At the screen edge it points to one out of view. Change course. A closing arrow warns of a torpedo. Pink means under {warn_s}s left. A notch points to an off-screen attacker."], ["Shields","An empty shield side exposes your hull. Press {shield_keys} to shift strength to that side. Press again to balance. Avoid hits to recharge."], ["Power","Send power to one system at the cost of the other two. Bigger ships wait longer between changes.\n{k_e1} · Weapons — Fire faster.\n{k_e2} · Shields — Stronger shields. Double shield recharge.\n{k_e3} · Engines — Move and turn faster. Boost costs less.\n{k_e4} · Balanced — Restore normal rates."],
		["Vent", "Shield hits lock up energy. If a hit needs more than you have left, you overload. Press {k_vent} to vent between fights and refill faster. While venting or overloaded, you can steer but lose shields, guns, boost and abilities. Locked energy drains while your shields rest. An overload ends after {ov_min} to {ov_max}s by ship, longer for a heavy hit (at most {ov_cap}s); a Vent ends when the battery is clear."], ["Bomber runs","Fly straight to narrow the spread. Hold fire to charge. You can speed up or brake but can't turn. Release when full to fire. Wait too long and the torpedoes fire on their own.\nRelease early or right-click to cancel for free. {k_special} still works. Torpedoes arm after {arm} units. They bypass shields. Flak and point defense can stop them. Light Bombers fire {light_count}, Bombers {mid_count} and Heavy Bombers {heavy_count}."], ["Wingmen","For pilots. Tap {k_wheel} over an enemy to attack, a large ally to guard or empty space to form up. Hold {k_wheel} or click Wing for more orders. Surviving wingmen return home when you die and relaunch with you."],
		["Repairs and shopping", "{k_kit} uses a kit. Its drone repairs your hull for {kit_s}s or until shot down. Repair bays heal nearby ships. Press {k_dock} near your mothership to dock and repair. Press {k_hangar} to shop.{parts} Gear and kits share {gear_slots} slots."], ["Camera","{k_cam} switches between Follow and Free. Hold {k_center} to center on your ship. Scroll to zoom. In Free, drag with the middle button, use a screen edge or click the minimap. While dead, a pilot can press {k_watch} to watch the next ally. {k_center} restores the view."], ["Turn and stop","The short mark shows where your ship is turning. Dots predict your turn. Four corners show where you would stop at the soonest, with the key that does it beside them. Slow down near rocks. Fast hits hurt.{rocks}"],
	],
	"Admiral": [
		["Lead the fleet", "Guard your mining drones. Choose Build → Fighter to buy a squadron. Choose Base → Research → Research Module to open upgrades."], ["Find your controls","While docked, press {k_board} for the board. Close it for Orders, Build and Base. In flight, {k_board} opens fleet controls. Your ship coasts while the movement keys pan the map. Press {k_board} again to fly."], ["Give an order","Click a ship or drag to select several. Right-click empty space to move, an enemy to attack, an ally to escort or an allied building to defend. Right-click your mothership to retreat and dock."], ["Set a goal","Choose Defend, Escort or Push lane. A plain Move or Attack cancels this goal. Hold pauses it. Stop clears orders and goals."],
		["Build ships", "Order 1–{squad} strike craft or one larger ship. Your fleet has {limit} slots. Orders wait for funds and space. Click a ship in the queue to give it a first order."], ["Queue","Builds take funds and slots when they start. Drag to reorder. Hold to keep progress. Cancel for a full refund. Choose New ships to set a meeting point before ordering."], ["Fund the fleet","Team funds grow over time. You also get {ore_share}% of ore deliveries and rewards for destroying turrets and repair bays. Build mining drones for more ore. Click an ore field to send drones there. A drone without your order stays at the first field it picks."], ["Research","Under Base → Research, build the module named above a locked column. Hover over a card for details. Some ships need both a facility and an upgrade."],
		["Defend lanes", "{defenses} shows lost posts. A lost post stops its waves. After {post_min} min, clear nearby enemies and pay {post_cost} team funds to rebuild. Replace turrets under Base → More → Turret list."], ["Support your pilots","Repair bays stay where they land. Place wards where your team can see. A Waypoint boosts speed, shield recharge and sight for {wp_s}s inside its ring. Press Gather fleet twice to send squadrons there."], ["Siege","Place a waypoint near the enemy mothership to start an assault. Computer pilots can join in or rush home to defend. From {move_from}, dock and choose Base → Move base to bring yours closer."],
		["Fly a ship", "In the Hangar, use your own credits. Press {k_dock} to launch. Tap {k_wheel} to order selected squadrons. Hold for the fleet wheel. With none selected, a tap does nothing and the wheel orders all available squadrons."], ["Fleet wheel","Aim first. Release over an order to send it. Release in the middle or press {k_cancel} to cancel. Click a ship or press its number to queue it. Shift fills the queue. Alt sets repeat."], ["Deputy","The Deputy can spend team funds. After {away_s}s without orders or flight input, it takes over even if help is off. Give an order or fly to regain control."],
	],
}
## With damage_model on a ship dies by function, and three paragraphs say so: heading -> [the words of WANT, the words then].
const WANT_MODEL := {
	"Read the rings": ["The arc shows hull.", "The arc shows ship function."],
	"Shields": ["exposes your hull", "leaves your armour open"],
	"Repairs and shopping": ["repairs your hull for {kit_s}s or until shot down. Repair bays heal nearby ships.", "works on breaches first, or a small ship's cockpit up to half, then engines, guns and armour, for {kit_s}s or until shot down. One breach can take {kits}. Repair bays are faster. Only docking brings crew back."],
}
## The marks that must stand in the raw strings.
const MARK_LIST := ["k_ping", "k_pause", "k_cancel", "k_board", "k_dock", "k_special", "k_fwd", "k_back", "k_left", "k_right", "k_lock", "k_assist", "k_boost", "target_keys", "shield_keys", "k_e1", "k_e2", "k_e3", "k_e4", "k_vent", "k_wheel", "k_kit", "k_hangar", "k_cam", "k_watch", "k_center"]
## The key words that must not be typed into the raw strings.
const TYPED_KEYS := r"\b(W|S|V|Z|R|B|F|C|G|X|H|Tab|Esc|Shift|Ctrl|Caps Lock|Space|Mouse[0-9])\b"

## The running match, the HUD once found, and the help panel's script (for functions looked up by name).
var world: World
var hud: Hud
var panel: Script
## How many cases were made, how many failed, the frames seen, and whether the cases have started.
var checks := 0
var fails := 0
var _seen := 0
var _started := false
## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	panel = load("res://scripts/ui/help_panel.gd") as Script
## Wait for the HUD, then run every case once.
func _process(_dt: float) -> void:
	_seen += 1
	if _seen > 3000:
		print("help2_check: FAIL timeout: the cases did not finish")
		get_tree().quit()
		return
	if hud == null:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
	if not _started and world != null and hud != null and _seen >= 20 and world.phase == "play":
		_started = true
		_run()
## Count one case; print a FAIL line with `what` when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("help2_check: FAIL " + what)
## Wait `n` frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
## Does the help panel's script have a function named `fn`?
func _has(fn: String) -> bool:
	return panel.get_script_method_list().any(func(m: Dictionary) -> bool: return str(m["name"]) == fn)
## The panel's filled form of `text`, or `text` itself on a panel without fill().
func _filled(text: String) -> String:
	return str(panel.call("fill", text)) if _has("fill") else text
## Whole seconds as minutes, a colon, two digits.
func _mss(seconds: float) -> String:
	return "%d:%02d" % [int(seconds / 60.0), int(seconds) % 60]
## A key of both seats: the flight key, and the docked Admiral's own when it differs.
func _both(action: String) -> String:
	var fly := KeyMapText.key_of(action)
	var home := KeyMap.first_key("home", action)
	return fly if home == "" or home == fly else "%s, or %s while docked," % [fly, home]
## Every mark and its value, built from the constants and the key map at this moment.
func _values() -> Dictionary:
	var num := ["zero", "one", "two", "three", "four", "five", "six"]
	var lock: Array = OverloadRules.CLASS_S.values()
	var mult := float(WorldSlipstream.SPEED_MULT)
	var v := {
		"pilots": num[Rules.PILOTS_PER_TEAM], "admiral": num[1], "lane_turrets": num[MapLayout.LANE_SITE_KINDS.size()], "strain_n": num[Rules.STRAIN_RESPAWNS],
		"wave_first": _mss(Minions.FIRST_WAVE), "wave_every": str(int(Rules.tune("wave_interval", Minions.WAVE_INTERVAL))), "post_min": str(int(PostData.REBUILD_TICKS / 3600.0)), "post_cost": str(int(PostData.POST["cost"])), "bd_radius": Util.money(TurretData.BACKDOOR_RADIUS), "bd_pct": str(roundi(TurretData.BACKDOOR_MULT * 100.0)),
		"cu_from": _mss(ComebackDirector.START_TIME), "cu_hold": "a minute" if int(ComebackDirector.HOLD_TIME) == 60 else "%ds" % int(ComebackDirector.HOLD_TIME),
		"cu_base": Util.money(ComebackDirector.STRUCT_BASE), "cu_step": Util.money(ComebackDirector.STRUCT_PER_TURRET), "cu_cap": Util.money(ComebackDirector.STRUCT_CAP), "cu_max": Util.money(ComebackDirector.TEAM_CAP),
		"strain_win": str(int(Rules.STRAIN_WINDOW)), "strain_time": str(int(Rules.STRAIN_TIME)), "vh": str(roundi((Difficulty.VERY_HARD_INCOME - 1.0) * 100.0)),
		"extreme": "Extreme doubles it." if is_equal_approx(Difficulty.EXTREME_INCOME, 2.0) else "Extreme adds %d%%." % roundi((Difficulty.EXTREME_INCOME - 1.0) * 100.0),
		"arm": str(int(Weapons.WEAPONS["torpedo"]["arm"])), "warn_s": str(int(ShipRing.DANGER_SECS)), "ov_min": str(int(lock.min())), "ov_max": str(int(lock.max())), "ov_cap": str(int(OverloadRules.MAX_S)),
		"kit_s": str(int(Structures.KIT_DRONE["duration"])), "parts_max": str(Fit.MODULE_SLOTS.size()), "gear_slots": str(Items.SLOTS),
		"squad": str(RtsHulls.SQUADRON_SIZE), "limit": str(RtsHulls.CAP_IN_FORCE), "wp_s": str(int(Rules.WAYPOINT_TIME)), "ore_share": str(roundi(float(Rules.tune("ore_treasury_share", Rules.ORE_TREASURY_SHARE)) * 100.0)),
		"move_from": _mss(Rules.move_unlock_time()), "away_s": str(int(Absence.AWAY_TICKS / 60.0)),
		"grow_min": str(int(JungleScaleFeature.STEP_SECONDS / 60.0)), "grow_until": _mss(JungleScaleFeature.LAST_STEP * JungleScaleFeature.STEP_SECONDS),
		"grow_pay": str(roundi(JungleScaleFeature.REWARD_PER_5 * 100.0)), "grow_power": str(roundi(JungleScaleFeature.STRENGTH_PER_5 * 100.0)),
		"gank_from": _mss(JungleScaleFeature.GANK_FROM), "ls_mult": "twice" if is_equal_approx(mult, 2.0) else "%s times" % str(mult), "ls_enemy": Util.money(WorldSlipstream.ENEMY_BLOCK),
		"vote_from": str(int(SurrenderFeature.START_TIME / 60.0)), "vote_turrets": str(SurrenderFeature.TURRET_GAP), "vote_kills": str(SurrenderFeature.KILL_GAP),
		"vote_time": str(int(SurrenderFeature.VOTE_TIME)), "vote_window": str(int(SurrenderFeature.KILL_WINDOW / 60.0)), "vote_share": str(roundi(SurrenderFeature.PASS_SHARE * 100.0)), "spool": str(int(RedeployFeature.SPOOL)),
		"k_ping": _both("team_wheel"), "k_hangar": _both("hangar"), "k_cam": _both("center_camera"), "cant": str(PingData.SLICES[3][0]),
		"defenses": "Base → Defenses" if KeyMap.preset_choice("home_layout") == "A" else "Base → More → Defenses",
		"kits": LifePanel.kit_range(),
	}
	for pair: String in "k_pause:pause k_cancel:cancel k_board:admiral_board k_dock:dock k_special:special k_fwd:thrust_forward k_back:thrust_back k_left:strafe_left k_right:strafe_right k_lock:face_lock k_assist:assist_toggle k_boost:boost k_e1:energy_weapons k_e2:energy_shields k_e3:energy_thrusters k_e4:energy_balanced k_vent:vent k_wheel:wheel k_kit:use_kit k_watch:center_camera k_center:center_on_ship".split(" "):
		v[pair.get_slice(":", 0)] = KeyMapText.key_of(pair.get_slice(":", 1))
	for pair: String in "light_count:lancet mid_count:torpedo heavy_count:heavy_salvo".split(" "):
		var n := int(Weapons.WEAPONS[pair.get_slice(":", 1)]["lanes"])
		v[pair.get_slice(":", 0)] = "%d %s" % [n, "torpedo" if n == 1 else "torpedoes"]
	var targets := PackedStringArray()
	for k: String in KeyMap.effective_keys("flying", "target"):
		targets.append("middle-click" if k == "Mouse3" else KeyCodes.display(k))
	v["target_keys"] = "none" if targets.is_empty() else " or ".join(targets)
	var shields := [KeyMapText.key_of("shield_front"), KeyMapText.key_of("shield_rear"), KeyMapText.key_of("shield_left"), KeyMapText.key_of("shield_right")]
	v["shield_keys"] = "an arrow key" if shields == ["Up", "Down", "Left", "Right"] else "%s, %s, %s or %s" % shields
	# The pieces that hold marks of their own are filled before they go in.
	v["surrender"] = " A team that surrenders loses. From {vote_from} min, a team behind by at least {vote_turrets} standing turrets and {vote_kills} recent pilot kills faces a {vote_time}s surrender vote. Only kills in the last {vote_window} min count. At least {vote_share}% must vote yes. Computer votes count. If you are the only human on your team, your No fails the vote. If you do not answer, the computer's votes decide.".format(v) if Game.variant("surrender") == "vote" else ""
	v["jump"] = " With the Hyperspace Module, the Hangar also offers a jump to a friendly turret or repair bay. The jump takes {spool}s.".format(v) if Game.variant("redeploy") == "on" else ""
	var sale: Array = Parts.ORDER.filter(func(id: String) -> bool: return Parts.for_sale(id))
	v["parts"] = ""
	if sale.size() == 1:
		v["parts"] = " One part is on sale: %s%s." % [Parts.ROWS[sale[0]]["label"], ", for corvettes and larger" if int(Parts.ROWS[sale[0]].get("min_size", 0)) > 0 else ""]
	elif sale.size() > 1:
		v["parts"] = " Fit up to %d parts." % Fit.MODULE_SLOTS.size()
	v["rocks"] = " Heavy guns can break some rocks. Ore rocks stay." if MapLayout.ROCKS_BREAKABLE else " You can't break these rocks."
	var has_skill: bool = (load("res://scripts/data/difficulty.gd") as GDScript).get_script_constant_map().has("SKILL_STEP")
	v["skill"] = " They also fly worse on Easy and better from Hard up." if has_skill else ""
	return v
## Is damage_model on for the human's team (the words of WANT_MODEL stand then)?
func _model_on() -> bool:
	return Game.variant_for(Game.human_team, "damage_model") == "on"
## The check's own filled entries of page `page` for the rules as they are now.
func _want(page: String) -> Array:
	var values := _values()
	var out: Array = []
	for e: Array in WANT[page]:
		var heading := str(e[0])
		var text := str(e[1])
		if (heading == "Wingmen" and not Game.test_wing) or (heading == "Catch-up pay" and Game.variant("bounties") == "off"):
			continue
		if Rules.damage_modifiers_removed():
			text = text.replace(WANT_FRIGATES, "").replace(WANT_BACKDOOR, "")
		if _model_on() and WANT_MODEL.has(heading):
			text = text.replace(WANT_MODEL[heading][0], WANT_MODEL[heading][1])
		if heading == "The jungle" and not ["", "off"].has(Game.variant("jungle_scale")):
			text += WANT_GROWS
		out.append([heading, HelpPanel.KILL_FEED_LEGEND if heading == "Kills and scores" else text.format(values)])
		if heading == "Boost" and Game.variant("slipstream") == "on":
			out.append([WANT_LANE[0], str(WANT_LANE[1]).format(values)])
	return out
## The panel's entries of page `page`, without the orders that feature modules add on the Admiral page.
func _own_entries(page: String) -> Array:
	var got: Array = HelpPanel.page_entries(page)
	return got.slice(0, got.size() - CommandOrders.help_entries().size()) if page == "Admiral" else got
## The headings of `entries`.
func _headings(entries: Array) -> Array:
	return entries.map(func(e: Array) -> String: return str(e[0]))
## Every heading and paragraph of page `page`, joined.
func _page_words(page: String) -> String:
	return "\n".join(HelpPanel.page_entries(page).map(func(e: Array) -> String: return "%s\n%s" % [e[0], e[1]]))
## True when every paragraph of the check's page is the panel's; a DIFF line names each that is not.
func _same_words(tag: String, page: String) -> bool:
	var got := _own_entries(page)
	var want := _want(page)
	var ok := got.size() == want.size()
	for w: Array in want:
		if not got.any(func(g: Array) -> bool: return str(g[0]) == str(w[0]) and str(g[1]) == str(w[1])):
			ok = false
			print("help2_check: DIFF %s %s" % [tag, w[0]])
	return ok
## The lines the panel shows now, as "<page> | <heading> | <paragraph>" (the kill intro as its own line).
func _word_lines() -> PackedStringArray:
	var out := PackedStringArray()
	for page: String in PAGE_NAMES:
		for e: Array in HelpPanel.page_entries(page):
			out.append("%s | %s | %s" % [page, e[0], str(e[1]).replace("\n", " / ")])
	out.append("The match | kill intro | %s" % _filled(HelpPanel.KILL_FEED_INTRO))
	return out
## True when no line the panel shows now holds a brace.
func _no_braces() -> bool:
	for line in _word_lines():
		if line.contains("{") or line.contains("}"):
			print("help2_check: DIFF c25 %s" % line.left(120))
			return false
	return true
## Make the window `size`, close the big panels and open How to play.
func _open_help(size: Vector2i) -> bool:
	get_tree().root.size = size
	await _frames(12)
	hud._close_others(null)
	hud._toggle_help()
	await _frames(6)
	return hud.help != null and hud.help.visible
## c16, c18, c19, c20: the panel on screen.
func _screen_cases() -> void:
	var opened: bool = await _open_help(Vector2i(1280, 720))
	var bad16: Array[String] = []
	if opened:
		for b: Button in hud.help._tabs:
			if PAGE_NAMES.has(b.text):
				b.pressed.emit()
				await _frames(3)
				var labels := hud.help.get_node("Col/Scroll/Body").find_children("*", "Label", true, false)
				if labels.is_empty() or (labels[0] as Label).text != str(HelpPanel.page_entries(b.text)[0][0]):
					bad16.append(b.text)
	_expect(opened and bad16.is_empty(), "c16 tabs: opened %s, wrong %s" % [opened, str(bad16)])
	var bad18: Array[String] = []
	var bad19: Array[String] = []
	for size: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		var up: bool = await _open_help(size)
		if not up:
			bad18.append("not open")
			bad19.append("not open")
			continue
		for page: String in PAGE_NAMES:
			hud.help._show(page)
			await _frames(3)
			var body := hud.help.get_node("Col/Scroll/Body") as Control
			for n: Node in body.find_children("*", "Label", true, false):
				var l := n as Label
				if l.size.x > body.size.x + 0.5 or l.get_minimum_size().y > l.size.y + 0.5 or l.get_visible_line_count() < l.get_line_count():
					bad18.append("%dx%d %s: %s" % [size.x, size.y, page, l.text.left(30)])
			if size.x == 1280:
				var bottom := (hud.help.get_node("Col/Scroll") as Control).get_global_rect().end.y
				for i in 2:
					if (body.get_child(0).get_child(i) as Control).get_global_rect().end.y > bottom + 0.5:
						bad19.append(page)
	_expect(bad18.is_empty(), "c18 cut labels: %s" % str(bad18.slice(0, 4)))
	_expect(bad19.is_empty(), "c19 first entry below the fold: %s" % str(bad19))
	var intro := WANT_INTRO.format(_values())
	var same := 0
	var views := 0
	var names := 0
	var shown: bool = await _open_help(Vector2i(1280, 720))
	if shown:
		hud.help._show("The match")
		await _frames(3)
		for row: Node in hud.help.get_node("Col/Scroll/Body").get_children():
			if row.get_child_count() == 0 or not row.get_child(0) is Label or (row.get_child(0) as Label).text != "Kills and scores":
				continue
			same = row.get_children().filter(func(c: Node) -> bool: return c is Label and (c as Label).text == intro).size()
			for n: Node in row.find_children("*", "", true, false):
				views += 1 if n is KillIcons.View else 0
				names += 1 if n is KillIcons.NameTag else 0
	_expect(same == 1 and views == KillIcons.COUNT + 1 and names == 1, "c20 kills: intro %d, icons %d, name tags %d" % [same, views, names])
	hud._close_others(null)
## c27: the note box in the browser build and outside it. The boxes are the check's own and are never opened.
func _note_box_case() -> String:
	var scene := load("res://scenes/ui/note_box.tscn") as PackedScene
	var had := Game.options.has("web-sim")
	var was: Variant = Game.options.get("web-sim")
	Game.options["web-sim"] = true
	var web := scene.instantiate() as Control
	hud.add_child(web)
	await _frames(3)
	var col := web.get_node("Card/Col")
	var found := col.get_children().filter(func(c: Node) -> bool: return c is Label and (c as Label).text == ADVICE)
	var width := (web.get_node("Card") as Control).get_combined_minimum_size().x
	var good: bool = found.size() == 1 and col.get_child(col.get_child_count() - 1) == found[0] and (found[0] as Label).autowrap_mode == TextServer.AUTOWRAP_OFF and is_equal_approx(width, 640.0)
	web.queue_free()
	Game.options.erase("web-sim")
	var plain := scene.instantiate() as Control
	hud.add_child(plain)
	await _frames(3)
	var said := plain.find_children("*", "Label", true, false).any(func(n: Node) -> bool: return (n as Label).text.contains("automatic downloads"))
	var kids := plain.get_node("Card/Col").get_child_count()
	plain.queue_free()
	if had:
		Game.options["web-sim"] = was
	_expect(good and not said and kids == 3, "c27 note box: web labels %d, card width %.0f, plain says it %s, plain children %d" % [found.size(), width, said, kids])
	return "none" if found.is_empty() else ADVICE
## Every case, the WORD lines, the summary, and everything put back.
func _run() -> void:
	print("help2_check: seat %s" % world.human_role)
	var variants_was := Game.variants.duplicate()
	var wing_was := Game.test_wing
	var rocks_was := MapLayout.ROCKS_BREAKABLE
	var removed_was := Game.damage_modifiers_removed
	for key: String in ["bounties", "slipstream", "jungle_scale", "redeploy"]:
		Game.variants[key] = "on"
	Game.variants["surrender"] = "vote"
	Game.test_wing = true
	MapLayout.ROCKS_BREAKABLE = false
	Game.damage_modifiers_removed = true
	var before := [str(HelpPanel.PAGES), str(HelpPanel.LANE_SPEED_HELP), str(HelpPanel.METER_HELP)]
	for i in 2:
		for page: String in PAGE_NAMES:
			HelpPanel.page_entries(page)
	_word_cases()
	_number_case()
	_raw_case()
	_rule_cases()
	await _screen_cases()
	var note_word: String = await _note_box_case()
	_expect(before == [str(HelpPanel.PAGES), str(HelpPanel.LANE_SPEED_HELP), str(HelpPanel.METER_HELP)], "c26 the constants changed")
	_key_cases()
	_brace_case_and_words(note_word)
	_vote_case()
	Game.variants = variants_was
	Game.test_wing = wing_was
	MapLayout.ROCKS_BREAKABLE = rocks_was
	Game.damage_modifiers_removed = removed_was
	if checks != EXPECTED:
		fails += 1
		print("help2_check: FAIL count: %d cases ran, %d wanted" % [checks, EXPECTED])
	print("help2_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("help2_check: 0 failures")
	get_tree().quit()
## c1 to c7: the pages' headings and words.
func _word_cases() -> void:
	_expect(_headings(HelpPanel.page_entries("The match")) == _headings(_want("The match")), "c1 The match headings: %s" % str(_headings(HelpPanel.page_entries("The match"))))
	_expect(_same_words("c2", "The match"), "c2 The match words")
	_expect(_headings(HelpPanel.page_entries("Flying")) == _headings(_want("Flying")), "c3 Flying headings: %s" % str(_headings(HelpPanel.page_entries("Flying"))))
	_expect(_same_words("c4", "Flying"), "c4 Flying words")
	var admiral := _headings(HelpPanel.page_entries("Admiral"))
	_expect(admiral == _headings(_want("Admiral")) + _headings(CommandOrders.help_entries()), "c5 Admiral headings: %s" % str(admiral))
	_expect(_same_words("c6", "Admiral"), "c6 Admiral words")
	# c7 reads the three pages' own entries and the kill intro only: the rows that CommandOrders.help_entries() adds
	# to the Admiral page are left out (the Bounty order's help line in features/admiral_orders.gd still says
	# "treasury"; the names build mends it on its own branch).
	var all := PackedStringArray([_filled(HelpPanel.KILL_FEED_INTRO)])
	for page: String in PAGE_NAMES:
		for e: Array in _own_entries(page):
			all.append("%s\n%s" % [e[0], e[1]])
	var old_words := RegEx.new()
	old_words.compile(r"(?i)\b(treasury|rally|seat|seats|held|yard|on head)\b")
	var ore := RegEx.new()
	ore.compile(r"\bORE\b")
	var hits: Array[String] = []
	for text in all:
		for rx: RegEx in [old_words, ore]:
			for m in rx.search_all(text):
				hits.append(m.get_string())
	_expect(hits.is_empty(), "c7 old words: %s" % str(hits.slice(0, 12)))
## c8: each number of the table stands on its page as its constant gives it.
func _number_case() -> void:
	var v := _values()
	var pages := {"match": _page_words("The match"), "fly": _page_words("Flying"), "adm": _page_words("Admiral")}
	Game.damage_modifiers_removed = false
	pages["older"] = _page_words("The match")
	Game.damage_modifiers_removed = true
	pages["parts"] = _filled(str(panel.call("parts_line", ["pd_module", "plating"]))) if _has("parts_line") else ""
	var rows := [
		["pilots", "match", "Each side has {pilots} pilots and {admiral} Admiral."], ["lane_turrets", "match", "starts with {lane_turrets} turrets"], ["wave_first", "match", "Waves start at {wave_first} and"], ["wave_every", "match", "leave every {wave_every}s."],
		["post_min", "match", "can rebuild it after {post_min} min."], ["post_min", "adm", "After {post_min} min, clear nearby enemies"], ["post_cost", "adm", "pay {post_cost} team funds to rebuild."], ["bd_radius", "older", "within {bd_radius} units"], ["bd_pct", "older", "only {bd_pct}% of normal damage"], ["cu_from", "match", "After {cu_from}, a team"], ["cu_hold", "match", "far behind for {cu_hold} is paid"], ["cu_base", "match", "is paid {cu_base} credits"], ["cu_step", "match", "plus {cu_step} a turret behind"], ["cu_cap", "match", "up to {cu_cap}, for each"], ["cu_max", "match", "at most {cu_max} a match."], ["strain_n", "match", "If {strain_n} pilots respawn"], ["strain_win", "match", "respawn within {strain_win}s,"], ["strain_time", "match", "stop recharging for {strain_time}s."], ["vh", "match", "Very hard adds {vh}%."], ["extreme", "match", "{extreme}"], ["arm", "fly", "Torpedoes arm after {arm} units."], ["light_count", "fly", "Light Bombers fire {light_count},"], ["mid_count", "fly", ", Bombers {mid_count} and"], ["heavy_count", "fly", "Heavy Bombers {heavy_count}."], ["warn_s", "fly", "under {warn_s}s left."], ["ov_min", "fly", "ends after {ov_min} to"], ["ov_max", "fly", " to {ov_max}s by ship"], ["ov_cap", "fly", "(at most {ov_cap}s)"], ["kit_s", "fly", "armour, for {kit_s}s or until shot down." if _model_on() else "your hull for {kit_s}s"], ["parts_max", "parts", "Fit up to {parts_max} parts."], ["gear_slots", "fly", "Gear and kits share {gear_slots} slots."], ["squad", "adm", "Order 1–{squad} strike craft"], ["limit", "adm", "Your fleet has {limit} slots."], ["ore_share", "adm", "also get {ore_share}% of ore deliveries"], ["wp_s", "adm", "sight for {wp_s}s inside"], ["move_from", "adm", "From {move_from}, dock"], ["away_s", "adm", "After {away_s}s without orders"], ["grow_min", "match", "Every {grow_min} minutes,"], ["grow_until", "match", "up to {grow_until}, dens"], ["grow_pay", "match", "dens pay {grow_pay}% more"], ["grow_power", "match", "have {grow_power}% more hull"], ["gank_from", "match", "After {gank_from} computer junglers"], ["ls_mult", "fly", "up to {ls_mult} as fast"], ["ls_enemy", "fly", "can see within {ls_enemy} ends it"], ["vote_from", "match", "From {vote_from} min, a team behind"], ["vote_turrets", "match", "at least {vote_turrets} standing turrets"], ["vote_kills", "match", "and {vote_kills} recent pilot kills"], ["vote_time", "match", "faces a {vote_time}s surrender vote."], ["vote_window", "match", "in the last {vote_window} min count."], ["vote_share", "match", "At least {vote_share}% must vote yes."], ["spool", "fly", "The jump takes {spool}s."],
	]
	var bad := 0
	for r: Array in rows:
		if not str(pages[r[1]]).contains(str(r[2]).format(v)):
			bad += 1
			print("help2_check: DIFF c8 %s" % r[0])
	if not (is_equal_approx(float(Rules.ENERGY_MODES[2]["regen"]), 2.0) and str(pages["fly"]).contains("Double shield recharge.")):
		bad += 1
		print("help2_check: DIFF c8 double_shield")
	_expect(bad == 0, "c8 numbers: %d not on the page" % bad)
## c17: the raw strings type no key word (the Fleet wheel paragraph excepted) and hold every key mark.
func _raw_case() -> void:
	var raw := PackedStringArray([str(HelpPanel.LANE_SPEED_HELP[0]), str(HelpPanel.LANE_SPEED_HELP[1]), HelpPanel.JUNGLE_GROWS, HelpPanel.KILL_FEED_INTRO])
	var keyed := raw.duplicate()
	for page: String in HelpPanel.PAGES:
		for e: Array in HelpPanel.PAGES[page]:
			raw.append("%s\n%s" % [e[0], e[1]])
			keyed.append(str(e[0]) if str(e[0]) == "Fleet wheel" else "%s\n%s" % [e[0], e[1]])
	var typed := RegEx.new()
	typed.compile(TYPED_KEYS)
	var found: Array[String] = []
	for text in keyed:
		for m in typed.search_all(text):
			if not found.has(m.get_string()):
				found.append(m.get_string())
	var joined := "\n".join(raw)
	var missing := MARK_LIST.filter(func(mark: String) -> bool: return not joined.contains("{%s}" % mark))
	_expect(found.is_empty() and missing.is_empty(), "c17 typed keys %s, missing marks %s" % [str(found), str(missing)])
## c9 to c11, c13 to c15, c21, c22: the lines that follow a rule or a choice.
func _rule_cases() -> void:
	Game.variants["surrender"] = "off"
	var off := _page_words("The match").to_lower()
	Game.variants["surrender"] = "vote"
	var on := _page_words("The match").to_lower()
	_expect(not off.contains("surrender") and not off.contains("vote") and on.contains("surrender") and on.contains("vote"), "c9 surrender off and on")
	Game.variants["bounties"] = "off"
	var paid_off := _headings(HelpPanel.page_entries("The match")).has("Catch-up pay")
	Game.variants["bounties"] = "on"
	var paid_on := _headings(HelpPanel.page_entries("The match")).has("Catch-up pay")
	_expect(not paid_off and paid_on, "c10 bounties: off shows %s, on shows %s" % [paid_off, paid_on])
	MapLayout.ROCKS_BREAKABLE = true
	var breaks := _page_words("Flying")
	MapLayout.ROCKS_BREAKABLE = false
	var stays := _page_words("Flying")
	_expect(breaks.contains("Heavy guns can break some rocks") and stays.contains("You can't break these rocks"), "c11 rocks")
	Game.test_wing = false
	var wing_off := _headings(HelpPanel.page_entries("Flying")).has("Wingmen")
	Game.test_wing = true
	var wing_on := _headings(HelpPanel.page_entries("Flying")).has("Wingmen")
	_expect(not wing_off and wing_on, "c13 wingmen: without a wing %s, with one %s" % [wing_off, wing_on])
	var a := str(panel.call("defenses_path", "A")) if _has("defenses_path") else "none"
	var b := str(panel.call("defenses_path", "B")) if _has("defenses_path") else "none"
	_expect(a == "Base → Defenses" and b == "Base → More → Defenses", "c14 defenses path: A '%s', B '%s'" % [a, b])
	var backdoor := "Without a friendly minion within %s units" % Util.money(TurretData.BACKDOOR_RADIUS)
	Game.damage_modifiers_removed = false
	var older := _page_words("The match")
	Game.damage_modifiers_removed = true
	var today := _page_words("The match")
	_expect(older.contains(backdoor) and older.contains("Bring frigates and capital ships") and not today.contains(backdoor) and not today.contains("Bring frigates and capital ships"), "c15 damage modifiers")
	Game.variants["slipstream"] = "off"
	var lane := _headings(HelpPanel.page_entries("Flying")).has("Lane speed")
	Game.variants["slipstream"] = "on"
	_expect(not lane, "c21 slipstream off shows Lane speed")
	Game.variants["jungle_scale"] = "off"
	var jungle := ""
	for e: Array in HelpPanel.page_entries("The match"):
		if str(e[0]) == "The jungle":
			jungle = str(e[1])
	Game.variants["jungle_scale"] = "on"
	_expect(jungle != "" and not jungle.contains("grow") and not jungle.contains("ambush"), "c22 camps off: '%s'" % jungle.left(80))
## c23, c24: the key and part helpers.
func _key_cases() -> void:
	var over_was := KeyMap.overrides()
	var choice_was := KeyMap.choices()
	var got: Array[String] = ["none", "none", "none"]
	if _has("key_or_docked") and _has("target_keys"):
		KeyMap.replace_state({}, {})
		got[0] = str(panel.call("key_or_docked", "team_wheel"))
		got[2] = str(panel.call("target_keys"))
		KeyMap.replace_state({}, {"home_layout": "A"})
		got[1] = str(panel.call("key_or_docked", "team_wheel"))
		KeyMap.replace_state(over_was, choice_was)
	_expect(got == ["T, or Mouse4 while docked,", "T", "Caps Lock or middle-click"], "c23 keys (B, A, target): %s" % str(got))
	var lines: Array[String] = []
	if _has("parts_line"):
		for ids: Array in [[], ["pd_module"], ["plating"]]:
			lines.append(str(panel.call("parts_line", ids)))
		lines.append(_filled(str(panel.call("parts_line", ["pd_module", "plating"]))))
	var want: Array[String] = ["", " One part is on sale: %s, for corvettes and larger." % Parts.ROWS["pd_module"]["label"], " One part is on sale: Plating.", " Fit up to %d parts." % Fit.MODULE_SLOTS.size()]
	_expect(lines == want, "c24 parts line: %s" % str(lines))
## c25, then the WORD lines in the set-up and the WORD-ALT lines of the four other set-ups.
func _brace_case_and_words(note_word: String) -> void:
	var clean := _no_braces()
	var base := _word_lines()
	for line in base:
		print("WORD " + line)
	print("WORD note box, browser build | " + note_word)
	var over_was := KeyMap.overrides()
	var choice_was := KeyMap.choices()
	for alt: String in ["surrender off", "breakable rocks", "older damage rules", "layout A"]:
		Game.variants["surrender"] = "off" if alt == "surrender off" else "vote"
		MapLayout.ROCKS_BREAKABLE = alt == "breakable rocks"
		Game.damage_modifiers_removed = alt != "older damage rules"
		if alt == "layout A":
			KeyMap.replace_state({}, {"home_layout": "A"})
		clean = _no_braces() and clean
		for line in _word_lines():
			if not base.has(line):
				print("WORD-ALT %s | %s" % [alt, line])
	Game.variants["surrender"] = "vote"
	MapLayout.ROCKS_BREAKABLE = false
	Game.damage_modifiers_removed = true
	KeyMap.replace_state(over_was, choice_was)
	_expect(clean, "c25 a brace is left")
## c12: what the two vote sentences say is true. It runs last (a passed vote ends the match), with no await after it.
func _vote_case() -> void:
	var vote: Object = world.features.get("surrender")
	if vote == null or world.human == null:
		_expect(false, "c12 no surrender module or no human seat")
		return
	var t := world.human.team
	var ai: Array = vote.get("ai_yes")
	vote.call("_open", t)
	ai[t] = int(vote.call("seats_of", t)) - 1
	vote.call("cast_vote", t, false)
	vote.call("_count", t)
	var after_no := world.phase
	vote.call("_open", t)
	ai[t] = int(vote.call("seats_of", t)) - 1
	vote.call("_count", t)
	var after_none := world.phase
	world.phase = "play"
	_expect(after_no == "play" and after_none == "end", "c12 vote: after a No '%s', after no answer '%s'" % [after_no, after_none])
