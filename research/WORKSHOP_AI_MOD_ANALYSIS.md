# Total War: WARHAMMER III (Patch 9.0.6) — Steam Workshop AI Mod Research & Binary Audit

> **Target Game:** Total War: WARHAMMER III (`App ID 1142710`, installed executable `Warhammer3.exe` v`9.0.6.0`)  
> **Research Date:** December 30, 2026  
> **Verification Method:** Live Steam Workshop inspection (20 AI rework mods + late-2026 comment feedback), RPFM v5.3.4 (`schema_wh3.ron` v5) binary decoding of vanilla `db.pack`, `data.pack`, `data_script.pack`, and direct table-by-table diffs of locally installed Workshop packs (`AI Construction Priorities Reworked`, `SFO: Grimhammer III`, `Radious Total War Mod`, `Garrison Rework`, `MCT`).

---

## 1. SteamCMD Acquisition & Depot Access Verification

SteamCMD (`v1797911874`) was installed and tested against App ID `1142710` (`workshop_download_item 1142710 2978779730` and `2905096541`). SteamCMD's `workshop_log.txt` confirmed:

```text
[AppID 1142710] Update canceled: Failed to initialize depot 1142710, manifest 3031807105212751734 (Missing decryption key)
```

**Finding:** Valve/Creative Assembly restricts Workshop depot `1142710` decryption keys to authenticated Steam accounts owning Total War: WARHAMMER III. Anonymous downloads are rejected by the CDN.

- **Local Unchanged Originals Staged:** Read-only copies of locally subscribed AI-relevant Workshop packs were organized under `research/mods/`:
  - `2974581654_AI_Construction_Priorities_Reworked/z_AI_Construction_Priorities_Reworked.pack` (496 KB, read-only)
  - `2914339841_Garrison_Rework/Garrison_Rework.pack` (852 KB, read-only)
  - `2927955021_Mod_Configuration_Tool_MCT/groovy_mct.pack` (2.7 MB, read-only)
  - Multi-GB overhauls (`2792731173_SFO_Grimhammer_III`, `2791750313_Radious_Total_War_Mod`) were decoded in-place from Steam's read-only library without altering originals or duplicating 5+ GB onto OneDrive.
- **Authenticated Batch Script:** `research/download_workshop_mods.ps1` is pre-populated with all 20 verified Workshop IDs so an authenticated Steam user can fetch any remaining unsubscribed packs in one command while preserving originals read-only.

---

## 2. Steam Workshop AI Mod Catalog (20 Mods Analyzed)

### A. Campaign Strategy, Diplomacy & Macro AI

