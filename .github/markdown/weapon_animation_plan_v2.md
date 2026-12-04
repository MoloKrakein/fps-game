# Weapon animation plan (v2)

Repo: `MoloKrakein/fps-game`, branch `Work-In-Progress`
Template weapon: pistol (`pistol_model.tscn`, `pistol.tres`). Then the G3.

This replaces `weapon_animation_streamline_plan.md`. That plan removed `ActionDef` and the events. When tried, the slide went back to its original position during reload, so v2 keeps the current behavior and streamlines around it.

## 1. Goals

1. The `Weapon` resource owns all action timing.
2. Keep the current behavior: `ActionDef`, `drives_slide`, fades, `BoltPosition`, `ActionLayer`, and `HeldOpenLayer` stay as they are.
3. Keep the animation workflow minimal: fewer places to set a number, no new tree nodes.
4. Layer a baked Blender recoil animation on top of the procedural visual recoil.

## 2. Step 0: back to a known baseline

- Revert the removal attempt: `git restore .` for unstaged changes, `git stash` to keep it aside, or `git revert <commit>` if committed.
- Check in the editor that an empty reload holds the slide open and a rack releases it, so later changes can be compared with this baseline.

## 3. Phase 1: the Weapon resource owns timing

**The bug.** In `WeaponActions.get_reload_duration()`:

```gdscript
duration = clip_length
duration *= calculated / weapon.reload_time   # reload_time cancels out
```

The result is `clip_length x skill multiplier`. Editing `reload_time` changes nothing while a clip exists.

**Steps**

1. In `weapon_actions.gd`, set the reload duration to `weapon.get_calculated_reload_speed()` (`reload_time x skill and attachment multipliers`). The existing `_clip_speed` already stretches the clip to the duration. Event fractions stay valid because they are fractions.
2. Add optional fields to `weapon.gd`, all in seconds, `0` = current behavior:

```gdscript
@export_group("Action Timing")
@export var empty_reload_time: float = 0.0   # 0 = reload_time x (empty clip length / loaded clip length)
@export var shell_time: float = 0.0          # 0 = reload_time / capacity (current behavior)
@export var rack_time: float = 0.0           # 0 = profile.rack_time, then ctrl.rack_lockout_time
@export var rack_hold_time: float = 0.0      # 0 = profile.rack_hold_time
@export var rack_release_time: float = 0.0   # 0 = profile.rack_release_time
@export var equip_time: float = 0.0          # 0 = clip length
```

3. Add one function, `resolve_duration(action_id) -> float`, in `weapon_actions.gd`. It checks the `Weapon` field first, then the profile, then the clip length. `get_reload_duration`, `get_rack_duration`, and `_span` call it, so callers stay unchanged.
4. Apply the skill and attachment multiplier in `resolve_duration` only. Rack scaling is decided in the open questions.
5. Add one debug print per action: clip length, base time, multiplier, duration, speed.
6. Keep `quick_reload_time_multiplier` in the profile for now.
7. Fill the fields for the pistol first, then the G3, then the other weapons.

## 4. Phase 2: events in seconds

- Let `ActionEvent` take either the existing fraction `at` or a new `at_seconds` (time inside the clip as authored).
- When an action starts, the timeline converts `at_seconds / clip_length` into a fraction. Everything downstream is unchanged.
- Existing fractions keep working. Convert them to seconds only when an event is next retimed, or by a one-off script.
- No `.tscn` change is required for this phase.

## 5. Phase 3: baked recoil layer on the procedural recoil

**Why this works.** The procedural code writes the model node's transform. A baked clip is sampled in code and added into the same offsets, so nothing in the AnimationTree changes.

**Design**

- Each weapon gets one `Animation` resource with the position and rotation tracks of a single recoil bone (or empty).
- `add_recoil()` starts a shot instance: elapsed time 0, with the current `strength`.
- `_update_recoil()` samples every live instance each frame and sums them into `_recoil_offset_pos` and `_recoil_offset_rot`. Instances are removed when elapsed time passes the clip length. Cap the count (for example 8).
- Sampling uses `position_track_interpolate` and `rotation_track_interpolate`. Subtract the pose at time 0, so a non-identity rest pose still gives a zero offset at the start.
- Overlapping shots add together, so full-auto does not restart the clip.
- The existing multipliers (calculated recoil, ADS, tiredness, running aim, two-handed) are already in `strength`.
- `_recoil_pivot_shift` still works because the baked rotation lands in `_recoil_offset_rot`.

**New fields on `Weapon`**

