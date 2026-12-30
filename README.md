# Aegis AI: Unified Tactical & Strategic Rework for Total War: WARHAMMER III (Patch 9.0.6+)

A research-backed, zero-cheat, compatibility-first AI overhaul for **Total War: WARHAMMER III (`App ID 1142710`, Patch `9.0.6.0`)**, combining surgical database deltas, native `bai_values` siege/tactical re-weighting, and fault-isolated supervisory Lua controllers for both **Campaign** and **Real-Time Battle / Siege AI**.

---

## Project Structure

- **[mod/!aegis_ai_rework.pack](file:///c:/Users/retar/OneDrive/Desktop/AIMod/mod/!aegis_ai_rework.pack)** — Ready-to-play compiled WH3 Mod Pack (`84.8 KB`, 17 files, RPFM v5.3.4 verified, Lua 5.1 bytecode verified).
- **[mod/build_pack.ps1](file:///c:/Users/retar/OneDrive/Desktop/AIMod/mod/build_pack.ps1)** — Reproducible RPFM v5.3.4 build script compiling all DB deltas, Loc, TXT weights, and Lua scripts straight from vanilla Patch 9.0.6 table definitions.
- **[mod/src/](file:///c:/Users/retar/OneDrive/Desktop/AIMod/mod/src/)** — Full editable source files:
  - `battle_ai/bai_values_major.txt` & `bai_values_minor.txt`
  - `script/battle/mod/aegis_tactical_battle_ai.lua`
  - `script/campaign/mod/aegis_strategic_campaign_ai.lua`
  - `script/mct/settings/aegis_ai_mct.lua`
- **[research/WORKSHOP_AI_MOD_ANALYSIS.md](file:///c:/Users/retar/OneDrive/Desktop/AIMod/research/WORKSHOP_AI_MOD_ANALYSIS.md)** — Full comparative research dossier of 20 Steam Workshop AI mods, late-2026 player feedback, binary diffs against vanilla 9.0.6 / SFO / Radious / AI CPR, and engine limitations.
- **[research/TECHNICAL_PLAN.md](file:///c:/Users/retar/OneDrive/Desktop/AIMod/research/TECHNICAL_PLAN.md)** — Complete technical specification and architecture blueprint.
- **[research/download_workshop_mods.ps1](file:///c:/Users/retar/OneDrive/Desktop/AIMod/research/download_workshop_mods.ps1)** — Authenticated SteamCMD batch script for pulling all 20 surveyed Workshop packs into per-mod subfolders under `research/mods/` (note: Valve/CA requires an authenticated Steam login owning App `1142710` to decrypt Workshop depot `1142710`).
- **[research/mods/](file:///c:/Users/retar/OneDrive/Desktop/AIMod/research/mods/)** — Per-mod organized research archive with unchanged read-only copies of locally subscribed packs and binary diff summaries.

---

## Installation & Load Order

1. Copy **`mod\!aegis_ai_rework.pack`** into your Total War: WARHAMMER III `data` directory:
   ```powershell
   Copy-Item "c:\Users\retar\OneDrive\Desktop\AIMod\mod\!aegis_ai_rework.pack" "E:\SteamLibrary\steamapps\common\Total War WARHAMMER III\data\"
   ```
2. Open the Total War Launcher (or WH3 Mod Manager), enable **`!aegis_ai_rework.pack`**, and place it **near the top** of your load order (the `!` prefix sorts it early automatically; if running alongside SFO or Radious, place Aegis **below** them only if you want Aegis's CAI/Battle AI values to win).
3. **Multiplayer & Mod Compatibility:**
   - **100% Multiplayer Safe (Co-op & Head-to-Head Campaigns + Battles):** Uses deterministic integer simulation ticks in battle, `table.sort()` before every state mutation, `cm:save_named_value` / `cm:load_named_value` state persistence across save/reloads, locked deterministic MP defaults (preventing unsynced local MCT desyncs), and strict `is_player_controlled()` / `is_script_controlled()` checks (safe for Play-as-AI and gifted units).
   - **Universal Overhaul & Custom Mod Compatibility:** Built strictly with minimal `!aegis_*` delta tables and zero hardcoded unit/region keys. Compatible with **SFO: Grimhammer III**, **Radious**, **Immortal Empires Expanded (IEE)**, **The Old World**, **Mixu's Unlocker**, **OvN**, **Landmarks of Legend**, and custom unit/faction packs. Strictly mobilizes `NORMAL` field armies only (never touches Caravans, Convoys, Black Arks, Ogre Camps, Blood Hosts, Waaagh! attachments, or Rogue Armies).
   - **Optional Companion Mods:** **Mod Configuration Tool (MCT v0.9+)** (`2927955021`) for live SP toggles, **Ranged Units Not Firing Fix** (`3836639771`) for 80+ unit firing queue unlocking, and auto-coexistence with **AI Construction Priorities Reworked** (defers growth dismantling if detected).

---

## What Aegis AI Changes (At a Glance)

### Campaign Map & Construction Strategy
- **Smarter Construction Balance:** Context-aware province templates (`0%` defense in safe economic heartlands, `15%–25%` in balanced provinces, `25%–30%` in military/frontier provinces), stronger province synergy multipliers, raised AI `construction_funding_cap` (`3000 -> 9000`) & `army_funding_cap` (`6000 -> 10000`) so AI saves cleanly for T4/T5 upgrades without free gold, and a **Safe Maxed-Province Pure-Growth Dismantler** that only frees obsolete pure-growth slots once the capital is T5 *and* all owned minor settlements are T3 (never touching WoC, Wood Elves, Tomb Kings, Nurgle, Ogres, or hybrid income/replenishment farms).
- **Strategic Army Movement & Homeland Defense:** Dramatically raises homeland defense (`0.75 -> 7.0`), capital defense (`0.8 -> 6.5`), besieged-city relief (`3.0 -> 8.5`), territory recapture (`4.0 -> 7.5`), contiguous province completion (`0.0 -> 5.0`), high-quality military hub recruitment (`20.0 -> 28.0` vs local `14.0`), and multi-army coordination (`5.0 -> 7.5`).
- **Anti-Stagnation Without Chaos:** Shortens idle thresholds (`5 -> 2` rounds), pairs a **Homeland-First Idle Stack Mobilizer** (via CA's native `invasion_manager` with 6-turn auto-release back to CAI), and adds a conservative Turn-25+ stagnation-breaker diplomacy check (only fires when `0` wars, `2+` idle full armies, and bordering attitude `<= -80`).
- **Patch 9.0.6 Safe Sieges:** Reduces vanilla's inflated fortification strength bonus (`300000 -> 185000`) and multiplier (`1.3 -> 1.15`) so AI assaults instead of starving defenders for 10 turns — while deliberately **not** touching Patch 9.0's fragile siege labour-force / attrition tables.

### Real-Time Battle & Siege AI
- **No More Solo General/Cavalry Suicides:** Fixes all 22 vanilla `ai_usage_groups_tables` entries where fast cavalry, monsters, and flying generals had `flanker = false`.
- **Ranged-Disadvantage Fast Advance:** Supervisory Lua Battle AI detects ranged power disparity, range disadvantage, or `>=2.5%` HP attrition under missile fire and pushes stalled/walking AI melee lines into a **coordinated running advance**, cleanly releasing control on melee contact or 8-second TTL expiration.
- **Decisive Charges & Flank Strikes:** Unleashes fast flankers against exposed enemy artillery and archers once the main infantry line nears (`<=190m`), and orders close-range walking/idle melee units (`<=95m`) into an immediate running charge.
- **Siege Assault Momentum:** Re-weighted `bai_values_major.txt` & `bai_values_minor.txt` (enabling `ATTACK_ENEMY_ARCHERS` for fast/flanker/flying/shock/stalker units and boosting breach/gate pushes over wall-ladder clogs) paired with a live Siege Stall-Breaker that pushes attackers idling under tower fire toward enemy victory/major capture points.
- **Backline Interception & Lord Safety:** Redirects nearby idle melee/anti-cavalry units to defend threatened AI artillery/archers and pulls overextended fragile casters/low-HP commanders back toward their army core.
- **Zero-Regression Combat Rules:** 8 surgical `_kv_rules_tables` responsiveness keys (`break_off_ignore_collision_time = 1.0`, tighter formed combat attack distance, reduced order-dropping, `90s` mage melee fallback) — explicitly excluding `generic_matched_combat_percentage = 100` (monster freeze bug) and `obstructed_ratio = 0.25` (ranged walk-in bug).

---

## In-Game Verification Checklist

1. **Custom Battle — Ranged Disadvantage Test:** Pick an artillery/archer-heavy player army vs a melee-heavy AI army (e.g., Warriors of Chaos or Greenskins) on an open field map. Open fire at long range — confirm the AI stops slow-walking and commits a coordinated running advance while cavalry/hounds flank once the line nears.
2. **Custom Battle — Siege Assault Test:** Defend a major walled city against an AI attacker. Verify gate-crushers and melee push through breaches/gates and do not idle outside under tower fire, while fast units hunt exposed wall/street archers.
3. **Immortal Empires Campaign Test:** Start a campaign (optional: enable `aegis_debug_logging` in MCT and check `lua_mod_log.txt`). Confirm AI builds walls in frontier/military provinces while focusing heartlands on economy, upgrades capitals to T4/T5, relieves besieged cities, and mobilizes idle stacks without Turn-2 lore-breaking war spam.
