-- Look and feel: https://wiki.hypr.land/configuring/core/config-options/
local c = require("modulos.colores")
local base = require("modulos.politicas").base

hl.config({
    general = {
        gaps_in     = base.general.gaps_in,  -- espacio entre ventanas
        gaps_out    = base.general.gaps_out,  -- espacio entre las ventanas y el borde de la pantalla
        border_size = base.general.border_size,

        resize_on_border = false,  -- true = redimensionar arrastrando bordes y huecos
        allow_tearing    = true,   -- solo afecta a ventanas con la regla "immediate" (Roblox)
        layout           = "dwindle",
    },

    decoration = {
        rounding       = base.decoration.rounding,  -- radio 10px, igual que las islas de la barra
        rounding_power = 2.0,                       -- curva circular limpia coherente con QML/CSS

        active_opacity     = base.decoration.active_opacity,
        inactive_opacity   = base.decoration.inactive_opacity,
        fullscreen_opacity = 1.0,  -- en pantalla completa nada es transparente

        -- Sombra discreta y contenida (sin halos negros pesados)
        shadow = {
            enabled      = true,
            range        = 18,
            render_power = 3,
            offset       = { 0, 4 },
        },

        -- Blur eficiente para Radeon 610M @ 60 Hz: 2 pasadas, size 6, noise muy sutil.
        blur = {
            enabled           = true,
            size              = 6,
            passes            = 2,
            new_optimizations = true,
            ignore_opacity    = true,
            popups            = true,
            xray              = false,
            noise             = 0.008,
            contrast          = 1.02,
            brightness        = 0.94,
            vibrancy          = 0.12,
            vibrancy_darkness = 0.05,
        },
    },

    animations = { enabled = base.animations.enabled },

    -- Layouts: dwindle (el actual), master y scrolling. Se cambia con general.layout
    dwindle   = { preserve_split = true },
    master    = { new_status = "master" },
    scrolling = { fullscreen_on_one_column = true },
})

-- "Smart gaps" (Nivel 6, paso 6): una sola ventana en mosaico ocupa toda la pantalla sin borde ni esquinas,
-- manteniendo solo la separación superior respecto a la barra.
--   w[tv1] = workspace con exactamente 1 ventana en mosaico visible · f[1] = workspace con una ventana maximizada
-- Para volver a los huecos siempre: comentar estas líneas.
local gap_arriba = { top = base.general.gaps_out.top, right = 0, bottom = 0, left = 0 }
hl.workspace_rule({ workspace = "w[tv1]", gaps_out = gap_arriba, gaps_in = 0 })
hl.workspace_rule({ workspace = "f[1]",   gaps_out = gap_arriba, gaps_in = 0 })
hl.window_rule({ name = "no-gaps-wtv1", match = { float = false, workspace = "w[tv1]" }, border_size = 0, rounding = 0 })
hl.window_rule({ name = "no-gaps-f1",   match = { float = false, workspace = "f[1]" },   border_size = 0, rounding = 0 })

-- Grupos = ventanas apiladas en pestañas (Nivel 6, paso 4). Atajos en atajos.lua (SUPER+T, SUPER+, y SUPER+.)
-- Los colores salen de colores.lua, así que siguen al tema (Ayu o wallpaper) igual que el resto.
hl.config({
    group = {
        groupbar = {
            enabled             = true,
            font_family         = "IBM Plex Sans",
            font_size           = 11,
            height              = 22,
            gradients           = true,   -- pestañas rellenas de color (no solo una línea)
            rounding            = 6,
            gradient_rounding   = 6,
            indicator_height    = 0,      -- sin rayita extra: ya se ve por el relleno
            gaps_in             = 4,
            keep_upper_gap      = false,
            middle_click_close  = true,   -- clic central en una pestaña = cerrarla
        },
    },
})

-- ---------- Colores ----------
-- Todo lo que depende de la paleta va aquí, en una función: al cambiar de tema o de wallpaper, tema.sh la
-- llama en caliente (hyprctl dispatch 'colores_tema() or hl.dsp.no_op()') en vez de hacer «hyprctl reload».
-- Una recarga completa reinicia temporizadores y reglas de espacio, y el 13-11-2026 dejó Hyprland colgado.
-- borde_musica(a, b, sombra): mientras suena algo con carátula, Quickshell (BordeMusica.qml) pone en el
-- borde activo los colores de la portada; borde_musica() vuelve a los del tema.
local musica = nil
local function colores()
    local acento = musica and musica[1] or c.rgba("acento", "a8")
    hl.config({
        general = { col = {
            -- Borde sólido 1px Grafito Editorial: sin degradado ni animación borderangle
            active_border   = acento,
            inactive_border = c.rgba("borde", "ff"),
        } },
        -- Sombras neutras contenidas sin halo neón
        decoration = { shadow = { color = c.rgba("fondo", "55"), color_inactive = c.rgba("fondo", "2e") } },
        group = {
            col = {
                border_active   = c.rgba("acento2", "a8"),
                border_inactive = c.rgba("borde", "ff"),
            },
            groupbar = {
                text_color          = c.rgba("sobreAcento"),
                text_color_inactive = c.rgba("texto", "cc"),
                col = {
                    active   = c.rgba("acento", "ee"),
                    inactive = c.rgba("seleccion", "ee"),
                },
            },
        },
    })
end
colores()

_G.borde_musica = function(a, b, sombra)
    musica = a and { a, b or a, sombra or a } or nil
    colores()
end

_G.colores_tema = function()
    c.recargar()
    colores()
end
