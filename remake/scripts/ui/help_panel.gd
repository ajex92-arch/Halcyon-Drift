class_name HelpPanel
extends PanelContainer
## WHAT THIS IS: the "How to play" panel (key H), with four pages: The
## match, Flying, Admiral, and Keys (every key of the game, by mode).
##
## HOW IT WORKS: the layout is the scene scenes/ui/help_panel.tscn: a box
## (the "HelpLook" look) holding one column, Col > Head (Title, one button
## per page: TheMatch, Flying, Admiral, Keys, then Close) and Scroll > Body (the
## scrolling area, at least 120 pixels tall: it takes the height that is
## left). Each page button shows its page's name, which is also
## the page's key in PAGES, where all the text lives. _show() fills Body
## with the chosen page: each entry is a heading in the interface's highlight
## colour and a wrapped paragraph, made in code. The paragraphs are short: every
## number and key in them is filled from the code at each showing (page_entries,
## fill, marks). The current page's button is in the highlight colour too. When
## the window's width changes, HudPanels
## calls rebuild() so the paragraphs wrap to the new width.
## The Keys page is not text in PAGES but a table made from the key list (KeyMapText.help_table):
## a block per mode with each action's name, its two keys and, for a key that
## does not work, "unavailable". It follows the player's own key changes. Its
## "Change keys" button sends `change_keys`.
##
## WHO USES IT: HudPanels makes it from scenes/ui/help_panel.tscn (H toggles
## it, through HudInput), hides it when `closed` is sent and opens the Controls
## page when `change_keys` is sent.

## Sent when the player presses "Close (H)".
signal closed
## Sent when the player presses "Change keys" on the Keys page.
signal change_keys

## Added to the "The jungle" paragraph while the "jungle_scale" rule switch is on (draft words).
## DRAFT (the designer's to read): all three sentences.
const JUNGLE_GROWS := " Every {grow_min} minutes, up to {grow_until}, dens pay {grow_pay}% more and their ships have {grow_power}% more hull and gun damage. A den in a fight waits until it has rested. After {gank_from} computer junglers may ambush a hurt pilot near a jungle exit."

## The paragraph of the "The kill feed" entry is a picture, not text: _show() puts KillIcons.legend() (the 17 icons with their
## words and the two gold frames) under the entry's heading and a short introduction, in place of this marker.
const KILL_FEED_LEGEND := "(the icons and frames: KillIcons.legend())"

## The introduction above the kill feed legend.
const KILL_FEED_INTRO := "Read kills left to right. Attacker → cause → victim. Marks show teams. Pilots hold {k_board} for scores. Admirals open Board → Pilots."

