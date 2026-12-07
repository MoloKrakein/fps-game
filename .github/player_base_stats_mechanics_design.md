# Player Stats and Loadout Foundation

This document records the current stat model, not aspirational or superseded formulas. The [Skill Card System Design Reference](./markdown/skill_card_design_reference.md) is authoritative for skill/card decisions.

## Core stat pipeline

`PlayerStats` resolves base stats, armor-rig modifiers, card modifiers, skill modifiers, temporary modifiers, and manual debug overrides. Flat values are added before multipliers; derived values such as swiftness, movement speed, stamina multipliers, dodge and crit are then calculated. The resolver submits skill and card modifiers through `set_build_modifiers()`.

| Stat | Current base / rule |
|---|---|
| Max health | 100 |
| Max armor | 50 without an armor rig; an equipped rig supplies its configured armor value |
| Armor regeneration | 5 per second after a 3 second damage-free delay |
| Damage mitigation | 0 |
| Crit chance | 5%, capped at 45% |
| Crit multiplier | 2.0 |
| Dodge chance | 0%, capped at 55%; one independent roll per incoming hit |
| Stamina pool | 100 |
| Movement speed multiplier | 0.85 at 0 swiftness to 1.20 at 100 swiftness |

Actual health/armor damage handling is defined in `HealthComponent`; armor gating and penetration depend on `DamageInfo` and the selected armor path. Do not promise universal no-overflow armor gating: some attacks can explicitly bypass it.

## Loadout weight and swiftness

Current swiftness is `clamp(100 - total_loadout_weight + flat_swiftness_bonus, 0, 100)`. Total weight includes the armor rig, equipped weapon data (including weapon attachments), and melee loadout weight. The resulting movement-speed multiplier is derived linearly from swiftness. Stamina drain and recovery multipliers also shift with swiftness.

The loadout UI should expose the actual resolved value. Avoid hard-coded archetype numbers unless they are calculated from real armor and weapon resources.

## Dodge and critical chance

- Dodge is a flat per-hit chance, independent of sprinting, sliding, diving, vaulting, or being idle.
- `HealthComponent.take_damage_with_info()` rolls dodge once per hit, unless `DamageInfo.bypass_evasion` is set. A successful dodge emits `EventBus.on_attack_dodged`.
- Dodge resolves from its base/evasion contributions plus flat `dodge_chance` modifiers and is capped at 0.55.
- There is no dodge overflow conversion into movement or reload speed and no movement-state dodge bonus in the skill tree.
- Crit starts at 0.05 and is capped at 0.45. Swiftness contributes additional crit only when the `crit_swiftness_enabled` rule flag is active; cards may enable rules, skills remain numeric-only.
- Aiming, mounting, and bullet-time crit bonuses are state-dependent card rules, not skill-tree defaults.

## Skill and card boundaries

- Minor Arcana skills are always flat or multiplier stat modifiers. They never add `rule_flags`.
- Major Arcana cards own event reactions, state/rule changes, gadgets, resource loops, and their cooldown/cap behavior.
- Keep Swords focused on weapon/melee numbers; Wands on mobility; Pentacles on armor/loadout; Cups on sustain and objectives.
- Use `WeaponTraits` and the card's weapon-fit multiplier rather than branching on weapon classes.

## Godot source of truth

- Base and derived values: `_Assets/Player/components/PlayerStats.gd`
- Loadout weight: `PlayerStats._get_loadout_weight()` and `Weapon.get_loadout_weight()`
- Incoming damage, dodge and armor behavior: `_Assets/Components/health_component.gd`
- Player build and skill ranks: `_Assets/Player/components/PlayerBuildResolver.gd`
- Card and skill design decisions: `.github/markdown/skill_card_design_reference.md`
