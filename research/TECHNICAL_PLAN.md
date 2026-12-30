# Technical Plan: Aegis AI — Unified Tactical & Strategic Rework for Total War: WARHAMMER III (Patch 9.0.6+)

## 1. Design Philosophy & Four Engineering Pillars

1. **Intelligent Behavior Over Cheats:** Zero artificial combat stat buffs, zero free gold/upkeep handouts, zero unfair anti-player bias. Every improvement comes from fixing broken priority weights, unit classifications, siege scoring, and real-time tactical hesitation.
2. **Zero-Regression Compatibility:**
   - Strictly **minimal delta DB tables** with unique `!aegis_` filenames (never monolithic 276-row copies like Radious).
   - **Never touch** `unit_special_abilities_tables` (preserves SFO/Radious/unit pack compatibility), `groupformations.bin` (avoids formation lockouts), `cdir_military_generator_template_ratios` (avoids Patch 9.0 Bretonnia/WoC recruitment bricking), or Patch 9.0 siege labour-force/attrition tables (avoids the 0-labour-force bug).
   - **Zero `memreader Plus` dependency** (100% pure pack + Lua, patch-resilient, safe alongside `Ranged Units Not Firing Fix` if the user chooses to pair it!).
3. **Bounded Performance:**
   - Battle Lua tick runs every `1500 ms` (not every frame), skips routed/shattered/scripted/player units, caches army scans, and wraps every tick in `pcall()`.
   - Campaign Lua runs strictly on `FactionTurnStart` / `BuildingCompleted` events with O(forces) early-exit guards — negligible turn-time overhead.
4. **Maintainability & Modularity:**
   - Clean separation into 4 independent layers (Campaign Strategy DB, Construction & Budget DB, Native Battle AI DB/TXT, and Supervisory Lua Controllers) with optional **MCT (Mod Configuration Tool)** runtime toggles.

---

## 2. Architecture Breakdown

### Layer 1: Campaign Strategic AI & Army Movement (DB Deltas)

