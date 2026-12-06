# Skill Card System: Design Reference (read before touching skills, perks, cards or weapons)

This file is the long-term memory for the skill / perk / card systems in `MoloKrakein/fps-game` (Godot 4, typed GDScript). It records **decisions already made** and the **rules to follow**. Task lists live in the plan files (`skill_card_system_plan.md`, `debug_menu_perf_fix_plan.md`, `skill_card_expansion_plan.md`). If this file and the code disagree, say so in the commit message instead of guessing.

Suggested location: `docs/skill_card_design_reference.md`, linked from your Copilot instructions file.

---

## 1. Game context

- First-person shooter, similar to Payday 2 in structure but with **simpler skills** and **deeper weapon mechanics and physics**.
- Weapons use a manual reload: reloading from empty requires manually racking or rechambering. Pump and bolt weapons have manual cycles.
- Physics matters: enemies stumble, fall and ragdoll; the player can kick ragdolls and throw props; explosions apply knockback.
- Player movement: dive, slide, vault, sprint, mounting weapons. Bullet time is driven by a resource called **focus**.
- Enemies: squad AI with a coordinator (attack tokens, flanking), morale (**shock**, **fear**, **broken**), perception (vision, alerts), armor that can be broken.
- A melee system (Payday 2 style quick-use knife) is being designed separately and is **not in the repo yet**.

## 2. The two progression systems

1. **Skill tree**: small passive boosts, **numeric only** (flat and multiplier modifiers). No rule flags. Themed on the **Minor Arcana**: four suits are the four branches.
   - Swords: weapon handling, recoil, reload, melee
   - Wands: mobility
   - Pentacles: armor, loadout, swiftness
   - Cups: sustain, utility, objectives
2. **Skill cards / perks**: tarot **Major Arcana 0 to 13** (14 cards). The player equips cards in slots. Cards change **rules** (triggers, gadgets, mechanics).

### Slots

- Three core slots, **in any order, no cost, no previous-slot requirement**:
  - **Slot I Identity:** the card's gadget plus a passive. Does not generate resources by itself.
  - **Slot II Support/Enabler:** turns events into resources or sets things up.
  - **Slot III Payoff/Escalation:** spends or escalates what slot II produces.
- **A card's effect depends on the slot it sits in.** The same card in several slots uses each slot's own entry (slot I entry, slot II entry, slot III entry). Putting the same card again enhances it; `pair_bonus` is an optional extra when a card occupies 2 or more slots.
- Only **slot I** grants the gadget. Slots II and III can upgrade the slot I gadget of the **same card** through `gadget_modifiers`.
- **Slot IV (modifier):** Major Arcana **14 to 21** (Temperance, Devil, Tower, Star, Moon, Sun, Judgement, World). One build-wide modifier with a bonus **and** a penalty, using RNG, resource conversion or trade-offs. Implemented through `WildcardData`. Later work; do not block earlier phases on it.
- Future idea (not in scope): upright and reversed versions of each card.

## 3. Architecture (files in `_Assets/Player/components/` unless noted)

| File | Role |
|---|---|
| `PlayerStats.gd` | Final stats from `BASE_STATS` + flat modifiers, then multipliers. Holds `active_flags`. `set_build_modifiers()` is the entry point from the resolver. Emits `stats_changed`. |
| `PlayerBuildResolver.gd` | Owns `cards`, `card_slots` (3), `wildcard_slot`, skill ranks and points, temp modifiers, effect activation, gadget and cooldown. Emits `build_changed`. |
| `StatModifier.gd` | `flat_modifiers`, `multipliers` (`Dictionary[StringName, float]`), `rule_flags`. |
| `CardData.gd` | A card: `card_id`, `display_name`, `slot_entries` (exactly 3), optional `pair_bonus`. |
| `SlotEntry.gd` | One slot of a card: `role`, `summary`, `modifiers`, `effect` (a `PerkEffect`), `gadget` (slot I only), `gadget_modifiers`. |
| `GadgetDef.gd` | Gadget name, effect id, cooldown, radius, scene. |
| `WildcardData.gd` | Slot IV card: bonus modifiers, penalty modifiers (required), effect. |
| `SkillNodeData.gd` | Tree node: branch, tier, costs, prerequisites, Basic and Ace modifiers. |
| `PerkEffect.gd` | Base for reactive behaviour: `activate(ctx)`, `deactivate()`, `can_fire()`, `mark_fired()`, `tick(delta)`, internal cooldown. |
| `PerkContext.gd` | Services for effects: `restore_focus`, `restore_armor`, `suppress_enemy`, `damage_enemy`, `enemies_in_radius`, `apply_temp_modifier`. |
| `effects/` | `RegenAcceleratorEffect`, `PhantomSlipEffect`, `ExecutionReaverEffect`, and `LegacyDeckEffect` (to be replaced by data-driven effects). |
| `_Assets/UI/BuildMenu.gd` | Player-facing build menu (K). |
| `_Assets/UI/DebugBuildMenu.gd` | Debug menu (F9, debug builds only): free loadout, tree ranks, stat deltas, flags and effects, tools. |
| `_Assets/Weapon/Scripts/weapon.gd` | `Weapon` resource (see section 6). |
| `_Assets/event_bus.gd` | Global signals. **Read it for real names before using any signal.** |

