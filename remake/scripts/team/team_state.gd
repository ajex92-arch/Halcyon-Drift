class_name TeamState
extends RefCounted
## WHAT THIS IS: one team's shared notebook. Everything that belongs to a
## whole side, not to one ship or one pilot, is kept here: the team's
## money (the treasury), its tech tree (facilities and research) and the
## upgrades research has given, who sits in the admiral's seat, the rally
## waypoint (and whether a human placed it), when each lane's first minion
## wave got to its anchor (the AI opening), the late-game siege and the
## "defend the base!" call, respawn strain, the mining-drone build line, and
## a few numbers for the end screen. DESIGN.md A7, A12, A13.
##
## HOW IT WORKS: there are two of these, one per team (World.teams). Every
## tick (one small step of the game clock; `dt` is its length in seconds)
## World calls tick(), which does, in this order:
##   1. once a second, look for enemy big ships attacking our mothership,
##      and if they are, call our pilots home to defend (TeamDefense);
##   2. count down respawn strain (TeamStrain);
##   3. stop there if our mothership is destroyed. Otherwise add the
##      mothership's own income to the treasury
##      (Rules.MOTHERSHIP_SKIM, 3 credits per second), run the build list
##      (Production: it starts what can be paid and finishes ships), move the
##      facility and research queues on (TeamTech), and build mining drones
##      (TeamDrones).
## The variables all live here, because many files read and write them
## directly (ts.treasury, ts.siege_lane, ts.turret_armor ...). The real
## work is done by "part" objects, one per job, that each keep a link back
## to this notebook:
##   TeamTech     the tech tree: what may be queued, progress, and
##                turning finished research into upgrades
##   TeamSiege    where our big ships gather and attack during a siege
##   TeamDefense  the "all pilots defend the mothership!" call
##   TeamStrain   respawn strain (too many respawns in a short time)
##   TeamDrones   the mining-drone build line and where drones died
##   Production   the build list: ships, research, modules and drones, paid
##                when they start (scripts/rts/production.gd)
## A function below that only calls a part says so ("the real code is
## ..."); it stays here so other files can keep calling it on TeamState.
##
## WHO USES IT: WorldSetup makes the two teams, and World's tick loop calls
## tick(). Admiral orders that cost money go through AdmiralCommand, which
## checks them and then calls queue_facility(), queue_research() or
## spend(); the AI admiral's parts read this notebook, and AdmiralSiege
## writes the siege fields. AI pilots (PilotAI, PilotGoals, PilotShopping)
## read the siege, defend and waypoint fields. Ships, turrets, wards,
## repair bays, mining drones, the mothership and the minion spawners read
## the upgrade fields. Economy pays into the treasury and counts the stats;
## MatchRules calls note_respawn(); MiningDrone calls note_drone_loss().
## The admiral board, HUD, minimap and end screen show it all.

# --- who we are -----------------------------------------------------------------

## Which side this is: 0 = Aurelian, 1 = Vhorr (Rules.TEAM_NAMES holds the internal labels).
var team := 0
## The game world (ships, motherships, ore nodes, the match clock).
var world: World = null
## The team's shared money, in credits. It starts at Rules.START_TREASURY
## (1,500). Mining, the mothership's income and destroyed enemy turrets and
## repair bays add to it (through earn()); the admiral spends it.
var treasury := Rules.START_TREASURY
## All the credits the admiral has spent so far this match (every successful
## spend() adds to it; refunds do not take from it). Tests read it to say how
## much the admiral spent in a stretch of time.
var spent := 0.0
## What every payment into the treasury (earn()) is multiplied by: 1.0 normally.
## WorldSetup gives the enemy team of a single human the multiplier of the chosen
## difficulty (Difficulty.team_income_mult()).
var income_mult := 1.0
## The difficulty level the enemy team's multiplier came from ("" for the human's team and in a
## match with no human seat). Easy, Medium and Hard share 1.0, so the screens read the level here.
var difficulty_level := ""
## Feature hook (fork economy_comebacks): when set, spend() calls it with
## the amount after every successful spend. Not set (the default) = no call.
var spend_hook := Callable()
## Fleet Doctrine levels finished (DoctrineFeature, 0..10). Each level gives
## our pilot ships +2% max hull and +3% shield regeneration (ShipStats). 0 =
## no doctrine, the normal game.
var doctrine_level := 0
## Who sits in the admiral's seat: "ai" or "human".
var admiral := "ai"
## False while a human admiral is out flying their own ship.
var admiral_docked := true

