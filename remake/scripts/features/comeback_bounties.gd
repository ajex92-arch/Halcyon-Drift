class_name ComebackBountiesFeature
extends RefCounted
## WHAT THIS IS: the feature module for idea C2 (variants bounties:on and
## bounties:equal): accrued pilot bounties, and big structure bounties that
## only the team that is BEHIND can earn. It is the "earned way back" for a
## trailing team, and the alternative to the admiral fork's F2.
##
## HOW IT WORKS:
##  (a) Accrued bounty. Every pilot has a running score. It grows by 1 for
##  every 3 credits earned from kills and assists, and by 1 for every 20
##  credits from minions and derelicts (Events.credits_earned). The first
##  100 points are a buffer; the bounty is the score above it, at most 700.
##  When that pilot's ship is destroyed, the killer's bounty grows by it
##  (World.bounty_hooks, read by Economy._ship_killed) and the score is
##  reset to 0. This replaces the 50-per-streak shutdown bonus (the tuned
##  number shutdown_per_streak is set to 0); the ace buff is unchanged.
##  While the killer's team is ahead, that is while the team it killed is
##  behind, that payout is halved; it is paid whole to a team that is behind,
##  and whole when nobody is behind. Nothing is paid once the match is over.
##  The figure shown for it is what the receivers were credited (bounty_paid).
##  (b) Structure bounties. ComebackDirector keeps its own deficit D and says
##  when a team is "behind" (from 14:00, D of 3 for 60 s, plus a 30 s
##  linger). Each enemy turret or repair bay that team destroys while
##  behind pays 250 credits plus 75 for each turret the team is behind (at
##  most 1,000, and at most 4,000 a match to a team), the same on every
##  difficulty. Two thirds go to its pilots: 60% of that split among those who
##  damaged the structure in the last 15 s or flew within 3,000 of it, 40%
##  split among all of its pilots. One third goes to its treasury. A team
##  without a pilot gets the treasury's third only, and only that counts toward
##  the 4,000. A last hit by the structure's own side or by the Scum pays nobody.
##  With bounties:equal the pilots' part is split
##  equally among all its pilots, alive or dead, with no contributor share.
##  A gold ring and a banner show both teams which structures pay.
##  The AI uses it: it scores those enemy turrets 1.5 times better when
##  choosing a turret to push (World.push_weight_hooks), and the flex pilot
##  and the junglers within 8,000 of one fly off to attack it
##  (World.pilot_think_hooks). Counted in Game.usage as
##  "bounty_structure_kills", "bounty_structure_credits", "bounty_acc_paid"
##  and "bounty_diverts".
##
## WHO USES IT: FeatureRegistry installs it for --variant=bounties:on or
## bounties:equal. The kill feed (HudFeed) reads bounty_at_death() for the
## figure on a kill line that ended a streak; running_bounty() is the number
## a pilot carries now.

## The variant key.
const KEY := "bounties"
## The first points of the accrued score do not count (a buffer).
const ACC_BUFFER := 100.0
## The most accrued bounty a ship can carry, in credits.
const ACC_CAP := 700.0
## Credits earned from kills and assists per point of score.
const KILL_PER_POINT := 3.0
## Credits earned from minions and derelicts per point of score.
const MINION_PER_POINT := 20.0
## The share paid to the pilots who helped (the rest goes to all the pilots).
const CONTRIB_SHARE := 0.6
## The treasury's part of a structure bounty; the pilots get the rest (two to one).
const TREASURY_PART := 1.0 / 3.0
## Seconds back that a hit on the structure counts as helping.
const CONTRIB_WINDOW := 15.0
## A pilot this near (world units) to the structure when it falls also counts.
const NEAR_RANGE := 3000.0
## A payout earned while the killer's team is ahead, that is while the team it
## killed is behind, is multiplied by this (it is not cut when nobody is behind).
const LEADER_ACC_MULT := 0.5
## Flex pilots and junglers this near (world units) to a bounty structure
## fly off to attack it.
const DIVERT_RANGE := 8000.0
## The AI scores a bounty turret this many times better.
const PUSH_WEIGHT := 1.5