### Data flow

Selecting a card, wildcard or skill rank -> `PlayerBuildResolver._refresh_player_stats()` -> collect modifiers from each equipped slot entry (by **slot index**), the wildcard (bonus and penalty), the skill nodes, and temp modifiers -> `PlayerStats.set_build_modifiers()` -> `stats_changed` -> `build_changed`. Effects are activated and deactivated by the resolver when the build changes, and ticked every frame.

## 4. Rules for effects

1. **One verb per card.** Do not make every card pay out focus or "suppress nearby enemies". Rewards must vary: armor, ammo, chambered round, cooldown refund, stacks, dodge, knockback, and so on.
2. Every effect that generates a resource has an **internal cooldown** and a **cap**.
3. Cooldowns are **per effect**, not per card.
4. Effects belong to a **slot entry**; their conditions use the **slot position**, not how many copies of the card are equipped.
5. Events count **per trigger pull**, not per pellet or projectile (a shotgun shot is one `on_weapon_fired`).
6. Prefer effects as `.tres` resources (trigger, conditions, actions) over per-card scripts. Use a script only for behaviour that does not fit.
7. Effects connect to `EventBus` in `activate()` and disconnect in `deactivate()`, with `is_connected` guards.
8. Do not add rule flags to the skill tree. Flags belong to cards.
9. No effect may call per-frame allocations or heavy scans. See section 9.

## 5. Decisions already made

- **Dodge is a flat chance per hit**, the same idle or moving. `HealthComponent.take_damage_with_info` rolls once per hit and negates on success. Cap 0.55. No movement-dependent dodge, no overflow conversion into move or reload speed, no `dodge_enabled` gate. A dodge emits `EventBus.on_attack_dodged`.
- **Weapon fit, not weapon classes.** Effects read traits derived from the `Weapon` resource and get a fit multiplier from **0.5 to 1.5** (never 0, so no card is dead on a weapon). Never write `if weapon_type == SNIPER`. Cards are designed around a "home" weapon type but work on others.
- **Magician and melee:** a melee quick-use swap counts as a swap for the Magician's slot I (the stashed weapon finishes chambering). It counts toward the slot III swap chain only if a shot was fired since the last swap.
- **Hierophant and melee:** a melee swap does **not** break Devotion stacks.
- **Hermit vs Death:** the Hermit's kills are silent and do not alert the squad; Death's kills are executions that frighten nearby enemies.
- **Melee is not locked to one card.** Numeric melee stats live in the tree (Swords). Death is the rule-changer.
- Ace rank currently adds on top of Basic. `ace_replaces_basic` exists as an option; default false.
- Legacy systems (`SkillResource`, `perk_deck_slots`, `perk_slots`, `select_perk`, the code-generated deck roster, `LegacyDeckEffect`) are being removed. Do not add new code that depends on them.

## 6. Weapon traits

The `Weapon` resource already has: `weapon_type` (pistol, rifle, SMG, shotgun, sniper, heavy), `damage`, `pellet_count`, `fire_rate_rpm`, `fire_mode`, `armor_penetration`, `impact_multiplier`, `handling_weight` (0 agile to 1 heavy), `loadout_weight`, `mags_ammo`, `is_open_bolt`, `is_reload_per_bullet`, `is_hitscan`, `action_profile` (pump or bolt), `ammo_type`, explosion fields, `shoot_range`, recoil values, `equip_time`.

Derived traits (a static `WeaponTraits` helper, normalized 0..1):

- `shot_weight` = `damage * pellet_count`
- `cadence` = `fire_rate_rpm`
- `is_manual_cycle` = `action_profile != null`
- `handling` = `handling_weight`
- `penetration` = `armor_penetration`
- `magazine` = `mags_ammo`