# --- tech tree (the real code is in TeamTech) -----------------------------------

## Facilities (modules built onto the mothership) we own: id -> true. We
## start with Tech.START_FACILITIES (the Fighter Facility).
var facilities := {}
## Research we have finished: tech id -> true.
var done := {}
## The facility being built, at most one (the module dock builds one at a time).
## The ones waiting behind it are in the build list (`production`). Each entry
## is {"id", "left" (seconds still to go), "total" (seconds it takes in all)}.
var building: Array = []
## The research being done, at most one (and it makes progress only while we own
## the Research Module). The ones waiting behind it are in the build list
## (`production`). Each entry looks like the ones in `building`.
var research: Array = []

# --- upgrades from research (TeamTech.apply_effect adds to these) ---------------
# "A fraction" below means a bonus where 0.25 = +25%.

## Drive upgrades researched per ship tier ("small", "medium", "large",
## "capital") -> how many. Read through drive_level().
var drive := {"small": 0, "medium": 0, "large": 0, "capital": 0}
## Armor upgrades researched per ship tier -> how many (armor_level()).
var armor := {"small": 0, "medium": 0, "large": 0, "capital": 0}
## Extra points a tick for the Bomber's tightness score (Steady Sights research:
## 1 makes the +2 a tick into +3, so the fan is tight in 2 s instead of 3 s).
## RunFan.tick() reads it every tick.
var fan_gain := 0
## Extra hit points for our torpedoes, as a fraction: 0.5 = they take half
## again as much to shoot down (Armoured Torpedoes research). Ship hands it to
## its torpedo gun every tick.
var torp_hp_bonus := 0.0
## True = a Scout's ping also stalls nearby enemy engines (ShipAbilities).
var scout_emp := false
## True = the admiral may launch repair bays.
var repair_bays := false
## How many repair drones each repair bay carries (starts at 1).
var bay_drones := 1
## True = repair bays get a shield and a point-defense gun.
var bay_defenses := false
## Extra mining-drone hull, as a fraction.
var drone_armor := 0.0
## Extra ore each mining drone carries per trip, as a fraction.
var mining_capacity := 0.0
## Credits every pilot gets each time they respawn (MatchRules pays it).
var stipend := 0.0
## True = torpedo turrets may be built.
var turret_torp := false
## Extra turret hull, as a fraction.
var turret_armor := 0.0
## Extra weapon range for all our ships, turrets and our mothership, as a
## fraction.
var team_range := 0.0
## True = our wards see 40% farther.
var ward_upgrade := false
## Extra mothership hull, as a fraction (it also adds a little damage
## resistance; Mothership.apply_upgrades).
var ms_hull := 0.0
## Extra mothership shields and shield regeneration, as a fraction.
var ms_shield := 0.0
## Extra point-defense guns on the mothership (a count).
var ms_pd := 0
## Flak batteries on the mothership (a count).
var ms_flak := 0
## Heavy cannon batteries on the mothership (a count).
var ms_heavy := 0
## Ion lances on the mothership (a count).
var ms_ion := 0
## Extra hull and damage for our minions, as a fraction (Reinforced Waves
## research; WorldSpawner uses it).
var minion_buff := 0.0
## Extra Patrol Leaders (corvettes) per lane in every free minion wave
## (Escort Wing research; MinionDirector uses it). With
## --variant=escort_wing:upgrade no corvette is added: above 0 it means the
## first Patrol Leader of each lane's wave is upgraded instead
## (EscortWingFeature).
var wave_corvettes := 0