| Table (`!aegis_*`) | Key Changes (Vanilla 9.0.6 -> Aegis) | Problem Solved |
|---|---|---|
| `cai_variables_tables` | `ATTACK_ALL_ENEMY_SETTLEMENTS_IF_FACTION_HASNT_EXPANDED_FOR_ROUNDS`: `5 -> 3`<br>`..._MAX_PRIORITY_IN_ROUNDS`: `20 -> 7`<br>`FAILED_TMS_TASK_MEMORY_HORIZON`: `6 -> 3`<br>`FORTIFIED_SETTLEMENT_FORTIFICATION_BONUS`: `300000 -> 185000`<br>`FORTIFIED_SETTLEMENT_FORTIFICATION_MULTIPLIER`: `1.3 -> 1.15`<br>`FORTIFIED_SETTLEMENT_FORTIFICATION_MULTIPLIER_PRE_ASSAULT`: `1.2 -> 1.08`<br>`UNFORTIFIED_SETTLEMENT_FORTIFICATION_BONUS`: `100000 -> 65000`<br>`SETTLEMENT_LOST_STRENGTH_PENALTY_COORDINATOR`: `100000 -> 160000`<br>`TURNS_TO_IGNORE_SETTLEMENT_AFTER_RAZING`: `5 -> 2`<br>`TURNS_TO_IGNORE_SETTLEMENT_AFTER_SACKING` (+ `_CRD`): `2 -> 1`<br>`CNSTR_PRIORITY_OVER_COST_MODIFICATION`: `0.1 -> 0.22`<br>`STRATEGIC_STANCE_CONTROL_WEIGHT_FOR_TASKS`: `0.0 -> 0.25` | Cures passive turtling; stops 10-turn siege starving WITHOUT touching Patch 9.0 labour-force math; boosts homeland defense value; improves building ROI; aligns diplomatic stances with actual army tasks |
| `cai_task_management_system_variables_tables` | `ALLOCATOR_RELEASE_FORCES_TO_AGGRESSIVE_ACTION_UNITS_THRESHOLD`: `9 -> 13`<br>`ALLOCATOR_REQUIRE_FORCES_TO_RETURN_ON_POST_RELEASE_UNITS_THRESHOLD`: `8 -> 9`<br>`ALLOCATOR_SCORING_DISTANCE_SCALING_TIME_TO_TARGET_IN_ROUNDS_UPPER_BOUND_NONRECRUITING`: `5 -> 7`<br>`ALLOCATOR_SCORING_DISTANCE_SCALING_RETAINED_MINIMUM_SCORE_PROPORTION_NONRECRUITING`: `0.2 -> 0.3` | Stops DeepWar-style half-stack suicides by finishing armies to 13+ units before committing; widens strategic vision from 5 to 7 turns |
| `cai_task_management_system_task_generator_variables_tables` (+ `variable_group_junctions`) | `ACT_IF_NO_ACTVITY_WITHIN_ROUNDS`: `5 -> 2`<br>`PRIORITY_SCALING_MAX_PRIORITY_AFTER_ROUNDS_ACTIVATION`: `10 -> 5` | Eliminates multi-turn army idle stalls |
| `cai_task_management_system_task_generator_groups_generators_junctions_tables` | On `wh3_combi_tms_generator_group_default`:<br>- `DEFEND_ALL_SETTLEMENTS_WHEN_ENEMY_FORCES_IN_OUR_TERRTORY`: `0.75 -> 7.0`<br>- `ACTIVELY_DEFEND_CAPITAL`: `0.8 -> 6.5`<br>- `DEFEND_BESIEGED_SETTLEMENT`: `3.0 -> 8.5`<br>- `RECAPTURE_RECENTLY_LOST_TERRITORY`: `4.0 -> 7.5`<br>- `DEFEND_REGIONS_NEIGHBOURING_ENEMY`: `3.0 -> 5.0`<br>- `ATTACK_PROVINCES_NEIGHBOURNIG_OWN_PROVINCES_ENEMY`: `0.0 -> 5.0`<br>- `ATTACK_NEIGHBOURING_WAR_REGIONS`: `1.0 -> 4.5`<br>- `ATTACK_REGIONS_NEIGHBOURNIG_OWN_REGIONS_ENEMY`: `3.0 -> 5.5`<br>- `ATTACK_ALL_ENEMY_MAIN_THREAT_FORCES`: `6.0 -> 8.5`<br>- `ATTACK_ALL_ENEMY_MAIN_THREAT_SETTLEMENTS`: `4.0 -> 6.5`<br>- `ATTACK_ENEMY_LAST_SETTLEMENT`: `5.0 -> 8.5`<br>- `ATTACK_ALL_ENEMY_SETTLEMENTS_IF_HAVENT_EXPANDED_RECENTLY`: `6.0 -> 9.0`<br>- `FOLLOW_ARMY`: `5.0 -> 7.5`<br>- `RECRUIT_WITH_MAIN_ARMY_IN_HIGH_QUALITY_REGION`: `20.0 -> 28.0`<br>- `RECRUIT_WITH_MAIN_ARMY_IN_LOCAL_REGION`: `20.0 -> 14.0`<br>- `WITHDRAW_DAMAGED_ARMIES`: `10.0 -> 13.0` | Makes the AI genuinely defend invaded territory & besieged capitals, complete contiguous provinces instead of marching across oceans, recruit higher-tier units at military hubs, withdraw battered armies to replenish, coordinate reinforcing stacks, and finish off dying enemies |

### Layer 2: Campaign Construction & Budget AI (DB Deltas)

| Table (`!aegis_*`) | Key Changes | Problem Solved |
|---|---|---|
| `cai_construction_system_templates_junctions_tables` | Context-aware 3-tier split:<br>- Economic templates: `0%` defence / `35%` military / `65%` support<br>- Balanced templates: `20%` defence / `45%` military / `35%` support<br>- Military/frontier templates: `30%` defence / `50%` military / `20%` support | Fixes BOTH Vanilla/AI-CPR's 0%-walls weakness AND Radious's 50%-walls-everywhere slot waste |
| `cai_construction_system_synergy_levels_tables` | Gently strengthens `high` (`2.5 -> 3.25`) & `negative_high` (`-2.5 -> -3.25`) synergy multipliers without breaking DLC/WoC chains | Sharper province specialization (growth/economy/military synergy) while avoiding AI CPR's Patch 9.0.3 WoC economic stall |
| `cai_personalities_budget_allocations_tables` | Optimizes `wh3_budget_allocation_default` and `wh3_budget_allocation_militaristic` reserve caps & construction/military spend ratios (leaves pooled resources, Tomb Kings, Dechala, Rogue, Prologue untouched!) | Prevents treasury hoarding and ensures steady settlement upgrades + elite army funding |

