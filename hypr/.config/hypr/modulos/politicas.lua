-- Motor puro: sin IPC ni archivos; probado con Lua fuera del compositor.
local M = {}
M.perfiles = { cristal = true, lectura = true, minimo = true, rendimiento = true }
-- Ventanas que activan el modo juego automático: Roblox (Sober), los juegos de Steam (Proton: steam_app_<id>)
-- y los que van dentro de gamescope (FSR, scripts/juego-fsr.sh). También Wine: sus ventanas X11 llevan
-- de class el ejecutable («juego.exe»), y Heroic (Epic/GOG) marca el proceso con HEROIC_APP_NAME
-- (con GE-Proton vía umu la class puede ser «steam_app_default»).
local EMULADORES = {
    lutris = true, retroarch = true, rpcs3 = true, pcsx2 = true, ["pcsx2-qt"] = true,
    ["dolphin-emu"] = true, ppsspp = true, ppssppsdl = true, cemu = true,
    prismlauncher = true, ["org.prismlauncher.prismlauncher"] = true,
    ryujinx = true, yuzu = true, suyu = true, citra = true, azahar = true,
    duckstation = true, melonds = true, mgba = true, xemu = true,
    ["osu!"] = true, minecraft = true, ddnet = true,
}
function M.es_juego(clase, entorno)
    local c = type(clase) == "string" and clase:lower() or nil
    return (c ~= nil and (c == "org.vinegarhq.sober" or c == "gamescope" or c == "gamescope-wl"
            or EMULADORES[c] == true
            or c:match("^steam_app_%d+$") ~= nil
            or c == "steam_app_default" or c:match("^[^/]+%.exe$") ~= nil))
        or (type(entorno) == "string" and (entorno:find("libgamemodeauto", 1, true) ~= nil
            or ("\0" .. entorno):match("%zSteamAppId=[1-9]%d*%z") ~= nil
            or ("\0" .. entorno):match("%zSteamGameId=[1-9]%d*%z") ~= nil
            or ("\0" .. entorno):match("%zSTEAM_COMPAT_APP_ID=[1-9]%d*%z") ~= nil
            or ("\0" .. entorno):match("%zHEROIC_APP_NAME=[^%z]") ~= nil
            or ("\0" .. entorno):match("%zLUTRIS_GAME_UUID=[^%z]") ~= nil))
end
M.base = {
    general = { gaps_in = 5, gaps_out = { top = 6, right = 8, bottom = 8, left = 8 }, border_size = 1 },
    render = { direct_scanout = 2 }, -- auto para ventanas con content = "game"
    animations = { enabled = true },
    -- Cursor: que no estorbe al escribir ni al leer (se esconde al teclear y tras 5 s quieto)
    cursor = { hide_on_key_press = true, inactive_timeout = 5 },
    decoration = {
        -- Ventanas de trabajo 100% sólidas: la translucidez es para Quickshell, Fuzzel y (en Capa 4) Kitty
        rounding = 10, active_opacity = 1.0, inactive_opacity = 1.0,
        shadow = { enabled = true }, blur = { enabled = true },
        -- Modo zen: durante una sesión de concentración, las ventanas que no usas se atenúan
        dim_inactive = false, dim_strength = 0.22,
    },
}
local function copiar(t)
    local r = {}
    for k, v in pairs(t) do r[k] = type(v) == "table" and copiar(v) or v end
    return r
end
function M.resolver(e)
    local c = copiar(M.base)
    local perfil = M.perfiles[e.perfil] and e.perfil or "cristal"
    local juego = e.juego == "si" or (e.juego ~= "no" and e.juego_auto == true)
    if perfil ~= "cristal" then
        c.decoration.active_opacity = 1
        c.decoration.inactive_opacity = 1
        c.decoration.blur.enabled = false
    end
    if perfil == "minimo" or perfil == "rendimiento" or juego then
        c.animations.enabled = false
        c.decoration.shadow.enabled = false
        c.decoration.blur.enabled = false
        c.decoration.active_opacity = 1
        c.decoration.inactive_opacity = 1
        c.decoration.rounding = 0
    end
    if juego then
        -- En juegos el ratón es del juego: esconderlo al pulsar Shift rompe el shift lock de Roblox
        c.cursor.hide_on_key_press = false
        c.cursor.inactive_timeout = 0
        -- Activa direct scanout también en juegos forzados manualmente (SUPER+SHIFT+G)
        c.render.direct_scanout = 1
    end
    if perfil == "rendimiento" or juego then
        c.general.gaps_in = 0
        c.general.gaps_out = 0
        c.general.border_size = 1
    end
    if e.concentracion and not juego then
        c.decoration.dim_inactive = true
    end
    if e.bateria then
        c.decoration.blur.enabled = false
        c.decoration.shadow.enabled = false
    end
    return {
        config = c, juego = juego,
        no_molestar = juego or e.presentacion == true or e.concentracion == true or e.privacidad == true or e.reunion == true,
    }
end
return M
