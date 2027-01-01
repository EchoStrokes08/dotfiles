-- Modo presentación: al conectar un proyector, TV o monitor (HDMI/USB-C) aparece un menú
--   Duplicar · Extender a la derecha · Solo la externa · Solo el portátil
-- y se activa No molestar (que no salgan notificaciones delante de la clase). Al desconectarlo,
-- todo vuelve: pantalla del portátil encendida y No molestar apagado.
--   SUPER+ALT+P       volver a abrir el menú (con algo conectado)
--   hyprctl dispatch 'pantalla.duplicar("HDMI-A-1") or hl.dsp.no_op()'   (también extender / solo_externa / solo_portatil)
-- Probar sin cables:  hyprctl output create headless   (crea una pantalla falsa; quitarla: hyprctl output remove HEADLESS-2)
local p   = require("modulos.programas")
local INTERNA = "eDP-1"
local PERFILES_MON = os.getenv("HOME") .. "/.local/state/hypr-monitores.conf"

local function clave_monitor(nombre)
    local desc = nombre
    for _, m in ipairs(hl.get_monitors()) do
        if m.name == nombre and m.description and m.description ~= "" then
            desc = m.description
            break
        end
    end
    return tostring(desc):gsub("[^%w._-]", "_")
end

local function leer_perfiles()
    local res = {}
    local f = io.open(PERFILES_MON, "r")
    if not f then return res end
    for l in f:lines() do
        local k, v = l:match("^([^=]+)=([%w_]+)$")
        if k and v then res[k] = v end
    end
    f:close()
    return res
end

local function guardar_perfil(nombre, modo)
    local res = leer_perfiles()
    res[clave_monitor(nombre)] = modo
    local f = io.open(PERFILES_MON .. ".tmp", "w")
    if not f then return end
    for k, v in pairs(res) do f:write(k .. "=" .. v .. "\n") end
    f:close()
    os.rename(PERFILES_MON .. ".tmp", PERFILES_MON)
end

local function externa()   -- el primer monitor que no es el del portátil
    for _, m in ipairs(hl.get_monitors()) do
        if m.name ~= INTERNA then return m.name end
    end
end

-- OJO: hl.monitor COMBINA con la regla anterior de esa salida (no la sustituye). Por eso cada opción
-- dice explícitamente mirror = "" y disabled = false: si no, un «duplicar» o «solo la externa» de antes
-- se quedaría pegado.
local function interna_encendida()
    hl.monitor({ output = INTERNA, mode = "preferred", position = "0x0", scale = "auto", mirror = "", disabled = false })
end

local pantalla = {}
local ETIQUETA = { duplicar = "Duplicar", extender = "Extender", solo_externa = "Solo externa", solo_portatil = "Solo portátil" }
function pantalla.duplicar(nombre, sin_guardar)
    nombre = nombre or externa(); if not nombre then return end
    interna_encendida()
    hl.monitor({ output = nombre, mode = "preferred", position = "auto", scale = "auto", mirror = INTERNA, disabled = false })
    if not sin_guardar then guardar_perfil(nombre, "duplicar") end
end
function pantalla.extender(nombre, sin_guardar)
    nombre = nombre or externa(); if not nombre then return end
    interna_encendida()
    hl.monitor({ output = nombre, mode = "preferred", position = "auto-right", scale = "auto", mirror = "", disabled = false })
    if not sin_guardar then guardar_perfil(nombre, "extender") end
end
function pantalla.solo_externa(nombre, sin_guardar)
    nombre = nombre or externa(); if not nombre then return end
    hl.monitor({ output = nombre, mode = "preferred", position = "0x0", scale = "auto", mirror = "", disabled = false })
    hl.monitor({ output = INTERNA, mirror = "", disabled = true })
    if not sin_guardar then guardar_perfil(nombre, "solo_externa") end
end
function pantalla.solo_portatil(nombre, sin_guardar)
    nombre = nombre or externa(); if not nombre then return end
    interna_encendida()
    hl.monitor({ output = nombre, mirror = "", disabled = true })
    if not sin_guardar then guardar_perfil(nombre, "solo_portatil") end
end
function pantalla.menu(nombre)
    nombre = nombre or externa()
    if not nombre then
        hl.exec_cmd("notify-send -a Pantallas 'No hay ninguna pantalla externa conectada'")
        return
    end
    hl.exec_cmd("qs ipc call menu pantalla " .. nombre)
end
_G.pantalla = pantalla

hl.bind(p.mainMod .. " + ALT + P", function() pantalla.menu() end)

hl.on("monitor.added", function(m)
    if not m or m.name == INTERNA then return end
    require("modulos.escritorio").motivo("presentacion", true)
    local guardado = leer_perfiles()[clave_monitor(m.name)]
    if guardado and pantalla[guardado] then
        local nombre_mon = m.name
        hl.timer(function()
            pantalla[guardado](nombre_mon, true)
            hl.exec_cmd("qs ipc call osd mensaje 'Pantalla: " .. (ETIQUETA[guardado] or guardado) .. " (SUPER+ALT+P para cambiar)' f0379")
        end, { timeout = 1000, type = "oneshot" })
        return
    end
    -- un instante para que el monitor termine de aparecer antes de enseñar el menú
    hl.exec_cmd("sleep 1; qs ipc call menu pantalla " .. m.name)
end)

hl.on("monitor.removed", function(m)
    if not m or m.name == INTERNA then return end
    interna_encendida()   -- por si estaba en «solo la externa»: nunca quedarse sin pantalla
    local quedan = false
    for _, otra in ipairs(hl.get_monitors()) do
        if otra.name ~= INTERNA and otra.name ~= m.name then quedan = true end
    end
    require("modulos.escritorio").motivo("presentacion", quedan)
    hl.exec_cmd("qs ipc call osd mensaje 'Pantalla externa desconectada' f0379")
end)
