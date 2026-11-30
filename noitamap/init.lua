-- TODO: Uncomment when the PR to Streamer Wands mod is merged
-- If the Streamer Wands mod is enabled, then do nothing at all, thanks Dexter
-- if ModIsEnabled("streamer_wands") or ModIsEnabled("Streamer Wands") then return end
dofile("data/scripts/game_helpers.lua")
dofile_once("data/scripts/lib/utilities.lua")
dofile_once("data/scripts/lib/coroutines.lua")
dofile_once("data/scripts/debug/keycodes.lua")
dofile("data/scripts/lib/mod_settings.lua")

-- Register custom audio bank
ModRegisterAudioEventMappings("mods/noitamap/files/audio/GUIDs.txt")

-- "Play" empty sound so the custom soundbank sounds work
GamePlaySound("mods/noitamap/files/audio/noitamap.bank", "noitamap/dummy_sound", 0, 0)

-- Browser opening snippet provided by Dexter
local ffi = require("ffi")
local shell32 = ffi.load("Shell32.dll")

ffi.cdef([[
typedef void* HANDLE;
typedef HANDLE HINSTANCE;
typedef HANDLE HWND;
typedef char CHAR;
typedef const CHAR *LPCSTR;
typedef int INT;

HINSTANCE ShellExecuteA(
  /* in, optional */ HWND   hwnd,
  /* in, optional */ LPCSTR lpOperation,
  /* in */           LPCSTR lpFile,
  /* in, optional */ LPCSTR lpParameters,
  /* in, optional */ LPCSTR lpDirectory,
  /* in */           INT    nShowCmd
);
]])

-- Executes launching command
function win32_open(path)
    local SHOWNORMAL = 1
    shell32.ShellExecuteA(nil, "open", path, nil, nil, SHOWNORMAL)
end

-- Candidate exe paths to try per browser preference. We try short names
-- first (resolved via Windows App Paths registry / PATH); if that fails
-- we fall through to common install locations. This catches things like
-- Firefox Developer Edition / Nightly, which don't register firefox.exe
-- in App Paths. Paths are built from env vars so non-C-drive Windows
-- installs and per-user (LOCALAPPDATA) installs are picked up. The final
-- fallback in open_url is the OS URL handler.
local PF = os.getenv("ProgramFiles") or "C:\\Program Files"
local PFX86 = os.getenv("ProgramFiles(x86)") or "C:\\Program Files (x86)"
local LA = os.getenv("LOCALAPPDATA") or ""

local BROWSER_PATHS = {
    chrome = {"chrome.exe", PF .. "\\Google\\Chrome\\Application\\chrome.exe",
              PFX86 .. "\\Google\\Chrome\\Application\\chrome.exe", LA .. "\\Google\\Chrome\\Application\\chrome.exe"},
    brave = {"brave.exe", PF .. "\\BraveSoftware\\Brave-Browser\\Application\\brave.exe",
             PFX86 .. "\\BraveSoftware\\Brave-Browser\\Application\\brave.exe",
             LA .. "\\BraveSoftware\\Brave-Browser\\Application\\brave.exe"},
    msedge = {"msedge.exe", PFX86 .. "\\Microsoft\\Edge\\Application\\msedge.exe",
              PF .. "\\Microsoft\\Edge\\Application\\msedge.exe"},
    firefox = {"firefox.exe", PF .. "\\Mozilla Firefox\\firefox.exe", PFX86 .. "\\Mozilla Firefox\\firefox.exe",
               PF .. "\\Firefox Developer Edition\\firefox.exe", PF .. "\\Firefox Nightly\\firefox.exe"}
}

function get_browser_candidates()
    local pref = ModSettingGet("noitamap.BROWSER")
    if pref == nil or pref == "" or pref == "default" then
        return nil
    end
    if pref == "custom" then
        local custom = ModSettingGet("noitamap.BROWSER_CUSTOM_PATH")
        if custom == nil or custom == "" then
            return nil
        end
        return {custom}
    end
    return BROWSER_PATHS[pref]
end

function open_url(url)
    local SHOWNORMAL = 1
    local candidates = get_browser_candidates()
    if candidates ~= nil then
        for _, exe in ipairs(candidates) do
            local hinst = shell32.ShellExecuteA(nil, "open", exe, '"' .. url .. '"', nil, SHOWNORMAL)
            local code = tonumber(ffi.cast("intptr_t", hinst))
            if code > 32 then
                return true
            end
        end
        -- every candidate failed - fall through to OS URL handler so the
        -- map still opens (Proton/Wine path; or a Windows machine without
        -- the chosen browser installed).
    end
    local hinst = shell32.ShellExecuteA(nil, "open", url, nil, nil, SHOWNORMAL)
    return tonumber(ffi.cast("intptr_t", hinst)) > 32
