--------------------------------------------------------------------------------
-- Aegis AI: Strategic Campaign AI Supervisor
-- Target: Total War: WARHAMMER III (Patch 9.0.6+)
-- Location: script/campaign/mod/aegis_strategic_campaign_ai.lua
--
-- Modules (all optional-MCT configurable, MP/save-safe, zero AI stat cheats):
--   1. Homeland-First Idle Stack Mobilizer:
--        Detects healthy non-human AI field armies (>=14 units) sitting at the
--        same map coordinates for 2+ turns without besieging/recruiting.
--        Priority A: Intercept warring enemies inside the faction's own lands.
--        Priority B: Advance on nearest land-reachable hostile frontier city.
--        Uses CA's native invasion_manager:new_invasion_from_existing_force
--        with abort_on_target_owner_change(true) and a strict 6-turn release
--        back to normal CAI so armies never permanently lock.
--   2. Safe Maxed-Province Pure-Growth Dismantler:
--        When an AI finishes a T5 major settlement AND every AI-owned minor
--        settlement in that province is already T3, dismantles ONLY verified
--        pure-growth buildings (strict safe whitelist excluding hybrid farms,
--        WoC, Wood Elves, Tomb Kings, Nurgle, Ogres, Hordes) so AI replaces
--        obsolete growth slots with high-tier military/economy/defense chains.
--   3. Conservative Stagnation-Breaker Diplomacy:
--        Turn 25+, ONLY if a major AI faction has 0 active wars, 2+ full idle
--        armies, and borders a non-allied/non-NAP faction with attitude <= -80,
--        triggers a realistic war declaration to prevent peaceful late-game
--        stalemates without Hecleas-style Turn 2 lore-breaking chaos.
--------------------------------------------------------------------------------

local AEGIS_CAMP_CFG = {
    enable_idle_mobilizer    = true,
    enable_growth_dismantle  = true,
    enable_stagnation_wars   = true,
    mobilizer_start_turn     = 18,
    idle_turn_threshold      = 2,
    min_army_units           = 14,
    max_target_dist_sq       = 26000, -- ~160 campaign map logical units squared
    max_invasion_turns       = 6,
    stagnation_start_turn    = 25,
    stagnation_attitude_max  = -80,
    debug_log                = false,
}

local function camp_log(msg)
    if AEGIS_CAMP_CFG.debug_log then
        if ModLog then
            ModLog("[AegisCampaignAI] " .. tostring(msg))
        elseif out then
            out("[AegisCampaignAI] " .. tostring(msg))
        end
    end
end

-- Persistent runtime tracking (lightweight in-session; resets cleanly on load)
local force_last_pos = {}     -- [force_cqi] = { x, y, idle_turns }
local active_mobilizations = {} -- [invasion_key] = { faction = key, expires_turn = n }
local faction_peace_idle = {} -- [faction_key] = consecutive idle peaceful turns

-- Cultures excluded from growth dismantling (unique building/horde economies)
local EXCLUDED_GROWTH_SUBCULTURES = {
    wh_dlc03_sc_bst_beastmen          = true,
    wh_main_sc_chs_chaos              = true,
    wh_dlc05_sc_wef_wood_elves        = true,
    wh2_dlc09_sc_tmb_tomb_kings       = true,
    wh2_dlc11_sc_cst_vampire_coast    = true,
    wh3_main_sc_nur_nurgle            = true,
    wh3_main_sc_ogr_ogre_kingdoms     = true,
    wh3_main_sc_kho_khorne            = true,
    wh3_main_sc_sla_slaanesh          = true,
    wh3_main_sc_tze_tzeentch          = true,
    wh3_main_sc_dae_daemons           = true,
    wh3_dlc23_sc_chd_chaos_dwarfs     = true,
}

-- Safe pure-growth building chain prefixes (explicitly EXCLUDES income/replenishment
-- multi-purpose farms such as Bretonnia/Cathay/Kislev/Empire income chains)
local SAFE_PURE_GROWTH_PATTERNS = {
    "^wh_main_dwf_resource_beer",
    "^wh_main_dwf_farm_",
    "^wh_main_grn_farm_",
    "^wh_main_vmp_farm_",
    "^wh2_main_hef_growth_",
    "^wh2_main_def_growth_",
    "^wh2_main_lzd_growth_",
    "^wh2_main_skv_growth_",
    "^wh_dlc08_nor_growth_",
}

local function is_safe_pure_growth_building(building_key)
    if not building_key then return false end
    for i = 1, #SAFE_PURE_GROWTH_PATTERNS do
        if string.find(building_key, SAFE_PURE_GROWTH_PATTERNS[i]) then
            return true
        end
    end
    return false