## The match.
var world: World
## The shared who-is-behind scorekeeper.
var director: ComebackDirector
## True for bounties:equal (the whole structure pay split equally).
var equal := false
## Each pilot's accrued score: PilotProfile -> points.
var score := {}
## The accrued bounty that was paid for each pilot's ship when it was last
## destroyed, after halving, rounded UP to a whole credit: PilotProfile -> int.
## Written by the pay hook after the halving, so a carried 300 reads 150 when the
## victim's team was behind and 300 when it was not, and a part-credit payment
## reads the next whole credit (0.5 reads 1, 1.5 reads 2, exactly 3.0 reads 3); a
## later death overwrites it, and it is 0 when nothing was paid. When the economy
## has paid the kill, bounty_paid() puts the credited sum here (with the
## receivers' gear and difficulty). Only the display reads it (bounty_at_death()).
var death_bounty := {}
## The same pay before rounding, for bounty_paid(): PilotProfile -> credits.
var hook_pay := {}
## The pilots currently flying off at a bounty structure: PilotProfile ->
## true. Used to count each diversion once.
var diverting := {}


## Switch the match to this idea (see HOW IT WORKS).
func install(w: World) -> void:
	world = w
	var value := Game.variant(KEY)
	if value != "on" and value != "equal":
		push_warning("bounties: unknown value \"%s\" (use off, on or equal); nothing changed" % value)
		return
	equal = value == "equal"
	# Step 1: (a) the accrued bounty replaces the streak bonus.
	Game.tunables["shutdown_per_streak"] = 0.0
	w.bounty_hooks.append(_accrued_bounty)
	Events.credits_earned.connect(_on_credits_earned)
	# Step 2: (b) the director, the structure payouts and the AI use.
	director = ComebackDirector.ensure(w)
	director.enable_banner()
	Events.unit_killed.connect(_on_unit_killed)
	w.push_weight_hooks.append(_push_weight)
	w.pilot_think_hooks.append(_divert)


## A pilot was paid: grow their accrued score (see HOW IT WORKS (a)).
func _on_credits_earned(p: RefCounted, amount: float, reason: String) -> void:
	var gain := 0.0
	if reason == "kill" or reason == "assist":
		gain = amount / KILL_PER_POINT
	elif reason == "minion" or reason == "derelict":
		gain = amount / MINION_PER_POINT
	if gain > 0.0:
		score[p] = minf(ACC_BUFFER + ACC_CAP, float(score.get(p, 0.0)) + gain)


## World.bounty_hooks entry: pilot `victim`'s ship `_ship` was destroyed.
## Returns the accrued bounty (score above the buffer, at most 700, halved
## when the killer's team is ahead, that is when the victim's team is behind,
## and whole when nobody is behind) and resets the score to 0. It also writes
## the credits paid, after halving, rounded up to a whole credit, into
## death_bounty (0 when nothing is paid); the pay it returns is not rounded.
func _accrued_bounty(victim: PilotProfile, _ship: Ship) -> float:
	var points := float(score.get(victim, 0.0))
	score[victim] = 0.0
	var pay := clampf(points - ACC_BUFFER, 0.0, ACC_CAP)
	if pay <= 0.0 or world.phase != "play":
		death_bounty[victim] = 0
		hook_pay[victim] = 0.0
		return 0.0
	if director.is_behind(victim.team):
		pay *= LEADER_ACC_MULT
	death_bounty[victim] = ceili(pay)
	hook_pay[victim] = pay
	Game.count_usage("bounty_acc_paid", int(pay))
	return pay


## Economy._ship_killed calls this after it has paid for `victim`'s ship. `share` is the credits the killer and helpers were
## really credited, divided by the kill's bounty (0 when nobody got it). The accrued part of that is the figure to show.
func bounty_paid(victim: PilotProfile, share: float) -> void:
	# (The 0.001 keeps a share that should be exactly 1 from rounding up to the next credit.)
	death_bounty[victim] = maxi(0, ceili(float(hook_pay.get(victim, 0.0)) * share - 0.001))


## The running bounty pilot `p` carries now, in whole credits (rounded down):
## their score above the buffer of 100, at most 700, and 0 for a pilot with no
## score. It reads and writes nothing; the display shows this number.
func running_bounty(p: PilotProfile) -> int:
	return int(clampf(float(score.get(p, 0.0)) - ACC_BUFFER, 0.0, ACC_CAP))