# --- feature hooks for the AI admiral (docs/FUN_PLAN.md, AdmiralSmartFeature) ---

## Feature hook: the fleet-composition call the AI admiral makes about the
## enemy fleet: "anti_capital", "anti_strike" or "" (no call: today's
## game). AI pilots' shopping lists read it (PilotShopping.wish_list).
var comp_call := ""
## Feature hook: a function f(ts: TeamState, plan: Array) -> Array that
## gives the AI admiral's build plan in a different order for this team.
## AdmiralPlan.next_step() calls it when it is valid. An empty Callable
## (the default) = the plan as it is written in AdmiralPlan.PLAN.
var plan_hook := Callable()

# --- waypoint -------------------------------------------------------------------

## Where the admiral's rally waypoint is (Vector2.INF = never set).
var waypoint := Vector2.INF
## Match time (seconds) when the waypoint runs out.
var waypoint_until := 0.0
## True when the waypoint was placed by a human admiral (the order came
## through the command overlay), false when the AI admiral placed it. In the
## opening, AI pilots follow only a human's waypoint (PilotGoals._pick_station).
var waypoint_by_human := false

# --- the AI opening (the real code is in PilotGoals) ----------------------------

## Per lane ("top", "mid", "bot"): the match time (seconds) at which our first
## minion wave was first seen level with that lane's anchor (our outer turret). A lane is
## missing from the dictionary until then. PilotGoals.opening_active() writes
## it, once per lane; it is a fact about the team and the lane, not about one
## pilot, so a pilot that was dead, docked or away when the wave got there
## still ends its opening as soon as it flies again.
var first_wave_at := {}

# --- siege and defend (the real code is in TeamSiege and TeamDefense) -----------

## Late-game siege: the lane ("top", "mid" or "bot") our fleet (every ship
## bigger than a strike craft, plus bombers) gathers on to attack the enemy
## mothership; "" = no siege. Set by the AI
## admiral's siege plan (AdmiralSiege) or by any admiral's waypoint near
## the enemy mothership (AdmiralCommand.set_waypoint); TeamDefense calls it
## off when our own base is attacked. The AI pilots read it.
var siege_lane := ""
## The siege's phase: "gather" (mass at a staging point part-way down the
## lane, so the slow capital ships arrive together), then "assault" (close
## on the enemy mothership); "" = no siege.
var siege_phase := ""
## Who declared the siege that is on: "" none, "human" a siege the human Admiral declared, "deputy" a siege the deputy's
## Admiral declared, "ai" a computer Admiral's on a team with no human Admiral. It means something only while `siege_lane`
## is not "" (TeamDefense clears the lane and phase directly and leaves this alone; the next declaration overwrites it).
var siege_by := ""
## Match time (seconds) when the current siege phase began. AdmiralSiege
## sets it and uses it to end a long gather or spot a stalled assault.
var siege_t := 0.0
## Defend: while enemy big ships attack our mothership, every AI pilot
## nearby comes to fight at this point (Vector2.INF = never set). Set by
## TeamDefense.update() until defend_until; PilotGoals reads it.
var defend_point := Vector2.INF
## Match time (seconds) when the defend call runs out.
var defend_until := 0.0

# --- respawn strain (the real code is in TeamStrain) ----------------------------

## Match times (seconds) of recent pilot respawns. Times older than
## Rules.STRAIN_WINDOW (30 s) are dropped at each new respawn.
var respawn_log: Array[float] = []
## Seconds of respawn strain left (0 = none). While it is above 0 the
## mothership's guns are slowed and its shields don't recharge.
var strain_t := 0.0

# --- mining drones (the real code is in TeamDrones) -----------------------------

