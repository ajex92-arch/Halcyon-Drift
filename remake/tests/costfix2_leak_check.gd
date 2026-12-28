extends Node
## WHAT THIS IS: the check that a match's sight and damage parts are freed when its world is: the
## Vision, its ray caster and cover part, the Combat and its beam part. Before World._exit_tree()
## let them go they held each other for ever, one more set for each New Match of a session.
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --force-hud --seed=7 --test=costfix2_leak_check
## Prints "FAIL ..." lines and "costfix2_leak_check: N failures" last.
##
## HOW IT WORKS: it lets a match run a second and a half, keeps a weak link to each of the five
## objects on a node beside the main scene (which New Match does not take away), starts the match
## again as the pause menu's Restart does (Game.restart_match) and, in the new match, asks every
## old link whether its object is still there. It does that twice in a row, and main.gd loads this
## test afresh each time.
##
## WHO USES IT: main.gd loads it for --test=costfix2_leak_check.

## The name of the node beside the main scene that keeps the links between matches.
const KEEPER := "Costfix2Keeper"
## Restarts to make.
const ROUNDS := 2
## Physics frames a match runs before it is looked at.
const FRAMES := 90

## The running match.
var world: World


## main.gd calls this once a match.
func setup(w: World) -> void:
	world = w
	_run()


## Judge the old match's links, if there was one, then keep this match's and restart, or end.
func _run() -> void:
	var keeper := get_tree().root.get_node_or_null(KEEPER)
	if keeper == null:
		keeper = Node.new()
		keeper.name = KEEPER
		keeper.set_meta("round", 0)
		keeper.set_meta("fails", 0)
		keeper.set_meta("links", {})
		get_tree().root.add_child.call_deferred(keeper)
	for i in FRAMES:
		await get_tree().physics_frame
	var done: int = keeper.get_meta("round")
	var fails: int = keeper.get_meta("fails")
	var links: Dictionary = keeper.get_meta("links")
	for label: String in links:
		var gone: bool = (links[label] as WeakRef).get_ref() == null
		print("PROBE costfix2_leak_check: match %d's %s is %s" % [done, label, "freed" if gone else "STILL IN MEMORY"])
		if not gone:
			fails += 1
			print("FAIL costfix2_leak_check: match %d's %s is still there after its world was freed" % [done, label])
	if done >= ROUNDS:
		print("costfix2_leak_check: %d failures" % fails)
		get_tree().quit()
		return
	keeper.set_meta("round", done + 1)
	keeper.set_meta("fails", fails)
	keeper.set_meta("links", {
		"vision": weakref(world.vision),
		"ray caster": weakref(world.vision.rays),
		"cover part": weakref(world.vision.cover),
		"combat": weakref(world.combat),
		"beam part": weakref(world.combat.beam_area),
	})
	Game.restart_match("pilot")
