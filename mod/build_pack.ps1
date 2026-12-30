<#
.SYNOPSIS
    Builds and validates !aegis_ai_rework.pack for Total War: WARHAMMER III (Patch 9.0.6+)
    using RPFM v5.3.4's official MCP backend so every DB table uses the exact vanilla
    Patch 9.0.6 table version and passes RPFM diagnostics cleanly.
#>
$ErrorActionPreference = "Stop"

$rpfmDir   = "C:\Users\retar\.gemini\antigravity\brain\e782d88f-c203-4b5c-87fd-b7f0093f15a4\scratch\tools\rpfm"
$vanDbDir  = "C:\Users\retar\.gemini\antigravity\brain\e782d88f-c203-4b5c-87fd-b7f0093f15a4\scratch\vanilla_db"
$wh3DbPack = "E:\SteamLibrary\steamapps\common\Total War WARHAMMER III\data\db.pack"
$srcDir    = "c:\Users\retar\OneDrive\Desktop\AIMod\mod\src"
$outPack   = "c:\Users\retar\OneDrive\Desktop\AIMod\mod\!aegis_ai_rework.pack"
$url       = "http://127.0.0.1:45127/mcp"

$proc = Start-Process -FilePath "$rpfmDir\rpfm_server.exe" -NoNewWindow -PassThru -RedirectStandardOutput "$rpfmDir\build_out.log" -RedirectStandardError "$rpfmDir\build_err.log"