## The help text: page name -> list of [heading, paragraph] pairs, shown in
## this order. A word in braces is a mark: fill() puts the number, the key or the
## sentence of the match there (marks()). (The first paragraph of The match and
## "Turrets" read differently while the damage modifiers are removed: see
## PAGES_MODIFIERS_REMOVED.)
const PAGES := {
	"The match": [
		["Destroy the enemy mothership. Protect yours.", "Each side has {pilots} pilots and {admiral} Admiral. The Admiral leads the fleet and can fly too.{surrender} Bring frigates and capital ships to attack the mothership."],
		## DRAFT: the sentence on the last hit.
		["Pick a lane", "Top, Mid and Bottom link the bases. Follow your minions, the free ships in each wave. Let them reach turrets first. The last hit on an enemy minion pays most."],
		["Waves and posts", "Waves start at {wave_first} and leave every {wave_every}s. Each side starts with {lane_turrets} turrets and a defense post per lane. Destroy a post to stop its waves. The Admiral can rebuild it after {post_min} min."],
		["Turrets", "Hit a ship near its turret and the turret may fire at you. Without a friendly minion within {bd_radius} units, pilots deal only {bd_pct}% of normal damage to turrets and posts."],
		["The jungle", "Rocks block sight. Small ships fit through gaps. Scrap and warning lights mark pirate dens. Kill these pirates, the Scum, for credits."],
		["Credits and team funds", "Earn credits over time and from kills, assists and ore. Spend them in the Hangar. Guard mining drones for extra pay. Destroy loaded enemy drones to steal ore. Team funds pay for the fleet."],
		## DRAFT: both sentences of the catch-up pay.
		["Catch-up pay", "After {cu_from}, a team that stays far behind for {cu_hold} is paid {cu_base} credits plus {cu_step} a turret behind, up to {cu_cap}, for each enemy turret or repair bay it destroys, at most {cu_max} a match. A pilot who keeps earning carries a Bounty for whoever shoots them down."],
		["When you die", "You lose your ship and parts. You keep gear and kits. Shop while you wait to respawn. The wait grows over time."],
		["Respawn strain", "If {strain_n} pilots respawn within {strain_win}s, your mothership's guns slow and its shields stop recharging for {strain_time}s. The Admiral doesn't count."],
		["Team calls", "Tap {k_ping} to mark a spot. A pending request changes this to Accept. Hold for more calls or choose {cant} to decline."],
		["Kills and scores", KILL_FEED_LEGEND],
		["Difficulty", "Enemy income is normal up to Hard. Very hard adds {vh}%. {extreme} From Hard up, enemy pilots turn to evade small ships.{skill}"],
		["Pause", "{k_pause} pauses or resumes. {k_cancel} closes a tool or view, or clears a selection or target. When nothing is left to close, it opens Pause. Choose Look around to move the camera."],
	],
	"Flying": [
		["Launch and fight", "Pick a ship or take the free Scout. Press {k_dock} to launch. Aim with the mouse. Left-click to fire. Right-click or press {k_special} for your ability, if your ship has one.{jump}"],
		["Move", "{k_fwd} moves forward. {k_back} brakes, then reverses. {k_left} and {k_right} slide small ships. They turn larger ships unless you hold the brake. Hold {k_lock} to keep your heading. Press {k_assist} to turn flight assist off and glide. Press again to restore it."],
		## DRAFT: the boost that starts by itself and the Fighter's drift.
		["Boost", "Hold {k_boost} and {k_fwd} to boost. This uses energy. Scouts, Fighters, Lance Fighters and Light Bombers can boost. Hold {k_fwd} at top speed in a straight line and the boost starts by itself. In a Fighter at speed, hold {k_boost} with {k_fwd} and {k_back} let go to drift."],
		["Aim", "Fixed guns fire straight ahead. Turrets track your aim as far as they can turn. Point defense fires on its own and can stop torpedoes."],
		["Pick a target", "Press {target_keys} to mark the visible enemy nearest the cursor. Pick it again for your last visible attacker. {k_cancel} clears the mark. If the target dies, the next visible enemy near the cursor takes its place."],
		["Read the rings", "Blue bars show shields. The arc shows hull. The triangle shows power. On your target's frame, aim for the shortest or missing shield bar."],
		## DRAFT: the two sentences on the triangle.
		["Dodge", "A plain triangle marks a Bomber aiming at you. At the screen edge it points to one out of view. Change course. A closing arrow warns of a torpedo. Pink means under {warn_s}s left. A notch points to an off-screen attacker."],
		["Shields", "An empty shield side exposes your hull. Press {shield_keys} to shift strength to that side. Press again to balance. Avoid hits to recharge."],
		["Power", "Send power to one system at the cost of the other two. Bigger ships wait longer between changes.\n{k_e1} · Weapons — Fire faster.\n{k_e2} · Shields — Stronger shields. Double shield recharge.\n{k_e3} · Engines — Move and turn faster. Boost costs less.\n{k_e4} · Balanced — Restore normal rates."],
		## DRAFT: the draining of locked energy and how an overload or a Vent ends.
		["Vent", "Shield hits lock up energy. If a hit needs more than you have left, you overload. Press {k_vent} to vent between fights and refill faster. While venting or overloaded, you can steer but lose shields, guns, boost and abilities. Locked energy drains while your shields rest. An overload ends after {ov_min} to {ov_max}s by ship, longer for a heavy hit (at most {ov_cap}s); a Vent ends when the battery is clear."],
		## DRAFT: the sentence on the torpedo counts.
		["Bomber runs", "Fly straight to narrow the spread. Hold fire to charge. You can speed up or brake but can't turn. Release when full to fire. Wait too long and the torpedoes fire on their own.\nRelease early or right-click to cancel for free. {k_special} still works. Torpedoes arm after {arm} units. They bypass shields. Flak and point defense can stop them. Light Bombers fire {light_count}, Bombers {mid_count} and Heavy Bombers {heavy_count}."],
		## DRAFT: "For pilots."
		["Wingmen", "For pilots. Tap {k_wheel} over an enemy to attack, a large ally to guard or empty space to form up. Hold {k_wheel} or click Wing for more orders. Surviving wingmen return home when you die and relaunch with you."],
		["Repairs and shopping", "{k_kit} uses a kit. Its drone repairs your hull for {kit_s}s or until shot down. Repair bays heal nearby ships. Press {k_dock} near your mothership to dock and repair. Press {k_hangar} to shop.{parts} Gear and kits share {gear_slots} slots."],
		## DRAFT: "While dead, a pilot can press ..."
		["Camera", "{k_cam} switches between Follow and Free. Hold {k_center} to center on your ship. Scroll to zoom. In Free, drag with the middle button, use a screen edge or click the minimap. While dead, a pilot can press {k_watch} to watch the next ally. {k_center} restores the view."],
		["Turn and stop", "The short mark shows where your ship is turning. Dots predict your turn. Four corners show where you would stop at the soonest, with the key that does it beside them. Slow down near rocks. Fast hits hurt.{rocks}"],
	],
	"Admiral": [
		["Lead the fleet", "Guard your mining drones. Choose Build → Fighter to buy a squadron. Choose Base → Research → Research Module to open upgrades."],
		["Find your controls", "While docked, press {k_board} for the board. Close it for Orders, Build and Base. In flight, {k_board} opens fleet controls. Your ship coasts while the movement keys pan the map. Press {k_board} again to fly."],
		["Give an order", "Click a ship or drag to select several. Right-click empty space to move, an enemy to attack, an ally to escort or an allied building to defend. Right-click your mothership to retreat and dock."],
		["Set a goal", "Choose Defend, Escort or Push lane. A plain Move or Attack cancels this goal. Hold pauses it. Stop clears orders and goals."],
		["Build ships", "Order 1–{squad} strike craft or one larger ship. Your fleet has {limit} slots. Orders wait for funds and space. Click a ship in the queue to give it a first order."],
		["Queue", "Builds take funds and slots when they start. Drag to reorder. Hold to keep progress. Cancel for a full refund. Choose New ships to set a meeting point before ordering."],
		["Fund the fleet", "Team funds grow over time. You also get {ore_share}% of ore deliveries and rewards for destroying turrets and repair bays. Build mining drones for more ore. Click an ore field to send drones there. A drone without your order stays at the first field it picks."],
		["Research", "Under Base → Research, build the module named above a locked column. Hover over a card for details. Some ships need both a facility and an upgrade."],
		["Defend lanes", "{defenses} shows lost posts. A lost post stops its waves. After {post_min} min, clear nearby enemies and pay {post_cost} team funds to rebuild. Replace turrets under Base → More → Turret list."],
		["Support your pilots", "Repair bays stay where they land. Place wards where your team can see. A Waypoint boosts speed, shield recharge and sight for {wp_s}s inside its ring. Press Gather fleet twice to send squadrons there."],
		["Siege", "Place a waypoint near the enemy mothership to start an assault. Computer pilots can join in or rush home to defend. From {move_from}, dock and choose Base → Move base to bring yours closer."],
		["Fly a ship", "In the Hangar, use your own credits. Press {k_dock} to launch. Tap {k_wheel} to order selected squadrons. Hold for the fleet wheel. With none selected, a tap does nothing and the wheel orders all available squadrons."],
		["Fleet wheel", "Aim first. Release over an order to send it. Release in the middle or press {k_cancel} to cancel. Click a ship or press its number to queue it. Shift fills the queue. Alt sets repeat."],
		["Deputy", "The Deputy can spend team funds. After {away_s}s without orders or flight input, it takes over even if help is off. Give an order or fly to regain control."],
	],
}

