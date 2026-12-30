class_name GadgetFactory extends RefCounted
## Picks the GadgetBehavior class for a gadget id. Add a line here when you add a gadget class.
## Ids without a class use the base GadgetBehavior, which runs the resolver's older effect table.


static func create(
	resolver: PlayerBuildResolver, card: CardData, gadget: GadgetDef
) -> GadgetBehavior:
	match gadget.get_id():
		&"bullet_time":
			return BulletTimeGadget.new(resolver, card, gadget)
		&"momentum_dash":
			return MomentumDashGadget.new(resolver, card, gadget)
		&"breach_ram":
			return BreachRamGadget.new(resolver, card, gadget)
		&"execution_reap":
			return ReapGadget.new(resolver, card, gadget)
		&"damage_inversion", &"steady_breath":
			return SteadyBreathGadget.new(resolver, card, gadget)
		&"armor_sunder", &"scales":
			return ScalesGadget.new(resolver, card, gadget)
	return GadgetBehavior.new(resolver, card, gadget)