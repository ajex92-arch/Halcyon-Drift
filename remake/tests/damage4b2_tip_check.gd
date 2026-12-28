extends RtsUiCheckBase
## WHAT THIS IS: the check of the Admiral's selection tooltips with the damage model on: ship function, crew and the count of breached
## ships take the place of the hull.
##
## HOW IT WORKS: the base fills both fleets and finds the HUD; the check selects a squadron of ships with a crew through the overlay,
## reads its tag's tooltip, opens a breach on one ship and reads it again. With the switch off it prints the tooltips' md5 (compared
## by hand between two builds).
##
## HOW TO RUN IT: see RtsUiCheckBase (--test=damage4b2_tip_check, plain and with --variant=damage_model:on).
##
## WHO USES IT: main.gd loads it for --test=damage4b2_tip_check.


## Set the name printed in front of the result line.
func _init() -> void:
	label = "damage4b2_tip_check"


## Select the squadrons `ids` and lay the selection out.
func _select(ids: Array[int]) -> void:
	hud.overlay.set_selection(ids, false)
	hud.command_view.refresh()
	hud.layout.apply()
	hud.command_view.refresh()


## The tooltip of the tag that stands for squadron `id` alone ("" when there is none).
func _tip_of(id: int) -> String:
	var sel := hud.command_view.sel
	for i in sel.POOL:
		if (sel._tag_ids[i] as Array) == [id]:
			return (sel._tags[i] as SelectionTag).tooltip_text
	return ""


## The cases.
func run() -> void:
	var on := Game.variant_for(world.human_team, "damage_model") == "on"
	var crewed: Squad = null
	for rec: Squad in squads():
		var ships := RtsSelect.ships_of(world, rec)
		if not ships.is_empty() and CrewData.HULLS.has(rec.hull_id):
			crewed = rec
			break
	check("setup: a squadron of ships with a crew", crewed != null)
	if crewed == null:
		return
	_select([crewed.id])
	var ships := RtsSelect.ships_of(world, crewed)
	var tip := _tip_of(crewed.id)
	if not on:
		print("damage4b2_tip_check: INFO off tip md5 %s: %s" % [tip.md5_text(), tip])
		check("off: the tooltip says the hull", tip.contains(", hull ") and not tip.contains("crew"), tip)
		return
	check("whole: function and crew take the hull's place", tip.contains("ship function ") and tip.contains(", crew 100%") and not tip.contains(", hull ") and not tip.contains("breached"), tip)
	var s := ships[0]
	s.armour.a_hp[0] = 0
	s.air_crew.open_breach(0, 7, null)
	hud.command_view.refresh()
	tip = _tip_of(crewed.id)
	var share := 0.0
	for one in ships:
		share += one.air_crew.share()
	var want := ", crew %d%%, 1 breached" % ShipMeter.pct(share / float(ships.size()))
	check("holed: the crew's mean and one breached",tip.contains(want) and not tip.contains(", hull "), "%s / want %s" % [tip, want])