## The mining drone being built, at most one (the drone bay builds one at a
## time): the ore node id it should work, or "" to let it choose each trip. The
## ones waiting behind it are in the build list (`production`); drones_queued()
## counts both.
var drone_queue: Array[String] = []
## Seconds until the drone at the front of the queue is finished.
var drone_t := 0.0
## Seconds until the mothership builds a free drone. It only counts down
## while we have fewer than 3 drones (living plus queued).
var free_drone_t := 0.0
## How many of our mining drones have been destroyed this match.
var drones_lost := 0
## How many mining drones our Admiral has paid for this match (Production; a
## cancelled one is taken off again). Only the test match's DRONES line reads this
## and `drones_free` (tests/fun_probe.gd); no fingerprint and no recording holds them.
var drones_paid := 0
## How many mining drones the mothership has given free (TeamDrones). The
## starting drones are in neither count.
var drones_free := 0
## Where our drones died: ore node id -> [the match time (seconds) of each
## loss there]. Mining drones avoid nodes where drones keep dying
## (World.best_node_for_drone asks drone_danger()).
var drone_loss_log := {}

# --- stats for the end screen and tests -----------------------------------------

## All the ore our drones have brought home (1 ore is worth 1 credit).
var ore_delivered := 0.0
## All the ore our pilots, turrets and minions took from enemy drones they shot
## down (1 ore is worth 1 credit).
var ore_stolen := 0.0
## The part of ore_stolen taken in the first 10 minutes of the match: the snowball
## measure.
var ore_stolen_10m := 0.0
## Enemy ships our pilots destroyed (a pilot of ours made the last hit).
var kills := 0
## Enemy turrets our side destroyed.
var turrets_destroyed := 0
## When each facility and research finished: id -> match time (seconds).
var unlock_times := {}
## Feature hook: a different build order for the AI admiral, as a list of
## [kind, id] steps like AdmiralPlan.PLAN. Empty (the default) = the normal
## PLAN. Forward Redeploy (RedeployFeature) sets it. AdmiralPlan.next_step()
## reads it.
var plan_override: Array = []

# --- the parts (made in _init) --------------------------------------------------

## The tech-tree part (team_tech.gd).
var tech: TeamTech
## The siege-points part (team_siege.gd).
var siege: TeamSiege
## The home-defence part (team_defense.gd).
var defense: TeamDefense
## The respawn-strain part (team_strain.gd).
var strain: TeamStrain
## The mining-drone part (team_drones.gd): the build line and the memory of
## where drones died.
var drone_line: TeamDrones
## The build list (production.gd): ships, research, modules and drones wait here for
## ore, pay when they start and build on their own lines.
var production: Production

# --- what we know of the enemy mothership (see note_enemy_ms) -------------------

## True while our computer players know the enemy mothership only from what the team saw (--no-ms-memory turns it
## off: they then read it live).
var ms_memory := true
## Where we saw the enemy mothership last (read it through known_ems()).
var ems_at := Vector2.ZERO
## Its rotation then.
var ems_rot := 0.0
## Its hull then, as a fraction.
var ems_hp := 1.0
## The match time of that sight; -1 while we have never seen it.
var ems_t := -1.0
## True when we have looked at that place since and it was not there, until we see it again.
var ems_lost := false
## How old (match seconds) a sight of the enemy mothership must be before an empty place means "lost" (DRAFT). A
## mothership moves at 80 a second and sight is kept in cells: one that steps out of sight leaves the place of the
## last sight lit for a moment, and would else count as gone before anyone has flown there.
const LOST_AFTER_S := 8.0
## True while a computer Admiral's bought big ships take part in its assault on the enemy mothership
## (--no-siege-fleet turns it off; AdmiralFleet and AdmiralSiege read it).
var siege_fleet := true