end

function launch_browser()
    local currentMapPos, reason = construct_url()
    if currentMapPos == nil then
        GamePrint(reason or "Noitamap: the current world seed is not available yet.")
    elseif not open_url(currentMapPos) then
        GamePrint("Noitamap: could not open a browser. Check the mod's browser setting.")
    end
end

function play_voiceline()
    local is_voiceline_enabled = ModSettingGet("noitamap.PLAY_MAP_OPENING_SOUND")
    local play_spicy_sound = ModSettingGet("noitamap.PLAY_SPICY_SOUND")
    if is_voiceline_enabled ~= false then
        local sound_path = "noitamap/what"
        if play_spicy_sound then
            sound_path = "noitamap/where"
        end
        GamePlaySound("mods/noitamap/files/audio/noitamap.bank", sound_path, get_player_or_camera_pos())
    end
end

-- Getting player entity, should work even the player is polymorphed, thanks Dexter
function get_player()
    local player = EntityGetWithTag("player_unit")[1] or EntityGetWithTag("polymorphed_player")[1] or nil
    if player ~= nil then
        return player
    end
end

-- Fallback to getting camera coordinates in case the player died
function get_current_camera_pos()
    local cam_x, cam_y = GameGetCameraPos()
    cam_x = math.floor(cam_x)
    cam_y = math.floor(cam_y)
    return cam_x, cam_y
end

-- Determine in which // world the player is
function get_current_pw()
    local ourPlayer = get_player()
    local pos_x, pos_y = 0, 0
    if ourPlayer then
        pos_x, pos_y = EntityGetTransform(ourPlayer)
    else
        pos_x, pos_y = get_current_camera_pos()
    end
    local pw = GetParallelWorldPosition(pos_x, pos_y)
    return pw
end

-- Current in-game coordinates
function get_player_or_camera_pos()
    local ourPlayer = get_player()
    local pos_x, pos_y = 0, 0
    if ourPlayer then
        pos_x, pos_y = EntityGetTransform(ourPlayer)
    else
        pos_x, pos_y = get_current_camera_pos()
    end
    return pos_x, pos_y
end

-- Canonical ordered list of telescope unlock keys.
-- Order MUST match the JS side (noitamap/src/unlocks.ts UNLOCK_KEYS).
local UNLOCK_KEYS = {"sea_lava", "crumbling_earth", "cloud_thunder", "nuke", "bomb_holy", "necromancy",
                     "material_cement", "firework", "exploding_deer", "spiral_shot", "tentacle", "sea_mimic",
                     "touch_grass", "cessation", "piss", "kantele", "ocarina", "musicbox", "alchemy", "everything",
                     "divide", "bomb_holy_giga", "nukegiga", "mestari", "duplicate", "pyramid", "dragon", "rain",
                     "polymorph", "paint", "maths", "funky", "fish", "homing_wand", "black_hole", "rainbow_trail",
                     "destruction"}

-- base64url alphabet
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"

