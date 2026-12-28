class_name Ledger
extends RefCounted
## WHAT THIS IS: one pilot's list of what they bought at the mothership since their last launch and may still take back at the full price. A line is one purchase: a ship, one fitted part or one repair kit. The list holds ONLY purchases that have not flown: launching clears it (WorldHangar.launch), so a thing with no line has flown and sells at the flown price. Ore earned while docked is never in it: the ledger gives lines back, it is not a copy of the pilot's credits.
##
## HOW IT WORKS: `lines` is the list, oldest first. A line is a Dictionary with five keys: "kind" ("hull", "part" or "kit"), "id" (what was bought), "slot" (the inventory slot of a kit, else -1), "paid" (a whole number: what the pilot paid, 0 for an unlocked pilot) and "tick" (the match tick of the purchase). add() files a line and says whether it did (it refuses a kind that is not in KINDS, an empty id and a negative sum); newest() is the line filed last; find() gives the index of the newest line with a kind, an id and a slot; take() removes the line at an index and gives it back; clear() empties the list; paid_total() adds up every "paid". The door functions for a part: buy_part() files a part line at the price made a whole number and says what was paid; part_sell_value() says what selling a part gives back (all it paid while its line is there, the flown share Rules.SELL_BACK of its price once it has flown); undo_newest() takes the newest line out and gives it back with its refund. refund() is the ONE refund function: everything paid for something that has not flown, half of it (Rules.SELL_BACK, rounded down to whole credits) for something that has, and 0 for a sum below 0.
##
## WHO USES IT: Production.cancel gives the ore of a started item back through refund(paid, false) (the Admiral's cancel, by hand or by the CANCEL order); tests/production_check.gd checks the class and that cancel. Every PilotProfile holds one (PilotProfile.ledger), emptied by WorldHangar.launch. The hangar's part buy, sell and undo are to call the door functions behind the switch hangar_ledger (Rules.VARIANT_DEFAULTS, off by default: today's shop), from CS2 S5.

## The kinds a line may have.
const KINDS := ["hull", "part", "kit"]

## The lines, oldest first.
var lines: Array[Dictionary] = []


## How many lines the ledger holds.
func size() -> int:
	return lines.size()


## File one purchase: its kind (one of KINDS), what was bought, the inventory slot of a kit (else -1), what was paid (a whole number, 0 or more) and the match tick. Returns true when it was filed; a kind that is not in KINDS, an empty id or a negative sum files nothing and returns false.
func add(kind: String, id: String, slot: int, paid: int, tick: int) -> bool:
	if not KINDS.has(kind) or id == "" or paid < 0:
		return false
	lines.append({"kind": kind, "id": id, "slot": slot, "paid": paid, "tick": tick})
	return true


## The line filed last, or an empty Dictionary when there is none.
func newest() -> Dictionary:
	if lines.is_empty():
		return {}
	return lines[lines.size() - 1]


## The index of the newest line with this kind, id and slot, or -1 when there is none.
func find(kind: String, id: String, slot: int) -> int:
	for i: int in range(lines.size() - 1, -1, -1):
		var ln: Dictionary = lines[i]
		if String(ln["kind"]) == kind and String(ln["id"]) == id and int(ln["slot"]) == slot:
			return i
	return -1


## Remove the line at index `i` and give it back. An index outside the list removes nothing and gives back an empty Dictionary.
func take(i: int) -> Dictionary:
	if i < 0 or i >= lines.size():
		return {}
	var ln: Dictionary = lines[i]
	lines.remove_at(i)
	return ln


## Remove every line.
func clear() -> void:
	lines.clear()


## What the lines add up to: the sum of every "paid".
func paid_total() -> int:
	var total: int = 0
	for ln: Dictionary in lines:
		total += int(ln["paid"])
	return total


## The buy line for a part: file a "part" line for `id`, paid at `price` made a whole number (rounded down; a price below 0
## counts as 0, so an unlocked pilot's price of 0 files 0), at match tick `tick`. Returns the whole number filed, which is
## what the caller takes from the pilot, or -1 when nothing was filed (an empty id). Changes only this ledger.
func buy_part(id: String, price: float, tick: int) -> int:
	var paid: int = int(floorf(maxf(price, 0.0)))
	if not add("part", id, -1, paid, tick):
		return -1
	return paid


## What selling part `id` gives back: all it paid (refund(paid, false)) while the ledger holds a part line for it (the
## newest such line), else the flown share of `list_price` made a whole number (refund(whole, true): it has flown).
## `list_price` is what this pilot pays for the part now (the caller passes the shop's pay_price of the list price, so an
## unlocked pilot, who pays 0, gets 0 back). Pure: changes nothing.
func part_sell_value(id: String, list_price: float) -> int:
	var i: int = find("part", id, -1)
	if i >= 0:
		return Ledger.refund(int(lines[i]["paid"]), false)
	return Ledger.refund(int(floorf(maxf(list_price, 0.0))), true)


## The undo of the newest line: take the line filed last out of the ledger and give back {"line": that line, "refund":
## refund(its paid, false)} (a line still in the ledger has not flown, so all of it); an empty ledger gives back an empty
## Dictionary and changes nothing. The caller pays the refund to the pilot and takes the thing back.
func undo_newest() -> Dictionary:
	if lines.is_empty():
		return {}
	var ln: Dictionary = take(lines.size() - 1)
	return {"line": ln, "refund": Ledger.refund(int(ln["paid"]), false)}


## The one refund function. What a pilot gets back for something that cost `paid`: all of it while it has not flown, and half of it (Rules.SELL_BACK) rounded down to whole credits once it has. A sum below 0 gives back 0.
static func refund(paid: int, flown: bool) -> int:
	var whole: int = maxi(paid, 0)
	if not flown:
		return whole
	return int(floorf(float(whole) * Rules.SELL_BACK))