## Set up team `t` in world `w`. We start owning Tech.START_FACILITIES (the
## Fighter Facility), and the free-drone clock starts at
## Structures.MINING_DRONE "free_every" (20 s). Then we make our parts.
func _init(t: int, w: World) -> void:
	team = t
	world = w
	var v: Variant = Game.opt("no-ms-memory")
	ms_memory = v == null or str(v) == "false" or str(v) == "0"
	var f_opt: Variant = Game.opt("no-siege-fleet")
	siege_fleet = f_opt == null or str(f_opt) == "false" or str(f_opt) == "0"
	# The facilities every team starts with.
	for f: String in Tech.START_FACILITIES:
		facilities[f] = true
	free_drone_t = float(Structures.MINING_DRONE["free_every"])
	# Make the parts. Each one keeps a link back to this notebook.
	tech = TeamTech.new(self)
	siege = TeamSiege.new(self)
	defense = TeamDefense.new(self)
	strain = TeamStrain.new(self)
	drone_line = TeamDrones.new(self)
	production = Production.new(self)


# --- money ----------------------------------------------------------------------

## Pay `amount` credits into the treasury, times income_mult. Everything the
## team earns for its admiral goes through here: the mothership's income, the
## ore share, the rewards for enemy turrets and repair bays destroyed. (Getting
## back money the team spent, such as the refund of an admiral order, adds to
## `treasury` directly: it is not income.)
func earn(amount: float) -> void:
	treasury += amount * income_mult


## Do we have `amount` credits? (A tiny 0.001 slack, so rounding never
## blocks a purchase we can exactly afford.) Always yes while the Admiral of
## this team is unlocked (UnlockAll: the test option "Unlock everything").
func can_afford(amount: float) -> bool:
	return UnlockAll.is_unlocked(self) or treasury >= amount - 0.001


## Pay `amount` credits from the treasury. Returns false, and pays
## nothing, if we can't afford it. An unlocked Admiral (UnlockAll) pays
## nothing: the order goes through and the treasury stays as it is.
func spend(amount: float) -> bool:
	if UnlockAll.is_unlocked(self):
		return true
	if not can_afford(amount):
		return false
	treasury -= amount
	spent += amount
	# Feature hook (fork economy_comebacks): a function f(amount) told about
	# every spend. Not set (the default) = nothing happens.
	if spend_hook.is_valid():
		spend_hook.call(amount)
	return true


# --- tech (each of these forwards to TeamTech) ----------------------------------

## All research finished or queued: tech id -> true. The real code is
## TeamTech.planned_tech().
func planned_tech() -> Dictionary:
	return tech.planned_tech()


## Is facility `id` in the build queue? The real code is
## TeamTech.is_building().
func is_building(id: String) -> bool:
	return tech.is_building(id)


## Is research `id` in the research queue? The real code is
## TeamTech.is_researching().
func is_researching(id: String) -> bool:
	return tech.is_researching(id)


## "" if facility `id` can be queued now (cost not checked), else why not.
## The real code is TeamTech.facility_blocker().
func facility_blocker(id: String) -> String:
	return tech.facility_blocker(id)


## "" if research `id` can be queued now (cost not checked), else why not.
## The real code is TeamTech.tech_blocker().
func tech_blocker(id: String) -> String:
	return tech.tech_blocker(id)


## Queue facility `id` and put it in the build list. Returns "" or the
## reason it failed. The real code is TeamTech.queue_facility().
func queue_facility(id: String) -> String:
	return tech.queue_facility(id)


## Queue research `id` and put it in the build list. Returns "" or the
## reason it failed. The real code is TeamTech.queue_research().
func queue_research(id: String) -> String:
	return tech.queue_research(id)


## May our pilots buy hull `ship_id`? The real code is
## TeamTech.ship_unlocked().
func ship_unlocked(ship_id: String) -> bool:
	return tech.ship_unlocked(ship_id)


## Every hull our pilots may buy, in Ships.ORDER order. The real code is
## TeamTech.unlocked_ships().
func unlocked_ships() -> Array:
	return tech.unlocked_ships()


## How many Drive upgrades we have for ship tier `tier`. The real code is
## TeamTech.drive_level().
func drive_level(tier: String) -> int:
	return tech.drive_level(tier)


