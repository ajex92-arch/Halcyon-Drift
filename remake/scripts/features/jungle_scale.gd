class_name JungleScaleFeature
extends RefCounted
## WHAT THIS IS: the feature module for the "jungle_scale" rule variant (fork
## teamfights_jungle, idea D3). The jungle grows with the match: camps pay
## more and fight harder as the minutes pass, and after 20:00 the AI
## junglers ambush hurt enemy pilots near the jungle exits. REQ-CHANGE: none.
##
## HOW IT WORKS:
##   - Camps grow in steps: the match's step is the whole number of 5-minute
##     blocks passed, never more than 6 (30:00). A camp made while the match
##     runs takes it as it spawns; after that a camp takes a step only while it
##     rests (no target, reset timer run out, hull full), so it stays full. In a
##     fight or healing it keeps its step.
##   - A camp's step sets its pay, x(1 + 0.08 x step) (Derelict.reward_mult,
##     read by Economy), and its hull and gun damage, x(1 + 0.05 x step). A Scum
##     Fighter takes its carrier's step when it is launched. The neutral
##     Dreadnought is no camp and does not grow, nor do its fighters.
##   - Growth is one rule for the whole match: it works only when the switch is
##     on for the match (--variant or the preset). A team's own --variant-team0
##     or --variant-team1 does not turn it on.
##     The ambush needs that same match switch.
##   - The feed shows GROWTH_LINE once, at the first step the match reaches after
##     its start; never on a map without camps.
##   - The AI rule (pilot_think): after 20:00 a jungler with most of its hull
##     "gangs" a lane when (1) that lane's enemy wave has gone past the
##     middle node (some enemy minion on it is nearer our end than the lane's
##     middle) and (2) a visible enemy pilot below 50% hull is within 5,000 of
##     a jungle exit of that lane (and within 8,000 of the jungler). The
##     jungler then hunts that pilot instead of clearing camps. It never
##     reads skill. No random numbers are drawn.
##     The team must see that minion too, and a hull with the role no_hunt
##     never ambushes.
## Usage counts: "gank_attempts" (a jungler starts a hunt; at most one per
## jungler per 25 seconds).
##
## WHO USES IT: FeatureRegistry installs it for --variant=jungle_scale:on.
## PilotAI's feature hook calls pilot_think(). Derelict.setup() calls
## on_spawn(). Economy reads each derelict's reward_mult.

## The variant key this module belongs to.
const KEY := "jungle_scale"
## Extra camp reward per 5 minutes of match time (0.08 = +8%).
const REWARD_PER_5 := 0.08
## Extra derelict hull and gun damage per 5 minutes (0.05 = +5%).
const STRENGTH_PER_5 := 0.05
## Match time (seconds) from which the AI junglers gank: 20:00.
const GANK_FROM := 1200.0
## An enemy pilot below this hull fraction is a gank target.
const GANK_HULL := 0.5
## The enemy pilot must be within this many world units of a jungle exit.
const EXIT_RANGE := 5000.0
## ...and within this many world units of the jungler.
const GANK_REACH := 8000.0
## Seconds before the same jungler can count another gank attempt.
const GANK_COOLDOWN := 25.0
## Seconds between two refreshes.
const STEP := 2.0
## Seconds of match time per growth step (5 minutes).
const STEP_SECONDS := 300.0
## The last growth step, reached at 30:00.
const LAST_STEP := 6
## The feed line shown once, when the camps take their first step (draft words).
const GROWTH_LINE := "Jungle camps grow every 5 minutes"

