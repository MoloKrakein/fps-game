# Skill and Major Arcana Card Foundation

This blueprint follows the canonical [skill and card design reference](./markdown/skill_card_design_reference.md). If an older plan conflicts with that reference, use the reference and update the plan before implementing.

## Design foundation

- The Minor Arcana skill tree is for small, deterministic numeric upgrades.
- The 14 Major Arcana cards change combat rules, create event-driven loops, or provide a signature gadget.
- Weapon traits let a card favor its intended weapon style while still contributing with other weapons.
- Player stats, weapon events, enemy states, and objective events are shared interfaces. Cards should compose through these hooks rather than bespoke card-to-card logic.
- Keep perk behavior measurable in the debug menu and affordable during combat: no per-frame enemy scans, node churn, or duplicate refreshes.

## Skill tree blueprint

There are four Minor Arcana branches with four tiers and two choices per tier:

| Branch | Focus | Suitable numeric modifiers |
|---|---|---|
| Swords | Weapons and melee | Handling, recoil, spread, reload, melee damage and speed |
| Wands | Mobility | Stamina, swiftness, movement, dodge, handling |
| Pentacles | Defense and loadout | Armor, regeneration, impact, mitigation, fall damage |
| Cups | Sustain and fieldcraft | Ammo pickup, objective speed, armor sustain, focus regeneration |

Skills have Basic and Ace ranks. Basic costs 1 point, Ace costs 2 additional points, and Ace adds to Basic unless `ace_replaces_basic` is enabled. Keep prerequisites and tier gates visible in the K menu. Skills may contain only flat values and multipliers; do not attach `rule_flags`, event triggers, gadgets, or new mechanics to them.

The current tier gate is: Tier 1 is open; a Basic rank in the previous tier opens the next tier; Acing both nodes two tiers below can also open a later tier. Keep unlock behavior in `PlayerBuildResolver` and covered by the player-facing build menu.

## Major Arcana card blueprint

The player equips three card entries in any order, with no point cost or mandatory progression between slots:

1. **Identity:** passive rule and the card's gadget.
2. **Support / Enabler:** reacts to events and generates a capped resource or setup.
3. **Payoff / Escalation:** spends, converts, or escalates the setup.

Each card provides a distinct entry for each slot. Repeating a card enables its optional `pair_bonus`; only the Identity slot grants the gadget, while later entries can modify that card's gadget. Keep effects event-driven, use a per-effect cooldown and resource cap, and count a shotgun trigger pull once rather than counting pellets.

Use the 14-card roster and slot-specific design in the canonical reference as the content blueprint. Each card should have one primary verb, a readable home weapon style, and a useful fit across other weapons. Avoid cards that all reward the same event with focus or nearby-enemy suppression.

## Implementation foundation

- `PlayerBuildResolver` owns equipped cards, skill ranks, modifier collection, gadgets, and effect lifetimes.
- `PlayerStats` resolves base values, flat modifiers, multipliers, derived values, and publishes `stats_changed`.
- `EventBus` is the shared boundary for weapon, player, enemy, and objective events. Read its current signal names before adding consumers.
- `PerkEffect` and `PerkContext` own reactive card behavior; effects connect on activation and disconnect on deactivation.
- `WeaponTraits` supplies normalized weapon characteristics. Balance around trait fit rather than weapon-type checks.
- Build and debug menus should display current ranks, stat deltas, active effects, and weapon traits without rebuilding controls on every update.

## Delivery order

1. Keep the four-branch numeric skill tree and resolver refresh path correct.
2. Define and verify shared event and weapon-trait contracts.
3. Implement card Identity/gadget, then one Support and Payoff loop end to end.
4. Add remaining card effects as data-driven resources where practical; use scripts only for behavior that does not fit the generic effect model.
5. Verify representative mixed-slot builds, weapon fit, event counts, cooldowns, caps, and headless startup before broadening the roster.

## Current implementation caveats

- The project has 32 skill resources and 14 card resource files. The card resources currently preserve the earlier generated entries; they are not yet a full implementation of every detailed Major Arcana behavior in the design reference.
- `PlayerBuildResolver` still contains legacy deck fallback code and `LegacyDeckEffect`; avoid expanding that path and remove it only as a separate, verified migration.
- The separate player base-stat document must remain consistent with the flat, movement-independent dodge decision in the canonical reference.
