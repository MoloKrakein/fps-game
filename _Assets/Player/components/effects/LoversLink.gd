class_name LoversLink extends RefCounted
## Two enemies bound together by the Lovers gadget. It lives in ctx.card_state(), so every slot
## of the card sees the same link (no node metadata on enemies).

const STATE_KEY: StringName = &"link"

var first: BaseEnemy
var second: BaseEnemy
var expires_at_msec: int = 0
## Overkill damage of each linked enemy's last hit, used by the slot III payoff.
var overkill: Dictionary[BaseEnemy, float] = {}


static func create(a: BaseEnemy, b: BaseEnemy, duration_seconds: float) -> LoversLink:
	var link: LoversLink = LoversLink.new()
	link.first = a
	link.second = b
	link.expires_at_msec = Time.get_ticks_msec() + int(duration_seconds * 1000.0)
	return link


## The current link of this card, or null when there is none or it ran out.
static func current(context: PerkContext, card_id: StringName) -> LoversLink:
	var state: Dictionary = context.card_state(card_id)
	var link: LoversLink = state.get(STATE_KEY) as LoversLink
	if link != null and not link.is_active():
		state.erase(STATE_KEY)
		return null
	return link


## Both enemies are alive and the link has not run out.
func is_active() -> bool:
	return (
		Time.get_ticks_msec() < expires_at_msec
		and is_instance_valid(first) and not first.is_dead
		and is_instance_valid(second) and not second.is_dead
	)


## The other enemy of the link, or null. Works for a dying enemy, as long as its partner is alive.
func partner_of(enemy: BaseEnemy) -> BaseEnemy:
	if Time.get_ticks_msec() >= expires_at_msec:
		return null
	var partner: BaseEnemy = null
	if enemy == first:
		partner = second
	elif enemy == second:
		partner = first
	if partner == null or not is_instance_valid(partner) or partner.is_dead:
		return null
	return partner