## The match.
var world: World
## Unit uid -> the growth step that derelict or snub has now.
var camp_step := {}
## True when the switch is on for the whole match: only then do camps grow.
## Junglers ambush only then, too.
var grows := false
## The step at the first tick (-1 before it): a match that starts late says
## nothing about the steps before its start.
var first_step := -1
## True once the growth line was shown.
var told := false
## Jungler key (team * 100 + seat) -> the earliest match time of its next
## counted gank attempt.
var gank_next := {}
## Jungler key -> the match time of the last think its ambush took over.
var ambush_t := {}
## For each team, lane id -> true when the ENEMY wave on that lane is past the
## middle node (refreshed every STEP seconds).
var past_middle: Array = [{}, {}]
## Lane id -> the jungle exits (world positions on that lane's centre line).
var exits := {}
## Seconds until the next refresh.
var _t := 0.0


## Hook the module into match `w`: list the jungle exits of each lane and
## start the tick.
func install(w: World) -> void:
	world = w
	for lane: String in MapLayout.LANE_ORDER:
		var pts: PackedVector2Array = w.map.lanes[lane]
		var list: Array = []
		for e: Dictionary in w.map.entrances:
			if Util.dist_to_polyline(e["lane"], pts) < 600.0:
				list.append(e["lane"])
		exits[lane] = list
	# Growth is one rule for the whole match: the match-wide switch decides, never one team's own.
	grows = not ["", "off"].has(Game.variant(KEY))
	w.tick_hooks.append(Callable(self, "tick"))


## The growth step at match time `t`: the whole 5-minute blocks passed, never
## more than LAST_STEP.
static func step_at(t: float) -> int:
	return clampi(int(t / STEP_SECONDS), 0, LAST_STEP)


## Called by World every tick: give the monsters their growth step, show the
## growth line when it is due, and every STEP seconds refresh which enemy
## waves are past the middle.
func tick(dt: float) -> void:
	if grows:
		_grow_monsters()
		_tell()
	_t -= dt
	if _t > 0.0:
		return
	_t = STEP
	for t in 2:
		past_middle[t] = _waves_past_middle(t)


## Derelict.setup() calls this: a camp made while the match runs takes the
## match's step at once, before anything can fire at it or be hit by it.
func on_spawn(d: Derelict) -> void:
	if grows and _is_camp(d):
		_set_step(d, step_at(world.time))


## True when `d` is one of the map's camps (the Dreadnought is not).
func _is_camp(d: Derelict) -> bool:
	return world.jungle_director.camps.has(d.camp_id)


## Show GROWTH_LINE once, at the first step reached after the match's start, on
## a map that has camps.
func _tell() -> void:
	var now := step_at(world.time)
	if first_step < 0:
		first_step = now
	if not told and now > first_step and not world.jungle_director.camps.is_empty():
		told = true
		Events.feed.emit(GROWTH_LINE, "info", -1)


## A camp takes the match's step only while it rests (a camp not seen yet takes
## it at once). A Scum Fighter takes its carrier's step once, when it is first
## seen.
func _grow_monsters() -> void:
	var now := step_at(world.time)
	for u: Unit in world.monsters:
		if not u.alive:
			continue
		var want := now
		if u is Derelict:
			if not _is_camp(u as Derelict) or (camp_step.has(u.uid) and not _resting(u as Derelict)):
				continue
		elif u is SnubFighter:
			if camp_step.has(u.uid):
				continue
			var home_camp: Variant = (u as SnubFighter).carrier
			if not is_instance_valid(home_camp) or not _is_camp(home_camp as Derelict):
				continue
			want = int(camp_step.get((home_camp as Derelict).uid, now))
		else:
			continue
		_set_step(u, want)


## True while `d` rests: nobody to fight, its reset timer run out and its hull
## full (the comparison of Derelict's own reset).
func _resting(d: Derelict) -> bool:
	return not d.is_engaged() and d.engaged_t <= 0.0 and d.hull >= d.hull_max


