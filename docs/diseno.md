# Sistema de diseño

La referencia para cualquier panel nuevo de Quickshell. Los valores viven en dos archivos:

- `quickshell/.config/quickshell/Paleta.qml`: colores (leídos de la paleta activa de `tema.sh`).
- `quickshell/.config/quickshell/EstiloPanel.qml`: escalas de letra, radio, espacio, capas y movimiento.

`tests/test_estilo.py` falla si algo se sale de estas escalas.

## Color

Los nombres dicen la función, no el tono. En modo wallpaper `acento` puede ser azul o ámbar.

| Token | Ayu | Uso |
|---|---|---|
| `acento` | `#f19618` | Foco, selección, acción principal. El único color «de marca». |
| `acento2` | `#36a3d9` | Solo en parejas con `acento`: hora y minutos, dos series de una gráfica, ventanas aparcadas, privacidad. |
| `exito` | `#b8cc52` | Conectado, cargando, hecho. Fijo en todos los modos. |
| `aviso` | `#e6c446` | Atención sin urgencia. Fijo. |
| `peligro` | `#ff3333` | Error, batería baja, borrar. Fijo (en modo wallpaper `#ff5c57`). |
| `fondo` · `texto` · `seleccion` · `gris` | | Neutros. |
| `serie[]` | | Datos por categoría (barras de tiempo de pantalla, contextos de Brújula). No es decoración. |
| `sobreImagen` | `#f3efe0` | Texto encima del wallpaper (widgets del escritorio). |

Reglas:

- Un panel no tiene color propio. Todos usan `acento`; el color se reserva para estados.
- Éxito, aviso y peligro no salen de matugen: su mezcla los vuelve pasteles y dejan de leerse como estados.
- Un color escrito a mano (`"#rrggbb"`) solo puede estar en `Paleta.qml`.

Las paletas están en `tema/.config/tema/{ayu,ayu-claro,plantillas}/` (`colores.css` para Quickshell, `hyprland.lua` para Hyprland), con los mismos nueve nombres.

## Letra

Familia: Adwaita Sans (`Paleta.fuente`). Mono: JetBrainsMono Nerd Font (`Paleta.mono`) para atajos, código y cifras alineadas.

| px | Uso |
|---|---|
| 11 | Etiquetas en mayúsculas (`Etiqueta`), metadatos, horas. Mínimo absoluto. |
| 12 | Texto de botones y controles. |
| 13 | Texto de interfaz general. |
| 14 | Cuerpo y título de filas de lista. |
| 16 | Subtítulos, iconos de fila. |
| 20 | Títulos de tarjeta, iconos de tarjeta. |
| 26 | Título de panel. |
| 36 · 44 · 62 · 104 · 150 | Cifras grandes y relojes. |

Las etiquetas en mayúsculas llevan `letterSpacing: 1.4` y `bold`.

## Radio

| px | Uso |
|---|---|
| 4 | Puntos y barras finas. |
| 8 | Teclas (`Tecla`) y chips. |
| 12 | Botones y campos (`EstiloPanel.rControl`). |
| 16 | Tarjetas dentro de un panel (`TarjetaPanel`). |
| 24 | Paneles (`FondoPanel`, `EstiloPanel.rPanel`). |
| `height / 2` | Círculos y píldoras. Nunca un número fijo. |

Las ventanas de Hyprland usan 10 (`politicas.lua`), entre el control y la tarjeta.

## Espacio

`e1` 4 · `e2` 8 · `e3` 12 · `e4` 16 · `e5` 24 · `e6` 32. Entre elementos de una fila, 8; entre tarjetas, 12 o 16; margen interior de un panel, 24.

## Capas

El texto a distintas opacidades sobre el fondo del panel. Usa el token, no `Qt.alpha(Paleta.texto, …)`.