## The lines of PAGES that name a damage modifier, with the words shown
## instead of them while the damage modifiers are removed
## (Rules.damage_modifiers_removed()): heading -> paragraph. _show() swaps
## them in.
## (It shows what page_entries() gives, and page_entries() makes the swap.)
const PAGES_MODIFIERS_REMOVED := {
	"Destroy the enemy mothership. Protect yours.": "Each side has {pilots} pilots and {admiral} Admiral. The Admiral leads the fleet and can fly too.{surrender}",
	"Turrets": "Hit a ship near its turret and the turret may fire at you.",
}

## The display names of the four shield keys while they are untouched: then the Shields paragraph says "an arrow key".
const SHIELD_DEFAULTS: Array[String] = ["Up", "Down", "Left", "Right"]

## The "Flying" page's one entry about the ship function meter, shown only with damage_model "on".
const METER_HELP := ["Ship function", "Your ship readout shows Ship function: how much of your ship still works. At 0% the ship is lost, and you with it. Under it stand Mobility, Firepower and Survival. On the ship picture a dot works, a ring is hurt, a cross is out. More hull from gear or research gives more armour, and hits kill less crew and hurt the cockpit less."]

## The same entry where the match's role panel takes the bottom strip and the three readings are not drawn.
const METER_HELP_BAR := ["Ship function", "Your ship readout shows Ship function: how much of your ship still works. At 0% the ship is lost, and you with it. On the ship picture a dot works, a ring is hurt, a cross is out. More hull from gear or research gives more armour, and hits kill less crew and hurt the cockpit less."]