Trigger style balances a card: per-shot effects favour slow heavy weapons, per-hit effects favour fast weapons, per-time effects are neutral.

Balance rule: every weapon type should have **at least two cards** that suit it. The first draft overloads the bolt sniper (Magician, High Priestess, Emperor, Justice); keep Justice on rifles and medium ammo, give the Emperor to heavy weapons and rifles first, and scale the High Priestess penetration with shot weight with capped layers.

## 7. The 14 cards (first draft, numbers to tune in the debug menu)

Tarot symbol, then the verb the card is built around, then the slot entries. "Reads" lists weapon fields.

**00 The Fool** (leap of faith; commit to risky movement) - reads: `handling_weight`, `equip_time`
- I: dive and slide have no cooldown or fall damage. Gadget: dash forward.
- II: no spread penalty while diving or sliding; first shot after a dive landing crits.
- III: dive, slide and vault chained within 2 s build stacks (max 3) of flat dodge and crit; taking a hit clears them.

**01 The Magician** (sleight of hand; weapon variety) - reads: `action_profile`, `is_reload_per_bullet`, `equip_time`
- I: swapping away from a manual-cycle weapon completes its chambering. Gadget "Presto": instantly finishes cycling or reloading both weapons.
- II: the stashed weapon keeps reloading in the background at a reduced rate; faster swaps; first shot after a swap has no spread bloom. Per-shell reloads keep loading while stashed.
- III: fire, swap, fire builds swap-chain stacks (cap about 4, decay about 3 s). Each stack boosts the first shot after the next swap. At max stacks the next shot crits or fires free. A shot must be fired between swaps. The bonus is damage, never fire rate.
- Home weapons: bolt sniper, pump shotgun. Automatic weapons get background reload and instant ADS on swap-in.

**02 The High Priestess** (stillness, hidden knowledge; patience) - reads: `damage * pellet_count`, `armor_penetration`, `shoot_range`
- I: holding aim about 1 s highlights weak points (hitbox bones). Gadget: briefly shows enemies through walls.
- II: standing still tightens spread and removes sway.
- III: a held shot penetrates cover and one enemy, scaled by shot weight, with capped layers.

**03 The Empress** (abundance; overflow) - reads: `mags_ammo`
- I: faster armor regen and better ammo pickup. Gadget: supply cache (ammo and armor).
- II: armor regen beyond full becomes a temporary shield; kills drop small pickups.
- III: at full armor, kills refill a percentage of the magazine; armor regen delay is longer (trade-off).

**04 The Emperor** (authority, holding ground; fortify) - reads: `handling_weight`, recoil
- I: mounting is instant with near-zero recoil. Gadget: zone that lowers enemy accuracy and morale.
- II: damage mitigation and stagger immunity while mounted.
- III: holding position builds shock on enemies that see you; fully shocked enemies lose their attack token. Moving off resets it.