## How many Armor upgrades we have for ship tier `tier`. The real code is
## TeamTech.armor_level().
func armor_level(tier: String) -> int:
	return tech.armor_level(tier)


## Add one research `effect` (Tech.TECHS[id]["effect"]) to our upgrade
## fields. The real code is TeamTech.apply_effect().
func apply_effect(effect: Dictionary) -> void:
	tech.apply_effect(effect)


# --- siege and defend (forwarding to TeamSiege and TeamDefense) -----------------

## Where the enemy mothership is, as far as we know (known_ems()), measured along our copy of `lane`:
## {"s" (how far along the lane, in world units), "point" (the nearest
## point on the lane), "dist" (how far it is off the lane)}. The real code
## is TeamSiege.enemy_ms_on_lane().
func enemy_ms_on_lane(lane: String) -> Dictionary:
	return siege.enemy_ms_on_lane(lane)


# --- the enemy mothership, as far as we know it ---------------------------------

## Note what our team sees of the enemy mothership. While anything of ours sees it, we keep its place, turn and
## hull. While none does, the place we know is in our sight and the last sight is LOST_AFTER_S old, it has gone from
## there: ems_lost. Never seen in this match, the starting place in sight is enough at once.
## WorldVisibility.refresh() calls this as its last line, the one place the game does.
func note_enemy_ms() -> void:
	var ms := world.mothership(Rules.enemy_of(team))
	if ms == null or not ms.alive:
		return
	if ms.visible_to(team):
		ems_at = ms.global_position
		ems_rot = ms.rotation
		ems_hp = ms.hull_frac()
		ems_t = world.time
		ems_lost = false
	elif (ems_t < 0.0 or world.time - ems_t >= LOST_AFTER_S) and world.vision.is_visible(team, known_ems()["pos"] as Vector2):
		ems_lost = true


## The enemy mothership as our computer players know it: {"pos", "rot", "hp" (hull as a fraction), "lost"
## (we have looked where it was and it was gone)}. Before the first sight it is at its starting place with a full
## hull. With the memory off it is the live one, never lost.
func known_ems() -> Dictionary:
	var enemy := Rules.enemy_of(team)
	if not ms_memory:
		var ms := world.mothership(enemy)
		return {"pos": ms.global_position, "rot": ms.rotation, "hp": ms.hull_frac(), "lost": false}
	if ems_t < 0.0:
		return {"pos": world.map.mothership_pos[enemy], "rot": float(world.map.mothership_facing[enemy]), "hp": 1.0, "lost": ems_lost}
	return {"pos": ems_at, "rot": ems_rot, "hp": ems_hp, "lost": ems_lost}


## How far point `p` is from the hull of the enemy mothership where we know it (negative inside): the hull's own
## maths, its length and width read from the ship, on the place and turn of known_ems().
func known_ems_hull_dist(p: Vector2) -> float:
	var enemy := Rules.enemy_of(team)
	var ms := world.mothership(enemy)
	if not ms_memory:
		return ms.hull_dist(p)
	# (The fields are read straight, not through known_ems(): a pilot asks this for every minion it might farm.)
	var seen := ems_t >= 0.0
	var c: Vector2 = ems_at if seen else world.map.mothership_pos[enemy]
	var f := Vector2.from_angle(ems_rot if seen else float(world.map.mothership_facing[enemy])) * ms.half_len
	return p.distance_to(Util.closest_on_segment(p, c + f, c - f)) - ms.beam * 0.5


## May a computer player of ours aim at mothership `u`: it is in our sight now (or the memory is off).
func ms_in_sight(u: Unit) -> bool:
	return not ms_memory or u.visible_to(team)


## The siege staging point on `lane` (where big ships gather first). The
## real code is TeamSiege.stage_point().
func siege_stage_point(lane: String) -> Vector2:
	return siege.stage_point(lane)