## The "Flying" page's entry about what else can kill a ship, shown only with damage_model "on" (with the parts off too).
const CREW_HELP := ["Crew, air and cockpit", "Corvettes and larger ships live by their crew. An armour side shot black is a breach: air leaks out, and hits there kill crew. With no air left the crew dies, 1% a second. Dock, or let repair drones seal every breach. The crew of a bought Destroyer or Battlecruiser seals one breach by itself in about a minute. Under 40% crew your ship cannot repair itself. Smaller ships have no crew: you die when the cockpit is out."]


## The sentences that change with damage_model "on": the entry's heading -> [today's words, the words for ships that die by
## function].
const MODEL_WORDS := {
	"Read the rings": ["The arc shows hull.", "The arc shows ship function."],
	"Shields": ["exposes your hull", "leaves your armour open"],
	"Repairs and shopping": ["repairs your hull for {kit_s}s or until shot down. Repair bays heal nearby ships.",
			"works on breaches first, or a small ship's cockpit up to half, then engines, guns and armour, for {kit_s}s or until shot down. One breach can take {kits}. Repair bays are faster. Only docking brings crew back."],
}
## The "Flying" page's entry about leaving a big ship, shown only with damage_model and abandon_ship "on" ({key}: see abandon_help()).
const ABANDON_HELP := ["Abandon ship", "Frigates, Destroyers and Battlecruisers carry one escape Scout. Press {key}: 3 seconds later you leave in it and the ship is lost. At 0% you die with her."]


## ABANDON_HELP with the live key of the action "abandon" in it.
static func abandon_help() -> Array:
	return [ABANDON_HELP[0], str(ABANDON_HELP[1]).replace("{key}", ShipWreck.key_name())]


## The "Flying" page's entry about the ship function meter, [] when no screen shows one: `model` the switch, `parts`
## Rules.parts_on(), `seat` false for a spectator, `strip` false where the three readings are not drawn.
static func meter_help(model: bool, parts: bool, seat: bool, strip: bool) -> Array:
	if not (model and parts and seat):
		return []
	return METER_HELP if strip else METER_HELP_BAR


## The widths (pixels) of the first three columns of a Keys table: the action, the first key and the second key. The note column
## after them takes the width that is left (KEYS_NOTE_MIN at least).
const KEYS_COLUMN_WIDTHS: Array[float] = [300.0, 130.0, 130.0]
## The space (pixels) between two columns of a Keys table.
const KEYS_GAP := 14.0
## The least width (pixels) of a Keys table's note column, in a window too narrow to give it more.
const KEYS_NOTE_MIN := 160.0

## The page being shown (a key of PAGES, or "Keys").
var _page := "The match"
## The page buttons in the header row, in PAGES order, then Keys. Each one's text is
## its page's name.
@onready var _tabs: Array[Button] = [$Col/Head/TheMatch, $Col/Head/Flying, $Col/Head/Admiral, $Col/Head/Keys]
## The tables of the Keys page now showing, one grid of labels per mode (empty on the other pages).
var keys_grids: Array[GridContainer] = []
## The scrolling column that holds the current page's entries.
@onready var _body: VBoxContainer = $Col/Scroll/Body


## Called once when the node joins the scene: each page button shows its
## page and Close sends `closed`, and the first page is shown.
func _ready() -> void:
	for b in _tabs:
		b.pressed.connect(_show.bind(b.text))
	$Col/Head/Close.text = "Close (%s)" % KeyMapText.key_of("help")
	$Col/Head/Close.pressed.connect(func() -> void: closed.emit())
	_show(_page)


## Lay the current page out again for the width the panel now has (HudPanels
## calls this when the window's width changed).
func rebuild() -> void:
	_show(_page)


