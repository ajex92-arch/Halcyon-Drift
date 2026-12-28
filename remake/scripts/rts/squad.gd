class_name Squad
extends RefCounted
## WHAT THIS IS: the squadron record. One small plain object that says which ships
## belong together, who owns them, what they were told to do and where they gather.
## A bought squadron of three small ships is one record, a bought big ship is one
## record, and a pilot's wingman is one record each. It holds data and nothing else:
## no engine logic, no node references (ships are named by their unit id number),
## whole numbers only.
##
## HOW IT WORKS: whoever makes a squad (the yard when a build starts, the wing
## maker when a wingman is added) builds one with Squad.new(), fills the fields it
## owns and stores it in World.squads under its id. Later code reads and writes the
## fields named below; the "who sets it" note on each field says who is allowed to.
## A wing is several records that share a wing_id: the record whose own id equals
## its wing_id is the wing's first (lead) record, and an order sent to the wing is
## written to every living record with that wing_id.
##
## WHO USES IT: the yard (production, arrivals, the stand-in brain) for bought
## ships; the wingmen code and the squad engine for wings; the order handlers write
## the stances, formation and order; the Crew profile points back to its record by
## squad_id.

## The record's number. Unique in the match, taken from the world registry's counter.
## Set by the maker.
var id: int = -1

## The team: 0 or 1. Set by the maker.
var team: int = 0

## Who owns it: the Admiral's seat (5), a pilot's seat (0-4) for that pilot's wing,
## or -1 for the deputy. Set by the maker.
var owner_seat: int = -1

## What kind of record: "squadron" (3 small ships), "ship" (1 large ship) or "wing"
## (one wingman). Set by the maker.
var kind: String = ""

## The hull of every ship in the record (one hull per record). Set by the maker.
var hull_id: String = ""

## The most ships the record can hold: 3 or 1. A wing record is always 1. Set by the
## maker.
var max_members: int = 1

## The unit ids of the ships that are alive, in the order they were added. Set by the
## maker; whoever notices a death removes the dead one.
var member_uids: Array[int] = []

## For a wing: the unit id of the pilot's ship (rewritten at every launch). For a
## squadron or a ship: -1. Set by the maker, then by the squad engine.
var leader_uid: int = -1

## Fire stance: 0 at will, 1 return fire, 2 hold fire. Set by the stance order.
var fire_stance: int = 0

## Move stance: 0 hold, 1 manoeuvre, 2 roam. Set by the stance order.
var move_stance: int = 1

## Formation: 0 wedge, 1 line, 2 column, 3 loose. Set by the formation order.
var formation: int = 0

## The order that stands: {kind, target_kind, target, tick, settings}. `tick` is the
## tick on which the order was applied and `settings` is {} when the order has none.
## An empty Dictionary means idle. It has no `mode` key. Set by the order path.
var order: Dictionary = {}

## The orders waiting behind the standing one (the Shift list), each {kind, target_kind, target, tick, settings}, at most
## OrderKinds.ORDER_LIST_CAP of them; the first starts when the standing order has run its course (SquadronThink). A goal and
## the standing order are not counted. Plain data, not hashed. Set by the order path (SquadOrders) and SquadronThink.
var order_list: Array = []

## The goal a bought squadron is working towards, as a Dictionary: {kind, target_kind, target, tick, settings, phase}. kind is
## Defend, Escort or Push lane (the order words), target_kind and target are the order's (a whole-number point, a unit
## id or a lane id), tick the tick it applied, settings {} and phase a short word the think may note. Empty means no goal.
## A Hold keeps it and pauses it, a person's plain Move or Attack cancels it (SquadronThink.person_rules()), any other
## one-off Move or Attack goes back to it when it ends, a Stop or a new goal clears it. Set by the goal order path
## (SquadOrders); read by SquadronThink.
var goal: Dictionary = {}

## How many ships of the record are inside the mothership (docked after a Retreat). They are not in `member_uids`, which keeps
## meaning "ships in space"; the places they hold stay used (Capacity counts them) and a record with ships aboard is not gone.
## Plain data, not hashed. Set by DockRefit.
var aboard: int = 0

## The id of the refit item of the build list while one runs for this record (the missing ships being rebuilt), else "".
## Plain data, not hashed. Set by Production when the item is made and cleared when the squadron launches or the item is cancelled.
var refit_item: String = ""

## Where new or regrouping ships go, as a whole-number point in world units. Set by
## the yard and by the set-rally order.
var rally: Vector2i = Vector2i.ZERO

## What the squad is doing: 0 idle, 1 moving, 2 fighting, 3 retreating (a capital ship holding beside the mothership reads 3
## while it flies there), 4 docked (every living ship aboard, no refit item), 5 refitting (ships aboard with a refit item in any
## of its states), 6 launching (a new build until its ships exist, and a relaunch waiting for the mothership). Set by the brain
## that flies it, and by DockRefit and Production for the docked states.
var state: int = 0

## Which brain flies it: "standin" (the old stand-in), "squad" (the new brain, SquadronBrain) or "wingman". The yard writes
## "squad" while SquadronRules.use_squad_brain is true. Set by the maker.
var brain: String = ""

## The World tick count on which the record was made. Set by the maker.
var created_tick: int = 0

## For a wing: the id of the wing's lead (first) record, which has its own id here.
## For any other kind: -1. Set by the maker.
var wing_id: int = -1

## For a wing: the formation slot, 0 to 2. It never changes while the wingman lives.
## For any other kind: -1. Set by the maker.
var slot_index: int = -1

## For a wing bought in the wing shop: what its owner paid for it, in whole credits (0 for the free Scout and for
## an unlocked pilot); -1 for a wingman that was not bought (a test wing, or a place whose wingman was sold). Set by
## Squads.buy_wingman(), read by Squads.sell_wingman().
var paid: int = -1

## For a wing: true once the wingman has launched (Squads.launch_wingman()); a sale then gives back Rules.SELL_BACK
## of what was paid (Ledger.refund()). Squads.buy_wingman() sets it back to false for a new wingman.
var flown: bool = false

## The squad engine's and the new brain's private notes (the plan SquadronThink writes: mode, anchor, target, leash and more,
## see its header): smoothed heading, straggler, re-form, regroup
## and six-second skip timers (in ticks), and the record of the last order it took
## (kind, target, tick) so it can drop a repeat. Empty for the stand-in brain. It is
## not hashed and uses no dice. Set by the squad engine.
var engine: Dictionary = {}
