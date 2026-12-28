extends Node
## WHAT THIS IS: the picture tour of what the player sees of the damage model, on the real HUD. It saves twelve pictures: a Fighter's
## cockpit, a whole Destroyer, two breaches and their warning, a crew with no air and the ring's sign, a corvette low on crew, the card
## of a slow death, the fourth picture again in a 1366 x 657 window, a repair kit kept, a watched teammate whose crew was lost, the
## pause menu's ring switches, the end of the Help page on flying and the Hangar's kits. It is for people to look at, not a pass or
## fail check. It prints "damage4b_shots: N pictures" as its last line.
##
## HOW IT WORKS: it waits for the human pilot's ship, stops the match's physics (the HUD still runs), flies the human in each hull in
## turn, sets crew, air and breaches by hand, steps the warnings once and saves the screen. Headless it takes no picture.
##
## HOW TO RUN IT (needs a window):
##   godot --path remake --resolution 1280x720 -- --auto --role=pilot --seed=7 --variant=damage_model:on
##       --test=damage4b_shots --shots=<dir>
##
## WHO USES IT: main.gd loads it for --test=damage4b_shots; the lead runs it.

const DT := 1.0 / 60.0

## The running match (set by setup()).
var world: World
## The folder the pictures go into (--shots).
var dir := ""
## Pictures saved so far.
var taken := 0
## True once the tour has started.
var _started := false
## The HUD, found when the tour starts.
var _hud: Hud


## Main calls this once the match is built.
func setup(w: World) -> void:
	world = w
	dir = str(Game.opt("shots", OS.get_user_data_dir()))
	DirAccess.make_dir_recursive_absolute(dir)
	get_tree().root.size = Vector2i(1280, 720)
	process_mode = Node.PROCESS_MODE_ALWAYS


## Start once, when the HUD and the human's live ship exist.
func _process(_dt: float) -> void:
	if world == null or _started or get_tree().root.find_child("Hud", true, false) == null:
		return
	if world.human == null or world.human.ship == null or not is_instance_valid(world.human.ship) or not world.human.ship.alive:
		return
	_started = true
	_run()


## Let `n` frames pass.
func _frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


## Put the human in a new ship of hull `hid`, in open space, and let the warnings see it once.
func _fly(hid: String) -> Ship:
	var h := world.human
	if h.ship != null and is_instance_valid(h.ship) and h.ship.alive:
		world.try_dock(h.ship, true)
	h.state = "docked"
	h.hull_id = hid
	var s := world.launch(h)
	s.global_position = Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
	s.velocity = Vector2.ZERO
	world.registry.rebuild_hashes()
	_hud.toast_box.show_text("", false)
	_hud.toast_box.visible = false
	# The Hangar would cover the ship and the death card.
	_hud.hangar.visible = false
	_hud.life_tick(DT)
	await _frames(90)
	return s


## Open a breach in section `sec` of `s`.
func _hole(s: Ship, sec: int) -> void:
	s.armour.a_hp[sec] = 0
	s.air_crew.open_breach(sec, 9999, null)


## Save the screen as `file` once the screen has settled.
func _shot(file: String) -> void:
	await _frames(20)
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(file + ".png"))
	taken += 1
	print("shot ", file)


## The tour.
func _run() -> void:
	await _frames(5)
	_hud = get_tree().root.find_child("Hud", true, false) as Hud
	world.set_physics_process(false)
	var s := await _fly("fighter")
	s.parts.hp[s.parts.cockpit] = int(s.parts.rows[s.parts.cockpit]["hp_max"]) * 80 / 100
	await _shot("damage4b_1_fighter_cockpit_80")
	s = await _fly("destroyer")
	await _shot("damage4b_2_destroyer_whole")
	_hole(s, 0)
	_hole(s, 3)
	_hud.life_tick(DT)
	await _shot("damage4b_3_two_breaches")
	s.air_crew.air = 0
	s.air_crew.set_alive(s.air_crew.full * 24 / 100)
	_hud.life_tick(DT)
	await _shot("damage4b_4_no_air")
	get_tree().root.size = Vector2i(1366, 657)
	_hud.layout.apply()
	await _shot("damage4b_7_no_air_1366")
	get_tree().root.size = Vector2i(1280, 720)
	_hud.layout.apply()
	s = await _fly("logistics")
	s.air_crew.set_alive(s.air_crew.full / 4)
	_hud.life_tick(DT)
	await _shot("damage4b_5_corvette_crew_25")
	# A repair kit on a whole ship is kept, and says why.
	world.human.credits += 500.0
	world.human.buy_kit()
	s = await _fly("destroyer")
	s.use_repair_kit()
	await _shot("damage4b_8_kit_kept")
	s = await _fly("destroyer")
	_hole(s, 0)
	s.air_crew.air = 0
	while s.alive and world.tick_count < 1000000:
		world.time += DT
		world.tick_count += 1
		s._timers(DT)
	_hud.life_tick(DT)
	await _frames(30)
	_hud.hangar.visible = false
	await _shot("damage4b_6_slow_death_card")
	await _watch_a_lost_crew()
	await _menus()
	print("damage4b_shots: %d pictures" % taken)
	get_tree().quit()


## The words for a ship lost with its crew: the human, dead by now, watches a teammate whose crew drains away, and the feed
## gets the same teammate's line as an Admiral's ship.
func _watch_a_lost_crew() -> void:
	for p: PilotProfile in world.profiles:
		if p == world.human or p.team != world.human_team or p.is_crew:
			continue
		if p.ship == null or not is_instance_valid(p.ship) or not p.ship.alive:
			p.state = "docked"
			p.hull_id = "destroyer"
			world.launch(p)
		var mate := p.ship
		if mate == null:
			continue
		mate.global_position = Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
		world.registry.rebuild_hashes()
		world.camera.watch_ship(mate)
		await _frames(30)
		world.combat.kill(mate, ShipLife.slow_note(mate))
		var field := AdmiralField.new(world, world.human_team)
		field.profile = p
		field.on_trip = true
		field.trip = {"start": world.time, "reason": "defend", "hull": "destroyer", "resupplies": 0}
		field._end("destroyed")
		await _frames(30)
		_hud.hangar.visible = false
		await _shot("damage4b_9_teammate_lost_crew")
		return


## The screens with a text of the model that no flight shows: the pause menu's ring switches, the end of the Help page on
## flying and the Hangar's kits.
func _menus() -> void:
	_hud.panels.toggle_pause_menu()
	_hud.pause_menu.ask(PauseMenu.VIEW_PARTS)
	await _shot("damage4b_10_pause_ring_parts")
	_hud.pause_menu.resume()
	_hud._toggle_help()
	_hud.help._show("Flying")
	await _frames(5)
	(_hud.help.get_node("Col/Scroll") as ScrollContainer).scroll_vertical = 100000
	await _shot("damage4b_11_help_flying_end")
	_hud._toggle_help()
	_hud.hangar.visible = true
	_hud.hangar._set_tab("Kits")
	await _shot("damage4b_12_hangar_kits")
