class_name MendMark
extends Node2D
## WHAT THIS IS: the small green plus that stands above a ship's bar and name and pulses while a repair bay's drone is
## mending that ship (BAYSEE1). The hull bar alone cannot say it: the cockpit is mended last, so the bar stands still
## for most of a short mending.
##
## HOW IT WORKS: ShipVisual makes one for its ship and calls follow() every frame. It only reads the match: the bay
## drones' `healing` and `target`. It is a child of the ship's painter, so fog, the icon layer and the view cull hide
## it together with the ship, and nothing of an unseen enemy shows. The plus is drawn once for each camera zoom; the
## pulse only changes the node's scale.
##
## WHO USES IT: ShipVisual; tests/baysee1_check.gd finds it by its node name, "MendMark".

## From tip to tip at 100 percent, in screen pixels.
const SIZE_PX := 14.0
## How thick the two arms are, in screen pixels.
const ARM_PX := 4.6
## The dark edge round the plus, so that it reads over flames and shields, in screen pixels.
const EDGE_PX := 1.0
## How far the pulse goes each way (0.2: from 80 to 120 percent).
const PULSE := 0.2
## Pulses a second.
const BEATS := 2.0
## Ticks the mark stays after the last tick a drone mended, at normal speed and above (0.4 s: a tick with less than a
## whole point to add does not make it flicker, and it is gone within half a second). Below normal speed fewer ticks
## pass in a second, so follow() waits fewer of them.
const LINGER_TICKS := 24
## How far above the bar's line the name reaches, in screen pixels (ShipVisual draws it 8 above the bar).
const NAME_PX := 17.0
## How far above the bar's line the shield line reaches, in screen pixels.
const SHIELD_PX := 4.0
## Clear room between the mark at its largest and what is under it, in screen pixels.
const CLEAR_PX := 2.0

## The ships a bay's drone is mending, and the picture, world tick and match that list was gathered for: the drones are
## walked once for each picture, not once for each bar.
static var _under := {}
static var _under_for: Array = []

## The world tick at which a bay drone was last seen mending the ship.
var _seen_tick := -1000000
## Where the pulse is, 0 to 1.
var _phase := 0.0
## The camera zoom the plus was drawn for.
var _zoom := 0.0


## Is a repair bay's drone mending `ship` now (with the damage model on or off)? A target alone is not enough: the
## drone keeps it while it flies and after the work is done. A Logistics drone, a repair kit's and the mothership's
## supply drone do not count.
static func mending(ship: Ship) -> bool:
	var w := ship.world
	var now := [Engine.get_process_frames(), w.tick_count, w.get_instance_id()]
	if now != _under_for:
		_under_for = now
		_under.clear()
		for d: RepairDrone in w.repair_drones:
			if d.healing and d.alive and d.mode == RepairDrone.MODE_BAY and d.owner_unit is RepairBay and is_instance_valid(d.target):
				_under[d.target.get_instance_id()] = true
	return _under.has(ship.get_instance_id())


## One frame: show or hide the mark, place it and pulse it. `sr` is the ship's shield ring (the bar sits 10 screen
## pixels above it), `z` the camera zoom, `bar_shown` and `name_shown` what the painter draws, `dt` the frame's time
## (0 for a drawing in a pause).
func follow(ship: Ship, sr: float, z: float, bar_shown: bool, name_shown: bool, dt: float) -> void:
	# No bar, no mark, and no search for a drone.
	if not bar_shown:
		visible = false
		return
	var now := ship.world.tick_count
	if MendMark.mending(ship):
		_seen_tick = now
	visible = now - _seen_tick <= int(LINGER_TICKS * minf(1.0, ship.world.speed.factor))
	if not visible:
		return
	var px := 1.0 / maxf(0.02, z)
	var under := NAME_PX if name_shown else SHIELD_PX
	var half := (SIZE_PX * 0.5 + EDGE_PX) * (1.0 + PULSE)
	position = Vector2(0.0, -sr - (10.0 + under + CLEAR_PX + half) * px)
	# Real seconds: the beat stays calm at every game speed.
	_phase = fmod(_phase + dt / maxf(0.01, Engine.time_scale) * BEATS, 1.0)
	var s := 1.0 + PULSE * sin(TAU * _phase)
	scale = Vector2(s, s)
	if z != _zoom:
		_zoom = z
		queue_redraw()


## The plus: a dark edge, then the game's repair green.
func _draw() -> void:
	var px := 1.0 / maxf(0.02, _zoom)
	var h := SIZE_PX * 0.5 * px
	var a := ARM_PX * 0.5 * px
	var across := Rect2(-h, -a, 2.0 * h, 2.0 * a)
	var upright := Rect2(-a, -h, 2.0 * a, 2.0 * h)
	var edge := Palette.with_alpha(Palette.VOID, 0.9)
	draw_rect(across.grow(EDGE_PX * px), edge)
	draw_rect(upright.grow(EDGE_PX * px), edge)
	draw_rect(across, Palette.REPAIR)
	draw_rect(upright, Palette.REPAIR)