end

local function load_campaign_mct()
    if not get_mct then return end
    local ok, mct = pcall(get_mct)
    if not ok or not mct then return end
    local mod = mct:get_mod_by_key("aegis_ai_rework")
    if not mod then return end

    local function read_bool(key, def)
        local opt = mod:get_option_by_key(key)
        if opt then
            local val = opt:get_finalized_setting()
            if val ~= nil then return val end
        end
        return def
    end

    AEGIS_CAMP_CFG.enable_idle_mobilizer   = read_bool("aegis_enable_idle_mobilizer", true)
    AEGIS_CAMP_CFG.enable_growth_dismantle = read_bool("aegis_enable_growth_dismantle", true)
    AEGIS_CAMP_CFG.enable_stagnation_wars  = read_bool("aegis_enable_stagnation_wars", true)
    AEGIS_CAMP_CFG.debug_log               = read_bool("aegis_debug_logging", false)
end

local function dist_sq(x1, y1, x2, y2)
    local dx = x1 - x2
    local dy = y1 - y2
    return dx * dx + dy * dy
end

local function release_expired_mobilizations(faction_key, turn)
    if not invasion_manager then return end
    local remove_keys = {}
    for inv_key, info in pairs(active_mobilizations) do
        if info.faction == faction_key and turn >= info.expires_turn then
            local inv = invasion_manager:get_invasion(inv_key)
            if inv then
                pcall(function() inv:release() end)
            end
            remove_keys[#remove_keys + 1] = inv_key
            camp_log("Released mobilization " .. inv_key .. " back to CAI.")
        end
    end
    for i = 1, #remove_keys do
        active_mobilizations[remove_keys[i]] = nil
    end
end

local function find_homeland_intruder(faction, fx, fy)
    local best_char = nil
    local best_d2 = 1e18
    local region_list = faction:region_list()
    local owned_regions = {}
    for i = 0, region_list:num_items() - 1 do
        local r = region_list:item_at(i)
        if r and not r:is_null_interface() then
            owned_regions[r:name()] = true
        end
    end

    local enemies = faction:factions_at_war_with()
    for e = 0, enemies:num_items() - 1 do
        local ef = enemies:item_at(e)
        if ef and not ef:is_null_interface() and not ef:is_dead() then
            local e_forces = ef:military_force_list()
            for j = 0, e_forces:num_items() - 1 do
                local mf = e_forces:item_at(j)
                if mf and not mf:is_null_interface() and not mf:is_armed_citizenry() and mf:has_general() then
                    local gen = mf:general_character()
                    if gen and not gen:is_null_interface() and gen:has_region() then
                        local r_name = gen:region():name()
                        if owned_regions[r_name] then
                            local d2 = dist_sq(fx, fy, gen:logical_position_x(), gen:logical_position_y())
                            if d2 < best_d2 and d2 <= AEGIS_CAMP_CFG.max_target_dist_sq then
                                best_d2 = d2
                                best_char = gen
                            end
                        end
                    end
                end
            end
        end
    end
    return best_char
end

local function find_nearest_enemy_settlement(faction, fx, fy)
    local best_region = nil
    local best_owner = nil
    local best_d2 = AEGIS_CAMP_CFG.max_target_dist_sq
    local enemies = faction:factions_at_war_with()

    for e = 0, enemies:num_items() - 1 do
        local ef = enemies:item_at(e)
        if ef and not ef:is_null_interface() and not ef:is_dead() then
            local regs = ef:region_list()
            for r = 0, regs:num_items() - 1 do
                local reg = regs:item_at(r)
                if reg and not reg:is_null_interface() and not reg:is_abandoned() then
                    local sett = reg:settlement()
                    if sett and not sett:is_null_interface() then
                        local d2 = dist_sq(fx, fy, sett:logical_position_x(), sett:logical_position_y())
                        if d2 < best_d2 then
                            best_d2 = d2
                            best_region = reg:name()
                            best_owner = ef:name()
                        end
                    end
                end
            end
        end
    end
    return best_region, best_owner
end

-- Module 1 & 3: Turn-start strategic check for AI factions
local function on_ai_faction_turn_start(context)
    local ok, err = pcall(function()
        local faction = context:faction()
        if not faction or faction:is_null_interface() then return end
        if faction:is_human() or faction:is_dead() or faction:is_rebel() then return end
        if faction:is_quest_battle_faction() then return end

        local f_key = faction:name()
        local turn = cm:turn_number()
        release_expired_mobilizations(f_key, turn)

        if turn < AEGIS_CAMP_CFG.mobilizer_start_turn then return end

        local enemies = faction:factions_at_war_with()
        local num_wars = enemies:num_items()
        local idle_ready_forces = {}

        local mfl = faction:military_force_list()
        for i = 0, mfl:num_items() - 1 do
            local mf = mfl:item_at(i)
            if mf and not mf:is_null_interface()
                and not mf:is_armed_citizenry()
                and mf:has_general()
                and mf:unit_list():num_items() >= AEGIS_CAMP_CFG.min_army_units
            then
                local gen = mf:general_character()
                if gen and not gen:is_null_interface() and not gen:is_besieging() and not gen:is_at_sea() then
                    local cqi = mf:command_queue_index()
                    local gx = gen:logical_position_x()
                    local gy = gen:logical_position_y()
                    local rec = force_last_pos[cqi]

                    if rec and rec.x == gx and rec.y == gy then
                        rec.idle_turns = rec.idle_turns + 1
                    else
                        rec = { x = gx, y = gy, idle_turns = 0 }
                        force_last_pos[cqi] = rec
                    end

                    -- Do not interrupt recruiting armies or heavily wounded armies
                    local stance = mf:active_stance()
                    local is_recruiting = (stance == "MILITARY_FORCE_ACTIVE_STANCE_TYPE_MUSTER")
                    local avg_hp = cm:military_force_average_strength(mf) or 100

                    if not is_recruiting and avg_hp >= 70 and rec.idle_turns >= AEGIS_CAMP_CFG.idle_turn_threshold then
                        idle_ready_forces[#idle_ready_forces + 1] = { mf = mf, gen = gen, x = gx, y = gy, cqi = cqi }
                    end
                end
            end
        end

        -- Module 1: Mobilize up to 2 idle full stacks per turn (homeland defense first!)
        if AEGIS_CAMP_CFG.enable_idle_mobilizer and num_wars > 0 and #idle_ready_forces > 0 and invasion_manager then
            local dispatched = 0
            for i = 1, #idle_ready_forces do
                if dispatched >= 2 then break end
                local item = idle_ready_forces[i]
                local inv_key = "aegis_mob_" .. tostring(item.cqi)

                if not invasion_manager:get_invasion(inv_key) then
                    local intruder = find_homeland_intruder(faction, item.x, item.y)
                    if intruder then
                        local inv = invasion_manager:new_invasion_from_existing_force(inv_key, item.mf)
                        if inv then
                            inv:set_target("CHARACTER", intruder:command_queue_index(), intruder:faction():name())
                            inv:add_aggro_radius(25, nil, 3)
                            inv:start_invasion(nil, false, false, false)
                            active_mobilizations[inv_key] = { faction = f_key, expires_turn = turn + AEGIS_CAMP_CFG.max_invasion_turns }
                            force_last_pos[item.cqi].idle_turns = 0
                            dispatched = dispatched + 1
                            camp_log(f_key .. " mobilized idle army " .. item.cqi .. " to defend homeland against " .. intruder:faction():name())
                        end
                    else
                        local target_reg, target_owner = find_nearest_enemy_settlement(faction, item.x, item.y)
                        if target_reg and target_owner then
                            local inv = invasion_manager:new_invasion_from_existing_force(inv_key, item.mf)
                            if inv then
                                inv:set_target("REGION", target_reg, target_owner)
                                inv:add_aggro_radius(20, nil, 2)
                                inv:abort_on_target_owner_change(true)
                                inv:start_invasion(nil, false, false, false)
                                active_mobilizations[inv_key] = { faction = f_key, expires_turn = turn + AEGIS_CAMP_CFG.max_invasion_turns }
                                force_last_pos[item.cqi].idle_turns = 0
                                dispatched = dispatched + 1
                                camp_log(f_key .. " mobilized idle army " .. item.cqi .. " to attack " .. target_reg)
                            end
                        end
                    end
                end
            end
        end

        -- Module 3: Conservative Stagnation-Breaker Diplomacy (only Turn 25+, 0 wars, 2+ idle full stacks)
        if AEGIS_CAMP_CFG.enable_stagnation_wars and turn >= AEGIS_CAMP_CFG.stagnation_start_turn then
            if num_wars == 0 and #idle_ready_forces >= 2 then
                faction_peace_idle[f_key] = (faction_peace_idle[f_key] or 0) + 1
                if faction_peace_idle[f_key] >= 3 then
                    -- Pick worst-attitude bordering non-allied/non-NAP faction (attitude <= -80)
                    local worst_neighbor = nil
                    local worst_att = AEGIS_CAMP_CFG.stagnation_attitude_max
                    local met = faction:factions_met()
                    for m = 0, met:num_items() - 1 do
                        local other = met:item_at(m)
                        if other and not other:is_null_interface()
                            and not other:is_dead()
                            and not other:is_rebel()
                            and not other:is_quest_battle_faction()
                            and not faction:allied_with(other)
                            and not faction:is_vassal_of(other)
                            and not other:is_vassal_of(faction)
                            and not faction:at_war_with(other)
                            and not faction:has_non_aggression_pact_with(other)
                            and faction:borders_faction(other)
                        then
                            local att = faction:diplomatic_attitude_towards(other:name())
                            if att <= worst_att then
                                worst_att = att
                                worst_neighbor = other
                            end
                        end
                    end
                    if worst_neighbor then
                        cm:force_declare_war(f_key, worst_neighbor:name(), true, true)
                        faction_peace_idle[f_key] = 0
                        camp_log(f_key .. " broke peaceful stagnation -> declared war on " .. worst_neighbor:name() .. " (attitude=" .. tostring(worst_att) .. ")")
                    end
                end
            else
                faction_peace_idle[f_key] = 0
            end
        end
    end)
    if not ok then
        camp_log("FactionTurnStart error (safely isolated): " .. tostring(err))
    end
end

-- Module 2: Safe Maxed-Province Pure-Growth Dismantler
local function on_building_completed(context)
    if not AEGIS_CAMP_CFG.enable_growth_dismantle then return end
    local ok, err = pcall(function()
        local bld = context:building()
        if not bld or bld:is_null_interface() then return end
        local slot = bld:slot()
        if not slot or slot:is_null_interface() then return end
        if slot:type() ~= "primary" then return end

        local lvl = bld:building_level()
        if lvl ~= 5 and lvl ~= 3 then return end

        local region = bld:region()
        if not region or region:is_null_interface() then return end
        local owner = region:owning_faction()
        if not owner or owner:is_null_interface() or owner:is_human() then return end
        if EXCLUDED_GROWTH_SUBCULTURES[owner:subculture()] then return end

        local province = region:province()
        if not province or province:is_null_interface() then return end

        -- Verify capital is T5 AND every minor settlement owned by this faction in the province is T3
        local owner_cqi = owner:command_queue_index()
        local capital_is_t5 = false
        local all_owned_maxed = true
        local regions = province:regions()

        for i = 0, regions:num_items() - 1 do
            local r = regions:item_at(i)
            if r and not r:is_null_interface() and not r:is_abandoned() then
                if r:owning_faction():command_queue_index() == owner_cqi then
                    local sett = r:settlement()
                    if sett and not sett:is_null_interface() then
                        local p_slot = sett:primary_slot()
                        if p_slot and p_slot:has_building() then
                            local p_lvl = p_slot:building():building_level()
                            if r:is_province_capital() then
                                if p_lvl >= 5 then
                                    capital_is_t5 = true
                                else
                                    all_owned_maxed = false
                                end
                            else
                                if p_lvl < 3 then
                                    all_owned_maxed = false
                                end
                            end
                        end
                    end
                end
            end
        end

        if not (capital_is_t5 and all_owned_maxed) then return end

        -- Dismantle ONLY verified pure-growth buildings in this maxed province
        for i = 0, regions:num_items() - 1 do
            local r = regions:item_at(i)
            if r and not r:is_null_interface() and not r:is_abandoned() and r:owning_faction():command_queue_index() == owner_cqi then
                local slot_list = r:settlement():slot_list()
                for s = 0, slot_list:num_items() - 1 do
                    local sl = slot_list:item_at(s)
                    if sl and sl:has_building() and sl:type() ~= "primary" then
                        local b_name = sl:building():name()
                        if is_safe_pure_growth_building(b_name) then
                            cm:region_slot_instantly_dismantle_building(sl)
                            camp_log("Dismantled obsolete pure-growth building " .. b_name .. " in maxed province " .. province:key())
                        end
                    end
                end
            end
        end
    end)
    if not ok then
        camp_log("BuildingCompleted error (safely isolated): " .. tostring(err))
    end
end

-- Auto-executed constructor matching filename (aegis_strategic_campaign_ai)
function aegis_strategic_campaign_ai()
    load_campaign_mct()

    core:add_listener(
        "AegisAI_MctFinalized",
        "MctFinalized",
        true,
        function() load_campaign_mct() end,
        true
    )

    core:add_listener(
        "AegisAI_FactionTurnStart",
        "FactionTurnStart",
        true,
        on_ai_faction_turn_start,
        true
    )

    core:add_listener(
        "AegisAI_BuildingCompleted",
        "BuildingCompleted",
        true,
        on_building_completed,
        true
    )

    camp_log("Aegis Strategic Campaign AI initialized.")
end