## The accrued bounty that was paid for pilot `p`'s ship when it was last
## destroyed, after halving, rounded up to a whole credit (a payment of 0.5 reads
## 1, 1.5 reads 2, exactly 3.0 reads 3; 0 when nothing was paid or they have not
## been destroyed). It reads nothing but the store the pay hook wrote.
func bounty_at_death(p: PilotProfile) -> int:
	return int(death_bounty.get(p, 0))


## Feature hook (the minimap): one ring with the running bounty beside it ("+300", in the ace colour) for each pilot who flies,
## carries a bounty above 0 and whose ship the team `vt` the minimap shows can see (vt below 0 is a spectator who sees all): the
## sight rule of the Tab list's Ship and Status cells (the Tab figure itself ignores sight) and of the minimap's dots; a feature that
## blacks a contact out (minimap_hides, the beacons variant) hides its mark too. The Fleet layer button hides the dots but not the
## marks. A bought ship's crew has none, and a pilot has at most one. It reads and writes nothing in the match.
func minimap_marks(vt: int) -> Array:
	var out: Array = []
	for p: PilotProfile in world.profiles:
		if p.is_crew or p.state != "flying" or p.ship == null or not is_instance_valid(p.ship) or not p.ship.alive:
			continue
		var carried := running_bounty(p)
		if carried <= 0:
			continue
		if not (vt < 0 or FogOff.is_on() or p.team == vt or p.ship.visible_to(vt)):
			continue
		var blacked_out := false
		for f: Object in world.features.values():
			if f.has_method("minimap_hides") and f.call("minimap_hides", p.ship, vt):
				blacked_out = true
				break
		if blacked_out:
			continue
		out.append({"pos": p.ship.global_position, "color": Palette.ACE, "shape": "ring", "r": 5.0, "text": "+%d" % carried})
	return out


## The news line when team `team` is paid `due` credits for the `what` it destroyed ("turret" or "repair bay").
static func paid_text(team: int, due: float, what: String) -> String:
	return "Catch-up pay: %s are paid %s for the %s." % [Rules.TEAM_NAMES[team], Util.money(roundf(due)), what]


## A unit died: if it was an enemy turret or repair bay destroyed by the
## team that is behind, pay the structure bounty (see HOW IT WORKS (b)).
func _on_unit_killed(unit: Node, info: RefCounted) -> void:
	var s := unit as Unit
	if s == null or (s.kind != Unit.K_TURRET and s.kind != Unit.K_BAY):
		return
	var team := Rules.enemy_of(s.team)
	if world.phase != "play" or team < 0 or not director.is_behind(team):
		return
	# Whose last hit: a known attacker of another side than `team` (the Scum, or the owner) pays nobody.
	# An unknown attacker (a bare DamageInfo) still pays.
	var hit := info as DamageInfo
	if hit != null:
		var who := hit.source_profile as PilotProfile
		var by: int = who.team if who != null else hit.source_team
		if by != team and (who != null or hit.source_uid >= 0 or by != Rules.NEUTRAL):
			return
	# Step 1: how much (ComebackDirector.pot, nothing once the team's match cap is
	# spent), and who is in the team.
	var total := director.pot(team)
	if total <= 0.0:
		return
	var for_pilots := total * (1.0 - TREASURY_PART)
	var pilots: Array = []
	for p: PilotProfile in world.profiles:
		if p.team == team and p.role != "admiral" and p.slot < Rules.PILOTS_PER_TEAM:
			pilots.append(p)
	# What will be paid comes off the allowance BEFORE any money moves, so nothing that happens during a payment can
	# spend the same rest twice. A team without a pilot is paid the treasury's part only.
	var due := total if not pilots.is_empty() else total * TREASURY_PART
	director.paid[team] += due
	var emptied := director.left(team) <= 0.0
	# Step 2: equal split, or the contributors' 60% and everybody's 40%. Catch-up pay is not multiplied by a difficulty:
	# what reaches the pilots and the treasury adds up to `due` on every one. earn() multiplies by income_mult itself,
	# so each amount is handed over divided by it.
	if pilots.is_empty():
		pass
	elif equal:
		for p: PilotProfile in pilots:
			p.earn(for_pilots / float(pilots.size()) / p.income_mult, "comeback")
	else:
		var helpers: Array = []
		var who := Economy.contributors(world, s, CONTRIB_WINDOW, 0.0)
		for p: PilotProfile in pilots:
			var near: bool = p.ship != null and is_instance_valid(p.ship) and p.state == "flying" and p.ship.global_position.distance_to(s.global_position) <= NEAR_RANGE
			if who.has(p) or near:
				helpers.append(p)
		var helper_pool := for_pilots * CONTRIB_SHARE if not helpers.is_empty() else 0.0
		var everyone_pool := for_pilots - helper_pool
		for p: PilotProfile in helpers:
			p.earn(helper_pool / float(helpers.size()) / p.income_mult, "comeback")
		for p: PilotProfile in pilots:
			p.earn(everyone_pool / float(pilots.size()) / p.income_mult, "comeback")
	# Step 3: the treasury, the news, the banner and rings, and the counters.
	world.teams[team].earn(total * TREASURY_PART / world.teams[team].income_mult)
	Events.feed.emit(paid_text(team, due, "turret" if s.kind == Unit.K_TURRET else "repair bay"), "info", -1)
	director.refresh()
	if emptied:
		Events.feed.emit("Catch-up pay used up: %s have had all 4,000 for this match." % Rules.TEAM_NAMES[team], "info", -1)
		_spent(team)
	Game.count_usage("bounty_structure_kills")
	Game.count_usage("bounty_structure_credits", roundi(due))
	Game.count_usage("bounty_structure_credits_%d" % team, roundi(due))


