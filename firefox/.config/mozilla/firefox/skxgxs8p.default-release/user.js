// Firefox lee user.js al arrancar y copia estas preferencias a prefs.js.
// (dotfiles/firefox — perfil skxgxs8p.default-release)
user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true); // activa chrome/userChrome.css y userContent.css
user_pref("layout.css.prefers-color-scheme.content-override", 0);       // las webs en modo oscuro cuando lo soporten
user_pref("browser.theme.content-theme", 0);
user_pref("browser.theme.toolbar-theme", 0);

// ── Aceleración hardware Radeon 610M (RDNA2 / VA-API / WebRender) ───────
user_pref("gfx.webrender.all", true);
user_pref("gfx.canvas.accelerated", true);
user_pref("media.ffmpeg.vaapi.enabled", true);
user_pref("media.hardware-video-decoding.force-enabled", true);
user_pref("media.rdd-ffmpeg.enabled", true);
user_pref("media.av1.enabled", true);

// ── Integración Wayland y XDG Desktop Portal (Hyprland) ─────────────────
user_pref("widget.use-xdg-desktop-portal.file-picker", 1);
user_pref("widget.use-xdg-desktop-portal.mime-handler", 1);

// ── Menor desgaste del SSD NVMe y caché rápida en RAM ───────────────────
user_pref("browser.cache.disk.enable", false);
user_pref("browser.cache.memory.enable", true);
user_pref("browser.cache.memory.capacity", 524288); // 512 MiB en RAM
user_pref("browser.sessionstore.interval", 60000);   // guarda sesión cada 60 s en lugar de 15 s

// ── Privacidad y limpieza ligera (sin romper sitios) ────────────────────
user_pref("datareporting.healthreport.uploadEnabled", false);
user_pref("toolkit.telemetry.enabled", false);
user_pref("toolkit.telemetry.unified", false);
user_pref("extensions.pocket.enabled", false);
user_pref("browser.newtabpage.activity-stream.showSponsored", false);
user_pref("browser.newtabpage.activity-stream.showSponsoredTopSites", false);
user_pref("network.prefetch-next", false);
user_pref("network.dns.disablePrefetch", true);