## The siege assault rally point on `lane` (close to the enemy mothership).
## The real code is TeamSiege.assault_point().
func siege_assault_point(lane: String) -> Vector2:
	return siege.assault_point(lane)


## Is the "defend the mothership!" call on at match time `now` (seconds)?
## The real code is TeamDefense.defending().
func defending(now: float) -> bool:
	return defense.defending(now)


# --- waypoint -------------------------------------------------------------------

## Put the rally waypoint at `p` for Rules.WAYPOINT_TIME (75 s), and note
## whether a human admiral placed it (`by_human`, see waypoint_by_human).
## AdmiralCommand.set_waypoint() calls this, for human and AI admirals.
func set_waypoint(p: Vector2, by_human: bool = false) -> void:
	waypoint = p
	waypoint_until = world.time + Rules.WAYPOINT_TIME
	waypoint_by_human = by_human


## Is a waypoint set, and not run out yet?
func has_waypoint() -> bool:
	return waypoint != Vector2.INF and world.time < waypoint_until


## Is point `p` inside the live waypoint's circle (Rules.WAYPOINT_RADIUS,
## 1,200 units)? Our ships there get the waypoint bonuses (ShipStats).
func in_waypoint(p: Vector2) -> bool:
	return has_waypoint() and p.distance_to(waypoint) < Rules.WAYPOINT_RADIUS


# --- respawn strain (forwarding to TeamStrain) ----------------------------------

## A pilot of ours just respawned (minions don't count). Many respawns in a
## short time strain the mothership. MatchRules calls this. The real code
## is TeamStrain.note_respawn().
func note_respawn() -> void:
	strain.note_respawn()


# --- tick -----------------------------------------------------------------------

## One tick for this team; `dt` is the tick's length in seconds. World's
## tick loop calls it for both teams. The order of the steps is part of
## how the game behaves, so keep it.
func tick(dt: float) -> void:
	# Step 1: once a second, check whether enemy big ships are attacking
	# our mothership (TeamDefense).
	defense.tick(dt)
	var ms: Mothership = world.mothership(team)
	# Step 2: count down respawn strain (even while the mothership is gone).
	strain.tick(dt)
	# Step 3: no income, building or research while our mothership is
	# destroyed.
	if ms == null or not ms.alive:
		return
	# Step 4: the mothership's own income, in credits per second (a tuned
	# number: a feature module may change it, see Rules.tune).
	earn(float(Rules.tune("mothership_skim", Rules.MOTHERSHIP_SKIM)) * dt)
	# Step 4b: the build list (Production): finished items leave, ships being built
	# count up and arrive, and items waiting for ore start if they can pay. It runs
	# before the old queues so an item it starts moves on this very tick.
	production.tick(dt)
	# Step 5: move the facility and research queues on (TeamTech).
	tech.tick(dt, ms)
	# Step 6: build mining drones (TeamDrones).
	_drone_line(dt)


# --- mining drones (forwarding to TeamDrones) -----------------------------------

## One of our mining drones was destroyed while working node `node_id`, at
## match time `now` (seconds). MiningDrone calls this. The real code is
## TeamDrones.note_drone_loss().
func note_drone_loss(node_id: String, now: float) -> void:
	drone_line.note_drone_loss(node_id, now)


## How many of our drones were lost at node `node_id` in the last `window`
## seconds (150 unless told otherwise). The real code is
## TeamDrones.danger().
func drone_danger(node_id: String, now: float, window: float = 150.0) -> int:
	return drone_line.danger(node_id, now, window)


## Build mining drones for one tick of `dt` seconds: free ones when we are
## short, and the ones the admiral ordered. The real code is
## TeamDrones.tick().
func _drone_line(dt: float) -> void:
	drone_line.tick(dt)


## How many ordered mining drones are not yet built: the one being built in
## drone_queue plus the ones waiting or on hold in the build list.
func drones_queued() -> int:
	return drone_queue.size() + production.idle_count(Production.DRONE)