## Team `team`'s match cap has just been spent: the pilots who had flown off at a bounty structure let it go and think
## again.
func _spent(team: int) -> void:
	for p: PilotProfile in diverting.keys():
		if p.team != team:
			continue
		diverting.erase(p)
		var brain := world.pilot_ai.get(p) as PilotAI
		if brain != null:
			brain.target = null
			brain.lock_target = null
			brain.intent = ""
			brain.think_t = 0.0


## World.push_weight_hooks entry: while the pilot's team is behind, enemy
## turrets count 1.5 times better (their score, a distance, is divided).
func _push_weight(ship: Ship, t: Unit, score_in: float) -> float:
	if t.team == 1 - ship.team and director.is_behind(ship.team) and director.left(ship.team) > 0.0:
		return score_in / PUSH_WEIGHT
	return score_in


## World.pilot_think_hooks entry: a flex pilot or jungler of the team that
## is behind, healthy and within 8,000 of a bounty structure, flies off and
## attacks the nearest one. A ship that cannot enter the jungle only picks
## structures in the open lanes. A pilot who has accepted a living order to a
## named pilot (PilotPings) keeps that order's goal.
func _divert(ship: Ship, brain: PilotAI) -> void:
	var p := brain.profile
	if p.role != "flex" and p.role != "jungle":
		return
	var book := world.pings[ship.team] as PingBook
	if book != null and not book.is_empty():
		var order := book.newest_order_to(p.slot, world.tick_count)
		if order != null and order.state == PingData.STATE_ACCEPTED:
			# Let go of a structure picked earlier; the goal is the order's.
			if diverting.erase(p):
				brain.target = null
				brain.lock_target = null
			return
	if (brain.state != "lane" and brain.state != "jungle") or ship.hull_frac() < 0.6 or not director.is_behind(ship.team):
		diverting.erase(p)
		return
	# Step 1: the nearest bounty structure in reach.
	var best: Unit = null
	var best_d := DIVERT_RANGE
	for s: Unit in director.bounty_structures(ship.team):
		var dist := ship.global_position.distance_to(s.global_position)
		if dist < best_d and s.visible_to(ship.team) and (ship.is_small() or world.map.in_open_lane(s.global_position)):
			best_d = dist
			best = s
	if best == null:
		diverting.erase(p)
		return
	# Step 2: attack it (the same way the pilots push a turret).
	brain.target = best
	brain.lock_target = best
	brain.intent = "push"
	brain.goal = PilotTargeting.standoff(ship, best, ship.global_position)
	if not diverting.has(p):
		diverting[p] = true
		Game.count_usage("bounty_diverts")