-- Collect unlocks from persistent flags and encode as base64url bitfield.
function get_unlocks_param()
    -- Build byte array from bitfield
    local byte_count = math.ceil(#UNLOCK_KEYS / 8)
    local bytes = {}
    for i = 1, byte_count do
        bytes[i] = 0
    end

    for i, key in ipairs(UNLOCK_KEYS) do
        local flag = "card_unlocked_" .. key
        if HasFlagPersistent(flag) then
            local byte_idx = math.floor((i - 1) / 8) + 1
            local bit_pos = (i - 1) % 8
            bytes[byte_idx] = bytes[byte_idx] + (2 ^ bit_pos)
        end
    end

    -- base64url encode (no padding)
    local result = {}
    local i = 1
    while i <= #bytes do
        local b1 = bytes[i] or 0
        local b2 = bytes[i + 1] or 0
        local b3 = bytes[i + 2] or 0

        local n = b1 * 65536 + b2 * 256 + b3

        local c1 = math.floor(n / 262144) % 64
        local c2 = math.floor(n / 4096) % 64
        local c3 = math.floor(n / 64) % 64
        local c4 = n % 64

        result[#result + 1] = B64:sub(c1 + 1, c1 + 1)
        result[#result + 1] = B64:sub(c2 + 1, c2 + 1)

        if i + 1 <= #bytes then
            result[#result + 1] = B64:sub(c3 + 1, c3 + 1)
        end
        if i + 2 <= #bytes then
            result[#result + 1] = B64:sub(c4 + 1, c4 + 1)
        end

        i = i + 3
    end

    return table.concat(result)
end

-- Achievement-pillar flags (data/scripts/biomes/mountain_tree.lua spawn_pillars,
-- read from persistent/flags). SEPARATE channel from get_unlocks_param: that one
-- (&u=) is the spell-availability set used for map generation; this one (&p=)
-- is the player's real achievement-pillar completion so the map renders unlocked
-- segments in colour and locked ones desaturated.
--
-- Order here is irrelevant: both sides sort alphabetically before packing, so
-- bit positions match noitamap/src/pillars-unlocks.ts PILLAR_FLAG_ORDER. When
-- the flag set changes, update BOTH lists and bump PILLAR_UNLOCK_VERSION on BOTH
-- sides (a stale &p= with a mismatched version prefix is ignored by the map).
local PILLAR_UNLOCK_VERSION = "1"
local PILLAR_FLAGS = {"misc_chest_rain", "misc_util_rain", "misc_worm_rain", "misc_greed_rain", "misc_altar_tablet",
                      "misc_mimic_potion_rain", "misc_monk_bots", "misc_sun_effect", "misc_darksun_effect",
                      "secret_tower", "player_status_ghostly", "player_status_ratty", "player_status_funky",
                      "player_status_lukky", "player_status_halo", "essence_fire", "essence_water", "essence_laser",
                      "essence_air", "essence_alcohol", "secret_moon", "secret_moon2", "special_mood", "secret_dmoon",
                      "dead_mood", "secret_sun_collision", "secret_darksun_collision", "progress_ending0",
                      "progress_ending1_toxic", "progress_ending1_gold", "progress_ending2",
                      "progress_newgameplusplus3", "progress_nightmare", "miniboss_dragon", "miniboss_limbs",
                      "miniboss_meat", "miniboss_ghost", "miniboss_pit", "miniboss_alchemist", "miniboss_robot",
                      "miniboss_wizard", "miniboss_maggot", "miniboss_fish", "miniboss_islandspirit",
                      "miniboss_threelk", "miniboss_gate_monsters", "final_secret_orb3", "miniboss_sky",
                      "boss_centipede", "progress_orb_1", "progress_orb_evil", "progress_orb_all", "progress_pacifist",
                      "progress_nogold", "progress_clock", "progress_minit", "progress_nohit", "progress_sun",
                      "progress_darksun", "progress_sunkill", "secret_supernova", "secret_greed", "final_secret_orb",
                      "final_secret_orb2", "secret_chest_dark", "secret_chest_light", "card_unlocked_everything",
                      "card_unlocked_divide", "secret_fruit", "secret_allessences", "secret_meditation",
                      "secret_buried_eye", "secret_hourglass", "progress_hut_a", "progress_hut_b", "secret_null"}

-- Collect set pillar flags and encode as "<version>.<base64url bitfield>".
function get_pillar_flags_param()
    -- Sort a copy so bit order matches the JS side regardless of list order.
    local keys = {}
    for _, f in ipairs(PILLAR_FLAGS) do
        keys[#keys + 1] = f
    end
    table.sort(keys)

    local byte_count = math.ceil(#keys / 8)
    local bytes = {}
    for i = 1, byte_count do
        bytes[i] = 0
    end

    for i, key in ipairs(keys) do
        if HasFlagPersistent(key) then
            local byte_idx = math.floor((i - 1) / 8) + 1
            local bit_pos = (i - 1) % 8
            bytes[byte_idx] = bytes[byte_idx] + (2 ^ bit_pos)
        end
    end

    -- base64url encode (no padding) -- identical scheme to get_unlocks_param
    local result = {}
    local i = 1
    while i <= #bytes do
        local b1 = bytes[i] or 0
        local b2 = bytes[i + 1] or 0
        local b3 = bytes[i + 2] or 0

        local n = b1 * 65536 + b2 * 256 + b3

        local c1 = math.floor(n / 262144) % 64
        local c2 = math.floor(n / 4096) % 64
        local c3 = math.floor(n / 64) % 64
        local c4 = n % 64

        result[#result + 1] = B64:sub(c1 + 1, c1 + 1)
        result[#result + 1] = B64:sub(c2 + 1, c2 + 1)

        if i + 1 <= #bytes then
            result[#result + 1] = B64:sub(c3 + 1, c3 + 1)
        end
        if i + 2 <= #bytes then
            result[#result + 1] = B64:sub(c4 + 1, c4 + 1)
        end

        i = i + 3
    end

    return PILLAR_UNLOCK_VERSION .. "." .. table.concat(result)
end

-- Persistent Moon replacements, independent of spell and achievement unlocks.
-- Bit order matches noitamap/src/sun-unlocks.ts. Always include zero so a fresh
-- run/save cannot inherit Sun state from a previously opened map.
function get_sun_flags_param()
    local mask = 0
    if HasFlagPersistent("moon_is_sun") then mask = mask + 1 end
    if HasFlagPersistent("darkmoon_is_darksun") then mask = mask + 2 end
    return tostring(mask)
end

local function map_website()
    local host = ModSettingGet("noitamap.MAP_WEBSITE")
    if host == nil or host == "" then return "dynamic-map.noitamap.com" end
    return host
end

-- Return the map key and, only for Dynamic NG+, the actual run level.
function get_map_url_param(host)
    local classic = (host or map_website()) == "noitamap.com"
    local level = tonumber(SessionNumbersGetValue("NEW_GAME_PLUS_COUNT")) or 0
    if ModIsEnabled("Nightmare") or ModIsEnabled("nightmare") then
        return classic and "nightmare-main-branch" or "nightmare-dynamic-main-branch"
    elseif ModIsEnabled("Apotheosis") or ModIsEnabled("apotheosis") then
        if level >= 1 then return "apotheosis-new-game-plus" end
        return "apotheosis-beta-branch"
    elseif ModIsEnabled("Noitavania") or ModIsEnabled("noitavania") then
        if level >= 1 then return "noitavania-new-game-plus" end
        return "noitavania"
    elseif ModIsEnabled("biome-plus") or ModIsEnabled("Alternate Biomes") then
        return "alternate-biomes"
    elseif level >= 1 then
        if classic then return "new-game-plus-main-branch" end
        return "new-game-plus-dynamic-main-branch", level
    end
    return classic and "regular-main-branch" or "dynamic-main-branch"
end

function construct_url()
    local host = map_website()
    local map, level = get_map_url_param(host)
    if level and (level > 28 or level ~= math.floor(level)) then
        return nil, "Noitamap: the dynamic map supports NG+ levels 1 to 28."
    end

    local pos_x, pos_y = get_player_or_camera_pos()
    local pw = GetParallelWorldPosition(pos_x, pos_y)
    local columns = BiomeMapGetSize and BiomeMapGetSize()
    if type(columns) ~= "number" or columns <= 0 then
        if map:find("apotheosis", 1, true) or map:find("noitavania", 1, true) then
            columns = 100
        elseif map:find("nightmare", 1, true) or map:find("new-game-plus", 1, true) then
            columns = 64
        else
            columns = 70
        end
    end
    local shown_pw = math.max(-1, math.min(1, pw))
    local x = math.floor(pos_x - (pw - shown_pw) * columns * 512)
    local scheme = host:match("^localhost[:/]") and "http://" or "https://"
    local url = scheme .. host .. "/?x=" .. tostring(x) .. "&y=" .. tostring(math.floor(pos_y))
    if host == "noitamap.com" then
        return url .. "&zoom=930&map=" .. map .. "&src=mod"
    end

    url = url .. "&z=930&m=" .. map .. "&src=mod"
    if map == "dynamic-main-branch" or map == "nightmare-dynamic-main-branch" or level then
        local seed = tonumber(StatsGetValue("world_seed")) or current_world_seed
        if seed == nil or seed < 0 or seed > 4294967295 or seed ~= math.floor(seed) then return nil end
        url = url .. "&se=" .. string.format("%.0f", seed)
        if level then url = url .. "&ng=" .. tostring(level) end
        url = url .. "&u=" .. get_unlocks_param() .. "&p=" .. get_pillar_flags_param() .. "&sun=" .. get_sun_flags_param()
    end
    return url
end

function OnPlayerSpawned(player_entity)
    -- Capture the world seed so we can pass it to the map URL
    current_world_seed = tonumber(StatsGetValue("world_seed"))

    -- "Play" empty sound so the custom soundbank sounds work
    GamePlaySound("mods/noitamap/files/audio/noitamap.bank", "noitamap/dummy_sound", 0, 0)
end

-- Handling enabled mod settings and the map open command
function OnWorldPostUpdate()
    if not InputIsKeyJustDown(16) then
        return
    end

    local map_enabled = ModSettingGet("noitamap.MAP_OPENING_ENABLED")
    local sound_enabled = ModSettingGet("noitamap.PLAY_MAP_OPENING_SOUND")

    -- Default to true when settings haven't been initialized yet
    if map_enabled == nil then
        map_enabled = true
    end
    if sound_enabled == nil then
        sound_enabled = true
    end

    if map_enabled then
        if sound_enabled then
            play_voiceline()
            launch_browser()
        else
            launch_browser()
        end
    elseif sound_enabled then
        play_voiceline()
    end
    -- Debug: show full URL on screen if N has been pressed
    -- if InputIsKeyJustDown(17) then
    --     GamePrintImportant(tostring(construct_url()))
    -- end
    -- Debug: show current PW
    -- if InputIsKeyJustDown(18) then
    --     GamePrintImportant(tostring(get_current_pw()))
    -- end
end

-- Required to have async() working
function OnWorldPreUpdate()
    wake_up_waiting_threads(1)
end