## The Flying page's extra paragraph, shown only while the lane speed rule (slipstream) is on.
## DRAFT (the designer's to read): both sentences.
const LANE_SPEED_HELP := ["Lane speed", "Well behind your team's front and in the lane, your ship flies up to {ls_mult} as fast along it, without boost. An enemy ship your team can see within {ls_enemy} ends it, and so does taking or dealing damage."]


## The entries of page `p` in this match as [heading, filled paragraph] pairs, a new list of new pairs: its PAGES
## list, plus the orders that feature modules add on the Admiral page (CommandOrders) and, while that rule is on, the
## lane speed paragraph after "Boost" on the Flying page. "Catch-up pay" is there only while the rule switch
## "bounties" is on, "Wingmen" only with a test wing. The kill feed marker comes through as it is.
static func page_entries(p: String) -> Array:
	var entries: Array = (PAGES[p] as Array).duplicate()
	if p == "Admiral":
		entries.append_array(CommandOrders.help_entries())
	if p == "Flying" and Game.variant("slipstream") == "on":
		var at := entries.size()
		for i in entries.size():
			if str(entries[i][0]) == "Boost":
				at = i + 1
		entries.insert(at, LANE_SPEED_HELP)
	var out: Array = []
	var model := Game.variant_for(Game.human_team, "damage_model") == "on"
	for entry: Array in entries:
		var heading := str(entry[0])
		if (heading == "Catch-up pay" and Game.variant("bounties") == "off") or (heading == "Wingmen" and not Game.test_wing):
			continue
		var text := str(entry[1])
		if Rules.damage_modifiers_removed() and PAGES_MODIFIERS_REMOVED.has(heading):
			text = PAGES_MODIFIERS_REMOVED[heading]
		if model and MODEL_WORDS.has(heading):
			text = text.replace(MODEL_WORDS[heading][0], String(MODEL_WORDS[heading][1]).replace("{kits}", LifePanel.kit_range()))
		out.append([heading, fill(page_text(heading, text))])
	return out


## `text` with every mark put in: the numbers, keys and sentences of marks(), then the bombers' numbers.
static func fill(text: String) -> String:
	return bomber_numbers(text.format(marks()))


