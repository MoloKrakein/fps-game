# Skill and Card Implementation Foundation

The canonical gameplay decisions and 14-card roster live in [skill_card_design_reference.md](./skill_card_design_reference.md). The complementary [Perk Deck & Skill Tree Blueprint](../Perk%20Deck%20%26%20Skill%20Tree%20Blueprint.md) describes the design layers and recommended build order. This file tracks the implementation foundation; it must not redefine those decisions.

## Skill tree contract

- Four Minor Arcana branches: Swords, Wands, Pentacles, Cups.
- Four tiers and two numeric-only skill nodes per tier in each branch.
- Basic costs 1 point; Ace costs 2 additional points and adds to Basic by default.
- Skills may use only flat stat values and multipliers. Do not use rule flags, effects, event listeners, gadgets, or card-only mechanics.
- Dodge remains a flat per-hit chance, independent of movement, capped at 55%; skill bonuses do not convert overflow into other stats.
- The K menu and F9 menu expose rank state and the live stat values produced by selected ranks.

## Card and event implementation order

1. **Foundation:** keep `PlayerStats`, `PlayerBuildResolver`, `EventBus`, `WeaponTraits`, and effect context contracts consistent with the canonical reference.
2. **Identity:** implement one card's passive and usable gadget through its slot-I entry.
3. **Support:** add one event-driven setup/resource effect with an internal cooldown and a hard cap.
4. **Payoff:** consume or escalate that setup, proving that slot entries compose without direct card-to-card references.
5. **Roster:** repeat the verified pattern for remaining Major Arcana using `.tres` resources wherever generic triggers/conditions/actions suffice.
6. **Validation:** test one build for each branch, a mixed-slot combination, intended and off-home weapon fit, trigger-pull counting, cooldown/cap limits, reset behavior, and headless startup.

## Performance and correctness gates

- Events, not per-frame enemy polling, drive combat effects.
- Temporary effects expire and disconnect cleanly when their slot is removed.
- Resource-producing effects have per-effect cooldowns and caps.
- Build refreshes should be immediate for player selections and coalesced for bursts of temporary-stat changes.
- UI subscriptions exist only while menus are open; hidden UI does not allocate labels or rebuild controls.
- Keep headless validation logs separate from gameplay tests: known unrelated project errors should be reported, not mistaken for passing validation.

## Known implementation status

- The project currently contains 32 skill resources and 14 card resource files.
- The 14 resource files still reflect an earlier generated card draft; treat the detailed 00–13 slot designs in the canonical reference as the target, not as already shipped behavior.
- Legacy deck fallback code remains in `PlayerBuildResolver`. Do not add new features to it; migrate away from it separately with runtime coverage.
