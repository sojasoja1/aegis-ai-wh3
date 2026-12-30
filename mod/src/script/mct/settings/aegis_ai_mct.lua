--------------------------------------------------------------------------------
-- Aegis AI: Optional Mod Configuration Tool (MCT v0.9+) Settings
-- Location: script/mct/settings/aegis_ai_mct.lua
-- Safely no-ops if MCT is not installed.
--------------------------------------------------------------------------------

if not get_mct then return end

local mct = get_mct()
if not mct then return end

local mod = mct:register_mod("aegis_ai_rework")
mod:set_title("aegis_mct_title", true)
mod:set_author("Aegis AI Project")
mod:set_description("aegis_mct_description", true)

-- Section 1: Battle AI
local sec_battle = mod:add_new_section("aegis_sec_battle")
sec_battle:set_localised_text("aegis_sec_battle_title", true)

local function add_toggle(key, section_key, default_val)
    local opt = mod:add_new_option(key, "checkbox")
    opt:set_text(key .. "_text", true)
    opt:set_tooltip_text(key .. "_tooltip", true)
    opt:set_default_value(default_val)
    opt:set_assigned_section(section_key)
    return opt
end

add_toggle("aegis_enable_battle_ai", "aegis_sec_battle", true)
add_toggle("aegis_enable_ranged_disadvantage", "aegis_sec_battle", true)
add_toggle("aegis_enable_decisive_charges", "aegis_sec_battle", true)
add_toggle("aegis_enable_siege_momentum", "aegis_sec_battle", true)
add_toggle("aegis_enable_backline_defense", "aegis_sec_battle", true)
add_toggle("aegis_enable_spellcaster_ai", "aegis_sec_battle", true)
add_toggle("aegis_enable_lord_safety", "aegis_sec_battle", true)

-- Section 2: Campaign AI
local sec_camp = mod:add_new_section("aegis_sec_campaign")
sec_camp:set_localised_text("aegis_sec_campaign_title", true)

add_toggle("aegis_enable_idle_mobilizer", "aegis_sec_campaign", true)
add_toggle("aegis_enable_growth_dismantle", "aegis_sec_campaign", true)
add_toggle("aegis_enable_stagnation_wars", "aegis_sec_campaign", true)

-- Section 3: Diagnostics
local sec_diag = mod:add_new_section("aegis_sec_diag")
sec_diag:set_localised_text("aegis_sec_diag_title", true)
add_toggle("aegis_debug_logging", "aegis_sec_diag", false)