## Every mark of the help's words and what stands there now: the numbers from their constants, the keys from the key
## map and the sentences that follow a rule or a choice. Built fresh at each call. The bombers' numbers are
## bomber_numbers()'s own.
static func marks() -> Dictionary:
	var lock: Array = OverloadRules.CLASS_S.values()
	var faster := float(WorldSlipstream.SPEED_MULT)
	var held := int(ComebackDirector.HOLD_TIME)
	var extreme := float(Difficulty.EXTREME_INCOME)
	var m := {
		"pilots": word(Rules.PILOTS_PER_TEAM), "admiral": word(1), "lane_turrets": word(MapLayout.LANE_SITE_KINDS.size()),
		"wave_first": clock(Minions.FIRST_WAVE), "wave_every": str(int(Rules.tune("wave_interval", Minions.WAVE_INTERVAL))),
		"post_min": str(int(PostData.REBUILD_TICKS / 3600.0)), "post_cost": str(int(PostData.POST["cost"])),
		"bd_radius": Util.money(TurretData.BACKDOOR_RADIUS), "bd_pct": str(roundi(TurretData.BACKDOOR_MULT * 100.0)),
		"cu_from": clock(ComebackDirector.START_TIME), "cu_hold": "a minute" if held == 60 else "%ds" % held,
		"cu_base": Util.money(ComebackDirector.STRUCT_BASE), "cu_step": Util.money(ComebackDirector.STRUCT_PER_TURRET),
		"cu_cap": Util.money(ComebackDirector.STRUCT_CAP), "cu_max": Util.money(ComebackDirector.TEAM_CAP),
		"strain_n": word(Rules.STRAIN_RESPAWNS), "strain_win": str(int(Rules.STRAIN_WINDOW)), "strain_time": str(int(Rules.STRAIN_TIME)),
		"vh": str(roundi((Difficulty.VERY_HARD_INCOME - 1.0) * 100.0)),
		"extreme": "Extreme doubles it." if is_equal_approx(extreme, 2.0) else "Extreme adds %d%%." % roundi((extreme - 1.0) * 100.0),
		"warn_s": str(int(ShipRing.DANGER_SECS)),
		"ov_min": str(int(lock.min())), "ov_max": str(int(lock.max())), "ov_cap": str(int(OverloadRules.MAX_S)),
		"kit_s": str(int(Structures.KIT_DRONE["duration"])), "parts_max": str(Fit.MODULE_SLOTS.size()), "gear_slots": str(Items.SLOTS),
		"squad": str(RtsHulls.SQUADRON_SIZE), "limit": str(RtsHulls.CAP_IN_FORCE),
		"ore_share": str(roundi(float(Rules.tune("ore_treasury_share", Rules.ORE_TREASURY_SHARE)) * 100.0)),
		"wp_s": str(int(Rules.WAYPOINT_TIME)), "move_from": clock(Rules.move_unlock_time()),
		"away_s": str(int(Absence.AWAY_TICKS / 60.0)),
		"grow_min": str(int(JungleScaleFeature.STEP_SECONDS / 60.0)), "grow_until": clock(JungleScaleFeature.LAST_STEP * JungleScaleFeature.STEP_SECONDS),
		"grow_pay": str(roundi(JungleScaleFeature.REWARD_PER_5 * 100.0)), "grow_power": str(roundi(JungleScaleFeature.STRENGTH_PER_5 * 100.0)),
		"gank_from": clock(JungleScaleFeature.GANK_FROM),
		"ls_mult": "twice" if is_equal_approx(faster, 2.0) else "%s times" % str(faster), "ls_enemy": Util.money(WorldSlipstream.ENEMY_BLOCK),
		"cant": str(PingData.SLICES[3][0]),
		"k_ping": key_or_docked("team_wheel"), "k_hangar": key_or_docked("hangar"), "k_cam": key_or_docked("center_camera"),
		"target_keys": target_keys(), "defenses": defenses_path(KeyMap.preset_choice("home_layout")),
	}
	# The flight and shared keys: mark -> action.
	var keys := {"k_pause": "pause", "k_cancel": "cancel", "k_board": "admiral_board", "k_dock": "dock", "k_special": "special",
		"k_fwd": "thrust_forward", "k_back": "thrust_back", "k_left": "strafe_left", "k_right": "strafe_right", "k_lock": "face_lock",
		"k_assist": "assist_toggle", "k_boost": "boost", "k_e1": "energy_weapons", "k_e2": "energy_shields", "k_e3": "energy_thrusters",
		"k_e4": "energy_balanced", "k_vent": "vent", "k_wheel": "wheel", "k_kit": "use_kit", "k_watch": "center_camera",
		"k_center": "center_on_ship"}
	for mark: String in keys:
		m[mark] = KeyMapText.key_of(keys[mark])
	var shields: Array[String] = [KeyMapText.key_of("shield_front"), KeyMapText.key_of("shield_rear"), KeyMapText.key_of("shield_left"), KeyMapText.key_of("shield_right")]
	m["shield_keys"] = "an arrow key" if shields == SHIELD_DEFAULTS else "%s, %s, %s or %s" % shields
	# The sentences that hold marks of their own are filled here, so one format() leaves no brace behind.
	var surrender := ""
	if Game.variant("surrender") == "vote":
		var vote := {"vote_from": str(int(SurrenderFeature.START_TIME / 60.0)), "vote_turrets": str(SurrenderFeature.TURRET_GAP),
			"vote_kills": str(SurrenderFeature.KILL_GAP), "vote_time": str(int(SurrenderFeature.VOTE_TIME)),
			"vote_window": str(int(SurrenderFeature.KILL_WINDOW / 60.0)), "vote_share": str(roundi(SurrenderFeature.PASS_SHARE * 100.0))}
		## DRAFT: the last two sentences (the lone human's No, and no answer).
		surrender = " A team that surrenders loses. From {vote_from} min, a team behind by at least {vote_turrets} standing turrets and {vote_kills} recent pilot kills faces a {vote_time}s surrender vote. Only kills in the last {vote_window} min count. At least {vote_share}% must vote yes. Computer votes count. If you are the only human on your team, your No fails the vote. If you do not answer, the computer's votes decide.".format(vote)
	var jump := ""
	if Game.variant("redeploy") == "on":
		## DRAFT: both sentences of the jump.
		jump = " With the Hyperspace Module, the Hangar also offers a jump to a friendly turret or repair bay. The jump takes {spool}s.".format({"spool": str(int(RedeployFeature.SPOOL))})
	var skill := ""
	if (load("res://scripts/data/difficulty.gd") as GDScript).get_script_constant_map().has("SKILL_STEP"):
		## DRAFT.
		skill = " They also fly worse on Easy and better from Hard up."
	var sale: Array = Parts.ORDER.filter(func(id: String) -> bool: return Parts.for_sale(id))
	m["surrender"] = surrender
	m["jump"] = jump
	m["skill"] = skill
	m["parts"] = parts_line(sale).format({"parts_max": m["parts_max"]})
	m["rocks"] = " Heavy guns can break some rocks. Ore rocks stay." if MapLayout.ROCKS_BREAKABLE else " You can't break these rocks."
	return m