```gdscript
@export_group("Baked Recoil")
@export var recoil_animation: Animation          # null = procedural spring only (current behavior)
@export var recoil_time: float = 0.0             # 0 = clip length; speed = clip_length / recoil_time
@export_range(0.0, 1.0) var recoil_spring_blend: float = 0.0   # share of the spring recoil kept under the clip
```

**Stays unchanged:** camera and aim recoil, gameplay logic, sway, bob, look lag, sprint, and crouch.

**Clears:** `reset_recoil()`, weapon switch, and sprint suppression clear all shot instances.

**Authoring rules (Blender)**

- One bone or empty per weapon, keyed on position and rotation only.
- First and last frames are the rest pose. Put the peak at the end of the first impulse, then the settle. Overshoot is fine.
- Check the axis mapping after import (Blender to Godot). Add a per-weapon axis or scale override only if the test shows the motion goes the wrong way.

## 6. Phase 4: split `weapon_animation.gd` (move code, don't rewrite)

| New script | Takes from `weapon_animation.gd` |
|---|---|
| `anim_tree_setup` | tree wiring, clip role resolution |
| `slide_driver` | `set_slide_driven`, held-open, filter swapping |
| `anim_parts` | part show/hide |
| `anim_ads_scale` | ADS and body scaling |
| `anim_audit` | `audit_clips` (debug only) |

- The public API of `WeaponAnimation` stays the same, so callers don't change.
- Remove the legacy compatibility wrappers after a repo search shows nothing calls them.
- Do each move as its own commit and test the pistol and the G3 after each one.

## 7. Phase 5: cleanup

- Rewrite `weapon_template_guide_v2.md` to match the code.
- Remove deprecated profile timing fields once every weapon has its timing on `Weapon`.

## 8. Later and optional

- Replace the slide polling (`_shot_started` plus the 0.5 s timer) with an explicit signal at the end of the shot animation. This may fix the G3 overlap, but it changes behavior, so do it separately.
- Trim default values out of the `actions` arrays in `pistol_model.tscn` and `g3_model.tscn` (defaults already live in `_DEFAULTS`). This is the only `.tscn` edit.

## 9. Files touched

| File | Phase | Change |
|---|---|---|
| `_Assets/Weapon/Scripts/weapon.gd` | 1, 3 | timing fields, baked recoil fields |
| `.../Actions/weapon_actions.gd` | 1 | `resolve_duration`, reload fix, debug print |
| `.../Actions/action_event.gd`, `action_timeline.gd` | 2 | `at_seconds` support |
| `.../weapon_procedural_animator.gd` | 3 | shot instances, clip sampling |
| `.../weapon_animation.gd` | 4 | split into smaller scripts |
| `Resources/Weapons/*.tres` | 1, 3 | fill timing and recoil clip |
| `pistol_model.tscn`, `g3_model.tscn` | 8 | optional default trimming |
| `weapon_template_guide_v2.md` | 5 | rewrite |

## 10. Test checklist

1. Changing `reload_time` in the resource changes the reload length in game.
2. Skill reload speed scales loaded, empty, and quick reload.
3. Empty reload holds the slide open; rack releases it (baseline from step 0).
4. Ammo transfers once, even at a very large speed multiplier.
5. Cancelled reload transfers no ammo and restores part visibility.
6. G3 two-step rack: press 1 holds open, press 2 releases and chambers.
7. Events authored in seconds fire at the same moment as the matching fraction.
8. Baked recoil on a semi-auto weapon looks like the clip, scaled by ADS, tiredness, and the recoil multiplier.
9. Baked recoil on a full-auto weapon has no snap-back between shots.
10. A weapon with `recoil_animation = null` behaves exactly as before.
11. Sprint, weapon switch, and reload clear recoil with no leftover offset.
12. Bullet time (`PlayerTime.real`) slows the recoil playback along with everything else.

## 11. Risks

- Not testable outside the Godot editor. Run the editor after each phase before starting the next.
- Gameplay timing no longer follows the clip length. If an animator re-times a clip, retune the seconds on the weapon. The debug print shows the mismatch.
- The baked recoil axis mapping may need a one-time adjustment per rig.
- Other scripts may read `Weapon.reload_time` or `profile.rack_time`. Search the repo before removing anything.

## 12. Open questions

1. Should rack time scale with skills (`weapon_handling` only), or stay fixed?
2. Should `quick_reload_time_multiplier` move onto `Weapon` too, or stay in the profile?
3. Which weapons get a baked recoil clip first, and are any of them full-auto? (Phase 3 handles full-auto either way.)
4. Should the spring recoil stay under the baked clip (`recoil_spring_blend` > 0), or be fully replaced where a clip exists?