## Put `u` (a derelict or a Scum Fighter) on growth step `step`: hull and gun
## damage, and for a derelict its pay.
func _set_step(u: Unit, step: int) -> void:
	var had := int(camp_step.get(u.uid, 0))
	camp_step[u.uid] = step
	if step == had:
		return
	var r := (1.0 + STRENGTH_PER_5 * step) / (1.0 + STRENGTH_PER_5 * had)
	var before := u.hull_max
	u.hull_max *= r
	var mounts: Array = []
	if u is Derelict:
		# A camp takes a step only as it spawns or at full hull: it stays full.
		u.hull = u.hull_max
		(u as Derelict).reward_mult = 1.0 + REWARD_PER_5 * step
		mounts = (u as Derelict).mounts
	else:
		# A fighter hit in the tick of its launch keeps that damage.
		u.hull += u.hull_max - before
		mounts = [(u as SnubFighter).mount]
	for m: WeaponMount in mounts:
		# Each gun gets its own copy of the weapon data (the shared table
		# must not change) with the damage scaled.
		var d: Dictionary = m.def.duplicate()
		d["dmg"] = float(d["dmg"]) * r
		m.def = d


## For team `t`: lane id -> true when an ENEMY minion on that lane is nearer
## team `t`'s end than the lane's middle (the enemy wave is "past the middle
## node").
## Only a minion that team `t` sees counts.
func _waves_past_middle(t: int) -> Dictionary:
	var out := {}
	for lane: String in MapLayout.LANE_ORDER:
		var pts := MapLayout.lane_points(lane, t)
		var half := Util.polyline_length(pts) * 0.5
		for m: Minion in world.minions:
			if m.alive and m.team != t and m.lane == lane and m.visible_to(t) and float(Util.project_on_polyline(m.global_position, pts)["s"]) < half:
				out[lane] = true
				break
	return out


## The best gank target for jungler `ship` of team `team`: the nearest visible
## enemy pilot below GANK_HULL hull, within EXIT_RANGE of a jungle exit of a
## lane whose enemy wave is past the middle, and within GANK_REACH of the
## jungler. null when there is none.
func _target_for(team: int, ship: Ship) -> Ship:
	var best: Ship = null
	var bd := GANK_REACH
	for s: Ship in world.ships:
		# Enemy PILOTS only: a bought ship or a wingman (a crew) is never the ambush's prey.
		if s.profile == null or s.profile.is_crew:
			continue
		if not s.alive or s.team == team or s.hull_frac() >= GANK_HULL or not s.visible_to(team):
			continue
		var d := s.global_position.distance_to(ship.global_position)
		if d >= bd:
			continue
		for lane in past_middle[team]:
			for ex: Vector2 in exits[lane]:
				if ex.distance_to(s.global_position) < EXIT_RANGE:
					best = s
					bd = d
					break
			if best == s:
				break
	return best


## Feature hook (PilotAI._feature_takes_over): after GANK_FROM a jungler with
## most of its hull hunts a gank target (see HOW IT WORKS). Returns true when
## it set the goal and target.
## Never with the match's switch off, or in a hull with the role no_hunt.
func pilot_think(brain: PilotAI, ship: Ship) -> bool:
	if not grows or not PilotGoals.in_jungle(brain) or brain.profile.role != "jungle" or world.time < GANK_FROM:
		return false
	if ship.hull_frac() < 0.6 or brain.fallback_t > 0.0 or Ships.has_role(ship.hull_id, "no_hunt"):
		return false
	var prey := _target_for(brain.profile.team, ship)
	if prey == null:
		return false
	var key := brain.profile.team * 100 + brain.profile.slot
	if world.time >= float(gank_next.get(key, 0.0)):
		Game.count_usage("gank_attempts")
		gank_next[key] = world.time + GANK_COOLDOWN
	ambush_t[key] = world.time
	brain.target = prey
	brain.lock_target = prey
	brain.intent = "prey"
	brain.goal = prey.global_position
	return true


## True when the think `brain` is making now is an ambush (PilotLog words it).
func ambushing(brain: PilotAI) -> bool:
	return float(ambush_t.get(brain.profile.team * 100 + brain.profile.slot, -1.0)) == world.time