try {
    for ($i = 0; $i -lt 50; $i++) {
        Start-Sleep -Milliseconds 150
        try { Invoke-WebRequest -Uri $url -Method GET -TimeoutSec 1 -UseBasicParsing -ErrorAction Stop | Out-Null; break } catch { if ($_.Exception.Response) { break } }
    }

    $headers = @{ "Accept" = "application/json, text/event-stream" }
    $resp = Invoke-WebRequest -Uri $url -Method POST -Body '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"aegis-builder","version":"1.0"}}}' -ContentType "application/json" -Headers $headers -UseBasicParsing
    $sid = $resp.Headers["mcp-session-id"]
    if ($sid) { $headers["mcp-session-id"] = $sid }
    Invoke-WebRequest -Uri $url -Method POST -Body '{"jsonrpc":"2.0","method":"notifications/initialized"}' -ContentType "application/json" -Headers $headers -UseBasicParsing | Out-Null

    $script:rpcId = 10
    function Call-Mcp([string]$tool, [hashtable]$arguments) {
        $script:rpcId++
        $body = @{ jsonrpc="2.0"; id=$script:rpcId; method="tools/call"; params=@{ name=$tool; arguments=$arguments } } | ConvertTo-Json -Depth 25 -Compress
        $r = Invoke-WebRequest -Uri $url -Method POST -Body ([System.Text.Encoding]::UTF8.GetBytes($body)) -ContentType "application/json; charset=utf-8" -Headers $headers -UseBasicParsing -TimeoutSec 120
        $line = ($r.Content -split "`n" | Where-Object { $_ -like "data:*" -and $_.Length -gt 10 } | Select-Object -Last 1) -replace "^data:\s*", ""
        $parsed = $line | ConvertFrom-Json
        if ($parsed.result.isError) {
            throw "MCP tool '$tool' failed: $($parsed.result.content[0].text)"
        }
        return $parsed.result
    }

    Write-Host "[1/6] Initializing RPFM warhammer_3 session..." -ForegroundColor Cyan
    Call-Mcp "set_game" @{ game = "warhammer_3" } | Out-Null

    $dbPack = Call-Mcp "open_pack" @{ paths = @($wh3DbPack) }
    $dbKey = $dbPack.structuredContent.key
    Write-Host "  Opened vanilla db.pack ($dbKey)"

    $newPack = Call-Mcp "new_pack" @{ name = "!aegis_ai_rework.pack" }
    $modKey = $newPack.structuredContent.key
    Write-Host "  Created new mod pack ($modKey)"

    # Helper to load cached vanilla dump and find row indexes matching a predicate
    function Load-VanTable([string]$tableName) {
        return (Get-Content "$vanDbDir\$tableName.json" -Raw | ConvertFrom-Json)
    }

    function Get-ColMap($tblJson) {
        $map = @{}
        for ($i = 0; $i -lt $tblJson.columns.Count; $i++) {
            $map[$tblJson.columns[$i].name] = $i
        }
        return $map
    }

    function Add-DeltaTable([string]$tableName, [string]$fileSuffix, [array]$rowSpecs) {
        $vanPath = "db/$tableName/data__"
        $modPath = "db/$tableName/$fileSuffix"
        # Detect exact table version from vanilla db.pack
        $info = Call-Mcp "table_info" @{ file = @{ source = @{ pack = $dbKey }; path = $vanPath } }
        $ver = $info.structuredContent.version

        Call-Mcp "create_file" @{
            pack = $modKey
            path = $modPath
            kind = @{ type = "db"; table_name = $tableName; version = $ver }
        } | Out-Null

        $vanJson = Load-VanTable $tableName
        $cols = Get-ColMap $vanJson

        $edits = @()
        foreach ($spec in $rowSpecs) {
            # Find matching row in vanilla JSON
            $matchRow = $null
            foreach ($r in $vanJson.rows) {
                $ok = $true
                foreach ($mk in $spec.match.Keys) {
                    $ci = $cols[$mk]
                    if ("$($r.values[$ci])" -ne "$($spec.match[$mk])") {
                        $ok = $false; break
                    }
                }
                if ($ok) { $matchRow = $r; break }
            }
            if ($null -eq $matchRow) {
                throw "Could not find vanilla row in $tableName matching $($spec.match | ConvertTo-Json -Compress)"
            }
            $edits += @{
                op = "insert"
                copy_from = @{
                    file = @{ source = @{ pack = $dbKey }; path = $vanPath }
                    index = [int]$matchRow.index
                }
                values = $spec.values
            }
        }

        Call-Mcp "edit_table" @{ pack = $modKey; path = $modPath; edits = $edits } | Out-Null
        Write-Host "  Built $modPath ($($edits.Count) delta rows, schema v$ver)" -ForegroundColor Green
    }

    Write-Host "[2/6] Building Campaign Strategy & Army Movement DB deltas..." -ForegroundColor Cyan

    # 1. cai_variables_tables (15 surgical keys — incl. landmark & high-tier construction value target)
    Add-DeltaTable "cai_variables_tables" "!aegis_cai_vars" @(
        @{ match=@{ key="CAI_VARIABLE_ATTACK_ALL_ENEMY_SETTLEMENTS_IF_FACTION_HASNT_EXPANDED_FOR_ROUNDS" }; values=@{ value=3.0 } },
        @{ match=@{ key="CAI_VARIABLE_ATTACK_ALL_ENEMY_SETTLEMENTS_IF_FACTION_HASNT_EXPANDED_MAX_PRIORITY_IN_ROUNDS" }; values=@{ value=7.0 } },
        @{ match=@{ key="CAI_VARIABLE_FAILED_TMS_TASK_MEMORY_HORIZON" }; values=@{ value=3.0 } },
        @{ match=@{ key="CAI_VARIABLE_FORTIFIED_SETTLEMENT_FORTIFICATION_BONUS" }; values=@{ value=185000.0 } },
        @{ match=@{ key="CAI_VARIABLE_FORTIFIED_SETTLEMENT_FORTIFICATION_MULTIPLIER" }; values=@{ value=1.15 } },
        @{ match=@{ key="CAI_VARIABLE_FORTIFIED_SETTLEMENT_FORTIFICATION_MULTIPLIER_PRE_ASSAULT" }; values=@{ value=1.08 } },
        @{ match=@{ key="CAI_VARIABLE_UNFORTIFIED_SETTLEMENT_FORTIFICATION_BONUS" }; values=@{ value=65000.0 } },
        @{ match=@{ key="CAI_VARIABLE_SETTLEMENT_LOST_STRENGTH_PENALTY_COORDINATOR" }; values=@{ value=160000.0 } },
        @{ match=@{ key="CAI_VARIABLE_TURNS_TO_IGNORE_SETTLEMENT_AFTER_RAZING" }; values=@{ value=2.0 } },
        @{ match=@{ key="CAI_VARIABLE_TURNS_TO_IGNORE_SETTLEMENT_AFTER_SACKING" }; values=@{ value=1.0 } },
        @{ match=@{ key="CAI_VARIABLE_TURNS_TO_IGNORE_SETTLEMENT_AFTER_SACKING_CRD" }; values=@{ value=1.0 } },
        @{ match=@{ key="CAI_VARIABLE_CNSTR_PRIORITY_OVER_COST_MODIFICATION" }; values=@{ value=0.25 } },
        @{ match=@{ key="CAI_VARIABLE_CONSTRUCTION_SYSTEM_VALUE_FOR_MONEY_CONSIDERATION_TARGET" }; values=@{ value=2600.0 } },
        @{ match=@{ key="CAI_VARIABLE_STRATEGIC_STANCE_CONTROL_WEIGHT_FOR_TASKS" }; values=@{ value=0.25 } },
        @{ match=@{ key="CAI_VARIABLE_MAX_GOAL_EVALUATIONS_PER_ROUND" }; values=@{ value=4500.0 } }
    )

    # 2. cai_task_management_system_variables_tables
    Add-DeltaTable "cai_task_management_system_variables_tables" "!aegis_tms_vars" @(
        @{ match=@{ key="ALLOCATOR_RELEASE_FORCES_TO_AGGRESSIVE_ACTION_UNITS_THRESHOLD" }; values=@{ default_value=13.0 } },
        @{ match=@{ key="ALLOCATOR_REQUIRE_FORCES_TO_RETURN_ON_POST_RELEASE_UNITS_THRESHOLD" }; values=@{ default_value=9.0 } },
        @{ match=@{ key="ALLOCATOR_SCORING_DISTANCE_SCALING_TIME_TO_TARGET_IN_ROUNDS_UPPER_BOUND_NONRECRUITING" }; values=@{ default_value=7.0 } },
        @{ match=@{ key="ALLOCATOR_SCORING_DISTANCE_SCALING_RETAINED_MINIMUM_SCORE_PROPORTION_NONRECRUITING" }; values=@{ default_value=0.3 } }
    )

    # 3. cai_task_management_system_task_generator_variables_tables
    Add-DeltaTable "cai_task_management_system_task_generator_variables_tables" "!aegis_tms_gen_vars" @(
        @{ match=@{ key="ACT_IF_NO_ACTVITY_WITHIN_ROUNDS" }; values=@{ default_value="2" } },
        @{ match=@{ key="PRIORITY_SCALING_MAX_PRIORITY_AFTER_ROUNDS_ACTIVATION" }; values=@{ default_value="5" } }
    )

    # 4. cai_task_management_system_task_generator_variable_group_junctions_tables
    Add-DeltaTable "cai_task_management_system_task_generator_variable_group_junctions_tables" "!aegis_tms_gen_vgrp" @(
        @{ match=@{ variable_key="ACT_IF_NO_ACTVITY_WITHIN_ROUNDS"; variable_group_key="timed_priority_boost_quick" }; values=@{ value="2" } },
        @{ match=@{ variable_key="PRIORITY_SCALING_MAX_PRIORITY_AFTER_ROUNDS_ACTIVATION"; variable_group_key="timed_priority_boost_quick" }; values=@{ value="5" } }
    )

    # 5. cai_task_management_system_task_generator_groups_generators_junctions_tables
    Add-DeltaTable "cai_task_management_system_task_generator_groups_generators_junctions_tables" "!aegis_tms_priorities" @(
        @{ match=@{ task_generator_group_key="wh3_combi_tms_generator_group_default"; task_generator_key="CAI_GDS_TMS_TASK_GENERATOR_DEFEND_ALL_SETTLEMENTS_WHEN_ENEMY_FORCES_IN_OUR_TERRTORY" }; values=@{ priority=7.0 } },
        @{ match=@{ task_generator_group_key="wh3_combi_tms_generator_group_default"; task_generator_key="CAI_TMS_TASK_GENERATOR_ACTIVELY_DEFEND_CAPITAL" }; values=@{ priority=6.5 } },
        @{ match=@{ task_generator_group_key="wh3_combi_tms_generator_group_default"; task_generator_key="CAI_TMS_TASK_GENERATOR_DEFEND_BESIEGED_SETTLEMENT" }; values=@{ priority=8.5 } },
        @{ match=@{ task_generator_group_key="wh3_combi_tms_generator_group_default"; task_generator_key="CAI_TMS_TASK_GENERATOR_RECAPTURE_RECENTLY_LOST_TERRITORY" }; values=@{ priority=7.5 } },
        @{ match=@{ task_generator_group_key="wh3_combi_tms_generator_group_default"; task_generator_key="CAI_TMS_GDS_TASK_GENERATOR_DEFEND_REGIONS_NEIGHBOURING_ENEMY" }; values=@{ priority=5.0 } },
        @{ match=@{ task_generator_group_key="wh3_combi_tms_generator_group_default"; task_generator_key="CAI_TMS_TASK_GENERATOR_ATTACK_PROVINCES_NEIGHBOURNIG_OWN_PROVINCES_ENEMY" }; values=@{ priority=5.0 } },
        @{ match=@{ task_generator_group_key="wh3_combi_tms_generator_group_default"; task_generator_key="CAI_TMS_TASK_GENERATOR_ATTACK_NEIGHBOURING_WAR_REGIONS" }; values=@{ priority=4.5 } },
        @{ match=@{ task_generator_group_key="wh3_combi_tms_generator_group_default"; task_generator_key="CAI_TMS_TASK_GENERATOR_ATTACK_REGIONS_NEIGHBOURNIG_OWN_REGIONS_ENEMY" }; values=@{ priority=5.5 } },
        @{ match=@{ task_generator_group_key="wh3_combi_tms_generator_group_default"; task_generator_key="CAI_TMS_TASK_GENERATOR_ATTACK_ALL_ENEMY_MAIN_THREAT_FORCES" }; values=@{ priority=8.5 } },
        @{ match=@{ task_generator_group_key="wh3_combi_tms_generator_group_default"; task_generator_key="CAI_TMS_TASK_GENERATOR_ATTACK_ALL_ENEMY_MAIN_THREAT_SETTLEMENTS" }; values=@{ priority=6.5 } },
        @{ match=@{ task_generator_group_key="wh3_combi_tms_generator_group_default"; task_generator_key="CAI_TMS_GDS_TASK_GENERATOR_ATTACK_ENEMY_LAST_SETTLEMENT" }; values=@{ priority=8.5 } },
        @{ match=@{ task_generator_group_key="wh3_combi_tms_generator_group_default"; task_generator_key="CAI_TMS_TASK_GENERATOR_ATTACK_ALL_ENEMY_SETTLEMENTS_IF_HAVENT_EXPANDED_RECENTLY" }; values=@{ priority=9.0 } },
        @{ match=@{ task_generator_group_key="wh3_combi_tms_generator_group_default"; task_generator_key="CAI_TMS_TASK_GENERATOR_FOLLOW_ARMY" }; values=@{ priority=7.5 } },
        @{ match=@{ task_generator_group_key="wh3_combi_tms_generator_group_default"; task_generator_key="CAI_TMS_GDS_TASK_GENERATOR_RECRUIT_WITH_MAIN_ARMY_IN_HIGH_QUALITY_REGION" }; values=@{ priority=28.0 } },
        @{ match=@{ task_generator_group_key="wh3_combi_tms_generator_group_default"; task_generator_key="CAI_TMS_GDS_TASK_GENERATOR_RECRUIT_WITH_MAIN_ARMY_IN_LOCAL_REGION" }; values=@{ priority=14.0 } },
        @{ match=@{ task_generator_group_key="wh3_combi_tms_generator_group_default"; task_generator_key="CAI_TMS_GDS_TASK_GENERATOR_WITHDRAW_DAMAGED_ARMIES" }; values=@{ priority=13.0 } }
    )

    Write-Host "[3/6] Building Construction & Budget AI DB deltas..." -ForegroundColor Cyan

    # 6. cai_construction_system_templates_junctions_tables (context-aware 3-tier split; coc_balanced untouched!)
    Add-DeltaTable "cai_construction_system_templates_junctions_tables" "!aegis_cs_templates" @(
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_basic_balanced"; cai_construction_system_category_group="cai_defence_group" }; values=@{ value=20.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_basic_balanced"; cai_construction_system_category_group="cai_military_group" }; values=@{ value=45.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_basic_balanced"; cai_construction_system_category_group="cai_support_group" }; values=@{ value=35.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_basic_economic"; cai_construction_system_category_group="cai_defence_group" }; values=@{ value=0.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_basic_economic"; cai_construction_system_category_group="cai_military_group" }; values=@{ value=35.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_basic_economic"; cai_construction_system_category_group="cai_support_group" }; values=@{ value=65.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_basic_military"; cai_construction_system_category_group="cai_defence_group" }; values=@{ value=30.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_basic_military"; cai_construction_system_category_group="cai_military_group" }; values=@{ value=50.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_basic_military"; cai_construction_system_category_group="cai_support_group" }; values=@{ value=20.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_economist_balanced"; cai_construction_system_category_group="cai_defence_group" }; values=@{ value=15.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_economist_balanced"; cai_construction_system_category_group="cai_military_group" }; values=@{ value=40.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_economist_balanced"; cai_construction_system_category_group="cai_support_group" }; values=@{ value=45.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_economist_economic"; cai_construction_system_category_group="cai_defence_group" }; values=@{ value=0.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_economist_economic"; cai_construction_system_category_group="cai_military_group" }; values=@{ value=30.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_economist_economic"; cai_construction_system_category_group="cai_support_group" }; values=@{ value=70.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_economist_military"; cai_construction_system_category_group="cai_defence_group" }; values=@{ value=25.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_economist_military"; cai_construction_system_category_group="cai_military_group" }; values=@{ value=45.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_economist_military"; cai_construction_system_category_group="cai_support_group" }; values=@{ value=30.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_militaristic_balanced"; cai_construction_system_category_group="cai_defence_group" }; values=@{ value=25.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_militaristic_balanced"; cai_construction_system_category_group="cai_military_group" }; values=@{ value=50.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_militaristic_balanced"; cai_construction_system_category_group="cai_support_group" }; values=@{ value=25.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_militaristic_economic"; cai_construction_system_category_group="cai_defence_group" }; values=@{ value=15.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_militaristic_economic"; cai_construction_system_category_group="cai_military_group" }; values=@{ value=40.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_militaristic_economic"; cai_construction_system_category_group="cai_support_group" }; values=@{ value=45.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_militaristic_military"; cai_construction_system_category_group="cai_defence_group" }; values=@{ value=30.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_militaristic_military"; cai_construction_system_category_group="cai_military_group" }; values=@{ value=55.0 } },
        @{ match=@{ cai_construction_system_template="cai_construction_system_template_militaristic_military"; cai_construction_system_category_group="cai_support_group" }; values=@{ value=15.0 } }
    )

    # 7. cai_construction_system_synergy_levels_tables
    Add-DeltaTable "cai_construction_system_synergy_levels_tables" "!aegis_cs_synergies" @(
        @{ match=@{ key="cai_cs_synergy_level_high" }; values=@{ relative_effect=3.25 } },
        @{ match=@{ key="cai_cs_negative_level_high" }; values=@{ relative_effect=-3.25 } },
        @{ match=@{ key="cai_cs_synergy_level_medium" }; values=@{ relative_effect=1.0 } },
        @{ match=@{ key="cai_cs_negative_level_medium" }; values=@{ relative_effect=-1.0 } }
    )

    # 8. cai_personalities_budget_allocations_tables (enable saving for T4/T5 upgrades & elite armies without free gold)
    Add-DeltaTable "cai_personalities_budget_allocations_tables" "!aegis_budgets" @(
        @{ match=@{ key="wh3_budget_allocation_default" }; values=@{ army_funding_cap=10000; army_funds_allocation_percentage=54; army_turns_of_inactivity_until_cap=5; construction_funding_cap=9000; construction_funds_allocation_percentage=41; construction_turns_of_inactivity_until_cap=6 } },
        @{ match=@{ key="wh3_budget_allocation_militaristic" }; values=@{ army_funding_cap=10500; army_funds_allocation_percentage=59; army_turns_of_inactivity_until_cap=5; construction_funding_cap=8500; construction_funds_allocation_percentage=36; construction_turns_of_inactivity_until_cap=6 } }
    )

    Write-Host "[4/6] Building Native Battle AI DB deltas..." -ForegroundColor Cyan

    # 9. ai_usage_groups_tables (fix all 22 fast non-flanker groups so fast cavalry/flyers/lords stop solo suiciding!)
    $fastGroups = @(
        "flying_hybrid_highvalue", "flying_hybrid_highvalue_undead",
        "flying_mage_highvalue", "flying_mage_highvalue_undead",
        "flying_melee", "flying_melee_highvalue", "flying_melee_highvalue_undead",
        "flying_melee_mage_highvalue", "flying_melee_mage_highvalue_undead", "flying_melee_mage_hybrid_highvalue",
        "flying_melee_shock_highvalue", "flying_melee_shock_mage_highvalue", "flying_melee_shock_mage_hybrid_highvalue",
        "hybrid_cav_highvalue", "hybrid_mage_highvalue",
        "melee_cav", "melee_cav_shock", "melee_cav_shock_highvalue",
        "ranged_cav", "ranged_cav_harasser", "ranged_cav_highvalue", "ranged_direct_cav"
    )
    $augSpecs = @()
    foreach ($g in $fastGroups) {
        $augSpecs += @{ match=@{ key=$g }; values=@{ flanker=$true } }
    }
    Add-DeltaTable "ai_usage_groups_tables" "!aegis_usage_groups" $augSpecs

    # 10. _kv_rules_tables (8 surgical verified keys; zero monster-freeze or ranged-walk-in bugs)
    Add-DeltaTable "_kv_rules_tables" "!aegis_battle_rules" @(
        @{ match=@{ key="break_off_ignore_collision_time" }; values=@{ value=1.0 } },
        @{ match=@{ key="entity_action_attack_formed_combat_distance" }; values=@{ value=5.5 } },
        @{ match=@{ key="melee_seconds_in_close_proximity_to_stop_pursue" }; values=@{ value=0.5 } },
        @{ match=@{ key="melee_attack_threshold_modifier_idle_default" }; values=@{ value=0.22 } },
        @{ match=@{ key="melee_attack_threshold_modifier_ordered" }; values=@{ value=0.16 } },
        @{ match=@{ key="melee_mage_switch_to_melee_time" }; values=@{ value=90.0 } },
        @{ match=@{ key="battleai_sallyout_defend_settlement_preference" }; values=@{ value=0.14 } },
        @{ match=@{ key="battleai_ammo_threshold" }; values=@{ value=0.65 } }
    )

    # 11. _kv_battle_ai_ability_usage_variables_tables
    Add-DeltaTable "_kv_battle_ai_ability_usage_variables_tables" "!aegis_ability_vars" @(
        @{ match=@{ key="mana_saving_threshold" }; values=@{ value=0.18 } },
        @{ match=@{ key="mana_saving_max_added_amount" }; values=@{ value=0.22 } },
        @{ match=@{ key="min_score_for_activation" }; values=@{ value=0.58 } }
    )

    # 12. Localization table for optional MCT menu (text/db/aegis_ai_mct.loc)
    $locPath = "text/db/aegis_ai_mct.loc"
    Call-Mcp "create_file" @{ pack = $modKey; path = $locPath; kind = @{ type = "loc" } } | Out-Null
    $locRows = @(
        @{ key="aegis_mct_title"; text="Aegis AI: Tactical & Strategic Rework" },
        @{ key="aegis_mct_description"; text="Unified Campaign, Construction, Siege, and Tactical Battle AI Rework for Warhammer III (Patch 9.0.6+)." },
        @{ key="aegis_sec_battle_title"; text="Tactical Battle & Siege AI" },
        @{ key="aegis_enable_battle_ai_text"; text="Enable Supervisory Battle AI" },
        @{ key="aegis_enable_battle_ai_tooltip"; text="Master toggle for real-time Lua tactical battle interventions." },
        @{ key="aegis_enable_ranged_disadvantage_text"; text="Ranged-Disadvantage Fast Advance" },
        @{ key="aegis_enable_ranged_disadvantage_tooltip"; text="Forces outranged or bombarded AI melee forces to advance at running speed instead of crawling under fire." },
        @{ key="aegis_enable_decisive_charges_text"; text="Decisive Charges & Coordinated Flanking" },
        @{ key="aegis_enable_decisive_charges_tooltip"; text="Unleashes fast flankers against enemy artillery/ranged once main lines close, and forces close melee units to charge." },
        @{ key="aegis_enable_siege_momentum_text"; text="Siege Assault Momentum" },
        @{ key="aegis_enable_siege_momentum_tooltip"; text="Pushes stalled attacking AI units toward enemy capture points instead of idling under tower fire." },
        @{ key="aegis_enable_backline_defense_text"; text="Backline Ranged & Artillery Protection" },
        @{ key="aegis_enable_backline_defense_tooltip"; text="Redirects nearby idle AI melee/anti-large defenders to intercept flankers attacking AI ranged/artillery." },
        @{ key="aegis_enable_spellcaster_ai_text"; text="Tactical Spellcaster AI (365 Vanilla Spells)" },
        @{ key="aegis_enable_spellcaster_ai_tooltip"; text="Aims directional Wind/Breath spells down enemy lines, drops Bombardments/Vortexes on pinned blobs without friendly fire, snipes Lords/Monsters, and heals wounded blobs." },
        @{ key="aegis_enable_lord_safety_text"; text="Fragile Lord / Caster Anti-Suicide Guard" },
        @{ key="aegis_enable_lord_safety_tooltip"; text="Pulls overextended solo AI spellcaster/low-HP lords back toward their main line." },
        @{ key="aegis_sec_campaign_title"; text="Strategic Campaign AI" },
        @{ key="aegis_enable_idle_mobilizer_text"; text="Homeland-First Idle Stack Mobilizer" },
        @{ key="aegis_enable_idle_mobilizer_tooltip"; text="Mobilizes healthy full AI armies stuck idle for 2+ turns to intercept homeland intruders or attack nearby enemies." },
        @{ key="aegis_enable_growth_dismantle_text"; text="Safe Maxed-Province Growth Dismantler" },
        @{ key="aegis_enable_growth_dismantle_tooltip"; text="Dismantles obsolete pure-growth buildings once an AI province reaches T5 capital and T3 minor settlements." },
        @{ key="aegis_enable_stagnation_wars_text"; text="Conservative Stagnation-Breaker Diplomacy" },
        @{ key="aegis_enable_stagnation_wars_tooltip"; text="Prompts peaceful idle major factions (Turn 25+) to declare war on bordering hated enemies (attitude <= -80)." },
        @{ key="aegis_sec_diag_title"; text="Diagnostics" },
        @{ key="aegis_debug_logging_text"; text="Enable ModLog Debug Output" },
        @{ key="aegis_debug_logging_tooltip"; text="Writes detailed Aegis AI decisions to lua_mod_log.txt." }
    )
    $locEdits = @()
    foreach ($lr in $locRows) {
        $locEdits += @{ op = "insert"; values = @{ key = $lr.key; text = $lr.text; tooltip = $false } }
    }
    Call-Mcp "edit_table" @{ pack = $modKey; path = $locPath; edits = $locEdits } | Out-Null
    Write-Host "  Built $locPath ($($locEdits.Count) loc entries)" -ForegroundColor Green

    Write-Host "[5/6] Adding Battle AI TXT weights and Lua scripts..." -ForegroundColor Cyan
    $textFiles = @(
        @{ disk="$srcDir\battle_ai\bai_values_major.txt"; pack="battle_ai/bai_values_major.txt"; fmt="Plain" },
        @{ disk="$srcDir\battle_ai\bai_values_minor.txt"; pack="battle_ai/bai_values_minor.txt"; fmt="Plain" },
        @{ disk="$srcDir\script\battle\mod\aegis_spell_catalog.lua"; pack="script/battle/mod/aegis_spell_catalog.lua"; fmt="Lua" },
        @{ disk="$srcDir\script\battle\mod\aegis_tactical_battle_ai.lua"; pack="script/battle/mod/aegis_tactical_battle_ai.lua"; fmt="Lua" },
        @{ disk="$srcDir\script\campaign\mod\aegis_strategic_campaign_ai.lua"; pack="script/campaign/mod/aegis_strategic_campaign_ai.lua"; fmt="Lua" },
        @{ disk="$srcDir\script\mct\settings\aegis_ai_mct.lua"; pack="script/mct/settings/aegis_ai_mct.lua"; fmt="Lua" }
    )
    foreach ($tf in $textFiles) {
        Call-Mcp "create_file" @{ pack = $modKey; path = $tf.pack; kind = @{ type = "text"; format = $tf.fmt } } | Out-Null
        $rawText = [System.IO.File]::ReadAllText($tf.disk, [System.Text.Encoding]::UTF8)
        Call-Mcp "write_file" @{ pack = $modKey; path = $tf.pack; contents = @{ kind = "text"; text = $rawText } } | Out-Null
        Write-Host "  Added $($tf.pack) ($($rawText.Length) chars)" -ForegroundColor Green
    }

    # Ensure pack type is Mod and save
    Call-Mcp "update_pack" @{ pack = $modKey; pack_type = "Mod" } | Out-Null
    Call-Mcp "save_pack" @{ pack = $modKey; path = $outPack } | Out-Null
    Write-Host "  Saved pack: $outPack ($((Get-Item $outPack).Length) bytes)" -ForegroundColor Yellow

    # Close vanilla db.pack so diagnostics evaluate ONLY our mod pack cleanly!
    Call-Mcp "close_pack" @{ pack = $dbKey } | Out-Null

    Write-Host "[6/6] Running official RPFM v5.3.4 diagnostics..." -ForegroundColor Cyan
    $diag = Call-Mcp "run_diagnostics" @{ ignored_types = @() }
    Write-Host "  run_diagnostics: $($diag.content[0].text)"
    $dList = Call-Mcp "list_diagnostics" @{ pack = $modKey; limit = 100 }
    Write-Host "  list_diagnostics: $($dList.content[0].text)"

    # Also verify full file listing inside the saved pack
    $fList = Call-Mcp "list_files" @{ source = @{ pack = $modKey }; limit = 100 }
    Write-Host "=== Final Pack Contents ($($fList.structuredContent.total) files) ===" -ForegroundColor Cyan
    $fList.structuredContent.files | ForEach-Object { Write-Host "  $_" }
} finally {
    if ($proc -and -not $proc.HasExited) { Stop-Process -Id $proc.Id -Force }
}
