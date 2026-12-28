class_name PilotProfile
extends RefCounted
## WHAT THIS IS: one pilot's record for the whole match, human or AI. It
## outlives their ships: when a ship is destroyed, the pilot (and this
## record) carries on and respawns. It holds the pilot's credits (their own
## money, separate from the team treasury), their 6 gear slots (gear and
## repair kits), the hull and modules they will launch in next, what they
## are doing right now (docked, spooling, flying or dead), and their scores
## (kills, deaths, assists, streaks). DESIGN.md A3, A6.
##
## HOW IT WORKS: the record mostly holds numbers that other files change.
## It also answers questions about the gear slots (gear_stats(),
## free_slots(), kit_count() ...) and pays the pilot through earn(), which
## announces the payment so the screens can show "+45 minion", or through
## earn_quietly(), which does not. Both multiply the payment by income_mult,
## which is 1.0 except for the pilots of the team a difficulty level makes
## richer or poorer (Difficulty). The shop rules (what may be bought or sold,
## and the paying) live in a part, PilotProfileShop (pilot_profile_shop.gd);
## the shop functions here only forward to it.
##
## WHO USES IT: WorldSetup makes one per pilot (and one for each admiral's
## seat, human or computer). Economy pays pilots; MatchRules runs deaths and respawns;
## WorldHangar launches and docks them; the hangar screen and the AI
## pilots (PilotShopping) buy and sell; Ship and ShipStats read the gear
## stats; ShipAbilities uses up repair kits; the HUD, scoreboard and end
## screen show the scores.

# --- who and where ---------------------------------------------------------------

## The pilot's name, shown on the screens.
var callsign := ""
## Which side they fly for: 0 = Aurelian, 1 = Vhorr.
var team := 0
## Their seat number in the team (0, 1, 2 ...). AI pilots use it, for
## example, to spread out around a shared point.
var slot := 0
## True for a human (the player, or a human admiral), false for AI pilots.
var is_human := false
## True for the crew of a bought fleet ship (a yard ship or a wingman): a profile
## that is not a pilot. A crew has no money, no gear, no scoreboard line, no share
## of the ore, no respawn and no shopping trip; its ship is lost for good when it
## dies. Crew.make() sets it. Pilots keep false.
var is_crew := false
## The id of the squad record (Squad) the crew's ship belongs to, or -1 for a
## pilot. ship_lost events and the audits read it.
var squad_id := -1
## The pilot's own money, in credits. Starts at Rules.START_CREDITS (700).
var credits := Rules.START_CREDITS
## The 6 gear slots (Items.SLOTS). Each is {} (empty) or
## {"id": a gear item id or "repair_kit", "count": how many}. Only repair
## kits stack (up to 3 in a slot).
var inventory: Array = []
## The hull bought for the next launch ("" = none; Scouts are free).
var hull_id := ""
## The modules fitted to that hull (at most 2, Modules.MAX_PER_SHIP).
var modules: Array[String] = []
## What the pilot is doing: "docked" (in the hangar), "spooling" (waiting
## for a hyperspace launch), "flying" or "dead".
var state := "docked"
## True when their last ship was lost because its crew drained away (damage_model), not to a shot. Ship.on_killed() sets
## it at every death; only words on screen read it.
var crew_lost := false
## The ship they are flying now (null when they have none).
var ship: Ship = null
## Seconds left: the respawn countdown while dead, or the hyperspace spool
## countdown while spooling.
var respawn_t := 0.0
## The repair bay a hyperspace launch will arrive at (null = none).
var spool_bay: RepairBay = null
## Feature hook (Forward Redeploy, RedeployFeature): the repair bay or turret
## a redeploy jump will land at (null = none; always null unless
## --variant=redeploy is on). MatchRules.tick calls RedeployFeature.finish()
## when the spool ends; a site destroyed meanwhile is a freed object by then
## (it compares equal to null), which finish() counts as a lost site.
var spool_site: Unit = null
## True when the pilot docked holding fire with a gun that waited for a new press (damage_model): the next ship's guns wait too.
var dock_latch := false
## An AI pilot's job: "top", "mid" or "bot" (a lane), "jungle" or "flex".
## The admiral's own record (human or computer) says "admiral".
var role := "mid"

# --- scores -----------------------------------------------------------------------

