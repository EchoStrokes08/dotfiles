-- Opciones varias del compositor
hl.config({
    misc = {
        force_default_wallpaper    = 0,     -- sin fondos de la mascota
        disable_hyprland_logo      = true,
        vrr                        = 2,     -- VRR solo en pantalla completa (si el monitor lo soporta)
        allow_session_lock_restore = true,  -- si hyprlock se cae, se puede relanzar sin perder la sesión

        -- Swallow (Nivel 6, paso 6): si abres una app gráfica DESDE kitty (mpv, imv, zathura…),
        -- la app ocupa el sitio de la terminal en vez de partir la pantalla; al cerrarla, vuelve la terminal.
        enable_swallow = true,
        swallow_regex  = "^(kitty)$",   -- class de las terminales que se "tragan" ventanas
    },
    render = {
        direct_scanout = 2,             -- auto para ventanas con content = "game" (evita copias en la iGPU)
    },
    xwayland = {
        -- Las apps X11 se dibujan a resolución nativa en vez de estirarse ×1.5 (borrosas).
        -- Quien no sepa escalarse se verá más pequeño: Steam se corrige con
        -- STEAM_FORCE_DESKTOPUI_SCALING (entorno.lua).
        force_zero_scaling = true,
    },
    layers = {
        -- capas nuevas (notificaciones, menús) se dibujan encima de una ventana a pantalla completa
        allow_new_top_layers_over_existing_fullscreen = true,
    },
})

-- Permisos nativos Wayland (requieren reiniciar Hyprland y probar captura/screen sharing antes de activar):
-- https://wiki.hypr.land/configuring/core/advanced-configuration/permissions/
-- hl.config({ ecosystem = { enforce_permissions = true } })
-- hl.permission("/usr/(bin|local/bin)/grim", "screencopy", "allow")
-- hl.permission("/usr/(lib|libexec|lib64)/xdg-desktop-portal-hyprland", "screencopy", "allow")
-- hl.permission("/usr/(bin|local/bin)/gpu-screen-recorder", "screencopy", "allow")
-- hl.permission("/usr/(bin|local/bin)/quickshell", "screencopy", "allow")
-- hl.permission("/usr/(bin|local/bin)/hyprpicker", "screencopy", "allow")
-- hl.permission("/usr/(bin|local/bin)/hyprpm", "plugin", "allow")
