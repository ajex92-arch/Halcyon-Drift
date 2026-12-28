class_name WreckPaint
extends RefCounted
## WHAT THIS IS: the two drawings of abandon ship (ShipWreck): your own countdown and a wreck's seconds.
## HOW IT WORKS: static calls from ShipVisual._draw(), whose node does not turn with the ship; `px` is world units per
## screen pixel, so sizes are screen pixels.
## WHO USES IT: ShipVisual.


## Your own ship counting down: the seconds left (14 px) and a DANGER ring that closes on the ship.
static func draw_countdown(ci: CanvasItem, s: Ship, px: float) -> void:
	var left := _left(s.abandon_at, s)
	var r := s.radius * (1.0 + 1.5 * left / (WreckData.EJECT_TICKS / 60.0))
	ci.draw_arc(Vector2.ZERO, r, 0.0, TAU, 48, Palette.DANGER, 2.0 * px)
	_seconds(ci, s, px, left, 14.0, Palette.DANGER)


## A wreck: the seconds until it explodes (10 px).
static func draw_seconds(ci: CanvasItem, s: Ship, px: float) -> void:
	_seconds(ci, s, px, _left(s.wreck.end_tick, s), 10.0, Palette.MIST)


## Seconds left until tick `at`.
static func _left(at: int, s: Ship) -> float:
	return maxf(0.0, (at - s.world.tick_count) / 60.0)


## The number above the ship, `size` screen pixels high.
static func _seconds(ci: CanvasItem, s: Ship, px: float, left: float, size: float, color: Color) -> void:
	ci.draw_string(ThemeDB.fallback_font, Vector2(-40.0 * px, -(s.radius + 8.0 * px)), str(ceili(left)), HORIZONTAL_ALIGNMENT_CENTER, 80.0 * px, int(maxf(1.0, size * px)), color)