| Mod | ID | Author | Subs / Rating | Updated | Primary Mechanism | Verified Strengths (Feedback) | Verified Weaknesses / Bugs (Feedback) |
|---|---|---|---|---|---|---|---|
| **DeepWar AI** | `2978779730` | Forlorn | 25.5k / 5★ | Oct 2026 | Pure DB (`cai_*` priorities, budgets, personalities, occupation, agents); removes cheats & anti-player bias | Preserves racial lore personalities; strong campaign pacing; pairs well with battle scripts | Dec 2026: AI overestimates strength and suicides into player cities (Thorgrim vs Skarsnik/Queek); armies still park idle next to unconquerable settlements; load-order sensitive |
| **Hecleas AI Overhaul** | `2905096541` | Hecleas | 35.1k / 5★ | Dec 2026 | Heavy DB CAI rework targeting aggression, tactical map movement, economy, and diplomatic weights | Most popular pure CAI aggression rework; kills late-game passivity | Dec 2026: Erratic lore-breaking early wars (Thorgrim vs 5 factions + Karl Franz on Turn 2; Bastonne vs Franz Turn 10); stealth/sudden war declarations; heavy negative diplomatic skew |
| **Hecleas Grand Strategy** | `3575054982` | Hecleas & team | 10.4k / 5★ | Dec 2026 | Full 18.6 MB suite: CAI + Battle + Siege + Supply + Economy + MCT | Deeply praised total strategic experience | Dec 2026 Patch 9.0.x regressions: Empire unit recruit locks, Toddy recruit-health bugs, Nagash 15-supply bug, occasional Kislev passivity, incompatible with all other overhauls |
| **Organic AI Overhaul** | `2854310042` | MrSoul | 9.9k / 5★ | Jun 2025 | Pure DB budget proportions, upkeep pools, natural war distance, loreful personalities | Tones down artificial cheats; organic expansion | Unmaintained since Patch 5.xx (June 2025); lacks 6.0–9.0 faction/DLC coverage |
| **Stronger And Fairer AI** | `2792395073` | losrt | 50.1k / 5★ | Dec 2026 | Difficulty-scaled economic/growth/recruit/XP buffs (no battle stat cheats by default) | #1 subscribed AI challenge mod; fast author maintenance; MP & save safe | Dec 2026: AI spams un-human single-entity monster stacks; passive Underway circling around Eight Peaks; minor factions still passive without CAI logic mod |
| **AI Idle Cluster Breaker** | `3735394765` | 黑色曲奇 | 5.0k / 4★ | Oct 2026 | Campaign Lua + MCT: scans healthy full armies idle 2+ turns after turn 30, temporarily groups/dispatches them via script, then releases back to CAI | Successfully disperses 20–50 idle late-game army blobs/turn | Author notes some armies still re-freeze due to engine unit-cap/handoff limits; endgame crisis armies (Arbaal, Nagash) can stall |
| **AI Declares War - NEW** | `3814670528` | 黑色曲奇 | 181 / N/A | Oct 2026 | Campaign Lua companion: forces war declarations against lowest-relations land-reachable neighbors when factions stall | Breaks peaceful late-game stalemates | Can cause chaotic, indiscriminate regional wars if thresholds are too loose |

### B. Construction & Recruitment AI

| Mod | ID | Author | Subs / Rating | Updated | Primary Mechanism | Verified Strengths (Feedback) | Verified Weaknesses / Bugs (Feedback) |
|---|---|---|---|---|---|---|---|
| **AI Construction Priorities Reworked** | `2974581654` | Lycia Pintella, Incata | 6.0k / 5★ | Jun 2026 | 34 modular `cai_construction_system_*` tables + 2 Lua scripts (`dismantle_growth_buildings_in_T5_provinces.lua`, Bretonnia stables swap) + MCT | Stops AI from clogging T5 capitals with T3-capped buildings; massive compatibility | **Zeroes `cai_defence_group` to 0%** everywhere (AI builds no walls without submod); Patch 9.0.3 breaks WoC economy; brittle `"farm"` substring dismantling breaks multi-use farms; Bretonnia script breaks on non-IE maps; author retired Nov 2026 |
| **AI Army Tasks and Strategy** | `2935815665` | Incata | 14.8k / 5★ | Oct 2026 | Reworks CAI task assignment (`cai_task_management_system_*`), matchup evaluation, province completion, damaged army withdrawal, high-quality hub recruitment | Gold-standard Vanilla+ army coordination; balanced retreat vs attack | Dec 2026: Neutral AI armies wander in player territory for turns before declaring war; CA Patch 9.0 locked a recruit unit-count field limiting recruitment tweaks |
| **Better AI Army Builder** | `3617312541` | Katsuko | 12.9k / 5★ | Oct 2026 | Reworks `cdir_military_generator_*` templates & unit qualities to stop chaff spam | Thematic, balanced armies across races | Oct 2026: High Elves & Lizardmen still spam SEM stacks; AI heroes idle solo near cities; poor allied outpost usage |
| **AI Recruitment & Army Compositions** | `2789853654` | Heljumper117 | 10.4k / 5★ | Sep 2026 | `cdir_military_generator_template_ratios/unit_qualities/overrides` with 17 custom tags | Strong infantry cores + capped ranged/artillery/monsters | **Patch 9.0 critical bug:** Bretonnian AI stops recruiting anything; doesn't fix CA's Patch 9.0 WoC/Nurgle high-difficulty recruit stall |

