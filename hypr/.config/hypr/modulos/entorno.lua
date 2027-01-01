-- Variables de entorno: https://wiki.hypr.land/configuring/core/environment-variables/
-- Se leen al arrancar las apps: los cambios solo afectan a lo que se abra después
-- (algunas, como el cursor, piden cerrar sesión).

-- Cursor Bibata Classic (negro editorial con halo nítido): coherente con Grafito Editorial
hl.env("XCURSOR_SIZE",     "24")
hl.env("HYPRCURSOR_SIZE",  "24")
hl.env("XCURSOR_THEME",    "Bibata-Modern-Classic")
hl.env("HYPRCURSOR_THEME", "Bibata-Modern-Classic")

-- Apps Qt: que usen el tema GTK (colores oscuros) en vez del suyo por defecto
hl.env("QT_QPA_PLATFORMTHEME", "gtk3")

-- Steam es X11: con xwayland.force_zero_scaling (sistema.lua) hay que decirle la escala a mano
hl.env("STEAM_FORCE_DESKTOPUI_SCALING", "1.5")

-- Apps de flatpak (WhatsApp/zapzap, Roblox/Sober) en el menú de fuzzel
hl.env("XDG_DATA_DIRS", "/usr/local/share:/usr/share:/var/lib/flatpak/exports/share:" .. os.getenv("HOME") .. "/.local/share/flatpak/exports/share")

-- Mismo mapa de respaldo para clientes Wayland arrancados por el compositor.
hl.env("XKB_DEFAULT_LAYOUT", "latam")

-- Textos de las apps en español (Thunar, GTK, Qt…). Solo LC_MESSAGES: LANG sigue en C.UTF-8 para que
-- números, fechas y la salida de los scripts no cambien. Los servicios de systemd/D-Bus lo toman de
-- ~/.config/environment.d/81-idioma.conf. Ojo: nmcli traduce «yes» → «sí»; quien lo lea, con LC_ALL=C.
hl.env("LC_MESSAGES", "es_CO.UTF-8")
hl.env("LANGUAGE",    "es_CO:es")

-- Wayland nativo y aceleración de hardware (AMD Radeon 610M / RDNA2)
hl.env("QT_QPA_PLATFORM",                     "wayland;xcb")
hl.env("GDK_BACKEND",                         "wayland,x11,*")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
hl.env("ELECTRON_OZONE_PLATFORM_HINT",        "auto")
hl.env("SDL_VIDEODRIVER",                     "wayland,x11")
hl.env("LIBVA_DRIVER_NAME",                   "radeonsi")
hl.env("VDPAU_DRIVER",                        "radeonsi")
hl.env("AMD_VULKAN_ICD",                      "RADV")
hl.env("MESA_SHADER_CACHE_MAX_SIZE",          "12G")
hl.env("MESA_GLSL_CACHE_MAX_SIZE",            "12G")
hl.env("PROTON_USE_NTSYNC",                   "1")
hl.env("PROTON_ENABLE_NVAPI",                 "0")
