extends Node
## WHAT THIS IS: the pictures of the alert list's rows for a holed bought ship: one "Breach" row (a Flak) and one
## "Sealing" row (a Destroyer in group 2), then the same with that Destroyer selected. It is for people to look at, not a pass
## or fail check. It prints "damage6_shots: " and the rows' words as its last line.
##
## HOW IT WORKS: it waits for the Admiral's alert feed, stops the match's physics (the HUD still runs), makes the two
## ships at once beside the mothership, opens one breach in each, lets the feed poll and saves the screen. Headless it
## takes no picture and only prints the words.
##
## HOW TO RUN IT (needs a window):
##   godot --path remake --resolution 1280x720 -- --auto --role=admiral --bot=input --no-admiral-ai --force-hud --seed=7
##       --variant=damage_model:on --test=damage6_shots --shots=<dir>
##
## WHO USES IT: main.gd loads it for --test=damage6_shots; the lead runs it.

## The running match (set by setup()).
var world: World
## The folder the picture goes into (--shots).
var dir := ""
## True once the run has started.
var _started := false


## Main calls this once the match is built.
func setup(w: World) -> void:
	world = w
	dir = str(Game.opt("shots", OS.get_user_data_dir()))
	DirAccess.make_dir_recursive_absolute(dir)
	get_tree().root.size = Vector2i(1280, 720)
	process_mode = Node.PROCESS_MODE_ALWAYS


## Start once, when the HUD's alert feed exists.
func _process(_dt: float) -> void:
	if world == null or _started:
		return
	var hud := get_tree().root.find_child("Hud", true, false) as Hud
	if hud == null or hud.command_view == null or hud.command_view.alert_feed == null:
		return
	_started = true
	_run(hud)


## Let `n` frames pass.
func _frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


## A bought `hull` of the human's team at `at` with one breach: its squadron.
func _holed(hull: String, at: Vector2) -> Squad:
	var prod: Production = world.teams[world.human_team].production
	var it: Dictionary = prod.spawn_now(hull, 1)
	var rec := world.squads.get(int(it["squad"])) as Squad
	var s: Ship = SquadronThink.live_ships(world, rec)[0]
	s.global_position = at
	s.velocity = Vector2.ZERO
	s.air_crew.open_breach(0, 9999, null)
	world.registry.rebuild_hashes()
	return rec


## Make the two ships, wait for the rows, save the screen and print them.
func _run(hud: Hud) -> void:
	await _frames(30)
	world.set_physics_process(false)
	var home := world.mothership(world.human_team).global_position
	_holed("flak", home + Vector2(1500.0, 0.0))
	var ids: Array[int] = [_holed("destroyer", home + Vector2(1500.0, 500.0)).id]
	hud.command_view.groups.set_group(2, ids)
	await _frames(60)
	var feed := hud.command_view.alert_feed
	feed.poll()
	feed.refresh()
	await _frames(20)
	var words := PackedStringArray()
	for r: AlertFeed.AlertRow in feed._rows:
		if r.visible:
			words.append("%s %s" % [r._text.text, r._age.text])
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join("damage6_rows.png"))
	# The same with the Destroyer's squadron selected: the selection's header says its ship function.
	hud.overlay.set_selection(ids, false)
	hud.command_view.refresh()
	hud.layout.apply()
	await _frames(20)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join("damage6_selected.png"))
	print("damage6_shots: ", ", ".join(words))
	get_tree().quit()
