--------------------------------------------------------------------------------
-- Aegis AI: Tier 1 Automated Headless Lua 5.1 Behavioral & MP Determinism Suite
-- Executes the REAL production scripts against an emulated WH3 9.0.6 API harness.
--------------------------------------------------------------------------------

local SPELL_CATALOG   = "c:/Users/retar/OneDrive/Desktop/AIMod/mod/src/script/battle/mod/aegis_spell_catalog.lua"
local BATTLE_SCRIPT   = "c:/Users/retar/OneDrive/Desktop/AIMod/mod/src/script/battle/mod/aegis_tactical_battle_ai.lua"
local CAMPAIGN_SCRIPT = "c:/Users/retar/OneDrive/Desktop/AIMod/mod/src/script/campaign/mod/aegis_strategic_campaign_ai.lua"

local passed = 0
local failed = 0

local function assert_true(cond, msg)
    if not cond then
        error("ASSERTION FAILED: " .. tostring(msg), 2)
    end
end

local function run_test(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
        print(string.format("  [PASS] %s", name))
    else
        failed = failed + 1
        print(string.format("  [FAIL] %s -> %s", name, tostring(err)))
    end
end

-- ============================================================================
-- MOCK ENGINE HELPERS (BATTLE)
-- ============================================================================
local function make_vec(x, y, z)
    return {
        _x = x or 0, _y = y or 0, _z = z or 0,
        get_x = function(self) return self._x end,
        get_y = function(self) return self._y end,
        get_z = function(self) return self._z end,
    }
end

local function make_list(items)
    return {
        _items = items or {},
        count = function(self) return #self._items end,
        item = function(self, idx) return self._items[idx] end,
    }
end

local function make_unit(cfg)
    local u = {
        _uid = cfg.uid,
        _pos = make_vec(cfg.x or 0, 0, cfg.z or 0),
        _hp = cfg.hp or 1.0,
        _men = cfg.men or 100,
        _init_men = cfg.init_men or cfg.men or 100,
        _range = cfg.range or 0,
        _ammo = cfg.ammo or 0,
        _start_ammo = cfg.start_ammo or cfg.ammo or 0,
        _val = cfg.val or 500,
        _fast_spd = cfg.fast_spd or 4.0,
        _is_arty = cfg.is_arty or false,
        _is_cav = cfg.is_cav or false,
        _is_anti_cav = cfg.is_anti_cav or false,
        _can_fly = cfg.can_fly or false,
        _is_cmd = cfg.is_cmd or false,
        _can_magic = cfg.can_magic or false,
        _in_melee = cfg.in_melee or false,
        _idle = (cfg.idle ~= nil) and cfg.idle or true,
        _moving_fast = cfg.moving_fast or false,
        _under_missile = cfg.under_missile or false,
        _rear_threat = cfg.rear_threat or false,
        _routing = cfg.routing or false,
        _ai = (cfg.ai ~= nil) and cfg.ai or true,
        _player = cfg.player or false,
        _scripted = cfg.scripted or false,
        _spells = cfg.spells or {},
        _type = cfg.unit_type or "",
        _current_target = cfg.current_target,
    }
    function u:unique_ui_id() return self._uid end
    function u:type() return self._type end
    function u:current_target() return self._current_target end
    function u:position() return self._pos end
    function u:is_valid_target() return true end
    function u:is_routing() return self._routing end
    function u:is_shattered() return false end
    function u:is_leaving_battle() return false end
    function u:number_of_men_alive() return self._men end
    function u:initial_number_of_men() return self._init_men end
    function u:is_deployed() return true end
    function u:unary_hitpoints() return self._hp end
    function u:missile_range() return self._range end
    function u:ammo_left() return self._ammo end
    function u:starting_ammo() return self._start_ammo end
    function u:strategic_value() return self._val end
    function u:fast_speed() return self._fast_spd end
    function u:is_artillery() return self._is_arty end
    function u:is_fixed_artillery() return false end
    function u:is_unlimbered_artillery() return false end
    function u:is_limbered_artillery() return false end
    function u:is_cavalry() return self._is_cav end
    function u:is_chariot() return false end
    function u:is_war_beasts() return false end
    function u:can_fly() return self._can_fly end
    function u:is_anti_cavalry_infantry() return self._is_anti_cav end
    function u:is_commanding_unit() return self._is_cmd end
    function u:can_use_magic() return self._can_magic end
    function u:is_in_melee() return self._in_melee end
    function u:is_idle() return self._idle end
    function u:is_moving() return self._moving_fast end
    function u:is_moving_fast() return self._moving_fast end
    function u:is_under_missile_attack() return self._under_missile end
    function u:is_left_flank_threatened() return false end
    function u:is_right_flank_threatened() return false end
    function u:is_rear_flank_threatened() return self._rear_threat end
    function u:is_hidden() return false end
    function u:is_visible_to_alliance(alliance)
        assert_true(type(alliance) == "table" and alliance.armies ~= nil, "is_visible_to_alliance MUST receive a battle_alliance object, not an integer!")
        return true
    end
    function u:is_ai_controlled() return self._ai end
    function u:is_player_controlled() return self._player end
    function u:is_script_controlled() return self._scripted end
    function u:is_rampaging() return false end
    function u:is_climbing_ladder() return false end
    function u:is_on_top_of_wall() return false end
    function u:owned_non_passive_special_abilities() return self._spells end
    function u:can_perform_special_ability(k)
        for i = 1, #self._spells do
            if self._spells[i] == k then return true end
        end
        return false
    end
    return u
end

local function setup_battle_env(opts)
    local orders = {}
    local phase_cbs = {}
    local repeat_cbs = {}

    local function make_army(units, is_player, wom, wom_res)
        return {
            _units = make_list(units),
            _is_player = is_player or false,
            _wom = wom or 25,
            _wom_res = wom_res or 50,
            is_player_controlled = function(self) return self._is_player end,
            units = function(self) return self._units end,
            winds_of_magic_current = function(self) return self._wom end,
            winds_of_magic_reserve = function(self) return self._wom_res end,
            create_unit_controller = function()
                local assigned = {}
                return {
                    add_units = function(_, u) assigned[#assigned + 1] = u end,
                    take_control = function()
                        for i = 1, #assigned do
                            assigned[i]._scripted = true
                            orders[#orders + 1] = { op = "take", uid = assigned[i]._uid }
                        end
                    end,
                    release_control = function()
                        for i = 1, #assigned do
                            assigned[i]._scripted = false
                            orders[#orders + 1] = { op = "release", uid = assigned[i]._uid }
                        end
                    end,
                    clear_all = function() assigned = {} end,
                    goto_location = function(_, pos, fast)
                        for i = 1, #assigned do
                            orders[#orders + 1] = { op = "goto", uid = assigned[i]._uid, x = pos:get_x(), z = pos:get_z(), fast = fast }
                        end
                    end,
                    attack_unit = function(_, tgt, prim, fast)
                        for i = 1, #assigned do
                            orders[#orders + 1] = { op = "attack_unit", uid = assigned[i]._uid, target = tgt._uid, fast = fast }
                        end
                    end,
                    attack_location = function(_, pos, fast)
                        for i = 1, #assigned do
                            orders[#orders + 1] = { op = "attack_loc", uid = assigned[i]._uid, x = pos:get_x(), z = pos:get_z(), fast = fast }
                        end
                    end,
                    perform_special_ability = function(_, key, tgt)
                        for i = 1, #assigned do
                            orders[#orders + 1] = { op = "cast_unit", uid = assigned[i]._uid, key = key, target = tgt and tgt._uid or nil }
                        end
                    end,
                    perform_special_ability_ground = function(_, key, pos, angle, width)
                        for i = 1, #assigned do
                            orders[#orders + 1] = { op = "cast_ground", uid = assigned[i]._uid, key = key, x = pos:get_x(), z = pos:get_z(), angle = angle, width = width }
                        end
                    end,
                }
            end,
        }
    end

    local a1 = { armies = function() return make_list({ make_army(opts.a1_units, opts.a1_player, opts.a1_wom, opts.a1_wom_res) }) end }
    local a2 = { armies = function() return make_list({ make_army(opts.a2_units, opts.a2_player, opts.a2_wom, opts.a2_wom_res) }) end }

    local cap_locs = opts.capture_locations or {}
    local clm = make_list(cap_locs)

    _G.battle_vector = { new = function(_, x, y, z) return make_vec(x, y, z) end }
    _G.v = function(x, y, z) return make_vec(x, y, z) end
    _G.get_mct = opts.get_mct
    _G.ModLog = function() end
    _G.out = function() end

    _G.bm = {
        is_multiplayer = function() return opts.is_mp or false end,
        is_replay = function() return opts.is_replay or false end,
        is_tutorial = function() return false end,
        is_quest_battle = function() return opts.is_quest or false end,
        is_siege_battle = function() return opts.is_siege or false end,
        battle_outcome_decided = function() return false end,
        alliances = function() return make_list({ a1, a2 }) end,
        capture_location_manager = function() return clm end,
        register_phase_change_callback = function(_, phase, fn) phase_cbs[phase] = fn end,
        repeat_callback = function(_, fn, _, name) repeat_cbs[name] = fn end,
        remove_process = function(_, name) repeat_cbs[name] = nil end,
    }

    assert(loadfile(SPELL_CATALOG))()
    assert(loadfile(BATTLE_SCRIPT))()
    if phase_cbs["Deployed"] then phase_cbs["Deployed"]() end

    local function tick(n)
        for _ = 1, (n or 1) do
            if repeat_cbs["aegis_tactical_battle_tick"] then
                repeat_cbs["aegis_tactical_battle_tick"]()
            end
        end
    end

    return orders, tick
end

local function has_order(orders, op, uid, extra)
    for i = 1, #orders do
        local o = orders[i]
        if o.op == op and (not uid or o.uid == uid) then
            local ok = true
            if extra then
                for k, val in pairs(extra) do
                    if o[k] ~= val then ok = false; break end
                end
            end
            if ok then return true end
        end
    end
    return false
end

-- ============================================================================
-- BATTLE AI TESTS (1..6)
-- ============================================================================
print("=== Tier 1A: Tactical Battle & Siege AI Tests ===")

run_test("1. Ranged Disadvantage triggers running fast-advance & auto-releases on TTL/melee", function()
    local en_arty = make_unit({ uid = 101, x = 0, z = 0, range = 400, ammo = 30, is_arty = true, val = 1200, ai = false, player = true })
    local en_arch = make_unit({ uid = 102, x = 20, z = 0, range = 160, ammo = 25, val = 600, ai = false, player = true })
    local ai_inf  = make_unit({ uid = 201, x = 0, z = 250, idle = true, moving_fast = false, under_missile = true })

    local orders, tick = setup_battle_env({ a1_units = { en_arty, en_arch }, a1_player = true, a2_units = { ai_inf }, a2_player = false })
    tick(1)
    assert_true(has_order(orders, "goto", 201, { fast = true }), "AI melee should receive fast goto_location under ranged disadvantage")
    assert_true(ai_inf._scripted == true, "AI melee should be under temporary TTL lease")

    -- Simulate entering melee -> must release immediately on next tick!
    ai_inf._in_melee = true
    tick(1)
    assert_true(has_order(orders, "release", 201), "AI melee must release control upon melee contact")
    assert_true(ai_inf._scripted == false, "Unit should return cleanly to native AI control")
end)

run_test("2. Coordinated Flanker charges enemy artillery & close melee executes running charge", function()
    local en_arty = make_unit({ uid = 101, x = 0, z = 0, range = 400, ammo = 20, is_arty = true, val = 1000, ai = false, player = true })
    local en_inf  = make_unit({ uid = 102, x = 0, z = 40, val = 500, ai = false, player = true })
    local ai_inf  = make_unit({ uid = 201, x = 0, z = 110, idle = true, moving_fast = false }) -- 70m from en_inf (<95m)
    local ai_cav  = make_unit({ uid = 202, x = 80, z = 120, is_cav = true, fast_spd = 7.8, idle = true, moving_fast = false })

    local orders, tick = setup_battle_env({ a1_units = { en_arty, en_inf }, a1_player = true, a2_units = { ai_inf, ai_cav }, a2_player = false })
    tick(1)
    assert_true(has_order(orders, "attack_unit", 202, { target = 101, fast = true }), "Fast flanker should charge exposed enemy artillery")
    assert_true(has_order(orders, "attack_unit", 201, { target = 102, fast = true }), "Close melee unit should charge instead of walking")

    -- Also verify moving fast flanker & breakthrough melee dive weak unengaged ranged infantry over armored melee!
    local en_spear = make_unit({ uid = 105, x = 0, z = 50, val = 500, ai = false, player = true })
    local en_gun   = make_unit({ uid = 106, x = 10, z = 30, range = 145, ammo = 20, val = 650, ai = false, player = true })
    local ai_wolf  = make_unit({ uid = 205, x = 80, z = 90, is_cav = true, fast_spd = 9.0, idle = false, moving_fast = true }) -- moving flanker within 135m of gunners!
    local ai_boss  = make_unit({ uid = 206, x = 5, z = 95, is_cmd = true, idle = true }) -- melee lord 45m from spears vs 65m from exposed gunners (-55 bonus -> dives gunners!)
    local o2, t2 = setup_battle_env({ a1_units = { en_spear, en_gun }, a1_player = true, a2_units = { ai_wolf, ai_boss }, a2_player = false })
    t2(1)
    assert_true(has_order(o2, "attack_unit", 205, { target = 106, fast = true }), "Moving fast flanker must snap-dive exposed weak ranged infantry")
    assert_true(has_order(o2, "attack_unit", 206, { target = 106, fast = true }), "Breakthrough melee lord must prioritize weak unengaged ranged infantry")
end)

run_test("3. Siege Assault Momentum pushes stalled attackers toward enemy victory point", function()
    local en_def  = make_unit({ uid = 101, x = 0, z = 0, ai = false, player = true })
    local ai_atk  = make_unit({ uid = 201, x = 0, z = 220, idle = true, under_missile = true })
    local cap = {
        is_enabled = function() return true end,
        is_locked = function() return false end,
        holding_alliance_id = function() return 1 end,
        contributes_to_victory = function() return true end,
        position = function() return make_vec(0, 0, 10) end,
    }
    local orders, tick = setup_battle_env({
        is_siege = true, capture_locations = { cap },
        a1_units = { en_def }, a1_player = true,
        a2_units = { ai_atk }, a2_player = false,
    })
    tick(1)
    assert_true(not has_order(orders, "attack_loc", 201), "Should wait 2 stall ticks before intervening")
    tick(1)
    assert_true(has_order(orders, "attack_loc", 201, { x = 0, z = 10, fast = true }), "Stalled siege attacker must push enemy victory capture point")
end)

run_test("4. Backline Ranged Protection dispatches anti-cavalry defender to intercept flanker", function()
    local en_cav  = make_unit({ uid = 101, x = 0, z = 210, is_cav = true, fast_spd = 8.0, ai = false, player = true })
    local ai_arty = make_unit({ uid = 201, x = 0, z = 250, range = 400, ammo = 20, is_arty = true, rear_threat = true })
    local ai_spear = make_unit({ uid = 202, x = 15, z = 240, is_anti_cav = true, idle = true })

    local orders, tick = setup_battle_env({ a1_units = { en_cav }, a1_player = true, a2_units = { ai_arty, ai_spear }, a2_player = false })
    tick(1)
    assert_true(has_order(orders, "attack_unit", 202, { target = 101, fast = true }), "Anti-cavalry defender should intercept artillery flanker")
end)

run_test("5. Fragile Caster Lord Anti-Suicide Guard pulls overextended wizard back to army core", function()
    local en_inf  = make_unit({ uid = 101, x = 0, z = 50, ai = false, player = true })
    local ai_lord = make_unit({ uid = 201, x = 0, z = 120, is_cmd = true, can_magic = true, hp = 0.8 }) -- >120m ahead of core at z=300
    local ai_i1   = make_unit({ uid = 202, x = -20, z = 300, moving_fast = true })
    local ai_i2   = make_unit({ uid = 203, x = -10, z = 300, moving_fast = true })
    local ai_i3   = make_unit({ uid = 204, x = 10, z = 300, moving_fast = true })
    local ai_i4   = make_unit({ uid = 205, x = 20, z = 300, moving_fast = true })

    local orders, tick = setup_battle_env({ a1_units = { en_inf }, a1_player = true, a2_units = { ai_lord, ai_i1, ai_i2, ai_i3, ai_i4 }, a2_player = false })
    tick(1)
    assert_true(has_order(orders, "goto", 201, { z = 300, fast = true }), "Overextended caster lord should pull back to army core")
end)

run_test("6. MP Co-op/H2H Determinism (identical orders despite mismatched MCT; skips Play-as-AI)", function()
    -- Client A has MCT disabling Battle AI locally; Client B has no MCT. In MP both MUST run locked defaults identically!
    local fake_mct_off = function()
        return {
            get_mod_by_key = function()
                return { get_option_by_key = function() return { get_finalized_setting = function() return false end } end }
            end
        }
    end

    local function run_mp_client(mct_fn, play_as_ai)
        local en_arty = make_unit({ uid = 101, x = 0, z = 0, range = 400, ammo = 20, is_arty = true, val = 1200, ai = false, player = true })
        local ai_1 = make_unit({ uid = 205, x = 10, z = 240, idle = true })
        local ai_2 = make_unit({ uid = 202, x = -10, z = 240, idle = true })
        local orders, tick = setup_battle_env({
            is_mp = true, get_mct = mct_fn,
            a1_units = { en_arty }, a1_player = true,
            a2_units = { ai_1, ai_2 }, a2_player = play_as_ai,
        })
        tick(7) -- Includes lease + TTL expiry release in sorted uid order!
        return orders
    end

    local oA = run_mp_client(fake_mct_off, false)
    local oB = run_mp_client(nil, false)
    assert_true(#oA > 0 and #oA == #oB, "Both MP clients must produce identical command counts")
    for i = 1, #oA do
        assert_true(oA[i].op == oB[i].op and oA[i].uid == oB[i].uid, "MP order mismatch at index " .. i)
    end

    -- Verify H2H Play-as-AI receives ZERO orders
    local oH2H = run_mp_client(nil, true)
    assert_true(#oH2H == 0, "Play-as-AI human army must receive zero Aegis orders")
end)

run_test("10. Cavalry Backline Interception dispatches Demigryphs within 150m to save friendly artillery", function()
    local en_cav   = make_unit({ uid = 101, x = 0, z = 200, is_cav = true, fast_spd = 8.0, ai = false, player = true })
    local ai_arty  = make_unit({ uid = 201, x = 0, z = 250, range = 420, ammo = 20, is_arty = true, val = 1100, rear_threat = true })
    local ai_xbow  = make_unit({ uid = 202, x = -25, z = 240, range = 160, ammo = 20, val = 600 })
    local ai_demi  = make_unit({ uid = 203, x = 115, z = 230, is_cav = true, fast_spd = 7.6, idle = true, moving_fast = false }) -- ~119m from en_cav (>95m inf range, <=150m cav range!)

    local orders, tick = setup_battle_env({ a1_units = { en_cav }, a1_player = true, a2_units = { ai_arty, ai_xbow, ai_demi }, a2_player = false })
    tick(1)
    assert_true(has_order(orders, "attack_unit", 203, { target = 101, fast = true }), "Friendly cavalry within 150m must counter-charge backline flanker")
end)

run_test("11. Zero-Disruption Ranged Focus-Fire ignores actively firing artillery & only nudges truly stalled units", function()
    local en_hero = make_unit({ uid = 101, x = 0, z = 100, men = 1, init_men = 1, val = 900, is_cmd = true, ai = false, player = true })
    local en_inf  = make_unit({ uid = 102, x = 15, z = 105, men = 90, init_men = 90, val = 800, ai = false, player = true })
    local en_cav  = make_unit({ uid = 103, x = 60, z = 150, men = 45, init_men = 45, is_cav = true, val = 850, ai = false, player = true })

    local ai_arty_active  = make_unit({ uid = 200, x = -20, z = 350, range = 440, ammo = 100, start_ammo = 100, val = 1400, is_arty = true, idle = true })
    local ai_arty_stalled = make_unit({ uid = 201, x = 0, z = 350, range = 440, ammo = 100, start_ammo = 100, val = 1400, is_arty = true, idle = true })
    local ai_gun          = make_unit({ uid = 202, x = 55, z = 255, range = 145, ammo = 20, idle = true })
    local ai_outr         = make_unit({ uid = 203, x = 90, z = 255, range = 130, ammo = 20, is_cav = true, fast_spd = 8.4, idle = true })

    local orders, tick = setup_battle_env({
        a1_units = { en_hero, en_inf, en_cav }, a1_player = true,
        a2_units = { ai_arty_active, ai_arty_stalled, ai_gun, ai_outr }, a2_player = false,
    })
    -- Tick 1..3: active artillery expends ammo each tick; stalled units wait 4 ticks (no premature interruption!)
    tick(1); ai_arty_active._ammo = 24
    tick(1); ai_arty_active._ammo = 23
    tick(1); ai_arty_active._ammo = 22
    assert_true(not has_order(orders, "attack_unit", 201), "Must NOT interrupt artillery before 4 consecutive zero-shot idle ticks")
    tick(1)
    assert_true(not has_order(orders, "attack_unit", 200), "Actively firing artillery already on valid target must NEVER be interrupted")
    assert_true(has_order(orders, "attack_unit", 201, { target = 103, fast = false }), "Truly stalled multi-purpose Hellcannon must focus high-value target in range")
    assert_true(has_order(orders, "attack_unit", 202, { target = 103, fast = false }), "Truly stalled handgunners must focus nearby large cavalry threat in range")
    assert_true(has_order(orders, "attack_unit", 203, { target = 103, fast = true }), "Truly stalled missile cavalry must fire on exposed flank target")
end)

run_test("12. Role-Aware Melee Targeting (Anti-Large -> Cav, Monsters -> Dense Infantry, Hero Wizard never charges)", function()
    local en_inf  = make_unit({ uid = 101, x = 0, z = 100, men = 90, init_men = 90, val = 600, ai = false, player = true })
    local en_cav  = make_unit({ uid = 102, x = 15, z = 110, men = 45, init_men = 45, is_cav = true, val = 700, ai = false, player = true })

    local ai_halb = make_unit({ uid = 201, x = 0, z = 165, is_anti_cav = true, idle = true }) -- closer to en_inf (65m) vs en_cav (57m + large bonus)
    local ai_trol = make_unit({ uid = 202, x = 10, z = 165, men = 12, init_men = 12, idle = true }) -- large monster prefers 90-man infantry block!
    local ai_wiz  = make_unit({ uid = 203, x = 5, z = 165, men = 1, init_men = 1, can_magic = true, idle = true }) -- hero wizard must NOT melee-charge!

    local orders, tick = setup_battle_env({
        a1_units = { en_inf, en_cav }, a1_player = true,
        a2_units = { ai_halb, ai_trol, ai_wiz }, a2_player = false,
    })
    tick(1)
    assert_true(has_order(orders, "attack_unit", 201, { target = 102, fast = true }), "Anti-large infantry should prioritize charging cavalry")
    assert_true(has_order(orders, "attack_unit", 202, { target = 101, fast = true }), "Large monster should prioritize dense multi-model infantry block")
    assert_true(not has_order(orders, "attack_unit", 203), "Fragile hero wizard must NEVER be ordered to melee-charge")
end)

run_test("13. Tactical Spellcaster AI sweeps directional Wind spell down enemy line & aborts on friendly fire", function()
    local en_1 = make_unit({ uid = 101, x = 0,  z = 100, men = 90, init_men = 90, ai = false, player = true })
    local en_2 = make_unit({ uid = 102, x = 30, z = 100, men = 90, init_men = 90, ai = false, player = true })
    local wiz  = make_unit({ uid = 201, x = 15, z = 180, men = 1, init_men = 1, can_magic = true, spells = { "wh_main_spell_fire_the_burning_head", "mod_custom_unknown_spell" } })

    local orders, tick = setup_battle_env({ a1_units = { en_1, en_2 }, a1_player = true, a2_units = { wiz }, a2_player = false, a2_wom = 20 })
    tick(1)
    local found_wind = false
    for i = 1, #orders do
        local o = orders[i]
        if o.op == "cast_ground" and o.uid == 201 and o.key == "wh_main_spell_fire_the_burning_head" then
            assert_true(math.abs(math.abs(o.angle) - 90) < 10, "Wind spell must aim lengthwise (~90 deg) down enemy line, got " .. tostring(o.angle))
            found_wind = true
        end
    end
    assert_true(found_wind, "Fire wizard should cast directional Burning Head down enemy line")

    -- Now put a friendly unit right inside the blast corridor -> MUST NOT cast!
    local ally_blocker = make_unit({ uid = 202, x = 15, z = 100, men = 90, init_men = 90, moving_fast = true })
    local orders2, tick2 = setup_battle_env({ a1_units = { en_1, en_2 }, a1_player = true, a2_units = { wiz, ally_blocker }, a2_player = false, a2_wom = 20 })
    tick2(1)
    assert_true(not has_order(orders2, "cast_ground", 201), "Wind spell MUST abort when friendly infantry is inside blast corridor")
end)

run_test("14. Spellcaster AI drops Comet on pinned blob, snipes Lords with Spirit Leech, and heals wounded allies", function()
    -- A. Comet of Casandora targets pinned 2-unit blob over solo skirmisher
    local en_solo = make_unit({ uid = 101, x = -90, z = 100, men = 20, init_men = 20, moving_fast = true, ai = false, player = true })
    local en_b1   = make_unit({ uid = 102, x = 20,  z = 100, men = 90, init_men = 90, in_melee = true, ai = false, player = true })
    local en_b2   = make_unit({ uid = 103, x = 35,  z = 105, men = 90, init_men = 90, in_melee = true, ai = false, player = true })
    local wiz_h   = make_unit({ uid = 201, x = 20,  z = 240, men = 1, init_men = 1, can_magic = true, spells = { "wh_main_spell_heavens_comet_of_casandora" } })
    local o1, t1 = setup_battle_env({ a1_units = { en_solo, en_b1, en_b2 }, a1_player = true, a2_units = { wiz_h }, a2_player = false, a2_wom = 20 })
    t1(1)
    assert_true(has_order(o1, "cast_ground", 201, { key = "wh_main_spell_heavens_comet_of_casandora", x = 20, z = 100 }), "Comet must target pinned dense blob")

    -- B. Spirit Leech (100m base range) snipes Enemy Lord at 80m instead of 100-man chaff
    local en_lord  = make_unit({ uid = 111, x = 0,  z = 100, men = 1, init_men = 1, is_cmd = true, val = 1600, hp = 0.9, ai = false, player = true })
    local en_chaff = make_unit({ uid = 112, x = 10, z = 120, men = 100, init_men = 100, val = 300, ai = false, player = true })
    local wiz_d    = make_unit({ uid = 211, x = 0,  z = 180, men = 1, init_men = 1, can_magic = true, spells = { "wh_main_spell_death_spirit_leech" } })
    local o2, t2 = setup_battle_env({ a1_units = { en_lord, en_chaff }, a1_player = true, a2_units = { wiz_d }, a2_player = false, a2_wom = 15 })
    t2(1)
    assert_true(has_order(o2, "cast_unit", 211, { key = "wh_main_spell_death_spirit_leech", target = 111 }), "Spirit Leech must snipe single-entity Lord, not chaff")

    -- C. Earth Blood heals wounded ally
    local ally_hurt = make_unit({ uid = 222, x = 0, z = 200, hp = 0.45, val = 1100, moving_fast = true })
    local wiz_l     = make_unit({ uid = 221, x = 0, z = 240, men = 1, init_men = 1, can_magic = true, spells = { "wh_dlc05_spell_life_earth_blood" } })
    local o3, t3 = setup_battle_env({ a1_units = { en_chaff }, a1_player = true, a2_units = { wiz_l, ally_hurt }, a2_player = false, a2_wom = 15 })
    t3(1)
    assert_true(has_order(o3, "cast_ground", 221, { key = "wh_dlc05_spell_life_earth_blood" }) or has_order(o3, "cast_unit", 221, { key = "wh_dlc05_spell_life_earth_blood", target = 222 }), "Earth Blood must heal wounded ally")
end)

run_test("15. 3-Tier Artillery Profiles: Helstorms->Infantry, Cannons->Giants, Hellcannons->Multi-Purpose Elite/Monster", function()
    local en_giant = make_unit({ uid = 101, x = 0,  z = 100, men = 1,   init_men = 1,   val = 1500, ai = false, player = true })
    local en_orcs  = make_unit({ uid = 102, x = 20, z = 105, men = 100, init_men = 100, val = 850,  ai = false, player = true })
    local en_gob   = make_unit({ uid = 103, x = -10,z = 105, men = 120, init_men = 120, val = 300,  ai = false, player = true })

    -- 1. Helstorm (scatter_anti_infantry: high burst ammo=264 @ 480m) -> MUST proactively lock onto 100-man Orcs, never lone Giant/Lord!
    local ai_hel   = make_unit({ uid = 201, x = 0,  z = 350, range = 480, ammo = 264, start_ammo = 264, val = 1200, men = 32, init_men = 32, is_arty = true, idle = false })
    -- 2. Great Cannon (precision_anti_large: low single-shot ammo=88 @ 450m) -> MUST proactively lock onto Giant!
    local ai_can   = make_unit({ uid = 202, x = 20, z = 350, range = 450, ammo = 88,  start_ammo = 88,  val = 850,  men = 32, init_men = 32, is_arty = true, idle = false })
    -- 3. Hellcannon (multi_purpose_ap: elite high-value sv=1400, crew=4) -> Leaves native Fire-at-Will uninterrupted while active!
    local ai_hell1 = make_unit({ uid = 203, x = -20,z = 350, range = 450, ammo = 100, start_ammo = 100, val = 1400, men = 4,  init_men = 4,  is_arty = true, idle = false })

    local orders, tick = setup_battle_env({
        a1_units = { en_giant, en_orcs, en_gob }, a1_player = true,
        a2_units = { ai_hel, ai_can, ai_hell1 }, a2_player = false,
    })
    tick(1)
    assert_true(has_order(orders, "attack_unit", 201, { target = 102, fast = false }), "Helstorm must proactively lock onto dense 100-man Orcs, never lone Lord/Giant")
    assert_true(has_order(orders, "attack_unit", 202, { target = 101, fast = false }), "Great Cannon must proactively lock onto Giant")
    assert_true(not has_order(orders, "attack_unit", 203), "Active multi-purpose Hellcannon must remain uninterrupted on Fire-at-Will")

    -- 4. Verify Great Cannon STILL engages high-threat elite infantry (e.g., Chosen / Black Orcs) when no Giant/Monster is present!
    local en_chosen = make_unit({ uid = 108, x = 25, z = 110, men = 80,  init_men = 80,  val = 1400, ai = false, player = true })
    local en_chaff2 = make_unit({ uid = 109, x = 20, z = 120, men = 120, init_men = 120, val = 300,  ai = false, player = true })
    local ai_can2   = make_unit({ uid = 205, x = 20, z = 350, range = 450, ammo = 88, start_ammo = 88, val = 850, men = 32, init_men = 32, is_arty = true, idle = false })
    local o2, t2 = setup_battle_env({ a1_units = { en_chosen, en_chaff2 }, a1_player = true, a2_units = { ai_can2 }, a2_player = false })
    t2(1)
    assert_true(has_order(o2, "attack_unit", 205, { target = 108, fast = false }), "Great Cannon must lock onto high-threat elite infantry when no monsters/artillery are present")
end)

-- ============================================================================
-- CAMPAIGN AI TESTS (7..10)
-- ============================================================================
print("=== Tier 1B: Strategic Campaign AI, Persistence & Mod-Compat Tests ===")

local function make_zero_list(items)
    return {
        _items = items or {},
        num_items = function(self) return #self._items end,
        item_at = function(self, idx) return self._items[idx + 1] end,
    }
end

local function setup_campaign_env(opts)
    local listeners = {}
    local save_cbs = {}
    local load_cbs = {}
    local saved_store = {}
    local created_invasions = {}
    local released_invasions = {}
    local declared_wars = {}
    local dismantled_buildings = {}
    local cur_turn = opts.turn or 20

    _G.core = {
        add_listener = function(_, name, event, cond, cb)
            listeners[event] = listeners[event] or {}
            listeners[event][#listeners[event] + 1] = { name = name, cond = cond, cb = cb }
        end
    }

    _G.invasion_manager = {
        _invs = {},
        get_invasion = function(self, k) return self._invs[k] end,
        new_invasion_from_existing_force = function(self, k, mf)
            local inv = {
                key = k, cqi = mf:command_queue_index(),
                set_target = function(s, ttype, tgt, owner) s.target_type = ttype; s.target = tgt; s.owner = owner end,
                add_aggro_radius = function(s, r) s.aggro = r end,
                abort_on_target_owner_change = function(s, b) s.abort_chg = b end,
                start_invasion = function(s) s.started = true end,
                release = function(s)
                    released_invasions[#released_invasions + 1] = s.key
                    self._invs[s.key] = nil
                end,
            }
            self._invs[k] = inv
            created_invasions[#created_invasions + 1] = inv
            return inv
        end,
    }

    _G.cm = {
        turn_number = function() return cur_turn end,
        is_multiplayer = function() return opts.is_mp or false end,
        military_force_average_strength = function() return 95 end,
        add_saving_game_callback = function(_, cb) save_cbs[#save_cbs + 1] = cb end,
        add_loading_game_callback = function(_, cb) load_cbs[#load_cbs + 1] = cb end,
        save_named_value = function(_, k, v) saved_store[k] = v end,
        load_named_value = function(_, k, def) return saved_store[k] or def end,
        force_declare_war = function(_, a, b) declared_wars[#declared_wars + 1] = { a = a, b = b } end,
        region_slot_instantly_dismantle_building = function(_, slot)
            dismantled_buildings[#dismantled_buildings + 1] = slot:building():name()
        end,
    }

    _G.get_mct = opts.get_mct
    _G.ModLog = function() end
    _G.out = function() end

    assert(loadfile(CAMPAIGN_SCRIPT))()
    aegis_strategic_campaign_ai()

    return {
        set_turn = function(t) cur_turn = t end,
        fire = function(event, ctx)
            for _, l in ipairs(listeners[event] or {}) do l.cb(ctx) end
        end,
        save = function() for _, cb in ipairs(save_cbs) do cb({}) end end,
        load = function() for _, cb in ipairs(load_cbs) do cb({}) end end,
        saved_store = saved_store,
        created_invasions = created_invasions,
        released_invasions = released_invasions,
        declared_wars = declared_wars,
        dismantled_buildings = dismantled_buildings,
    }
end

local function make_camp_force(cfg)
    local gen = {
        is_null_interface = function() return false end,
        is_besieging = function() return cfg.besieging or false end,
        is_at_sea = function() return false end,
        logical_position_x = function() return cfg.x or 100 end,
        logical_position_y = function() return cfg.y or 100 end,
        command_queue_index = function() return cfg.gen_cqi or cfg.cqi end,
        has_region = function() return cfg.region ~= nil end,
        region = function() return { name = function() return cfg.region end } end,
        faction = function() return { name = function() return cfg.faction end } end,
    }
    return {
        is_null_interface = function() return false end,
        is_armed_citizenry = function() return false end,
        has_general = function() return true end,
        has_garrison_residence = function() return false end,
        force_type = function() return { key = function() return cfg.force_type or "NORMAL" end } end,
        command_queue_index = function() return cfg.cqi end,
        unit_list = function() return { num_items = function() return cfg.units or 18 end } end,
        general_character = function() return gen end,
        active_stance = function() return cfg.stance or "MILITARY_FORCE_ACTIVE_STANCE_TYPE_DEFAULT" end,
    }
end

run_test("7. Homeland-First Idle Mobilizer intercepts intruder before attacking enemy city & ignores Caravans", function()
    local env = setup_campaign_env({ turn = 20, is_mp = true })

    local intruder_force = make_camp_force({ cqi = 999, gen_cqi = 999, faction = "enemy_f", x = 110, y = 110, region = "home_reg_1" })
    local enemy_faction = {
        is_null_interface = function() return false end,
        is_dead = function() return false end,
        name = function() return "enemy_f" end,
        military_force_list = function() return make_zero_list({ intruder_force }) end,
        region_list = function()
            return make_zero_list({{
                is_null_interface = function() return false end,
                is_abandoned = function() return false end,
                name = function() return "enemy_city_1" end,
                settlement = function() return { is_null_interface = function() return false end, logical_position_x = function() return 150 end, logical_position_y = function() return 150 end } end,
            }})
        end,
    }

    local normal_idle  = make_camp_force({ cqi = 501, x = 100, y = 100, units = 18, force_type = "NORMAL" })
    local caravan_idle = make_camp_force({ cqi = 502, x = 100, y = 100, units = 18, force_type = "CARAVAN" })

    local ai_faction = {
        is_null_interface = function() return false end,
        is_human = function() return false end,
        is_dead = function() return false end,
        is_rebel = function() return false end,
        is_quest_battle_faction = function() return false end,
        name = function() return "ai_emp" end,
        factions_at_war_with = function() return make_zero_list({ enemy_faction }) end,
        military_force_list = function() return make_zero_list({ normal_idle, caravan_idle }) end,
        region_list = function() return make_zero_list({{ is_null_interface = function() return false end, name = function() return "home_reg_1" end }}) end,
    }

    -- 3 turn ticks at same position (turn 20 -> idle=0, turn 21 -> idle=1, turn 22 -> idle=2 -> MOBILIZE!)
    env.fire("FactionTurnStart", { faction = function() return ai_faction end })
    env.set_turn(21); env.fire("FactionTurnStart", { faction = function() return ai_faction end })
    env.set_turn(22); env.fire("FactionTurnStart", { faction = function() return ai_faction end })

    assert_true(#env.created_invasions == 1, "Only the NORMAL army should mobilize; CARAVAN must be excluded")
    assert_true(env.created_invasions[1].target_type == "CHARACTER" and env.created_invasions[1].target == 999, "Must prioritize homeland intruder CHARACTER first")

    -- Test Save/Load persistence & automatic release after 6 turns (turn 28)
    env.save()
    assert_true(env.saved_store["aegis_active_mobilizations"]["aegis_mob_501"].expires_turn == 28, "Mobilization expiry must persist in savegame")
    env.load()
    env.set_turn(28)
    env.fire("FactionTurnStart", { faction = function() return ai_faction end })
    assert_true(#env.released_invasions == 1 and env.released_invasions[1] == "aegis_mob_501", "Expired mobilization must auto-release back to CAI on turn 28")
end)

run_test("8. Safe Growth Dismantler fires ONLY at T5 capital + T3 minors & preserves hybrid/WoC buildings", function()
    local env = setup_campaign_env({ turn = 40 })

    local function make_region(is_cap, p_lvl, slot_blds, owner_obj, prov_ref)
        local p_slot = { has_building = function() return true end, building = function() return { building_level = function() return p_lvl end } end }
        local slots = {}
        for _, bn in ipairs(slot_blds) do
            slots[#slots + 1] = {
                has_building = function() return true end,
                type = function() return "secondary" end,
                building = function() return { name = function() return bn end } end,
            }
        end
        return {
            is_null_interface = function() return false end,
            is_abandoned = function() return false end,
            is_province_capital = function() return is_cap end,
            owning_faction = function() return owner_obj end,
            province = function() return prov_ref end,
            settlement = function()
                return {
                    is_null_interface = function() return false end,
                    primary_slot = function() return p_slot end,
                    slot_list = function() return make_zero_list(slots) end,
                }
            end,
        }
    end

    local owner_hef = { is_null_interface = function() return false end, is_human = function() return false end, subculture = function() return "wh2_main_sc_hef_high_elves" end, command_queue_index = function() return 7 end }
    local prov = { key = function() return "eataine" end, is_null_interface = function() return false end }
    local r_cap = make_region(true, 5, { "wh2_main_hef_growth_3", "wh_main_brt_farm_3" }, owner_hef, prov)
    local r_min_t2 = make_region(false, 2, { "wh2_main_hef_growth_2" }, owner_hef, prov)
    prov.regions = function() return make_zero_list({ r_cap, r_min_t2 }) end

    local ctx = {
        building = function()
            return {
                is_null_interface = function() return false end,
                slot = function() return { is_null_interface = function() return false end, type = function() return "primary" end } end,
                building_level = function() return 5 end,
                region = function() return r_cap end,
            }
        end
    }
    -- Minor still T2 -> MUST NOT dismantle!
    env.fire("BuildingCompleted", ctx)
    assert_true(#env.dismantled_buildings == 0, "Must not dismantle growth while a minor settlement is still T2")

    -- Upgrade minor to T3 -> MUST dismantle pure wh2_main_hef_growth_* ONLY, NOT wh_main_brt_farm_3 or modded landmarks!
    local r_min_t3 = make_region(false, 3, { "wh2_main_hef_growth_2", "wh2_main_hef_growth_landmark_special_3" }, owner_hef, prov)
    prov.regions = function() return make_zero_list({ r_cap, r_min_t3 }) end
    env.fire("BuildingCompleted", ctx)
    assert_true(#env.dismantled_buildings == 2, "Should dismantle exactly the 2 pure-growth buildings and preserve hybrid farm & modded landmark")
    assert_true(env.dismantled_buildings[1] == "wh2_main_hef_growth_3" and env.dismantled_buildings[2] == "wh2_main_hef_growth_2", "Wrong building dismantled")
end)

run_test("9. Conservative Stagnation Diplomacy triggers only Turn 25+ with 2 idle armies & attitude <= -80", function()
    local env = setup_campaign_env({ turn = 26 })
    local f1 = make_camp_force({ cqi = 601, x = 50, y = 50, units = 18 })
    local f2 = make_camp_force({ cqi = 602, x = 55, y = 55, units = 18 })

    local hated_neighbor = {
        is_null_interface = function() return false end, is_dead = function() return false end,
        is_rebel = function() return false end, is_quest_battle_faction = function() return false end,
        is_vassal_of = function() return false end,
        name = function() return "hated_orc" end,
    }
    local ai_dwf = {
        is_null_interface = function() return false end, is_human = function() return false end,
        is_dead = function() return false end, is_rebel = function() return false end,
        is_quest_battle_faction = function() return false end,
        name = function() return "ai_dwf" end,
        factions_at_war_with = function() return make_zero_list({}) end,
        military_force_list = function() return make_zero_list({ f1, f2 }) end,
        factions_met = function() return make_zero_list({ hated_neighbor }) end,
        allied_with = function() return false end,
        is_vassal_of = function() return false end,
        at_war_with = function() return false end,
        has_non_aggression_pact_with = function() return false end,
        borders_faction = function() return true end,
        diplomatic_attitude_towards = function() return -110 end,
    }

    -- 2 turns to become idle + 3 peaceful idle turns = turn 30 triggers war
    for t = 26, 30 do
        env.set_turn(t)
        env.fire("FactionTurnStart", { faction = function() return ai_dwf end })
    end
    assert_true(#env.declared_wars == 1 and env.declared_wars[1].b == "hated_orc", "Idle peaceful faction should declare war on bordering hated neighbor after 3 stagnant turns")
end)

print(string.format("\nTier 1 Summary: %d PASSED, %d FAILED", passed, failed))
if failed > 0 then os.exit(1) end
