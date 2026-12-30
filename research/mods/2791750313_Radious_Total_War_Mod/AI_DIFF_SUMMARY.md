# Radious Total War Mod (`2791750313`) — Verified Binary AI Diff Summary

- **Original Read-Only Source:** `E:\SteamLibrary\steamapps\workshop\content\1142710\2791750313\Radious_WH3_Mod_Part1.pack` (+ Parts 2–4, preserved untouched in Steam Workshop directory).
- **AI Tables Inspected via RPFM v5.3.4:**
  - `db/cai_variables_tables/data__rad` (11 rows):
    - Good anti-passivity values: `ATTACK_ALL_ENEMY_SETTLEMENTS_IF_FACTION_HASNT_EXPANDED_FOR_ROUNDS: 5 -> 3`, `..._MAX_PRIORITY_IN_ROUNDS: 20 -> 5`, `TURNS_TO_IGNORE_SETTLEMENT_AFTER_RAZING: 5 -> 2`, `..._AFTER_SACKING: 2 -> 1`.
    - **Flaw found:** `CAI_VARIABLE_FORTIFIED_SETTLEMENT_FORTIFICATION_MULTIPLIER` inflated to `6.0` (vanilla `1.3`) with `SIEGE_ENGINE_DECREASE = 3.0`, encouraging long siege-engine delays before assault.
  - `db/cai_task_management_system_task_generator_variables_tables/data__rad`: `ACT_IF_NO_ACTVITY_WITHIN_ROUNDS: 5 -> 2`, `PRIORITY_SCALING_MAX_PRIORITY_AFTER_ROUNDS_ACTIVATION: 10 -> 4`.
  - `db/cai_construction_system_templates_junctions_tables/data__rad`: Swings `cai_defence_group` from `0.0` to `50.0` on **every** balanced/economic template, wasting safe heartland slots on walls.
  - `db/_kv_rules_tables/data__rad`: **Monolithic 276-row copy** where only 16 actual gameplay values differ from vanilla (plus 8 float-rounding differences), creating unnecessary conflicts with every other `_kv_rules` mod.
- **Key Takeaway:** Adopt Radious's shorter inactivity thresholds (`2` turns) and faster post-sack/raze re-evaluation, while rejecting its monolithic `_kv_rules` overwrite, `6.0` fortification multiplier, and blanket `50%` defence construction ratio.