### Layer 3: Native Battle AI Weights & Unit Responsiveness (DB Deltas + `bai_values`)

| File | Key Changes | Problem Solved |
|---|---|---|
| `db/ai_usage_groups_tables/!aegis_usage_groups` | Sets `flanker = true` on all 18 fast non-flanker melee/cavalry/flying groups (`melee_cav`, `melee_cav_shock`, `melee_cav_shock_highvalue`, `hybrid_cav_highvalue`, `flying_melee*`, `flying_hybrid*`, `ranged_cav*`); keeps pure `flying_mage_highvalue` & `hybrid_mage_highvalue` as `support = true, flanker = true` | Eliminates solo flying lord / fast cavalry / monster suicide rushes at the C++ Battle AI level across all factions & unit mods |
| `db/_kv_rules_tables/!aegis_battle_rules` | 8 surgical verified keys:<br>- `break_off_ignore_collision_time`: `0 -> 1.0`<br>- `entity_action_attack_formed_combat_distance`: `2.5 -> 5.5`<br>- `melee_seconds_in_close_proximity_to_stop_pursue`: `1.5 -> 0.5`<br>- `melee_attack_threshold_modifier_idle_default`: `0.14 -> 0.22`<br>- `melee_attack_threshold_modifier_ordered`: `0.22 -> 0.16`<br>- `melee_mage_switch_to_melee_time`: `300.0 -> 90.0`<br>- `battleai_sallyout_defend_settlement_preference`: `0.05 -> 0.14`<br>- `battleai_ammo_threshold`: `0.75 -> 0.65` | Crisp order responsiveness, clean disengagement, faster idle reaction, smarter sallying — explicitly **avoiding** `generic_matched_combat_percentage=100` (monster freeze) and `obstructed_ratio=0.25` (ranged walk-in bug) |
| `db/_kv_battle_ai_ability_usage_variables_tables/!aegis_ability_vars` | `mana_saving_threshold`: `0.1 -> 0.18`, `mana_saving_max_added_amount`: `0.15 -> 0.22`, `min_score_for_activation`: `0.5 -> 0.58` | AI saves WoM slightly better for high-impact casts instead of wasting magic on single targets |
| `battle_ai/bai_values_major.txt` & `bai_values_minor.txt` | Enables `ATTACK_ENEMY_ARCHERS` for `FAST=4.0`, `FLANKER=4.5`, `FLYING=4.0`, `SHOCK=3.5`, `STALKER=4.5`, `HARASSER=3.5`; enables `ATTACK_ISOLATED_ENEMY` for `FAST=2.0`, `FLYING=2.5`, `STALKER=2.5`; boosts `OCCUPY_BREACH` (`MELEE=2.2`, `BLOCKER=2.5`, `GATE_CRUSHER=2.8`, `SHOCK=2.0`) & `OCCUPY_GATE_AREA` (`GATE_CRUSHER=4.0`, `MELEE=1.6`); lowers `OCCUPY_WALL` for melee (`0.65 -> 0.35`) so elite melee pushes breaches/gates while ranged holds walls/barricades | Directly fixes vanilla siege lethargy, wall-clogging, and ignored enemy archers/artillery |

### Layer 4: Supervisory Hybrid Lua Controllers (Battle + Campaign + Optional MCT)