## Pilot ships of the other team this pilot destroyed (the last hit).
var kills := 0
## How many times their ship was destroyed.
var deaths := 0
## Enemy ship kills they helped with, without the last hit.
var assists := 0
## Enemy minions they finished off ("last hits").
var minion_kills := 0
## Enemy minions another pilot of their team finished off, where they did at
## least 10% of the damage in the last 15 s and so shared the bounty
## (Economy._minion_killed, user test fork T-25). An inner count for the test
## reports: no screen shows it. `assists` is only for pilot ships.
var minion_assists := 0
## Derelict monsters they helped destroy.
var monster_kills := 0
## Kills in a row without dying (back to 0 when their ship is destroyed).
var streak := 0
## Their longest streak this match.
var best_streak := 0
## The match time of each pilot-ship kill of the current streak, oldest first.
## Emptied when their ship is destroyed. Economy counts a kill in the bounty
## on them once it is old enough (Economy.grown_kills).
var kill_times: Array[float] = []
## All credits earned this match, after income_mult: pay through earn() and
## earn_quietly() (the passive trickle too), not refunds, sales or insurance.
var earned := 0.0
## What every payment to this pilot is multiplied by: 1.0 normally. WorldSetup
## gives the pilots of the enemy team of a single human the multiplier of the
## chosen difficulty (Difficulty.team_income_mult()); a record made any other
## way keeps 1.0.
var income_mult := 1.0
## All the damage they dealt this match (Combat adds to it).
var damage_done := 0.0
## Match time (seconds) of the last damage they dealt (Combat sets it); -999 = never. It outlives a dock.
var dealt_at := -999.0
## Match time of the last hit their ship took (Unit.take_hit); -999 = never. It outlives a dock, not a death.
var taken_at := -999.0

# --- inner workings ---------------------------------------------------------------

## The stats of all their gear added together. It is worked out again only
## after the gear changes (see gear_stats()).
var _gear_stats := StatBlock.new()
## True = the gear changed, so _gear_stats must be added up again.
var _gear_dirty := true
## The shop part (pilot_profile_shop.gd): buying and selling.
var shop: PilotProfileShop

## The ledger (Ledger): what this pilot bought at the mothership since the last launch and may still take back at the full price. Made
## empty with the record; World launch empties it (everything bought before a launch has flown).
var ledger: Ledger


## Make a pilot record: name `name_value`, team `t`, seat `slot_index`, and
## whether it is a human (`human`). All 6 gear slots start empty.
func _init(name_value: String, t: int, slot_index: int, human: bool) -> void:
	callsign = name_value
	team = t
	slot = slot_index
	is_human = human
	# Six empty slots.
	inventory.resize(Items.SLOTS)
	for i in Items.SLOTS:
		inventory[i] = {}
	# Make the shop part (it keeps a link back to this record).
	shop = PilotProfileShop.new(self)
	# Make the ledger (empty: nothing bought yet).
	ledger = Ledger.new()


## Is this one of the computer's field pilots: not the human, and not an
## admiral's seat, and not the crew of a bought ship? The measuring tests
## (tests/fun_probe.gd and its parts) use it to count "AI pilots" only; the
## computer admiral's seat flies a few field trips (AdmiralField) and is
## measured by admiral_audit instead.
func is_ai_pilot() -> bool:
	return not is_human and role != "admiral" and not is_crew


## Pay the pilot `amount` credits for `reason` ("kill", "minion", "ore"
## ...), times income_mult. Nothing happens for 0 or less. It also adds to
## `earned` and announces the payment on Events (the game's message board:
## credits_earned) with the amount actually paid, so the screens can show
## "+45 minion". Every payment that has a message goes through here. A crew is
## never paid (it has no money).
func earn(amount: float, reason: String) -> void:
	if amount <= 0.0 or is_crew:
		return
	var paid := amount * income_mult
	credits += paid
	earned += paid
	Events.credits_earned.emit(self, paid, reason)


## Pay the pilot `amount` credits, times income_mult, without a message: the
## steady trickle (Economy.passive_income) and the running pay of a few feature
## modules. It adds to `credits` and `earned` like earn(). A crew is never paid.
func earn_quietly(amount: float) -> void:
	if is_crew:
		return
	var paid := amount * income_mult
	credits += paid
	earned += paid


# --- gear slots ---------------------------------------------------------------------

## All the pilot's gear stats added together (repair kits have none), as a
## StatBlock: a bag of named numbers such as "income" or "bounty_pct". The
## sum is remembered and only worked out again after the gear changed.
func gear_stats() -> StatBlock:
	if _gear_dirty:
		_gear_dirty = false
		# Start from zero and add every gear item's stats.
		_gear_stats.clear()
		for s: Dictionary in inventory:
			if s.is_empty() or s["id"] == Items.KIT["id"]:
				continue
			# A Mk II item (GearMk2Feature; its slot entry has an "mk" key)
			# counts GearMk2Feature.STAT_MULT times as much.
			if s.has("mk"):
				var st: Dictionary = Items.ITEMS[s["id"]]["stats"]
				for k: String in st:
					_gear_stats.add(k, float(st[k]) * GearMk2Feature.STAT_MULT)
			else:
				_gear_stats.add_dict(Items.ITEMS[s["id"]]["stats"])
	return _gear_stats