## "zero" to "six" for 0 to 6, else the digits.
static func word(n: int) -> String:
	var words: Array[String] = ["zero", "one", "two", "three", "four", "five", "six"]
	return words[n] if n >= 0 and n < words.size() else str(n)


## Match time `seconds` as minutes, a colon and two digits of seconds.
static func clock(seconds: float) -> String:
	return "%d:%02d" % [int(seconds / 60.0), int(seconds) % 60]


## The key of `action` for both seats: the flight key, and after it the docked Admiral's own key when that is another one
## (with its closing comma: more of the sentence follows).
static func key_or_docked(action: String) -> String:
	var fly := KeyMapText.key_of(action)
	var home := KeyMap.first_key("home", action)
	return fly if home == "" or home == fly else "%s, or %s while docked," % [fly, home]


## The keys that pick a target, joined by "or"; the middle mouse button by its name, "none" when unbound.
static func target_keys() -> String:
	var out := PackedStringArray()
	for k: String in KeyMap.effective_keys("flying", "target"):
		out.append("middle-click" if k == "Mouse3" else KeyCodes.display(k))
	return "none" if out.is_empty() else " or ".join(out)


## The sentence on parts for the parts `ids` on sale: nothing for none, the one part by name, else the number of
## part slots (its mark is left for marks()).
static func parts_line(ids: Array) -> String:
	if ids.is_empty():
		return ""
	if ids.size() > 1:
		return " Fit up to {parts_max} parts."
	var row: Dictionary = Parts.ROWS[ids[0]]
	## DRAFT: the sentence on the one part.
	return " One part is on sale: %s%s." % [row["label"], ", for corvettes and larger" if int(row.get("min_size", 0)) > 0 else ""]


## Where the Admiral finds Defenses with the home layout `preset`.
static func defenses_path(preset: String) -> String:
	return "Base → Defenses" if preset == "A" else "Base → More → Defenses"


## Show page `p`: mark its button in the highlight colour, clear the old entries, and add a
## heading and a paragraph per entry. Paragraphs are pinned to the panel's
## width (UiKit.panel_width, not our `size`, which cannot shrink below the
## paragraphs) minus 60 pixels (but at least 400) so they wrap neatly.
func _show(p: String) -> void:
	_page = p
	for b in _tabs:
		b.add_theme_color_override("font_color", UiKit.accent() if b.text == p else Palette.ICE)
	# queue_free removes each old entry at the end of this frame.
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	keys_grids.clear()
	var w := maxf(400.0, UiKit.panel_width(self) - 60.0)
	if p == "Keys":
		_show_keys(w)
		return
	var entries := page_entries(p)
	if p == "Flying":
		var w_now := Game.world as World
		var model := Game.variant_for(Game.human_team, "damage_model") == "on"
		var seat := w_now == null or w_now.human_role != "spectator"
		var meter: Array = meter_help(model, Rules.parts_on(), seat, w_now == null or ShipStatus.meter_strip_free(w_now.features))
		if not meter.is_empty():
			entries.append(meter)
		if model and seat:
			entries.append(CREW_HELP)
			if Game.variant_for(Game.human_team, "abandon_ship") == "on":
				entries.append(abandon_help())
	for entry: Array in entries:
		var row := UiKit.vbox(2)
		_body.add_child(row)
		row.add_child(UiKit.label(entry[0], 15, UiKit.accent()))
		# The kill feed entry is the legend of the icons and frames, drawn.
		if entry[1] == KILL_FEED_LEGEND:
			var intro := UiKit.label(KILL_FEED_INTRO, 14, Palette.ICE, true)
			intro.text = fill(KILL_FEED_INTRO)
			UiKit.pin_width(intro, w)
			row.add_child(intro)
			row.add_child(KillIcons.legend(w))
			continue
		var text: String = entry[1]
		var l := UiKit.label(text, 14, Palette.ICE, true)
		UiKit.pin_width(l, w)
		row.add_child(l)