#### A. `script/battle/mod/aegis_tactical_battle_ai.lua`
- **Guardrails:** Skips replays, multiplayer, tutorials, quest battles, player-controlled armies, and already-script-controlled units. Every tick wrapped in `pcall()`. Every taken unit has an **8-second TTL lease** and immediately calls `release_control()` upon entering melee, routing, shattering, or reaching target distance.
- **5 Real-Time Tactical Subsystems (1.5s interval):**
  1. **Ranged-Disadvantage & Artillery-Punishment Aggression:** Computes live enemy vs AI ranged threat (artillery count, max enemy missile range, ranged strategic value) and tracks `is_under_missile_attack()` + army HP attrition since battle start. When outranged OR taking `>2%` HP attrition under fire, forces walking/idle AI melee infantry, monsters, and flankers into a **coordinated fast advance (RUN)** toward the enemy line so they never slow-crawl under cannon fire!
  2. **Coordinated Decisive Charge & Flank Strike:** Prevents both *too-early* solo rushes and *too-late* charge hesitation:
     - Fast flankers/cavalry/flyers wait until the AI main infantry centroid is within `190m` of the enemy (or until ranged-disadvantage rush triggers), then decisively **charge** (`attack_unit(target, true, true)`) exposed enemy artillery, ranged units, or isolated flanks!
     - Melee infantry/monsters within `90m` of visible enemies that are idling or walking immediately receive a **running charge order**!
  3. **Siege Assault Momentum & Stalled-Attacker Fix:** In `battle:is_siege_battle()`, identifies attacking AI armies (opposite capture-point holder). Detects units stalling idle or crawling under tower fire outside engagement and pushes them at running speed toward the nearest enemy major/victory capture point (`battle_capture_location`), releasing control once inside `45m` or engaged in melee so native wall/gate/street navmesh finishes smoothly.
  4. **Backline Ranged & Artillery Protection:** Checks AI artillery/ranged units for `is_left_flank_threatened()` / `is_right_flank_threatened()` / `is_rear_flank_threatened()` or nearby hostile fast units (`<60m`), redirecting the nearest idle melee/anti-cavalry defender to intercept.
  5. **Fragile General / Caster Anti-Suicide Guard:** If an AI `is_commanding_unit()` (especially low-HP or `can_use_magic()`) pushes `>115m` ahead of the army's combat centroid with enemies nearby, pulls it back to the army line before releasing control.

#### B. `script/campaign/mod/aegis_strategic_campaign_ai.lua`
- **Module 1 — Homeland-First Idle Stack Mobilizer:** Tracks healthy non-human AI forces (`>=14` units, not besieging, not recruiting, not rebels/horde-quest factions) stationary at identical coordinates for `2+` consecutive turns (starting Turn 18).
  - **Priority 1 (Defend Homeland):** If any warring enemy force is inside a region owned by this faction, dispatches the idle army via `invasion_manager:new_invasion_from_existing_force` targeting that enemy character (`CHARACTER`) with an aggro radius!
  - **Priority 2 (Strategic Offense):** Otherwise targets the nearest land-reachable hostile frontier settlement (`REGION`) with `abort_on_target_owner_change(true)` and an automatic **6-turn release timer** back to native CAI.
- **Module 2 — Safe Maxed-Province Pure-Growth Dismantler:** Fires on `BuildingCompleted`. Only acts for AI factions when the province capital is T5 **AND** all AI-owned minor settlements in that province are T3. Strictly checks an explicit safe pure-growth whitelist (excluding hybrid income/replenishment farms, WoC, Wood Elves, Tomb Kings, Nurgle, Ogres, Hordes) before freeing the slot for high-tier military/economy/defense construction.
- **Module 3 — Conservative Stagnation-Breaker Diplomacy:** Starting Turn 25+, if a major AI faction has `0` active wars, `>=2` full armies sitting idle for `3+` turns, and a neighboring faction with attitude `<= -80` and no non-aggression/alliance/vassal treaty, triggers a natural war declaration (`cm:force_declare_war`).

#### C. `script/mct/settings/aegis_ai_mct.lua` + `text/db/aegis_ai_mct.loc`
- Optional MCT v0.9+ menu allowing players to toggle every Battle AI and Campaign AI subsystem independently without requiring MCT as a hard dependency.

---

## 3. Validation & Quality Gate Plan

1. **RPFM v5.3.4 Pack Compilation:** Build `!aegis_ai_rework.pack` natively via RPFM v5.3.4 MCP against Patch 9.0.6 `db.pack` table definitions.
2. **RPFM Official Diagnostics Gate:** Run `run_diagnostics` + `list_diagnostics` across the entire pack — require **0 Errors** and **0 Broken References / Outdated Tables**.
3. **Lua Static & Syntax Validation:** Verify every `.lua` file against strict syntax checks and verified WH3 9.0.6 API signatures extracted directly from `data.pack` scripting docs.
4. **Companion Pairing Guidance:** Document exact load order and optional synergy with `Ranged Units Not Firing Fix` (`3836639771`) if the player also wants `memreader Plus` engine tick-cap unlocking for 80+ unit battles.
