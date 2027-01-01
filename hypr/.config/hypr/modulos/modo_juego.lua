-- Compatibilidad de atajos/barra con el coordinador: estado explícito, sin recargar Hyprland.
local c = require("modulos.escritorio")
_G.modo_juego = { alternar = c.alternar_juego, activo = c.juego_activo }
hl.bind(require("modulos.programas").mainMod .. " + SHIFT + G", c.alternar_juego)
hl.bind(require("modulos.programas").mainMod .. " + ALT + G", hl.dsp.exec_cmd("qs ipc call modojuego toggle"))
hl.on("window.open", function(w)
    if w then
        c.ventanas_cambiaron()
        if not c.juego_activo() then
            hl.timer(function() c.ventanas_cambiaron() end, { timeout = 800, type = "oneshot" })
        end
    end
end)
hl.on("window.close", function(w)
    if w then c.ventanas_cambiaron(w.address) end
end)