| Token | Opacidad | Uso |
|---|---|---|
| `relleno` | 4 % | Fondo de tarjeta o control en reposo. |
| `rellenoActivo` | 8 % | Encima o elegido. |
| `borde` | 8 % | Contorno de tarjeta. |
| `bordeFuerte` | 14 % | Contorno de campo o control. |
| `velo` | 25 % | Pistas de deslizador, separadores marcados. |
| `apagado` | 45 % | Desactivado, marcadores de posición. |
| `tenue` | 68 % (opaco) | Texto secundario. |
| `secundario` | 85 % | Texto de apoyo sobre un resaltado. |

## Cristal

- Paneles al 82 % en oscuro y 86 % en claro con blur de 3 pasadas detrás (`EstiloPanel.opacidadPanel`), opacos cuando no hay blur (batería, perfiles lectura, mínimo y rendimiento, juego). Nunca por debajo de 80 %.
- Las ventanas son opacas. Solo kitty tiene su fondo translúcido (85 %).
- Refracción ambiental duotono (`acento` arriba-izquierda y `acento2` abajo-derecha) y filo especular prismático en `FondoPanel` e `IslaBarra`.
- `tema.py` usa `matugen --type scheme-fidelity --prefer saturation` para extraer duotonos vivos y fieles al wallpaper manteniendo las superficies neutras (`#121519` / `#f5f6f8`).

## Movimiento

| Token | ms | Uso |
|---|---|---|
| `rapido` | 120 | Hover, pulsar, cambios de color. |
| `normal` | 200 | Abrir y cerrar paneles, cambiar de página. |
| `lento` | 320 | Elementos grandes que se desplazan. |

Valen 0 cuando el perfil apaga las animaciones. Curva `Easing.OutCubic`; `Easing.OutBack` solo en la entrada de un panel o tarjeta. Duraciones a mano solo por debajo de 100 ms (micro-efectos) o desde 500 ms (fundidos del escritorio).

## Componentes

| Componente | Para |
|---|---|
| `FondoPanel` | El cristal de cualquier panel flotante. |
| `Superpuesta` | Esqueleto de panel centrado con velo, Esc y clic fuera para cerrar. |
| `EncabezadoPanel` | Medalla, sección, título y botón de cerrar. |
| `TarjetaPanel` | Sección dentro de un panel. |
| `BotonPanel` | Botón que reparte el ancho de una fila. |
| `BotonCompacto` | Botón de ancho natural para filas de acciones. |
| `FondoBoton` | Fondo de cualquier botón con estilo propio. |
| `FondoSeleccion` | Lo elegido: pestaña activa, fila actual de una lista, botón destacado. `marca: true` añade la barra lateral. |
| `ControlRapido` | Interruptor confirmado por su servicio. `compacto: true` = fila de 52 px; `conDetalle` = flecha integrada. |
| `AyudaSuper` | Capa de ayuda al mantener SUPER; no toma teclado ni ratón. |
| `CampoPanel` · `Interruptor` · `Deslizador` | Campos de texto, interruptores y deslizadores. |
| `Etiqueta` | Rótulo de sección en mayúsculas. |
| `Tecla` | Un atajo de teclado con relieve. |

Un panel no define su propio botón (`component X: Button`). Si falta una variante, se añade al componente compartido.

## Hyprland

Bordes, sombras y pestañas de grupo toman sus colores de `modulos/colores.lua` (misma paleta, mismos nombres). Al cambiar de tema, `tema.sh` llama en caliente a `colores_tema()` (definida en `apariencia.lua`) en lugar de `hyprctl reload`.

## ORION · Fase 2

El acento viene de Ayu o del wallpaper. Las superficies son neutras en ambos modos:
oscuro `#121519` y claro `#f5f6f8`, con texto `#edf0f5` / `#262c35`. El motor ajusta
acentos y estados hasta 4,5:1 sobre el fondo. `sobreAcento` es exclusivamente el texto
sobre una selección de acento **sólida**; en una selección tintada se usa `texto`.
Las tarjetas usan `superficie`, los controles `elevada` y bordes neutros. El cristal
conserva sombra y una luz muy tenue; mínimo conserva la jerarquía tonal sin efectos.