## `text` of the paragraph headed `heading`, with the sentence about camps that
## grow added to "The jungle" while the "jungle_scale" rule switch is on.
static func page_text(heading: String, text: String) -> String:
	if heading == "The jungle" and not ["", "off"].has(Game.variant("jungle_scale")):
		return text + JUNGLE_GROWS
	return text


## `text` with the bombers' numbers put in from the gun table `guns`: each mark in braces stands for a torpedo count,
## a hold, the wait once full or the unarmed distance. Text without the marks comes back as it was.
static func bomber_numbers(text: String, guns: Dictionary = Weapons.WEAPONS) -> String:
	var marks := {"arm": str(int(guns["torpedo"]["arm"]))}
	var ids := {"light": "lancet", "mid": "torpedo", "heavy": "heavy_salvo"}
	for key: String in ids:
		var def: Dictionary = guns[ids[key]]
		var count := int(def["lanes"])
		marks[key + "_count"] = "%d %s" % [count, "torpedo" if count == 1 else "torpedoes"]
		marks[key + "_hold"] = "%.1f" % float(def["windup"])
		marks[key + "_wait"] = "%.1f" % float(def["ready"])
	return text.format(marks)


## Fill Body with the Keys page: a line about it and the "Change keys" button, then for each mode
## (KeyMapData.MODES) a heading and a table made from the key list: the action, its first key, its
## second key and a note ("unavailable" when it does not work, extra keys, why it cannot be
## changed). `w` is the width the paragraphs get.
func _show_keys(w: float) -> void:
	var top := UiKit.hbox(12)
	_body.add_child(top)
	var about := UiKit.label("Every key of the game, by mode, as they are now (your own changes included). A key marked 'unavailable' does nothing in this match.", 14, Palette.ICE, true)
	about.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiKit.pin_width(about, maxf(300.0, w - 200.0))
	top.add_child(about)
	top.add_child(UiKit.button("Change keys", func() -> void: change_keys.emit(), 34.0))
	# The note column takes the width the other three leave (and their three gaps), so the table is as wide as the paragraphs.
	var note_w := maxf(KEYS_NOTE_MIN, w - (KEYS_COLUMN_WIDTHS[0] + KEYS_COLUMN_WIDTHS[1] + KEYS_COLUMN_WIDTHS[2] + 3.0 * KEYS_GAP))
	for m: String in KeyMapData.MODES:
		var title: String = KeyMapData.MODE_LABELS[m]
		if m == "flying_board":
			title += " (the same as Flying, except these)"
		elif m == "wheel":
			title += " (while X is held)"
		_body.add_child(UiKit.label(title, 15, UiKit.accent()))
		var grid := GridContainer.new()
		grid.columns = 4
		grid.add_theme_constant_override("h_separation", int(KEYS_GAP))
		grid.add_theme_constant_override("v_separation", 3)
		grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_body.add_child(grid)
		keys_grids.append(grid)
		for cell: String in ["Action", "Key", "Second key", ""]:
			grid.add_child(UiKit.label(cell, 14, Palette.MIST))
		for t: Dictionary in KeyMapText.help_table(m):
			var texts: Array[String] = [String(t["label"]), String(t["key1"]), String(t["key2"]), _keys_note(t)]
			for i in 4:
				# The action and note columns wrap, the same for every row (a long action such as "Queue Scout squadron (Shift:
				# to the cap, Alt: ..." is 352 pixels wide and was cut off at 300; a long note made the table, and the
				# panel with it, wider than the window); the two key columns are short and clip. A wrapping label measures its
				# height from the width it has, so each gets its width when it is made.
				var l := UiKit.label(texts[i] if texts[i] != "" or i == 3 else "none", 14, Palette.ICE if i < 3 and texts[i] != "" else Palette.MIST, i == 0 or i == 3)
				l.custom_minimum_size.x = note_w if i == 3 else KEYS_COLUMN_WIDTHS[i]
				l.clip_text = i == 1 or i == 2
				grid.add_child(l)


## The last cell of a Keys table row: "unavailable" when the row does not work, any extra keys and its note.
func _keys_note(t: Dictionary) -> String:
	var parts := PackedStringArray()
	if String(t["comes"]) != "":
		parts.append(String(t["comes"]))
	if String(t["more"]) != "":
		parts.append("also " + String(t["more"]))
	if String(t["note"]) != "":
		parts.append(String(t["note"]))
	return "; ".join(parts)
