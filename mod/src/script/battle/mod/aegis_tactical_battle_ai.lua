--------------------------------------------------------------------------------
-- Aegis AI: Supervisory Hybrid Real-Time Tactical Battle & Siege AI Controller
-- Target: Total War: WARHAMMER III (Patch 9.0.6+)
-- Location: script/battle/mod/aegis_tactical_battle_ai.lua
--
-- Multiplayer & Mod Compatibility Guarantees:
--   * 100% deterministic simulation-tick timing (integer tick counter inside
--     bm:repeat_callback; zero wall-clock drift, zero math.random, zero UI/local
--     player checks, sorted key iteration before all state transitions).
--   * Safe in Multiplayer Co-op & Head-to-Head battles:
--       - In MP, locks identical deterministic default config across all clients
--         so mismatched local MCT settings can never cause a desync.
--       - Skips any alliance containing a player-controlled army (including H2H
--         "Play as AI") and checks unit:is_ai_controlled() and
--         not unit:is_player_controlled() and not unit:is_script_controlled()
--         on every unit (never touches gifted units or other mods' scripted units).
--   * Universal Unit/Overhaul Mod Compatibility (SFO, Radious, Mixu, custom units):
--       - Uses purely dynamic runtime unit attributes (speed, missile_range,
--         ammo_left, strategic_value, unit class flags) with zero hardcoded unit keys.
--------------------------------------------------------------------------------

local AEGIS_CONFIG = {
    enable_battle_ai              = true,
    enable_ranged_disadvantage    = true,
    enable_decisive_charges       = true,
    enable_siege_momentum         = true,
    enable_backline_defense       = true,
    enable_lord_safety            = true,
    tick_interval_ms              = 1500,
    lease_ticks                   = 5,     -- 5 ticks * 1.5s = 7.5s max lease
    cooldown_ticks                = 4,     -- 4 ticks * 1.5s = 6.0s cooldown
    hp_loss_aggression_threshold  = 0.025, -- 2.5% HP loss under fire triggers rush
    ranged_disadvantage_ratio     = 1.25,  -- Enemy ranged power >= 1.25x AI ranged power
    flanker_commit_line_dist      = 190,   -- Main line within 190m -> unleash flankers
    infantry_charge_dist          = 95,    -- Infantry walking/idle within 95m -> charge
    backline_threat_dist          = 65,    -- Intercept threats within 65m of AI ranged/arty
    lord_overextend_dist          = 120,   -- Pull back solo lord >120m ahead of army
    debug_log                     = false,
}

local function aegis_log(msg)
    if AEGIS_CONFIG.debug_log then
        if ModLog then
            ModLog("[AegisBattleAI] " .. tostring(msg))
        elseif out then
            out("[AegisBattleAI] " .. tostring(msg))
        end
    end
end

-- Optional MCT settings loader (SP only; MP uses locked deterministic defaults to guarantee zero desync)
local function load_mct_settings()
    if bm and bm:is_multiplayer() then return end
    if not get_mct then return end
    local ok, mct = pcall(get_mct)
    if not ok or not mct then return end
    local mod = mct:get_mod_by_key("aegis_ai_rework")
    if not mod then return end

    local function read_bool(key, default_val)
        local opt = mod:get_option_by_key(key)
        if opt then
            local val = opt:get_finalized_setting()
            if val ~= nil then return val end
        end
        return default_val
    end

    AEGIS_CONFIG.enable_battle_ai           = read_bool("aegis_enable_battle_ai", true)
    AEGIS_CONFIG.enable_ranged_disadvantage = read_bool("aegis_enable_ranged_disadvantage", true)
    AEGIS_CONFIG.enable_decisive_charges    = read_bool("aegis_enable_decisive_charges", true)
    AEGIS_CONFIG.enable_siege_momentum      = read_bool("aegis_enable_siege_momentum", true)
    AEGIS_CONFIG.enable_backline_defense    = read_bool("aegis_enable_backline_defense", true)
    AEGIS_CONFIG.enable_lord_safety         = read_bool("aegis_enable_lord_safety", true)
    AEGIS_CONFIG.debug_log                  = read_bool("aegis_debug_logging", false)
end

-- Deterministic simulation state (keyed by integer unique_ui_id; always sorted before mutating)
local sim_tick = 0
local active_leases = {}     -- [uid] = { uc, unit, expires_tick, role }
local release_cooldowns = {} -- [uid] = cooldown_until_tick
local alliance_start_hp = {}
local alliance_committed = {}
local unit_stall_ticks = {}

local function dist2d(pos_a, pos_b)
    local dx = pos_a:get_x() - pos_b:get_x()
    local dz = pos_a:get_z() - pos_b:get_z()
    return math.sqrt(dx * dx + dz * dz)
end

local function is_unit_combat_viable(u)
    if not u then return false end
    if not u:is_valid_target() then return false end
    if u:is_routing() or u:is_shattered() or u:is_leaving_battle() then return false end
    if u:number_of_men_alive() <= 0 then return false end
    if not u:is_deployed() then return false end
    return true
end

local function is_ranged_unit(u)
    local range = u:missile_range() or 0
    local ammo = u:ammo_left() or 0
    return range > 40 and ammo > 0
end

local function is_artillery_unit(u)
    return u:is_artillery() or u:is_fixed_artillery() or u:is_unlimbered_artillery() or u:is_limbered_artillery()
end

local function is_fast_flanker(u)
    if is_artillery_unit(u) then return false end
    local fast_spd = u:fast_speed() or 0
    return u:is_cavalry() or u:is_chariot() or u:is_war_beasts() or u:can_fly() or fast_spd >= 6.5
end

local function is_melee_core(u)
    if is_artillery_unit(u) or is_ranged_unit(u) then return false end
    if u:is_commanding_unit() and u:can_use_magic() then return false end
    return true
end

local function release_lease(uid, cur_tick, reason)
    local entry = active_leases[uid]
    if not entry then return end
    pcall(function()
        entry.uc:release_control()
        entry.uc:clear_all()
    end)
    active_leases[uid] = nil
    release_cooldowns[uid] = cur_tick + AEGIS_CONFIG.cooldown_ticks
    aegis_log("Released unit " .. tostring(uid) .. " (" .. tostring(reason) .. ")")
end

local function release_all_leases(cur_tick)
    local keys = {}
    for uid in pairs(active_leases) do
        keys[#keys + 1] = uid
    end
    table.sort(keys)
    for i = 1, #keys do
        release_lease(keys[i], cur_tick or sim_tick, "cleanup")
    end
end

local function lease_and_issue(army, unit, cur_tick, lease_ticks, role, order_fn)
    local uid = unit:unique_ui_id()
    if active_leases[uid] then return false end
    if (release_cooldowns[uid] or 0) > cur_tick then return false end
    -- Strict ownership check: NEVER touch player-controlled, gifted, or other-mod scripted units
    if not unit:is_ai_controlled() or unit:is_player_controlled() or unit:is_script_controlled() then
        return false
    end
    if unit:is_rampaging() or unit:is_climbing_ladder() then return false end

    local uc = army:create_unit_controller()
    if not uc then return false end
    uc:add_units(unit)
    uc:take_control()

    local ok, err = pcall(order_fn, uc)
    if not ok then
        pcall(function()
            uc:release_control()
            uc:clear_all()
        end)
        aegis_log("Order error for unit " .. tostring(uid) .. ": " .. tostring(err))
        return false
    end

    active_leases[uid] = {
        uc = uc,
        unit = unit,
        expires_tick = cur_tick + (lease_ticks or AEGIS_CONFIG.lease_ticks),
        role = role,
    }
    aegis_log("Leased unit " .. tostring(uid) .. " role=" .. tostring(role))
    return true
end

local function scan_alliance(alliance)
    local data = {
        all_units = {},
        melee_units = {},
        fast_units = {},
        ranged_units = {},
        artillery_units = {},
        armies_by_uid = {},
        total_hp = 0,
        ranged_power = 0,
        max_range = 0,
        under_missile_count = 0,
        in_melee_count = 0,
        centroid_x = 0,
        centroid_z = 0,
        centroid_count = 0,
        core_x = 0,
        core_z = 0,
        core_count = 0,
    }

    local armies = alliance:armies()
    for a = 1, armies:count() do
        local army = armies:item(a)
        local units = army:units()
        for i = 1, units:count() do
            local u = units:item(i)
            if is_unit_combat_viable(u) then
                local uid = u:unique_ui_id()
                data.all_units[#data.all_units + 1] = u
                data.armies_by_uid[uid] = army
                data.total_hp = data.total_hp + (u:unary_hitpoints() or 0)

                local pos = u:position()
                data.centroid_x = data.centroid_x + pos:get_x()
                data.centroid_z = data.centroid_z + pos:get_z()
                data.centroid_count = data.centroid_count + 1

                if u:is_under_missile_attack() then
                    data.under_missile_count = data.under_missile_count + 1
                end
                if u:is_in_melee() then
                    data.in_melee_count = data.in_melee_count + 1
                end

                local rng = u:missile_range() or 0
                local ammo = u:ammo_left() or 0
                if rng > 40 and ammo > 0 then
                    if rng > data.max_range then data.max_range = rng end
                    local val = math.max(100, u:strategic_value() or 300)
                    local mult = is_artillery_unit(u) and 1.8 or 1.0
                    data.ranged_power = data.ranged_power + (val * mult)
                    data.ranged_units[#data.ranged_units + 1] = u
                end

                if is_artillery_unit(u) then
                    data.artillery_units[#data.artillery_units + 1] = u
                elseif is_fast_flanker(u) and not is_ranged_unit(u) then
                    data.fast_units[#data.fast_units + 1] = u
                elseif is_melee_core(u) then
                    data.melee_units[#data.melee_units + 1] = u
                    data.core_x = data.core_x + pos:get_x()
                    data.core_z = data.core_z + pos:get_z()
                    data.core_count = data.core_count + 1
                end
            end
        end
    end

    if data.centroid_count > 0 then
        local cx, cz = data.centroid_x / data.centroid_count, data.centroid_z / data.centroid_count
        data.centroid = (battle_vector and battle_vector:new(cx, 0, cz)) or v(cx, 0, cz)
    end
    if data.core_count > 0 then
        local kx, kz = data.core_x / data.core_count, data.core_z / data.core_count
        data.core_centroid = (battle_vector and battle_vector:new(kx, 0, kz)) or v(kx, 0, kz)
    else
        data.core_centroid = data.centroid
    end

    return data
end

local function find_nearest_visible_unit(source_pos, target_list, ai_alliance_idx, max_dist, prefer_unengaged, prefer_artillery)
    local best = nil
    local best_score = 1e12
    for i = 1, #target_list do
        local t = target_list[i]
        if is_unit_combat_viable(t) and t:is_visible_to_alliance(ai_alliance_idx) then
            local d = dist2d(source_pos, t:position())
            if (not max_dist) or d <= max_dist then
                local score = d
                if prefer_unengaged and t:is_in_melee() then
                    score = score + 75
                end
                if prefer_artillery and is_artillery_unit(t) then
                    score = score - 45
                end
                if score < best_score then
                    best_score = score
                    best = t
                end
            end
        end
    end
    return best, best_score
end

local function get_siege_attack_objectives(ai_alliance_idx)
    local objectives = {}
    local clm = bm:capture_location_manager()
    if not clm then return objectives end
    local count = clm:count()
    for i = 1, count do
        local loc = clm:item(i)
        if loc and loc:is_enabled() and not loc:is_locked() then
            local holder = loc:holding_alliance_id()
            if holder and holder ~= ai_alliance_idx then
                local prio = loc:contributes_to_victory() and 1 or 2
                objectives[#objectives + 1] = { loc = loc, pos = loc:position(), prio = prio }
            end
        end
    end
    return objectives
end

local function process_ai_alliance(ai_idx, ai_alliance, enemy_alliance, cur_tick, is_siege)
    -- Skip any alliance containing a player-controlled army (protects SP player, MP Co-op allies, & H2H Play-as-AI)
    local armies = ai_alliance:armies()
    for a = 1, armies:count() do
        if armies:item(a):is_player_controlled() then
            return
        end
    end

    local ai = scan_alliance(ai_alliance)
    local en = scan_alliance(enemy_alliance)

    if #ai.all_units == 0 or #en.all_units == 0 or not ai.centroid or not en.centroid then
        return
    end

    if not alliance_start_hp[ai_idx] or ai.total_hp > alliance_start_hp[ai_idx] then
        alliance_start_hp[ai_idx] = math.max(0.01, ai.total_hp)
    end

    local hp_loss_ratio = 1.0 - (ai.total_hp / alliance_start_hp[ai_idx])
    local army_separation = dist2d(ai.core_centroid, en.centroid)

    local outranged = (en.max_range > ai.max_range + 45) and (#en.ranged_units > 0)
    local outgunned = (en.ranged_power >= math.max(300, ai.ranged_power * AEGIS_CONFIG.ranged_disadvantage_ratio))
    local taking_missile_fire = (ai.under_missile_count >= 1) and (hp_loss_ratio >= AEGIS_CONFIG.hp_loss_aggression_threshold or ai.under_missile_count >= 3)
    local ranged_pressure = outranged or outgunned or taking_missile_fire

    if ai.in_melee_count >= 2 or ranged_pressure then
        alliance_committed[ai_idx] = true
    end

    local siege_objectives = {}
    local is_siege_attacker = false
    if is_siege then
        siege_objectives = get_siege_attack_objectives(ai_idx)
        is_siege_attacker = (#siege_objectives > 0)
    end

    -- 1. DECISIVE CHARGE & COORDINATED FLANKING CONTROLLER (runs before long-range march so close units charge immediately!)
    if AEGIS_CONFIG.enable_decisive_charges and not is_siege then
        local line_ready = (army_separation <= AEGIS_CONFIG.flanker_commit_line_dist) or (ai.in_melee_count >= 1) or taking_missile_fire
        if line_ready then
            local priority_pool = (#en.artillery_units > 0 and en.artillery_units)
                or (#en.ranged_units > 0 and en.ranged_units)
                or en.all_units

            local flank_issued = 0
            for i = 1, #ai.fast_units do
                local u = ai.fast_units[i]
                if not u:is_in_melee() then
                    local u_pos = u:position()
                    local target, d = nil, 1e12
                    -- Snap-dive unengaged enemy artillery within 155m even while moving on a flank arc
                    if #en.artillery_units > 0 then
                        local arty_t, arty_d = find_nearest_visible_unit(u_pos, en.artillery_units, ai_idx, 155, true, true)
                        if arty_t and not arty_t:is_in_melee() then
                            target, d = arty_t, arty_d
                        end
                    end
                    -- Otherwise charge exposed ranged/flanks when idling or walking
                    if (not target) and (u:is_idle() or not u:is_moving_fast()) then
                        target, d = find_nearest_visible_unit(u_pos, priority_pool, ai_idx, 260, true, true)
                        if not target then
                            target, d = find_nearest_visible_unit(u_pos, en.all_units, ai_idx, 180, true, false)
                        end
                    end
                    if target and d <= 260 then
                        local army = ai.armies_by_uid[u:unique_ui_id()]
                        local ok = lease_and_issue(army, u, cur_tick, 5, "flank_charge", function(uc)
                            uc:attack_unit(target, true, true)
                        end)
                        if ok then flank_issued = flank_issued + 1 end
                        if flank_issued >= 5 then break end
                    end
                end
            end
        end

        local charge_issued = 0
        for i = 1, #ai.melee_units do
            local u = ai.melee_units[i]
            if not u:is_in_melee() and (u:is_idle() or not u:is_moving_fast()) then
                local u_pos = u:position()
                local target, d = find_nearest_visible_unit(u_pos, en.all_units, ai_idx, AEGIS_CONFIG.infantry_charge_dist, false, false)
                if target and d <= AEGIS_CONFIG.infantry_charge_dist then
                    local army = ai.armies_by_uid[u:unique_ui_id()]
                    local ok = lease_and_issue(army, u, cur_tick, 4, "decisive_charge", function(uc)
                        uc:attack_unit(target, true, true)
                    end)
                    if ok then charge_issued = charge_issued + 1 end
                    if charge_issued >= 6 then break end
                end
            end
        end
    end

    -- 2. RANGED DISADVANTAGE & ANTI-SLOW-MARCH AGGRESSION (Field Battles, >95m)
    if AEGIS_CONFIG.enable_ranged_disadvantage and (not is_siege) and ranged_pressure then
        local issued = 0
        for i = 1, #ai.melee_units do
            local u = ai.melee_units[i]
            if not u:is_in_melee() and not u:is_moving_fast() then
                local u_pos = u:position()
                local target = find_nearest_visible_unit(u_pos, en.all_units, ai_idx, nil, false, false)
                if target then
                    local d = dist2d(u_pos, target:position())
                    if d > AEGIS_CONFIG.infantry_charge_dist and (u:is_idle() or not u:is_moving_fast()) then
                        local army = ai.armies_by_uid[u:unique_ui_id()]
                        local ok = lease_and_issue(army, u, cur_tick, 5, "ranged_rush", function(uc)
                            uc:goto_location(target:position(), true)
                        end)
                        if ok then issued = issued + 1 end
                        if issued >= 8 then break end
                    end
                end
            end
        end
    end

    -- 3. SIEGE ASSAULT MOMENTUM (Anti-Stall & Anti-Crawl Under Tower Fire)
    if AEGIS_CONFIG.enable_siege_momentum and is_siege and is_siege_attacker then
        local siege_issued = 0
        for i = 1, #ai.melee_units do
            local u = ai.melee_units[i]
            local uid = u:unique_ui_id()
            if u:is_in_melee() or u:is_on_top_of_wall() or u:is_climbing_ladder() then
                unit_stall_ticks[uid] = 0
            elseif u:is_idle() or (u:is_under_missile_attack() and not u:is_moving_fast()) then
                unit_stall_ticks[uid] = (unit_stall_ticks[uid] or 0) + 1
                if unit_stall_ticks[uid] >= 2 then
                    local u_pos = u:position()
                    local best_obj = nil
                    local best_score = 1e12
                    for j = 1, #siege_objectives do
                        local obj = siege_objectives[j]
                        local d = dist2d(u_pos, obj.pos)
                        local score = d + (obj.prio == 1 and 0 or 90)
                        if d > 40 and score < best_score then
                            best_score = score
                            best_obj = obj
                        end
                    end
                    if best_obj then
                        local army = ai.armies_by_uid[uid]
                        local ok = lease_and_issue(army, u, cur_tick, 5, "siege_push", function(uc)
                            uc:attack_location(best_obj.pos, true)
                        end)
                        if ok then
                            unit_stall_ticks[uid] = 0
                            siege_issued = siege_issued + 1
                        end
                        if siege_issued >= 6 then break end
                    end
                end
            else
                unit_stall_ticks[uid] = 0
            end
        end
    end

    -- 4. BACKLINE RANGED & ARTILLERY INTERCEPTION
    if AEGIS_CONFIG.enable_backline_defense and #ai.ranged_units > 0 then
        local def_issued = 0
        for i = 1, #ai.ranged_units do
            local r = ai.ranged_units[i]
            local threatened = r:is_left_flank_threatened() or r:is_right_flank_threatened() or r:is_rear_flank_threatened()
            if threatened or r:is_in_melee() then
                local r_pos = r:position()
                local attacker = find_nearest_visible_unit(r_pos, en.all_units, ai_idx, AEGIS_CONFIG.backline_threat_dist, false)
                if attacker then
                    local best_def = nil
                    local best_d = 95
                    for m = 1, #ai.melee_units do
                        local d_unit = ai.melee_units[m]
                        if not d_unit:is_in_melee() and not active_leases[d_unit:unique_ui_id()] then
                            local dd = dist2d(d_unit:position(), attacker:position())
                            local bonus = d_unit:is_anti_cavalry_infantry() and -25 or 0
                            if (dd + bonus) < best_d then
                                best_d = dd + bonus
                                best_def = d_unit
                            end
                        end
                    end
                    if best_def then
                        local army = ai.armies_by_uid[best_def:unique_ui_id()]
                        local ok = lease_and_issue(army, best_def, cur_tick, 5, "backline_guard", function(uc)
                            uc:attack_unit(attacker, true, true)
                        end)
                        if ok then def_issued = def_issued + 1 end
                        if def_issued >= 3 then break end
                    end
                end
            end
        end
    end

    -- 5. FRAGILE LORD / CASTER ANTI-SUICIDE GUARD
    if AEGIS_CONFIG.enable_lord_safety and not is_siege and ai.core_count >= 4 then
        for i = 1, #ai.all_units do
            local u = ai.all_units[i]
            if u:is_commanding_unit() and not u:is_in_melee() then
                local fragile = u:can_use_magic() or (u:unary_hitpoints() < 0.55)
                if fragile then
                    local d_from_core = dist2d(u:position(), ai.core_centroid)
                    local near_enemy, d_en = find_nearest_visible_unit(u:position(), en.all_units, ai_idx, 140, false)
                    if d_from_core > AEGIS_CONFIG.lord_overextend_dist and near_enemy and d_en < 130 then
                        local army = ai.armies_by_uid[u:unique_ui_id()]
                        lease_and_issue(army, u, cur_tick, 4, "lord_safety", function(uc)
                            uc:goto_location(ai.core_centroid, true)
                        end)
                    end
                end
            end
        end
    end
end

local function maintain_active_leases(cur_tick)
    local keys = {}
    for uid in pairs(active_leases) do
        keys[#keys + 1] = uid
    end
    table.sort(keys)

    for i = 1, #keys do
        local uid = keys[i]
        local entry = active_leases[uid]
        if entry then
            local u = entry.unit
            if not is_unit_combat_viable(u) then
                release_lease(uid, cur_tick, "nonviable")
            elseif u:is_in_melee() and entry.role ~= "lord_safety" then
                release_lease(uid, cur_tick, "melee_engaged")
            elseif cur_tick >= entry.expires_tick then
                release_lease(uid, cur_tick, "ttl_expired")
            end
        end
    end
end

local function aegis_battle_tick()
    local ok, err = pcall(function()
        sim_tick = sim_tick + 1

        if not bm or bm:battle_outcome_decided() then
            release_all_leases(sim_tick)
            if bm then bm:remove_process("aegis_tactical_battle_tick") end
            return
        end

        maintain_active_leases(sim_tick)

        local alliances = bm:alliances()
        if not alliances or alliances:count() < 2 then return end

        local is_siege = bm:is_siege_battle()
        local a1 = alliances:item(1)
        local a2 = alliances:item(2)

        process_ai_alliance(1, a1, a2, sim_tick, is_siege)
        process_ai_alliance(2, a2, a1, sim_tick, is_siege)
    end)
    if not ok then
        aegis_log("Tick error (safely isolated): " .. tostring(err))
    end
end

local function init_aegis_battle_ai()
    if not bm then return end
    load_mct_settings()

    if not AEGIS_CONFIG.enable_battle_ai then
        aegis_log("Disabled via MCT.")
        return
    end

    -- Skip replays, tutorials, and scripted quest battles (MP battles ARE supported deterministically!)
    if bm:is_replay() or bm:is_tutorial() or bm:is_quest_battle() then
        aegis_log("Skipping battle (Replay/Tutorial/Quest).")
        return
    end

    local started = false
    local function start_aegis_loop()
        if started then return end
        started = true
        pcall(function() bm:remove_process("aegis_wait_for_battle_start") end)
        aegis_log("Battle deployed; starting Aegis Supervisory Tactical AI.")
        bm:repeat_callback(
            aegis_battle_tick,
            AEGIS_CONFIG.tick_interval_ms,
            "aegis_tactical_battle_tick"
        )
    end

    if bm.get_current_phase_name and bm:get_current_phase_name() == "Deployed" then
        start_aegis_loop()
    else
        bm:register_phase_change_callback("Deployed", start_aegis_loop)
        -- Failsafe for ambush / skip-deployment / scripted battles where Deployed callback may not fire
        bm:repeat_callback(function()
            local ok_chk, ready = pcall(function()
                local phase = bm.get_current_phase_name and bm:get_current_phase_name() or ""
                if phase == "Deployed" then return true end
                if bm.time_elapsed_ms and bm:time_elapsed_ms() > 500 and not (bm.is_deployment_phase and bm:is_deployment_phase()) then
                    return true
                end
                return false
            end)
            if ok_chk and ready then
                start_aegis_loop()
            end
        end, 1000, "aegis_wait_for_battle_start")
    end

    bm:register_phase_change_callback(
        "VictoryCountdown",
        function()
            release_all_leases(sim_tick)
            bm:remove_process("aegis_tactical_battle_tick")
        end
    )
end

pcall(init_aegis_battle_ai)