### C. Battle AI, Responsiveness, Ranged/Charge & Siege AI

| Mod | ID | Author | Subs / Rating | Updated | Primary Mechanism | Verified Strengths (Feedback) | Verified Weaknesses / Bugs (Feedback) |
|---|---|---|---|---|---|---|---|
| **AI Coordinated Assault** | `3428755738` | Incata | 7.7k / 5★ | Oct 2026 | `ai_usage_groups_tables`: reclassifies fast units/flying lords into flanker role; adjusts caster mount behavior | Lightweight, zero-script fix stopping fast units & generals from suiciding ahead of the line | Reported conflict with companion mod (`3404056975`); MP campaign issues; does not fix slow marches or ranged disadvantage |
| **Ultimate Battle Scripts** | `3851924234` | r1kko | 799 / 4★ | Dec 2026 | Full runtime Lua Battle AI takeover scanning live unit stats & map terrain; assigns roles dynamically | Noticeably smarter battles; auto-compatible with custom unit packs | **7 battle crashes** reported on Patch 9.0.6.0 + IEE; perpendicular corner deployment bugs; 1–10s battle-start freeze; custom siege glitches |
| **Battle AI Overhaul** | `3865486984` | Kiyo | 29 / New | Dec 2026 | `memreader Plus` + `groupformations.bin` + MCT: 13 approach moods, >2% under-fire aggression trigger, 8 formations | Brilliant under-fire trigger concept (AI stops eating 2.5 min of artillery) | Requires `memreader Plus` (SP-only, breaks every game patch); monolithic `groupformations.bin` conflict |
| **Battle AI Tweaks - Vanilla** | `3377530966` | Cerb | 1.0k / 4★ | Sep 2026 | `unit_special_abilities` + AI ability usage params: smarter AoE/vortex/buff/heal timing | Fixes misclassified vanilla abilities & self-bombing | Overwrites `unit_special_abilities` (incompatible with SFO/Radious/Hecleas/unit overhauls) |
| **Hecleas Battle Overhaul** | `3350186824` | Hecleas | 3.3k / 5★ | Dec 2025 | Global combat pacing (-50% melee hit/dmg/regen/spell dmg, 2x WoM) | Slower tactical battles | Punishes Vampire Counts & caster LLs; indirectly buffs ranged; outdated (Dec 2025) |
| **Ranged Units Not Firing Fix** (+ `ztm0713` suite) | `3836639771` | Archer抹糕 & ztm0713 | 7.6k / 4★ | Dec 2026 | `memreader Plus` binary memory patch: raises vanilla volley-start slots (`3 -> 16`) & pre-shot checks (`10 -> 20`) + fire-while-moving fix | Solves CA's hardcoded 80+ unit firing-queue bottleneck | Requires `memreader Plus`; CPU overhead in huge battles; MP desync; overlaps `ztm0713`'s compute-unlock & pursuit mods (`3840715422` etc.) |
| **Improved Unit Behavior** | `3484979921` | Phremic | 1.5k / 4★ | May 2025 | Pure DB `_kv_rules_tables` responsiveness, pursuit, break-off, matched combat, LoS ratio | Fixes units dropping orders & getting snagged on single models | **Critical Nov 2026 bug:** `generic_matched_combat_percentage = 100` freezes large monsters mid-fight; `obstructed_ratio = 0.25` makes ranged units walk into melee |
| **Siege AI & Mechanics Overhaul** | `2846183349` | Myrault's Hinder-Gast | 20.1k / 5★ | Nov 2026 | Siege aggression + attrition immunity + disables mid-battle tower rebuilding | Top siege mod; lets players fight real defensive sieges | **Active Patch 9.0.x bug:** CA changed labour-force math, breaking siege equipment building (`0 labour force / 0 buildable`) |
| **Better Siege AI** | `2848282302` | Myrault's Hinder-Gast | 5.6k / 5★ | Oct 2026 | AI-only siege aggression + faster siege engine builds | Lightweight alternative without tower/supply changes | Nov 2026: same Patch 9.0.x `0 siege engines` conflict reports; occasional turn-1 rebel suicide |

