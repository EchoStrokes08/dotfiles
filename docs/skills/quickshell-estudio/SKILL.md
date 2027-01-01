---
name: quickshell-estudio
description: >-
  Estándar arquitectónico y visual para construir Estudios nativos en Quickshell
  (Obsidian Atelier / Grafito Editorial) con backend modular en Python stdlib,
  ciclo de vida 0% CPU/I/O en segundo plano, guardrails estrictos de seguridad,
  integración completa en Hyprland/Quickshell y verificación automatizada.
  Úsala siempre que crees o extiendas un panel tipo Sonido.qml, Disco.qml, Red.qml,
  SistemaEstudio.qml, Modos.qml o Doctor.qml.
---

# Quickshell Estudio — Estándar Obsidian Atelier (ORION)

Esta skill cristaliza la arquitectura probada en `Sonido.qml` + `audio_estudio.py` y `Disco.qml` + `disco_estudio.py`.

## 1. Brief visual previo (3 líneas obligatorias)

Antes de escribir QML, define en 3 líneas:
1. **Dirección estética:** Panel flotante `Superpuesta` (`panelCuidado: true`) en lenguaje *Obsidian Atelier / Grafito Editorial*, superficies limpias, bordes de `1px` y un único punto focal en cabecera.
2. **Paleta (regla 60-30-10):** 60% base oscura neutra (`Paleta.fondo`, `EstiloPanel.superficie`), 30% superficies elevadas y jerarquía tipográfica (`EstiloPanel.elevada`, `Paleta.texto`, `EstiloPanel.tenue`), 10% acento de marca (`Paleta.acento`) y semántica (`Paleta.exito`, `Paleta.aviso`, `Paleta.peligro`, `Paleta.acento2`).
3. **Par tipográfico:** `IBM Plex Sans` (`EstiloPanel.fuente`) para interfaz/títulos + `GeistMono Nerd Font` (`Paleta.mono`, `features: { "tnum": 1 }`) para cifras tabulares, velocidades, temperaturas, porcentajes y rutas.

## 2. Reglas visuales estrictas (`tests/test_estilo.py`)

- **Cero hex literales fuera de `Paleta.qml`** y cero nombres antiguos (`Paleta.naranja`, `Paleta.azul`, `Paleta.verde`, `Paleta.amarillo`, `Paleta.rojo`, `Paleta.morado`).
- **Cero emojis como íconos:** usar exclusivamente glifos Nerd Font vía `String.fromCodePoint(0x...)`.
- **Escalas exactas de `EstiloPanel.qml`:**
  - `pixelSize`: `11, 12, 13, 14, 16, 20, 26, 36, 44, 62, 104, 150`.
  - `radius`: `0, 4, 6, 8, 10, 12, 16, 24` (círculos y píldoras: `height / 2` o `width / 2`).
  - `spacing`, `margins`, `*Margin`, `padding`, `*Padding`: `0, 1, 1.5, 2, 4, 6, 8, 12, 16, 24, 32, 40, 48, 56`.
  - `duration`: prohibidos literales entre `100` y `499` ms; usar `EstiloPanel.rapido`, `EstiloPanel.normal` o `EstiloPanel.lento`.
- **Componentes compartidos:** reutilizar `Superpuesta`, `EncabezadoPanel`, `TarjetaPanel`, `NavegacionPanel`, `BotonCompacto`, `BotonPanel`, `CampoPanel`, `PieAtajos`. Nunca declarar `component X: Button` dentro de un panel.
- **Atención con `TarjetaPanel`:** su `default property alias contenido: interior.data` reparenta hijos a un `ColumnLayout` interno; nunca referenciar `parent.<prop>` desde un hijo directo de `TarjetaPanel` — asigna siempre un `id:` explícito a la `TarjetaPanel`.

## 3. Arquitectura backend Python (`hypr/.config/hypr/scripts/<nombre>_estudio.py`)

- **100% stdlib**, ejecutable (`chmod +x`), con `from __future__ import annotations`.
- **Cero valores hardcodeados:** detectar dinámicamente interfaces de red, MACs, discos, sensores `/sys/class/hwmon`, herramientas instaladas, gestor de archivos y terminal desde el entorno actual.
- **Ciclo de vida y limpieza inmediata:**
  - Llamar `libc.prctl(PR_SET_PDEATHSIG, signal.SIGTERM, 0, 0, 0)` al inicio de `main()`.
  - Mantener `_CANCEL = threading.Event()` y `_ACTIVE_PROCS: set[subprocess.Popen]` protegido por lock.
  - Registrar handlers para `SIGTERM` y `SIGINT` que activen `_CANCEL`, terminen todos los subprocesos hijos (`terminate()` + `kill()`) y salgan limpiamente.