**05 The Hierophant** (doctrine, ritual; single-weapon mastery, the Magician's opposite) - reads: `fire_rate_rpm`
- I: a timed "perfect" reload or rack rewards you. Gadget: blesses the current weapon and refills it instantly.
- II: staying on one weapon builds Devotion stacks (per kill or headshot, not per hit) that improve recoil and handling.
- III: at max Devotion the weapon's bullets deal bonus damage and pierce armor. Swapping weapons breaks it (except the melee quick-use swap).

**06 The Lovers** (union, choice; pairing) - reads: `pellet_count`, `is_hitscan`
- I: shots that hit a linked enemy also ping its partner. Gadget: link two enemies.
- II: linked enemies share shock and fear.
- III: killing one linked enemy sends the overkill into the partner and knocks it back with a physics impulse.

**07 The Chariot** (momentum, control; ram) - reads: `impact_multiplier`, `pellet_count`
- I: slide and dive collisions ragdoll enemies, with force from your speed. Gadget: Breach Ram.
- II: no sprint accuracy penalty; speed builds a charge.
- III: ramming one enemy into another damages both; each collision refunds the ram cooldown.

**08 Strength** (endurance; absorb) - reads: recoil, `handling_weight`
- I: being hit does not knock your aim off. Gadget: removes sway and halves recoil for 6 s.
- II: damage taken is stored as Resolve, improving recoil control.
- III: at full Resolve, release a shockwave that knocks enemies back and frightens them, scaled by Resolve.

**09 The Hermit** (solitude, lantern; isolate) - reads: `shoot_range`, suppressor attachment if present
- I: enemies notice you more slowly. Gadget: lights an area and reveals who is inside.
- II: isolated enemies take bonus damage and cannot alert their squad.
- III: kills on unaware, isolated enemies are silent and refund ammo.

**10 Wheel of Fortune** (fate, cycles; gamble) - reads: crit rate
- I: crit rerolls once on a miss. Gadget: spins a random buff from three shown options.
- II: the next wheel result is shown ahead of time and can be banked.
- III: pity luck: failed rolls (missed crit, a hit not dodged) build luck, and the next success is guaranteed.

**11 Justice** (balance; counterweight) - reads: `armor_penetration`, `ammo_type`
- I: armor penetration up. Gadget: records damage taken for 6 s and returns it as a burst.
- II: armor stripped from enemies becomes temporary armor for you.
- III: an enemy that damages you is marked; your next hit on it crits and ignores armor.

**12 The Hanged Man** (suspension, sacrifice; pause) - reads: total damage dealt
- I: bullet time drains more slowly. Gadget: pins enemies in place for a couple of seconds.
- II: bullet time gives flat dodge chance and armor regen.
- III: enemies hit during bullet time are pinned until it ends, then take the stored damage again.

**13 Death** (endings, transformation; melee and execution) - weapon-independent except the chambering effect
- I: melee is faster and swaps back instantly; melee hits on stumbled, fallen or broken enemies execute. Gadget "Reap": lunges at the nearest enemy within about 6 m and strikes (guaranteed knockdown, or execution if already staggered).
- II: melee hits add heavy stagger to set up executions; melee kills convert into whichever of armor or a chambered round you are lowest on.
- III: each melee execution frightens nearby enemies into breaking, refunds Reap's cooldown, and leaves your gun ready. A second execution within about 3 s extends it.

## 8. Systems the cards rely on

- **Events (`EventBus`):** existing ones include crit hit, hit dealt, damage taken, enemy stumbled, enemy fallen, enemy killed, armor broken and prop thrown (check `event_bus.gd` for exact names). To be added if missing: `on_weapon_swapped(player, from, to)`, `on_weapon_fired(weapon, shot_info)`, `on_perfect_reload(weapon)`, `on_mount_changed(mounted)`, `on_bullet_time_ended`, `on_attack_dodged`, `on_melee_swing_started`, `on_melee_hit(target, damage, charged)`, `on_melee_kill`.
- **`DamageInfo`:** has `bypass_evasion`. To add: `is_melee`, `is_execution` (kills regardless of health).
- **Enemy states:** stumbled, fallen, broken, shock and fear (morale), unaware and isolated (to be exposed for Hermit and Lovers), `can_be_executed()` (to be added).
- **Melee stats (to add to `BASE_STATS`):** `melee_damage`, `melee_speed`, `melee_range`, `melee_charge_time`, `melee_knockdown`. Names must match the melee resource when it exists.

## 9. Performance rules (learned the hard way)

- UI that listens to `stats_changed`, `build_changed` or `signature_cooldown_changed` must **connect only while visible and disconnect on close**, and must `return` early if hidden. A hidden debug menu once rebuilt about 35 labels on every stat change and made the game run several physics steps per frame.
- Reuse UI nodes; update `text` instead of freeing and recreating nodes.
- `_refresh_player_stats()` can be called often (temp modifiers). Avoid doing more than one refresh per frame for the same cause, and keep listeners cheap.
- Enemy AI is the main physics cost: `BaseEnemy._physics_process` calls `body_test_motion` for stair stepping and vaulting every tick. Skill effects must not add per-enemy per-tick work. Use events and short cooldowns, and avoid scanning groups every frame.
- Keep per-frame code allocation-free: no new arrays or strings in `_process` or `_physics_process` unless the value changed.

## 10. Conventions for generated code

- Static typing everywhere; typed arrays and dictionaries.
- Match the existing style (tabs, snake_case, `class_name`).
- Do not hand-write `.uid` files.
- Do not edit `.tscn` files unless the task names them, and say exactly which node you add and where.
- Do not invent names for signals, fields or methods. Look them up, and if something is missing, add it and mention it in the commit message.
- One commit per phase; the game must run after each.
- Keep debug-menu support: new cards, effects and stats should appear there without special code.

## 11. Open questions (do not decide silently)

- Do melee kills count for every effect listening to `on_enemy_killed`, or do some cards ignore them?
- Final reference constants for `WeaponTraits` normalization.
- Upright and reversed card versions.
- Whether slot IV cards also get per-slot-style entries or just one bonus and one penalty.
- Whether Ace should replace Basic by default.
