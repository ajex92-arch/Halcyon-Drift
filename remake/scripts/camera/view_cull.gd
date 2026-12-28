class_name ViewCull
extends RefCounted
## WHAT THIS IS: a quick answer to "is this spot near enough to the camera's view that its picture
## must be kept up to date?". A unit far from the camera cannot be seen, but Godot still asks its
## painter for a new picture every frame; with this, a painter can leave the far ones alone and
## bring them up to date on the first frame they come near. It only helps with drawing and
## changes nothing in the game.
##
## HOW IT WORKS: it reads the camera's centre (its own place plus its offset, so a jump counts in
## the same picture; CameraRig has no limits and no smoothing) and how much of the world the window
## shows at the camera's zoom. The reading is kept only while the frame and the camera's place and
## zoom stay the same, so a jump after the frame's first question is seen by the next one. near()
## then says whether a spot is inside that view, widened by a margin the caller gives (the room a
## picture may reach beyond its own spot: a gun's line to its target, a ship's torpedo fan). With
## no camera everything is near.
##
## WHO USES IT: ShipVisual and UnitVisual (the units' painters) and ResourceNode (the ore
## nodes), before they ask for a new picture.

## The frame the camera numbers below were read in.
static var _frame := -1
## The camera's centre, in world units, and its zoom at that reading (zero with no camera).
static var _centre := Vector2.ZERO
static var _zoom := Vector2.ZERO
## Half the width and half the height of the view, in world units (huge with no camera).
static var _half := Vector2(1.0e9, 1.0e9)


## Is `at` (world units) inside the camera's view widened by `margin` world units on every side?
static func near(vp: Viewport, at: Vector2, margin: float) -> bool:
	var f := Engine.get_process_frames()
	var cam := vp.get_camera_2d()
	var centre := Vector2.ZERO
	var zoom := Vector2.ZERO
	if cam != null:
		centre = cam.global_position + cam.offset
		zoom = cam.zoom
	if f != _frame or centre != _centre or zoom != _zoom:
		_frame = f
		_centre = centre
		_zoom = zoom
		_half = Vector2(1.0e9, 1.0e9) if cam == null else vp.get_visible_rect().size / (2.0 * zoom)
	return absf(at.x - _centre.x) <= _half.x + margin and absf(at.y - _centre.y) <= _half.y + margin