## The "hull_resist" of each gear item the pilot carries that has one, as a list of shares
## (0.08 = 8%, a Mk II item counting GearMk2Feature.STAT_MULT times as much), one entry
## per item. The armour sections turn each into armour points of its own
## (ArmourSections.gear_a), so two items add their points, not their shares.
func gear_resists() -> Array:
	var out: Array = []
	for s: Dictionary in inventory:
		if s.is_empty() or s["id"] == Items.KIT["id"]:
			continue
		var st: Dictionary = Items.ITEMS[s["id"]]["stats"]
		if not st.has("hull_resist"):
			continue
		var g := float(st["hull_resist"])
		if s.has("mk"):
			g *= GearMk2Feature.STAT_MULT
		out.append(g)
	return out


## The gear changed: add up the gear stats again next time, and make the
## ship (if they are flying one) rebuild its stats. PilotProfileShop calls
## this after buying or selling.
func gear_changed() -> void:
	_gear_dirty = true
	if ship != null:
		ship.stats_dirty = true


## Does a slot hold item `id`?
func has_item(id: String) -> bool:
	for s: Dictionary in inventory:
		if not s.is_empty() and s["id"] == id:
			return true
	return false


## Does a slot hold a gear item of category `cat` (such as "helmet")?
## Repair kits have no category.
func has_category(cat: String) -> bool:
	for s: Dictionary in inventory:
		if not s.is_empty() and s["id"] != Items.KIT["id"] and Items.ITEMS[s["id"]]["category"] == cat:
			return true
	return false


## How many of the 6 slots are empty.
func free_slots() -> int:
	var n := 0
	for s: Dictionary in inventory:
		if s.is_empty():
			n += 1
	return n


## How many repair kits the pilot has, over all slots.
func kit_count() -> int:
	var n := 0
	for s: Dictionary in inventory:
		if not s.is_empty() and s["id"] == Items.KIT["id"]:
			n += int(s["count"])
	return n


## Use up one repair kit from the first slot that holds kits; a slot left
## with none becomes empty. Returns false if there are none.
## ShipAbilities calls this when the pilot launches a repair drone.
func consume_kit() -> bool:
	for i in inventory.size():
		var s: Dictionary = inventory[i]
		if not s.is_empty() and s["id"] == Items.KIT["id"]:
			s["count"] = int(s["count"]) - 1
			if int(s["count"]) <= 0:
				inventory[i] = {}
			return true
	return false


# --- shop (each of these forwards to PilotProfileShop) ------------------------------

## "" if gear item `id` can be bought now, else why not. The real code is
## PilotProfileShop.gear_blocker().
func gear_blocker(id: String) -> String:
	return shop.gear_blocker(id)


## Buy gear item `id` into an empty slot. Returns "" or why not. The real
## code is PilotProfileShop.buy_gear().
func buy_gear(id: String) -> String:
	return shop.buy_gear(id)


## "" if a repair kit can be bought now, else why not. The real code is
## PilotProfileShop.kit_blocker().
func kit_blocker() -> String:
	return shop.kit_blocker()


## Buy one repair kit. Returns "" or why not. The real code is
## PilotProfileShop.buy_kit().
func buy_kit() -> String:
	return shop.buy_kit()


## Sell slot `i` (or throw away its kits) for Rules.SELL_BACK (half) of
## its price. The real code is PilotProfileShop.sell_slot().
func sell_slot(i: int) -> void:
	shop.sell_slot(i)


# --- hull and modules for the next launch --------------------------------------------

## What the next-launch hull and its modules cost in all, in credits (0
## with no hull). PilotShopping uses it to work out a trade-in.
func hull_value() -> float:
	if hull_id == "":
		return 0.0
	return Fit.value(Fit.build_from_modules(hull_id, modules))


## Buy hull `id` (our team's state is `ts`); the old hull trades in for
## half, its modules for 40%. Returns "" or why not. The real code is
## PilotProfileShop.buy_hull().
func buy_hull(id: String, ts: TeamState) -> String:
	return shop.buy_hull(id, ts)


## What this pilot pays for something that lists at `list_price` credits: that
## price, or 0 while the pilot is unlocked (UnlockAll). The real code is
## PilotProfileShop.pay_price().
func pay_price(list_price: float) -> float:
	return shop.pay_price(list_price)


## May this pilot buy hull `id` as far as the locks go (our team's state is
## `ts`)? The real code is PilotProfileShop.hull_unlocked().
func hull_unlocked(id: String, ts: TeamState) -> bool:
	return shop.hull_unlocked(id, ts)


## "" if module `id` can be fitted now, else why not. The real code is
## PilotProfileShop.module_blocker().
func module_blocker(id: String) -> String:
	return shop.module_blocker(id)


## Fit module `id`, or sell it back for 40% if it is already fitted.
## Returns "" or why not. The real code is PilotProfileShop.toggle_module().
func toggle_module(id: String) -> String:
	return shop.toggle_module(id)


## Kills / deaths / assists as text, such as "3 / 1 / 4".
func kda() -> String:
	return "%d / %d / %d" % [kills, deaths, assists]