- **Subprocesos reproducibles:** helper `_run(cmd, timeout, env_c=True)` basado en `Popen` registrado en `_ACTIVE_PROCS` con `LC_ALL=C` / `LANG=C` cuando se parsea salida CLI.
- **Contrato JSON estable:** devolver siempre JSON UTF-8 (`ensure_ascii=False`) con `ok` (`bool`), `mensaje` o `error`, y `cancelado` cuando corresponda.
- **Guardrails de seguridad duros:**
  - Validación por regex de dispositivos (`/dev/...`), MACs, nombres de unidades systemd (`^[A-Za-z0-9@_.:-]+$`) y rutas.
  - Nunca operar sobre rutas críticas del sistema ni la raíz de `$HOME`; nunca matar procesos de root o críticos (`Hyprland`, `qs`, `quickshell`, `systemd`, `dbus`, `pipewire`, `wireplumber`, etc.).
  - Soportar `--dry-run` en operaciones destructivas o con efectos laterales.
  - Privilegios elevados únicamente vía `pkexec` agrupado, manejando códigos `126` y `127` como cancelación limpia del usuario (`cancelado: true`).

## 4. Arquitectura frontend QML (`quickshell/.config/quickshell/<Nombre>.qml`)

- **Raíz:** `Superpuesta { id: panel; espacio: "<id>"; anchoTarjeta: 840; alturaRelativa: 0.06; panelCuidado: true }`.
- **0% CPU / 0% I/O al cerrar:** en `onAbiertoChanged`, cuando `!abierto`, detener explícitamente **todos** los `Process` (`running = false`) y `Timer` (`stop()`), y limpiar confirmaciones y estados transitorios.
- **Watchers / streams:** cualquier proceso continuo (`watch`, `watch-speed`, `meters`) se enlaza con `running: panel.abierto` o se detiene de inmediato en `onAbiertoChanged`.
- **Escaneos pesados:** solo bajo demanda (nunca automáticamente al abrir si son costosos como Bluetooth scan o búsqueda de duplicados). Cachear resultados en memoria mientras el panel permanezca abierto e invalidar al refrescar (`R`) o tras mutaciones.
- **Estados completos:** `hover`, `focus-visible`, `active`, `loading`, `empty` y `confirmando` (confirmación en 2 pasos antes de acciones destructivas).
- **Navegación por teclado:** `1`–`4` pestañas, `R` refrescar, `Esc` cancela confirmación activa o cierra el panel. Incluir `PieAtajos` al pie.

## 5. Checklist obligatoria de integración

1. **`quickshell/.config/quickshell/shell.qml`:**
   - `Loader { id: loader<Nombre>; active: false; source: "<Nombre>.qml" }`
   - Cierre explícito en `cerrarTodo()`.
   - `IpcHandler { target: "<id>" }` con `toggle()`, `abrir(pagina: string)`, `cerrar()` y `estado(): string` (JSON seguro incluso con `loader.item === null`: evitar `undefined !== ""`).
2. **`hypr/.config/hypr/modulos/atajos.lua`:** verificar primero con `grep -rn "CTRL" hypr/.config/hypr/modulos/` que el atajo `SUPER + CTRL + <letra>` esté libre y documentarlo con comentario.
3. **`hypr/.config/hypr/modulos/reglas.lua`:** añadir `<id>` a `quickshell-blur-velo` y `anim-quickshell-propias`.
4. **`quickshell/.config/quickshell/Lanzador.qml`:** añadir entrada con palabras clave ricas y `qs ipc call <id> toggle`.
5. **`quickshell/.config/quickshell/CentroControl.qml`:** añadir acceso discreto hacia `qs ipc call <id> toggle`.
6. **`docs/atajos.md`:** añadir fila de documentación **sin** `★` (preservar exactamente los 15 atajos esenciales que verifica `test_estilo.py`).

## 6. Protocolo de pruebas y verificación

1. Crear/extender `tests/test_<modulo>.py` usando **exclusivamente** `tempfile.TemporaryDirectory()`, mocks/fixtures y `--dry-run` (nunca tocar datos, red ni estado real del usuario).
2. Ejecutar:
   - `python3 -m unittest tests/test_estilo.py tests/test_<modulo>.py -v`
   - `find hypr -name '*.lua' -print0 | xargs -0 -n1 luac -p`
   - `hyprctl reload` y verificar `hyprctl configerrors` vacío.
3. Probar en vivo con `qs ipc call <id> abrir <tab>` / `estado` / `cerrar`.
4. Revisar `qs log --no-color` confirmando cero errores/warnings del nuevo `.qml`.
5. Confirmar con `pgrep -af 'python3.*<nombre>_estudio\.py'` que quedan **0 procesos huérfanos** al cerrar el panel.
6. Crear commit atómico limpio solo con los archivos de la fase.
