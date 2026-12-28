class_name AdmiralDroneRule
extends RefCounted
## WHAT THIS IS: the computer Admiral's simple drone rule. Today a computer drone picks its own ore node on every
## trip and the computer Admiral only builds drones. With this rule on, the computer Admiral also sends its free
## drones to the ore nodes it may mine, each node up to its limit: the second number of the node's X/Y figure (X
## is how many of the team's drones are at the node, Y how many it supports without running dry).
##
## HOW IT WORKS: once each time the computer Admiral thinks (AdmiralAI.tick, right after its drone steps) sends() is
## called for the team. When the team's switch (the rule variant "ai_drone_rule") is not "on" it returns at once and
## changes nothing, so a match with the switch off plays exactly as it did before the rule existed. Otherwise it
## looks at every node of its own side the team may mine (wanted(), with side equal to the team; the other nodes are not ranked), keeps those still below their limit (X below Y), skips a node
## where the team lost a drone in the last 150 seconds (the automatic choice's loss memory), takes the one with the
## most ore left (a tie goes to the lower node id), takes the nearest living drone
## of the team that has no order of its own (assign is empty: a drone a human sent is never touched), and sends it with the same DRONE_SEND
## order a human Admiral gives (AdmiralCommand.send_drone, so it has the same refusals). At most one drone is sent
## per team per think. A drone that was sent keeps its node for good (MiningDrone.send_to), so the rule sends each
## drone once and never moves it again, even when its node later runs low. Every send is written down in `sent`,
## which only the rule's check reads. The rule reads the world as it is (no fog), and it does not count a send as a
## hull bought.
##
## WHO USES IT: AdmiralAI.tick calls sends(); tests/ai_drone_rule_check.gd reads `sent` and calls wanted().

## How many of the latest sends `sent` keeps. A placeholder number, not a feel value: a match sends far fewer.
const KEEP_SENT := 256
## A node with less ore than this left is dry and is not wanted (the same cutoff the automatic choice uses).
const DRY_ORE := 80.0

## The latest sends, oldest first, at most KEEP_SENT of them. Each is a Dictionary: uid (the drone), node_id,
## x and y (the node's figure numbers just before the send), refused (the text send_drone returned, "" when it
## went through), cargo_before and cargo_after (the drone's hold before and after), picked_ore (the ore left at the
## node it was sent to) and best_ore (the most ore left among the own-side nodes below their limit and with no team loss in the last 150 seconds, at that moment).
static var sent: Array = []


## Does the rule want node `n` for `team` at all (not counting its limit)? No for a node with no ore rocks (a lane
## turret site), the other team's own node, a node with under DRY_ORE left, and a node the enemy holds with a live
## turret.
static func wanted(n: ResourceNode, team: int) -> bool:
	if n.ore.size() == 0:
		return false
	if MapLayout.is_team_kind(n.node_kind) and n.side != team:
		return false
	if n.total_ore() < DRY_ORE:
		return false
	if n.owner_team() == Rules.enemy_of(team):
		return false
	return true


## The nearest living mining drone of `team` that has no order of its own, to world position `at`; null when there
## is none. A tie goes to the lower unit number.
static func _free_drone_near(team: int, world: World, at: Vector2) -> MiningDrone:
	var best: MiningDrone = null
	var best_d := INF
	for d in world.mining_drones:
		if d.team != team or not d.alive or d.assign != "":
			continue
		var dist := d.global_position.distance_to(at)
		if dist < best_d or (is_equal_approx(dist, best_d) and best != null and d.uid < best.uid):
			best_d = dist
			best = d
	return best


## The rule for one think of `team`'s computer Admiral in `world`: send one free drone to the node with the most ore
## left among the wanted own-side nodes that are below their limit and have had no team loss in the last 150 seconds (a tie goes
## to the lower node id). Returns how many drones it sent (0 or 1). Returns 0 at
## once, with nothing read or changed, unless the team's switch is "on".
static func sends(team: int, world: World) -> int:
	if Game.variant_for(team, "ai_drone_rule") != "on":
		return 0
	var pick: ResourceNode = null
	var pick_x := 0
	var pick_y := 0
	var best_ore := -1.0
	for n: ResourceNode in TeamView.of(world, team).own_nodes():
		if not wanted(n, team):
			continue
		var nums := n.numbers(team)
		if nums.is_empty():
			continue
		var x := int(nums["drones"])
		var y := ResourceNode.drones_supported(float(nums["refill"]), float(nums["draw"]))
		if x >= y:
			continue
		# A node where the team lost a drone in the last 150 s is skipped (the automatic choice's loss memory)
		if world.teams[team].drone_danger(n.node_id, world.time) > 0:
			continue
		var ore := n.total_ore()
		var own := n.side == team
		if not own:
			continue
		if pick == null or ore > best_ore or (is_equal_approx(ore, best_ore) and n.node_id < pick.node_id):
			pick = n
			pick_x = x
			pick_y = y
			best_ore = ore
	if pick == null:
		return 0
	var drone := _free_drone_near(team, world, pick.global_position)
	if drone == null:
		return 0
	var cargo_before := drone.cargo
	var refused := world.command.send_drone(team, drone.uid, pick.node_id)
	sent.append({
		"uid": drone.uid, "node_id": pick.node_id, "x": pick_x, "y": pick_y, "refused": refused,
		"cargo_before": cargo_before, "cargo_after": drone.cargo, "picked_ore": pick.total_ore(), "best_ore": best_ore,
	})
	while sent.size() > KEEP_SENT:
		sent.pop_front()
	return 1 if refused == "" else 0