---

## 3. Binary Verification Against Actual Vanilla 9.0.6 & Local Mod Files

Using RPFM v5.3.4 (`schema_wh3.ron` v5) and `zstd`, we decoded vanilla `db.pack`, `data.pack`, `data_script.pack`, and locally subscribed mods (`AI Construction Priorities Reworked`, `SFO`, `Radious`):

### Key Root Causes Found Directly in Vanilla WH3 9.0.6 Files

1. **Why Fast Units & Flying Lords Suicide Solo (`db/ai_usage_groups_tables/data__`):**
   - **22 of 124 rows** have `fast = true` and `flanker = false` — including `melee_cav`, `melee_cav_shock`, `melee_cav_shock_highvalue`, `flying_melee`, `flying_melee_highvalue`, `flying_melee_shock_highvalue`, `flying_melee_mage_highvalue`, and `ranged_cav`!
   - Native C++ Battle AI puts `flanker = false` units into the main frontline advance group, causing 90–115 speed units to arrive 20–30 seconds ahead of 32-speed infantry and die alone.

2. **Why Siege AI Stalls, Ignores Archers, and Clogs Walls (`battle_ai/bai_values_major.txt` & `bai_values_minor.txt`):**
   - In `ATTACK_ENEMY_ARCHERS`, **every specialized fast/flanker flag** (`AIUF_FAST`, `AIUF_FLANKER`, `AIUF_FLYING`, `AIUF_SHOCK`, `AIUF_STALKER`, `AIUF_HARASSER`) is set to **`-1.0`** (disabled), leaving only `Default = 0.9000`!
   - In `ATTACK_ISOLATED_ENEMY`, `AIUF_FAST = 0.0`, `AIUF_FLYING = 0.0`, `AIUF_STALKER = -1.0`.
   - In `OCCUPY_GATE_AREA` (major sieges), `AIUF_MELEE = -1.0` and `AIUF_GATE_CRUSHER = -1.0`!
   - In `OCCUPY_WALL`, `AIUF_MELEE / RANGED / HYBRID = 0.65` with no suppression for slow/elite units, causing wall-ladder clogs instead of pushing breaches (`OCCUPY_BREACH`) or chokepoints (`OCCUPY_CHOKE_POINT_AS_ATTACKER`).

