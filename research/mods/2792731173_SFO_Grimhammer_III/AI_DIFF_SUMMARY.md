# SFO: Grimhammer III (`2792731173`) — Verified Binary AI Diff Summary

- **Original Read-Only Source:** `E:\SteamLibrary\steamapps\workshop\content\1142710\2792731173\sfo_grimhammer_3_main.pack` (2.06 GB, preserved untouched in Steam Workshop directory).
- **AI Tables Inspected via RPFM v5.3.4:**
  - `db/_kv_rules_tables/SFO_data` (18 rows — clean surgical delta, NOT a full 276-row copy):
    - `melee_attack_interval`: `4.0 -> 1.0`
    - `melee_hit_chance_max`: `90.0 -> 75.0`, `min`: `8.0 -> 10.0`, `base`: `35.0 -> 30.0`
    - `climbing_ladder_speed_modifier`: `1.0 -> 0.5`
    - `unit_firing_line_of_sight_considered_obstructed_ratio`: `0.75 -> 0.9`
    - `projectile_friendly_fire_ignore_allies_radius_coefficient`: `1.7 -> 1.5`
  - `db/cai_task_management_system_task_generator_groups_generators_junctions_tables/SFO_data`: Clean surgical priority overrides on `ATTACK_ALL_ENEMY_FORCES` (`10.0`) and `ATTACK_ALL_ENEMY_SETTLEMENTS` (`5.0`–`10.0`).
  - `db/cai_construction_system_synergies_tables/SFO_campaign`: Targeted Skaven plague/assassin province synergy adjustments.
  - `db/campaign_variables_tables/SFO_campaign`: Adjusts `max_siege_equipment = 10.0`, `siege_attrition_resistance_turns_base = 0.0`, `campaign_hitpoints_unit_besieged_attrition_min_strength_percent = 0.15`.
- **Key Takeaway:** SFO demonstrates strong surgical delta hygiene (`SFO_data` instead of monolithic overwrites), though its combat pacing rules (`melee_hit_chance`, `ward_save_max_value`) are overhaul-specific and unsuitable for a standalone Vanilla+ AI mod.