`tema.py` extrae JSON con matugen en modo `--dry-run`, rellena los roles de las plantillas,
valida y prepara una generación completa. Los archivos públicos apuntan a `actual/`;
un cambio de enlace publica la generación y `version` avisa a Paleta. Se cachea por
imagen/fecha/variante/plantillas. Un cerrojo impide mezclar generaciones y un identificador
de petición descarta resultados obsoletos. Las generaciones viven en el directorio de
estado: limpiar la caché del usuario no rompe los enlaces activos. Un fallo conserva
la generación anterior y avisa una sola vez hasta recuperarse.

El acento se funde en **500 ms** al seguir un fondo nuevo. Cambiar claro/oscuro es
inmediato para evitar contrastes transitorios incorrectos. Mínimo, rendimiento y la
preferencia **Reducir movimiento** desactivan el fundido. Esta preferencia es independiente
de estar enchufado o usar batería; batería/juego siguen gobernando los efectos costosos.

Hoy reserva el primer nivel a agenda y calendario vinculados, clima y resumen de pantalla.
La frase, sugerencias y cierre viven en «Más de tu día». Salud usa cuatro métricas compactas
y revisiones sobrias: no usa anillos ni medallas de colores. Los avisos van primero y la
rutina se despliega sin perder comprobaciones ni acciones. Se usa un desplazamiento por vista.

El centro separa **Perfil visual** de **Energía alta**. Los estados globales explican políticas
y el replay explica si graba, está pausado por privacidad o desactivado. Favoritos de controles:
máximo dos, para conservar espacio para los avisos. La bandeja conserva iconos originales,
ofrece favoritos y mantiene las solicitudes de atención visibles. Buds conserva los iconos y porcentajes de I/D en la barra, más estuche cuando esté disponible,
por preferencia explícita del usuario; desconocido se representa con «—».

## Selección (ORION 5.3)

Lo elegido no se tiñe del acento. Con fondos cálidos u oscuros, un tinte del 15–25 % del acento
sobre el fondo se vuelve marrón. La selección es una superficie neutra con un borde del acento:

| Token | Valor | Uso |
|---|---|---|
| `seleccionado` | `elevada` + 7 % del acento | Fondo de lo elegido en reposo. |
| `seleccionadoEncima` | texto al 10 % + 9 % del acento | Elegido y con el ratón encima o pulsado. |
| `bordeSeleccion` | acento al 80 % | Borde de lo elegido, medallas e iconos de cabecera. |

Sin degradados ni resplandor de color en botones, pestañas o filas: la sombra, si la hay, es negra.
El acento queda para el borde, el icono y la marca lateral.

![Selección neutra y controles compactos con un acento de atardecer](screenshots/orion-fase5-seleccion.png)

Se reproduce con `python3 tests/previsualizar_orion.py --fase5` (componentes reales, datos simulados). El mensaje propio en el agente usa
`elevada` con `bordeFuerte`. Las medallas de cabecera usan `elevada` con `bordeSeleccion`.

## Obsidian Atelier (2026)

El sistema visual evoluciona hacia **Obsidian Atelier**: cristal óptico sereno, jerarquía tonal
luminosa y acento quirúrgico (sin contornos de acento al 80 % en cada componente):

- **Paleta obsidiana / alabastro**: oscuro `#121519` (`texto #edf0f5`, `acento #f59e2d`, `acento2 #4eb4eb`,
  `exito #a9cf54`, `aviso #ecc54f`, `peligro #ff555c`, `seleccion #252d38`, `gris #9aa4b2`) y claro
  `#f5f6f8` (`texto #1f252e`, `acento #c46818`, `acento2 #2378b8`, `exito #4e7c10`, `aviso #9e6c0d`,
  `peligro #c9383e`, `seleccion #dfe5ee`, `gris #566070`).