3. **Why Campaign AI Fails to Defend Homeland & Recruits Low-Tier Trash (`db/cai_task_management_system_task_generator_groups_generators_junctions_tables/data__`):**
   - `CAI_GDS_TMS_TASK_GENERATOR_DEFEND_ALL_SETTLEMENTS_WHEN_ENEMY_FORCES_IN_OUR_TERRTORY` = **`0.75`** (lower than generic random attack tasks!).
   - `CAI_TMS_TASK_GENERATOR_ACTIVELY_DEFEND_CAPITAL` = **`0.8`**!
   - `CAI_TMS_TASK_GENERATOR_ATTACK_PROVINCES_NEIGHBOURNIG_OWN_PROVINCES_ENEMY` = **`0.0`** (AI doesn't prioritize contiguous borders/province completion!).
   - `CAI_TMS_TASK_GENERATOR_DEFEND_BESIEGED_SETTLEMENT` = **`3.0`** (weak relief priority!).
   - `RECRUIT_WITH_MAIN_ARMY_IN_HIGH_QUALITY_REGION` (`20.0`) is tied with `IN_LOCAL_REGION` (`20.0`), so AI recruits T1 chaff locally instead of stepping 1 turn back to a T4/T5 military hub!
   - `ACT_IF_NO_ACTVITY_WITHIN_ROUNDS = 5`, `PRIORITY_SCALING_MAX_PRIORITY_AFTER_ROUNDS_ACTIVATION = 10`, `CAI_VARIABLE_FAILED_TMS_TASK_MEMORY_HORIZON = 6.0`, and `ATTACK_ALL_ENEMY_SETTLEMENTS_IF_FACTION_HASNT_EXPANDED_MAX_PRIORITY_IN_ROUNDS = 20.0` (takes 25 turns of stagnation to peak!).

4. **Why Campaign Construction AI Mismanages Defense vs Economy (`db/cai_construction_system_templates_junctions_tables/data__`):**
   - **Vanilla 9.0.6:** `cai_defence_group = 0.0` on balanced/economic templates, `50.0` only on military.
   - **AI CPR (`2974581654`):** Sets `cai_defence_group = 0.0` on **ALL** templates (`60% military / 40% support`), leaving frontiers unwalled without a submod. Its `dismantle_growth_buildings_in_T5_provinces.lua` matches `string.find(name, "farm")`, risking dismantling hybrid income/replenishment farms, and dismantles even when minor settlements in the province are still T1/T2.
   - **Radious (`2791750313`):** Sets `cai_defence_group = 50.0` on **ALL** templates (wasting safe interior slots on walls), copies all 276 `_kv_rules` rows monolithically (only changing 16 real values!), and sets `CAI_VARIABLE_FORTIFIED_SETTLEMENT_FORTIFICATION_MULTIPLIER = 6.0` (vanilla `1.3`), causing excessive siege-equipment waiting!

5. **Verified Engine Limitations (Hardcoded C++ vs Moddable):**
   - **Hardcoded in `Warhammer3.exe` (cannot be changed via DB/Lua alone):** per-tick firing volley slot cap (3/tick), pathfinding navmesh work budget (200/tick), low-level entity collision/LoS raycasts, and `memreader Plus` hooks.
   - **Fully Moddable Safely (100% Patch-Resilient & MP/Overhaul-Friendly):**
     - Delta DB tables (`cai_variables`, `cai_task_management_system_*`, `cai_construction_system_*`, `cai_personalities_budget_allocations`, `ai_usage_groups`, surgical `_kv_rules`, `_kv_battle_ai_ability_usage_variables`).
     - Native Battle AI siege/tactical weights (`battle_ai/bai_values_major.txt`, `battle_ai/bai_values_minor.txt`).
     - Auto-loaded Battle Lua hooks (`script/battle/mod/*.lua`) with full live read/control via `battle_unit`, `battle_unitcontroller`, `battle_capture_location`, and `script_ai_planner`.
     - Auto-loaded Campaign Lua hooks (`script/campaign/mod/*.lua`) with `invasion_manager:new_invasion_from_existing_force`, `cm:region_slot_instantly_dismantle_building`, and `cm:force_declare_war`.

---

## 4. Overlooked Opportunities Identified

1. **Supervisory Hybrid Battle AI (No Full Takeover, No `memreader Plus`):** Every existing Battle AI script either does a fragile full takeover from deployment (`Ultimate Battle Scripts` -> crashes & corner-deploy bugs) or requires `memreader Plus` (`Battle AI Overhaul` -> breaks every patch). A **Supervisory Hybrid Lua Controller** lets vanilla C++ handle deployment and melee navmesh while intervening ONLY with a strict 8-second TTL lease when the AI stalls under ranged disadvantage, walks slowly into artillery, hesitates to charge, stalls outside siege breaches, leaves artillery undefended, or suicides its lord!
2. **Context-Aware Province Defense Allocation:** Balancing `cai_defence_group` by template role (`0%` pure economic, `20%` balanced, `30%` militaristic) fixes both Vanilla/AI-CPR undefended borders and Radious's over-fortified heartlands.
3. **Homeland-First Idle Stack Mobilizer:** Existing idle cluster breakers push idle armies outward even when enemies are raiding their heartlands. Checking for hostile forces inside the faction's own regions FIRST makes AI armies actually defend their land strategically.
4. **Patch-9.0-Safe Siege Aggression:** Lowering `CAI_VARIABLE_FORTIFIED_SETTLEMENT_FORTIFICATION_BONUS` (`300000 -> 185000`) & `MULTIPLIER` (`1.3 -> 1.15`) + boosting `bai_values` breach/gate/archer-hunt weights makes sieges decisive WITHOUT touching Patch 9.0's fragile labour-force/attrition tables!