- **Tokens ópticos** en `EstiloPanel`: `brilloSuperior`, `sombra`, `sombraSuave` y `bordeSeleccion`
  suavizado (42 % en oscuro, 48 % en claro). `superficie` y `elevada` pasan a porcelana luminosa en claro.
- **Cristal óptico (`FondoPanel`)**: doble sombra (contacto + flotación), degradado atmosférico de arriba
  hacia abajo, refracción ambiental sutil (`acento` / `acento2`), contorno único y filo especular superior.
- **Controles y navegación**: `ControlRapido` usa medallón circular de 32 px (acento sólido activo, neutro
  inactivo, sin insignia `✓`); `NavegacionPanel` y `Brujula` usan carril hundido con píldora elevada sin
  rayita redundante; `EncabezadoPanel` usa medalla de cristal teñido y cierre circular de 34 px.
- **Barra y capas flotantes**: módulos limpios sin minicápsulas ruidosas (cápsula tenue solo en peligro o
  hover); números de espacio siempre centrados; `Ayuda`, `PreviaEspacio`, `AyudaSuper`, `CapaAudifonos`,
  `CapaDescarga`, `CapaUnidad` y `CapaGrabacion` usan `FondoPanel`.
- **Relojes editoriales**: `HH` DemiBold y `mm` Light en alabastro en escritorio, bloqueo y SDDM.
- **Ecosistema coherente**: Hyprland (blur `10×3`, sombra `30`, bordes suavizados), GTK3/GTK4, Kitty,
  Firefox, Vesktop, Fuzzel, btop, Starship, Fastfetch y Pizarra comparten la misma paleta y radios.

## ORION · Profundidad (23-11-2026)

Dos interruptores distintos en `EstiloPanel`:

- **`efectos`** = cristal translúcido con blur. Solo en el perfil cristal, enchufado y sin juego.
- **`profundidad`** = sombras, luz ambiental del tema y filos de luz. Siguen en lectura y con batería,
  porque son estáticas y casi gratis. Se apagan en mínimo, rendimiento y juego.

Lectura es opaco, no plano. Todo componente nuevo usa `profundidad` para sus sombras y luces.

Ventanas (Hyprland): esquinas de 14 px. La ventana activa lleva un borde en degradado de 45°
(acento → acento2), que gira una vez al recibir el foco (`borderangle`, `once`: sin bucle, no gasta
batería), y proyecta un resplandor suave del acento. Las inactivas llevan una sombra neutra.
En la Lua de Hyprland el degradado se escribe `{ colors = { … }, angle = 45 }`, no como texto.

## ORION APEX (2026)

- **Capas Wayland consolidadas**: `CapaFondo.qml` reúne `FondoVivo`, `Panorama` y `CieloSolar` en un solo
  `PanelWindow` `Background` (`quickshell-fondo`); `CapaEscritorio.qml` reúne `ClimaVivo` y `Escritorio`
  en un solo `PanelWindow` `Bottom` (`quickshell-escritorio`). Reduce contextos OpenGL, `QSGRenderThread`s y
  presión sobre la VRAM dedicada (512 MB en Radeon 610M).
- **Telemetría sin forks**: `Sistema.qml` lee `/proc/stat`, `/proc/meminfo`, `/proc/uptime`, `k10temp` y
  AMDGPU VRAM/GTT con `FileView` nativos (0 subprocesos por tick).
- **Blur eficiente**: Hyprland usa `passes = 2`, `size = 9`, `new_optimizations = true`, `vfr = true`.
- **Diagnóstico y optimización raíz**: `scripts/orion-bench.sh` mide el estado real del sistema;
  `instalar/optimizar-sistema.sh` prepara los ajustes privilegiados (locale, arranque, BBR, noatime,
  kernel principal y limpieza quirúrgica).
