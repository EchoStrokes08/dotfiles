// Quickshell — punto de entrada. Quickshell lee ~/.config/quickshell/shell.qml al lanzar `qs`.
//
// QML en 30 segundos:
//   Tipo { propiedad: valor }      crea un objeto (cada archivo Mayúscula.qml es un tipo nuevo)
//   propiedad: otra.cosa * 2       es un BINDING: se recalcula solo cuando "otra.cosa" cambia
//   onAlgoChanged: { ... }         código que corre cuando cambia "algo"
//   id: nombre                     para referirse al objeto desde otros sitios
//
// Abrir/cerrar desde fuera (lo usa SUPER+D):  qs ipc call dashboard toggle
// Ver errores y recargar: Quickshell recarga solo al guardar; el log sale en la terminal de `qs`.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

ShellRoot {
    AvisoRecarga {}
    Lanzador { id: lanzador }
    OSD {}
    CapaLanzamiento {}   // las apps se abren desde su icono del lanzador
    CapaCaptura {}       // las capturas vuelan a una tarjeta flotante (capturas.sh)
    CapaCursor {}        // sacudir el dedo en el touchpad señala el puntero (Gestos.sacudida)
    Reposo {}            // reloj de mesa al dejar el equipo quieto (y «volviste» en la isla)
    CapaAudifonos {}     // al conectar los Buds, tarjeta con la batería de cada pieza (qs ipc call audifonos tarjeta)
    CapaUnidad {}        // al montar un USB o disco, tarjeta con espacio, Abrir y Expulsar (qs ipc call unidad muestra)
    CapaDescarga {}      // al terminar una descarga, tarjeta con miniatura, Abrir y Carpeta (qs ipc call descarga muestra)
    CapaGrabacion {}     // grabar: marco rojo alrededor de la región y tarjeta con el vídeo al parar (qs ipc call grabacion muestra)
    CapaModoJuego {}     // al abrir un juego: tarjeta bonita preguntando si cerrar apps abiertas (qs ipc call avisoJuego muestra)
    BordeMusica {}       // con música, el borde de la ventana activa toma los colores de la carátula
    VentanaViva {}       // SUPER+ALT+V: la ventana activa, en vivo y flotando en una esquina
    AvisoCopiado {}      // al copiar, la isla enseña lo copiado (contraseñas ocultas)
    Autorizacion {}   // agente de polkit: la ventana de la contraseña de administrador
    Emergentes {}
    function cargar(loader) {
        if (!loader.active) loader.active = true;
        return loader.item;
    }

    CentroControl { id: centro; onApagadoSolicitado: abrirApagado() }
    Loader { id: loaderApagado; active: false; source: "Apagado.qml" }
    Bloqueo {}
    Loader { id: loaderWallpapers; active: false; source: "Wallpapers.qml" }
    Loader { id: loaderPortapapeles; active: false; source: "Portapapeles.qml" }
    Loader { id: loaderMenu; active: false; source: "Menu.qml" }
    Chuleta { id: chuleta }
    AyudaSuper { id: ayudaSuper; esenciales: chuleta.esenciales[0]?.filas ?? [] }
    Loader { id: loaderVista; active: false; source: "Vista.qml" }
    Loader { id: loaderIA; active: false; source: "IA.qml" }
    Loader { id: loaderNota; active: false; source: "NotaRapida.qml" }
    Loader { id: loaderMesa; active: false; source: "Mesa.qml" }
    Loader { id: loaderFlujo; active: false; source: "Flujo.qml" }
    Loader { id: loaderModoJuego; active: false; source: "ModoJuego.qml" }
    Resumen { id: resumen }
    Loader { id: loaderBrujula; active: false; source: "Brujula.qml" }
    Loader { id: loaderMovil; active: false; source: "Movil.qml" }
    Loader { id: loaderAgente; active: false; source: "Agente.qml" }
    Loader { id: loaderImpresora; active: false; source: "Impresora.qml" }
    Loader { id: loaderSonido; active: false; source: "Sonido.qml" }
    Loader { id: loaderDisco; active: false; source: "Disco.qml" }
    Loader { id: loaderRed; active: false; source: "Red.qml" }
    Loader { id: loaderSistema; active: false; source: "SistemaEstudio.qml" }
    Loader { id: loaderModos; active: false; source: "Modos.qml" }
    Loader { id: loaderDoctor; active: false; source: "Doctor.qml" }
    // Cargador.qml es un singleton: solo existe si algo lo usa. Esto lo arranca al iniciar.
    readonly property bool conBateria: Cargador.conBateria
    readonly property int recordatoriosPendientes: Recordatorios.lista.length   // arranca Recordatorios.qml
    readonly property bool hayAudifonos: Audifonos.hayAudifonos                 // arranca Audifonos.qml
    readonly property int porActualizar: Actualizaciones.total                   // arranca Actualizaciones.qml
    readonly property int minutosSeguidos: Pausas.seguidos                       // arranca Pausas.qml
    readonly property bool climaListo: Clima.listo && Eventos.lista.length >= 0  // arranca Clima.qml y Eventos.qml

    // qs ipc call origen marcar X Y → el próximo panel nace de ese punto de la pantalla (Origen.qml)
    IpcHandler {
        target: "origen"
        function marcar(x: real, y: real): void { Origen.marcarPunto(x, y, ""); }
    }

    // Una barra por pantalla; si conectas un monitor, aparece otra sola
    Variants {
        id: barras
        model: Quickshell.screens
        Barra {
            required property var modelData
            screen: modelData
            onRelojPulsado: {
                const a = (loaderBrujula.item?.abierto ?? false) && (loaderBrujula.item?.pagina ?? -1) === 0;
                cerrarTodo();
                if (!a) cargar(loaderBrujula).abrir("hoy");
            }
        }
    }

    // CapaFondo.qml: único PanelWindow Background por pantalla (FondoVivo + Panorama + CieloSolar).
    //   qs ipc call panorama alternar
    Variants {
        model: Quickshell.screens
        CapaFondo { required property var modelData; screen: modelData }
    }
    // Esquinas de pantalla redondeadas (EsquinasPantalla.qml) y la energía que recorre el borde al
    // enchufar o desenchufar el cargador (CapaEnergia.qml)
    Variants {
        model: Quickshell.screens
        EsquinasPantalla { required property var modelData; screen: modelData }
    }
    Variants {
        model: Quickshell.screens
        CapaEnergia { required property var modelData; screen: modelData }
    }
    // batería baja (20 / 10 / ≤ 5 %) y carga completa en los bordes (CapaBateria.qml; avisos en Cargador.qml)
    Variants {
        model: Quickshell.screens
        CapaBateria { required property var modelData; screen: modelData }
    }
    IpcHandler {
        target: "panorama"
        function alternar(): void { PreferenciasUI.panorama = !PreferenciasUI.panorama; PreferenciasUI.guardar(); }
        function estado(): string { return PreferenciasUI.panorama ? "activo" : "inactivo"; }
    }

    // Actividades vivas (Actividades.qml): la burbuja de la isla con lo que está en marcha
    //   qs ipc call actividades temporizador 300 "Té" · cronometro · poner <id> <icono> <título> <detalle> <progreso> · quitar <id>
    IpcHandler {
        target: "actividades"
        function temporizador(segundos: int, nombre: string): void { Actividades.temporizar(segundos, nombre); }
        function cronometro(): void { Actividades.alternarCronometro(); }
        function poner(id: string, icono: string, titulo: string, detalle: string, progreso: real): void { Actividades.poner(id, icono, titulo, detalle, progreso); }
        function quitar(id: string): void { Actividades.quitar(id); }
        function estado(): string { return JSON.stringify(Actividades.lista.map(a => ({ id: a.id, titulo: a.titulo, detalle: a.detalle, progreso: a.progreso }))); }
    }

    // ALT+TAB cinematográfico (Conmutador.qml): carrusel 3D de ventanas en vivo, por uso reciente
    CapaConmutador {}
    IpcHandler {
        target: "conmutador"
        function siguiente(): void { Conmutador.siguiente(); }
        function anterior(): void { Conmutador.anterior(); }
        function soltar(): void { Conmutador.soltar(); }
        function cancelar(): void { Conmutador.cancelar(); }
        function estado(): string { return JSON.stringify({ abierto: Conmutador.abierto, visible: Conmutador.visible_, indice: Conmutador.indice, ventanas: Conmutador.ventanas.length }); }
    }

    // Al bajar 3 dedos, una cápsula sale de la isla siguiendo al dedo y se convierte en Brújula (Gestos.qml)
    Variants {
        model: Quickshell.screens
        CapaTirador { required property var modelData; screen: modelData; brujulaAbierta: loaderBrujula.item?.abierto ?? false }
    }

    // CapaEscritorio.qml: único PanelWindow Bottom por pantalla (ClimaVivo + Escritorio).
    //   qs ipc call clima simular lluvia   (llovizna · chubasco · tormenta · nieve · niebla · nubes · "" = real)
    PersistentProperties { id: escritorioCfg; reloadableId: "escritorio"; property bool activado: true }
    Variants {
        model: Quickshell.screens
        CapaEscritorio {
            required property var modelData
            screen: modelData
            activado: escritorioCfg.activado
        }
    }
    IpcHandler {
        target: "clima"
        function simular(tipo: string): void { Clima.simulado = tipo; }
        function estado(): string { return Clima.vivo || "despejado"; }
    }

    // Apagado cinematográfico (Despedida.qml): la pantalla se va a negro y la isla se despide
    //   qs ipc call despedida probar   → la animación entera sin apagar nada
    Variants {
        model: Quickshell.screens
        CapaDespedida { required property var modelData; screen: modelData }
    }
    IpcHandler {
        target: "despedida"
        function probar(): void { Despedida.hacer([], "apagar"); }
    }

    // «Tu día» (TuDia.qml): el resumen del día en tarjetas, en la pantalla con el foco
    //   qs ipc call tudia mostrar   · también al cerrar la jornada y desde el lanzador
    Loader { id: loaderTuDia; active: false; source: "CapaTuDia.qml" }
    Connections { target: TuDia; function onActivaChanged() { if (TuDia.activa) loaderTuDia.active = true; } }
    IpcHandler {
        target: "tudia"
        function mostrar(): void { cerrarTodo(); loaderTuDia.active = true; TuDia.mostrar(); }
        function semana(): void { cerrarTodo(); loaderTuDia.active = true; TuDia.mostrar(true); }
        function cerrar(): void { TuDia.cerrar(); }
        function estado(): string { return JSON.stringify({ activa: TuDia.activa, pagina: TuDia.actual, paginas: TuDia.paginas }); }
    }

    // Máquina del tiempo (Maquina.qml): tu pantalla se vuelve la primera tarjeta de una pila con los momentos del día
    //   qs ipc call maquina abrir
    Loader { id: loaderMaquina; active: false; source: "CapaMaquina.qml" }
    Connections { target: Maquina; function onActivaChanged() { if (Maquina.activa) loaderMaquina.active = true; } }
    IpcHandler {
        target: "maquina"
        function abrir(): void { cerrarTodo(); loaderMaquina.active = true; Maquina.abrir(); }
        function toggle(): void { if (Maquina.activa) Maquina.cerrar(); else { cerrarTodo(); loaderMaquina.active = true; Maquina.abrir(); } }
        function cerrar(): void { Maquina.cerrar(); }
        function estado(): string { return JSON.stringify({ activa: Maquina.activa, indice: Maquina.indice, tarjetas: Maquina.tarjetas.length }); }
    }

    // Letras en modo cine (Letras.qml): lo que suena a pantalla completa con la letra sincronizada
    //   qs ipc call letras toggle   (SUPER+SHIFT+Y)
    Loader { id: loaderLetras; active: false; source: "CapaLetras.qml" }
    Connections { target: Letras; function onActivaChanged() { if (Letras.activa) loaderLetras.active = true; } }
    IpcHandler {
        target: "letras"
        function toggle(): void { if (!Letras.activa) { cerrarTodo(); loaderLetras.active = true; } Letras.alternar(); }
        function cerrar(): void { Letras.cerrar(); }
        function estado(): string { return JSON.stringify({ activa: Letras.activa, letra: Letras.estadoLetra, lineas: Letras.lineas.length, actual: Letras.actual }); }
    }

    // Inicio de sesión cinematográfico (Bienvenida.qml): una vez por sesión, una por pantalla
    Variants {
        model: Quickshell.screens
        Bienvenida { required property var modelData; screen: modelData }
    }
    IpcHandler {
        target: "escritorio"
        function toggle(): void { escritorioCfg.activado = !escritorioCfg.activado; }
        function estado(): string { return escritorioCfg.activado ? "visible" : "oculto"; }
    }

    // «dashboard» es el nombre antiguo de Brújula › Hoy: SUPER+D, el reloj de la barra y tres dedos abajo lo siguen usando
    IpcHandler {
        target: "dashboard"
        function toggle(): void {
            const a = (loaderBrujula.item?.abierto ?? false) && (loaderBrujula.item?.pagina ?? -1) === 0;
            cerrarTodo();
            if (!a) cargar(loaderBrujula).abrir("hoy");
        }
        function abrir(): void  { cerrarTodo(); cargar(loaderBrujula).abrir("hoy"); }
        function cerrar(): void { if (loaderBrujula.item) loaderBrujula.item.abierto = false; }
        // Alias antiguo: cambia de ESPACIO, no de pestaña. Usa «espacios ir» (o «brujula abrir <pagina>»).
        function irA(n: int): void { Hyprland.dispatch(`hl.dsp.focus({ workspace = ${n} })`); }
    }

    // Espacios de trabajo desde scripts y pruebas:  qs ipc call espacios ir 3
    IpcHandler {
        target: "espacios"
        function ir(n: int): void { Hyprland.dispatch(`hl.dsp.focus({ workspace = ${n} })`); }
        function actual(): string { return String(Hyprland.focusedWorkspace?.id ?? ""); }
    }

    // Lanzador de apps (SUPER+R):  qs ipc call lanzador toggle
    IpcHandler {
        target: "lanzador"
        function toggle(): void { const a = lanzador.abierto; cerrarTodo(); lanzador.abierto = !a; }
        function buscar(texto: string): void { cerrarTodo(); lanzador.abrirCon(texto); }
        function lanzar(texto: string): void { lanzador.lanzarPrimero(texto); }
    }

    // Notificaciones (SUPER+N panel, SUPER+SHIFT+N no molestar; el modo juego usa noMolestarSi/No)
    IpcHandler {
        target: "notificaciones"
        function toggle(): void { const a = centro.abierto && centro.seccion === "notificaciones"; cerrarTodo(); if (!a) centro.abrirEn("notificaciones"); }
        function avisos(): void { abrirCentro("avisos"); }
        function sonido(): void { abrirCentro("sonido"); }
        function noMolestar(): void { Notificaciones.alternarNoMolestar(); }
        function noMolestarSi(): void { Notificaciones.pausar("siempre"); }
        function noMolestarNo(): void { Notificaciones.pausar("off"); }
        // modo: minutos («30», «60»), «siempre», «off», «concentracion» o «reunion»
        function pausar(modo: string): void { Notificaciones.pausar(modo); }
        function motivo(nombre: string, activo: bool): void {
            Notificaciones.motivo(nombre, activo);
            if (nombre === "jornada" && activo) TuDia.alCerrarJornada();   // al cerrar el día, «Tu día»
        }
        function automatico(activo: bool): void { Notificaciones.automatico = activo; }
        function estado(): string { return Notificaciones.noMolestar ? "activo" : "inactivo"; }
        function borrar(): void { Notificaciones.borrarTodo(); }
    }

    // El centro del escritorio vive ahora en el centro de control (perfiles arriba, el resto en «Más»)
    IpcHandler {
        target: "centroEscritorio"
        function estado(): string { return JSON.stringify(EstadoEscritorio.datos); }
        function toggle(): void { const a = centro.abierto && centro.seccion === "mas"; cerrarTodo(); if (!a) centro.abrirEn("mas"); }
        function cerrar(): void { centro.abierto = false; }
    }

    IpcHandler {
        target: "mesa"
        // Ventanas y plantillas viven en el lanzador (ORION 4.1); el IPC antiguo sigue funcionando y redirige.
        function abrir(que: string): void {
            cerrarTodo();
            if (que === "ventanas" || que === "plantillas" || que === "") lanzador.abrirCon(que === "plantillas" ? "pl " : "v ");
            else cargar(loaderMesa).abrir(que);
        }
        function cerrar(): void { if (loaderMesa.item) loaderMesa.item.abierto = false; }
        // Editar las apps de un modo: estudiar | programar | descansar
        function apps(que: string): void {
            cerrarTodo();
            const m = cargar(loaderMesa);
            m.abrir("rutinas");
            const r = m.rutinas.find(x => x.id === que);
            if (r) m.editar(r);
        }
        function estado(): string {
            const m = loaderMesa.item;
            return JSON.stringify({abierto:m?.abierto ?? false, pagina:m?.pagina ?? "", reunion:Reunion.activa, ventanas:m?.ventanas.length ?? 0, plantillas:m?.plantillas.length ?? 0});
        }
    }

    // Brújula (SUPER+D): hoy · línea de tiempo (día, reglas automáticas, sesión anterior) · salud
    IpcHandler {
        target: "brujula"
        function abrir(pagina: string): void { cerrarTodo(); cargar(loaderBrujula).abrir(pagina); }
        function toggle(): void { const a = loaderBrujula.item?.abierto ?? false; cerrarTodo(); if (!a) cargar(loaderBrujula).abrir("hoy"); }
        function dia(fecha: string): void { cerrarTodo(); cargar(loaderBrujula).abrirDia(fecha); }
        function cerrar(): void { if (loaderBrujula.item) loaderBrujula.item.abierto = false; }
        function estado(): string {
            const b = loaderBrujula.item;
            return JSON.stringify({ abierto: b?.abierto ?? false, pagina: b?.pagina ?? 0, aviso: b?.aviso ?? "" });
        }
    }

    // Agente (SUPER+O): le hablas al escritorio; consulta, abre y propone acciones (scripts/agente.py)
    IpcHandler {
        target: "agente"
        function toggle(): void { const a = loaderAgente.item?.abierto ?? false; cerrarTodo(); if (!a) cargar(loaderAgente).abierto = true; }
        function memoria(): void { cerrarTodo(); const ag = cargar(loaderAgente); ag.verMemoria = true; ag.abierto = true; }
        function preguntar(texto: string): void { cerrarTodo(); cargar(loaderAgente).abrirYPreguntar(texto); }
        function analizarImagen(ruta: string, pregunta: string): void { cerrarTodo(); cargar(loaderAgente).abrirConImagen(ruta, pregunta); }
        function estado(): string {
            const ag = loaderAgente.item;
            return JSON.stringify({ abierto: ag?.abierto ?? false, pensando: ag?.pensando ?? false, listo: ag?.listo ?? false, mensajes: ag?.mensajes.length ?? 0 });
        }
    }

    // toggle (el móvil de la barra, movil.sh menu) → centro de control › Móvil · avisos → el panel de avisos y respuestas
    IpcHandler {
        target: "movil"
        function toggle(): void { const a = centro.abierto && centro.seccion === "movil"; cerrarTodo(); if (!a) centro.abrirEn("movil"); }
        function abrir(): void { cerrarTodo(); centro.abrirEn("movil"); }
        function avisos(): void { cerrarTodo(); cargar(loaderMovil).abrir(); }
        function cerrar(): void { if (loaderMovil.item) loaderMovil.item.abierto = false; }
        function estado(): string {
            const mv = loaderMovil.item;
            return JSON.stringify({ abierto: mv?.abierto ?? false, conectado: mv?.d?.conectado ?? false, avisos: mv?.d?.notificaciones?.length ?? 0 });
        }
    }

    IpcHandler {
        target: "modojuego"
        function toggle(): void {
            const a = loaderModoJuego.item?.abierto ?? false;
            cerrarTodo();
            if (!a) cargar(loaderModoJuego).abrir("resumen");
        }
        function abrir(pagina: string): void {
            cerrarTodo();
            cargar(loaderModoJuego).abrir(pagina);
        }
        function cerrar(): void {
            if (loaderModoJuego.item) loaderModoJuego.item.abierto = false;
        }
        function estado(): string {
            const mj = loaderModoJuego.item;
            return JSON.stringify({ abierto: mj?.abierto ?? false, pagina: mj?.pagina ?? 0, activo: mj?.activo ?? false });
        }
    }

    IpcHandler {
        target: "flujo"
        // Continuidad (proyectos) vive en el lanzador (ORION 4.1); organizar y selección siguen en Flujo.
        function abrir(pagina: string): void {
            cerrarTodo();
            if (pagina === "continuidad" || pagina === "proyectos") lanzador.abrirCon("proyecto");
            else cargar(loaderFlujo).abrir(pagina);
        }
        function cerrar(): void { if (loaderFlujo.item) loaderFlujo.item.abierto = false; }
        function estado(): string {
            const fl = loaderFlujo.item;
            return JSON.stringify({abierto:fl?.abierto ?? false,pagina:fl?.pagina ?? "",ocupado:fl?.ocupado ?? false,proyectos:fl?.proyectos.length ?? 0,seleccion:!!(fl?.seleccion.token)});
        }
    }

    // Selectores que sustituyen a fuzzel
    //   qs ipc call wallpapers toggle · qs ipc call portapapeles toggle · qs ipc call menu capturas
    function abrirCentro(seccion) {
        const cerrar = centro.abierto && centro.seccion === seccion;
        cerrarTodo();
        if (!cerrar) centro.abrirEn(seccion);
    }
    function abrirApagado() {
        cerrarTodo();
        const ap = cargar(loaderApagado);
        ap.screen = Quickshell.screens.find(pantalla => pantalla.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0] ?? null;
        ap.abierto = true;
    }
    IpcHandler {
        target: "apagado"
        function toggle(): void { if (loaderApagado.item?.abierto) loaderApagado.item.abierto = false; else abrirApagado(); }
    }

    function cerrarTodo() {
        if (loaderAgente.item) loaderAgente.item.abierto = false;
        if (loaderMovil.item) loaderMovil.item.abierto = false;
        if (loaderBrujula.item) loaderBrujula.item.abierto = false;
        if (loaderFlujo.item) loaderFlujo.item.abierto = false;
        if (loaderMesa.item) loaderMesa.item.abierto = false;
        if (loaderModoJuego.item) loaderModoJuego.item.abierto = false;
        lanzador.abierto = false; centro.abierto = false;
        if (loaderApagado.item) loaderApagado.item.abierto = false;
        if (loaderWallpapers.item) loaderWallpapers.item.abierto = false;
        if (loaderPortapapeles.item) loaderPortapapeles.item.abierto = false;
        if (loaderMenu.item) loaderMenu.item.abierto = false;
        chuleta.abierto = false;
        if (loaderImpresora.item) loaderImpresora.item.abierto = false;
        if (loaderSonido.item) loaderSonido.item.abierto = false;
        if (loaderDisco.item) loaderDisco.item.abierto = false;
        if (loaderRed.item) loaderRed.item.abierto = false;
        if (loaderSistema.item) loaderSistema.item.abierto = false;
        if (loaderModos.item) loaderModos.item.abierto = false;
        if (loaderDoctor.item) loaderDoctor.item.abierto = false;
        if (loaderVista.item) loaderVista.item.abierto = false;
        if (loaderIA.item) loaderIA.item.abierto = false;
        if (loaderNota.item) loaderNota.item.abierto = false;
        resumen.abierto = false;
    }
    IpcHandler {
        target: "wallpapers"
        function toggle(): void { const a = loaderWallpapers.item?.abierto ?? false; cerrarTodo(); if (!a) cargar(loaderWallpapers).abierto = true; }
    }
    IpcHandler {
        target: "portapapeles"
        function toggle(): void { const a = loaderPortapapeles.item?.abierto ?? false; cerrarTodo(); if (!a) cargar(loaderPortapapeles).abierto = true; }
        function copiarId(id: string): void { cargar(loaderPortapapeles).copiar({ id: id }); }   // lo mismo que un clic (pruebas)
    }
    // Impresora (SUPER+A y luego I): qs ipc call impresora toggle
    IpcHandler {
        target: "impresora"
        function toggle(): void { const a = loaderImpresora.item?.abierto ?? false; cerrarTodo(); if (!a) cargar(loaderImpresora).abierto = true; }
        function estado(): string {
            const imp = loaderImpresora.item;
            return JSON.stringify({abierto:imp?.abierto ?? false,estado:imp?.textoEstado ?? "",trabajos:imp?.trabajos.length ?? 0});
        }
    }
    // Estudio de audio (SUPER+CTRL+S): qs ipc call sonido toggle · abrir <salidas|entradas|apps|rutas> · cerrar · estado
    IpcHandler {
        target: "sonido"
        function toggle(): void { const a = loaderSonido.item?.abierto ?? false; cerrarTodo(); if (!a) cargar(loaderSonido).abierto = true; }
        function abrir(pagina: string): void { cerrarTodo(); cargar(loaderSonido).abrirEn(pagina); }
        function cerrar(): void { if (loaderSonido.item) loaderSonido.item.abierto = false; }
        function estado(): string {
            const s = loaderSonido.item;
            return JSON.stringify({
                abierto: s?.abierto ?? false,
                cargado: s?.cargado ?? false,
                pagina: s?.pagina ?? 0,
                salidas: s?.salidas?.length ?? 0,
                entradas: s?.entradas?.length ?? 0,
                apps: s?.appsSalida?.length ?? 0,
                salidaActiva: s?.salidaActiva?.name ?? "",
                desalineadas: s?.desalineadas ?? 0
            });
        }
    }
    // Estudio de almacenamiento (SUPER+CTRL+A): qs ipc call disco toggle · abrir <discos|explorador|limpieza|salud> · cerrar · estado
    IpcHandler {
        target: "disco"
        function toggle(): void { const a = loaderDisco.item?.abierto ?? false; cerrarTodo(); if (!a) cargar(loaderDisco).abierto = true; }
        function abrir(pagina: string): void { cerrarTodo(); cargar(loaderDisco).abrirEn(pagina); }
        function cerrar(): void { if (loaderDisco.item) loaderDisco.item.abierto = false; }
        function estado(): string {
            const d = loaderDisco.item;
            return JSON.stringify({
                abierto: d?.abierto ?? false,
                cargado: d?.cargado ?? false,
                pagina: d?.pagina ?? 0,
                discos: d?.discos?.length ?? 0,
                rutaActual: d?.rutaActual ?? "",
                librePrincipal: d?.principal?.libre ?? 0,
                porcentajePrincipal: d?.principal?.porcentaje ?? 0,
                ocupado: !!((d?.ocupacion ?? "") !== "" || d?.cargandoExplorar || d?.cargandoLimpieza || d?.cargandoSalud || d?.cargandoDuplicados)
            });
        }
    }
    // Estudio de red, Bluetooth y puertos locales (SUPER+CTRL+R): qs ipc call red toggle · abrir <wifi|bluetooth|puertos|diag> · cerrar · estado
    IpcHandler {
        target: "red"
        function toggle(): void { const a = loaderRed.item?.abierto ?? false; cerrarTodo(); if (!a) cargar(loaderRed).abierto = true; }
        function abrir(pagina: string): void { cerrarTodo(); cargar(loaderRed).abrirEn(pagina); }
        function cerrar(): void { if (loaderRed.item) loaderRed.item.abierto = false; }
        function estado(): string {
            const r = loaderRed.item;
            return JSON.stringify({
                abierto: r?.abierto ?? false,
                cargado: r?.cargado ?? false,
                pagina: r?.pagina ?? 0,
                interfaz: r?.resumen?.interfaz ?? "",
                conectado: r?.resumen?.conectado ?? false,
                puertos: r?.puertos?.length ?? 0,
                ocupado: !!((r?.ocupacion ?? "") !== "" || r?.escaneandoWifi || r?.cargandoBt || r?.cargandoPuertos || r?.cargandoDiag)
            });
        }
    }
    // Estudio de sistema, procesos y servicios (SUPER+CTRL+E): qs ipc call sistema toggle · abrir <rendimiento|procesos|servicios|arranque> · cerrar · estado
    IpcHandler {
        target: "sistema"
        function toggle(): void { const a = loaderSistema.item?.abierto ?? false; cerrarTodo(); if (!a) cargar(loaderSistema).abierto = true; }
        function abrir(pagina: string): void { cerrarTodo(); cargar(loaderSistema).abrirEn(pagina); }
        function cerrar(): void { if (loaderSistema.item) loaderSistema.item.abierto = false; }
        function estado(): string {
            const s = loaderSistema.item;
            return JSON.stringify({
                abierto: s?.abierto ?? false,
                cargado: s?.cargado ?? false,
                pagina: s?.pagina ?? 0,
                cpuPct: s?.snap?.cpu?.pct ?? 0,
                ramPct: s?.snap?.memoria?.pct ?? 0,
                procesos: s?.procesos?.length ?? 0,
                perfil: s?.snap?.perfil ?? "",
                ocupado: !!((s?.ocupacion ?? "") !== "" || s?.cargandoProcesos || s?.cargandoServicios || s?.cargandoArranque)
            });
        }
    }
    // Orquestador reversible de modos de entorno (SUPER+CTRL+M): qs ipc call modos toggle | activar <normal|enfoque|presentacion|bateria> | cerrar | estado
    IpcHandler {
        target: "modos"
        function toggle(): void { const a = loaderModos.item?.abierto ?? false; cerrarTodo(); if (!a) cargar(loaderModos).abierto = true; }
        function activar(modo: string): void { const m = cargar(loaderModos); m.activar(modo); }
        function cerrar(): void { if (loaderModos.item) loaderModos.item.abierto = false; }
        function estado(): string {
            const m = loaderModos.item;
            return JSON.stringify({
                abierto: m?.abierto ?? false,
                modo: m?.datos?.modo ?? "normal",
                etiqueta: m?.datos?.etiqueta ?? "Normal",
                ocupando: m?.ocupando ?? false
            });
        }
    }
    // Orion Doctor: diagnóstico integral y auto-auditoría (< 3 s): qs ipc call doctor toggle | ejecutar | cerrar | estado
    IpcHandler {
        target: "doctor"
        function toggle(): void { const a = loaderDoctor.item?.abierto ?? false; cerrarTodo(); if (!a) cargar(loaderDoctor).abierto = true; }
        function ejecutar(): void { cerrarTodo(); const d = cargar(loaderDoctor); d.abierto = true; d.auditar(); }
        function cerrar(): void { if (loaderDoctor.item) loaderDoctor.item.abierto = false; }
        function estado(): string {
            const d = loaderDoctor.item;
            return JSON.stringify({
                abierto: d?.abierto ?? false,
                cargando: d?.cargando ?? false,
                estado: d?.datos?.estado ?? "OK",
                duracionMs: d?.datos?.duracion_ms ?? 0
            });
        }
    }
    IpcHandler {
        target: "menu"
        function cerrar(): void { if (loaderMenu.item) loaderMenu.item.abierto = false; }
        // Menú con las opciones que diga quien llama (scripts y módulos Lua), por scripts/menu.sh:
        //   menu.sh "Título" '[{"icono":983324,"texto":"…","cmd":"…"}]'
        // Llega en base64: «qs ipc call» parte los argumentos por las comas.
        function json(titulo: string, opcionesB64: string): void {
            cerrarTodo();
            try { cargar(loaderMenu).abrirCon(titulo, JSON.parse(Qt.atob(opcionesB64))); }   // Qt.atob ya devuelve el texto en UTF-8
            catch (e) { console.warn("menu json:", e); }
        }
        // Asistente local sobre lo seleccionado (SUPER+ALT+A → scripts/ia.sh)
        function ia(): void {
            cerrarTodo();
            const c = "~/.config/hypr/scripts/ia.sh ";
            cargar(loaderMenu).abrirCon("Asistente · sobre el texto seleccionado", [
                { icono: 0xF0284, texto: "Resumir",                    cmd: c + "resumir" },
                { icono: 0xF0E1E, texto: "Corregir ortografía",        cmd: c + "corregir" },
                { icono: 0xF03EB, texto: "Redactar mejor",             cmd: c + "mejorar" },
                { icono: 0xF02D7, texto: "Explicar (texto o error)",   cmd: c + "explicar" },
                { icono: 0xF05CA, texto: "Traducir",                   cmd: c + "traducir" },
                { icono: 0xF06A9, texto: "Preguntar sobre el texto…",  cmd: c + "preguntar" }
            ]);
        }
        // Modo concentración (SUPER+SHIFT+F): opciones según haya sesión o no
        function concentracion(): void {
            cerrarTodo();
            const q = "qs ipc call concentracion ";
            cargar(loaderMenu).abrirCon(Concentracion.activo ? "Concentración · quedan " + Concentracion.texto() : "Concentración",
                Concentracion.activo
                ? [ { icono: 0xF0415, texto: "Añadir 10 min", cmd: q + "sumar 10" },
                    { icono: 0xF04DB, texto: "Terminar ahora", cmd: q + "terminar" } ]
                : [ { icono: 0xF04FE, texto: "25 min (pomodoro)", cmd: q + "empezar 25" },
                    { icono: 0xF04FE, texto: "50 min",             cmd: q + "empezar 50" },
                    { icono: 0xF04FE, texto: "90 min",             cmd: q + "empezar 90" } ]);
        }
        // Pantalla externa conectada (modulos/presentacion.lua; SUPER+ALT+V)
        function pantalla(nombre: string): void {
            cerrarTodo();
            const h = f => `hyprctl dispatch 'pantalla.${f}("${nombre}") or hl.dsp.no_op()'`;
            cargar(loaderMenu).abrirCon("Pantalla conectada: " + nombre, [
                { icono: 0xF0379, texto: "Duplicar (proyector)",  cmd: h("duplicar") },
                { icono: 0xF0E51, texto: "Extender a la derecha", cmd: h("extender") },
                { icono: 0xF0379, texto: "Solo la externa",       cmd: h("solo_externa") },
                { icono: 0xF0322, texto: "Solo el portátil",      cmd: h("solo_portatil") }
            ]);
        }
        // Grabar pantalla (SUPER+ALT+R → grabar.sh)
        function grabar(): void {
            cerrarTodo();
            const c = "~/.config/hypr/scripts/grabar.sh ";
            cargar(loaderMenu).abrirCon("Grabar pantalla", [
                { icono: 0xF0A6D, texto: "Región",                cmd: c + "region" },
                { icono: 0xF0E51, texto: "Pantalla completa",     cmd: c + "pantalla" },
                { icono: 0xF075A, texto: "Región con audio",      cmd: c + "region-audio" },
                { icono: 0xF075A, texto: "Pantalla con audio",    cmd: c + "pantalla-audio" },
                { icono: 0xF0D78, texto: "Región como GIF",       cmd: c + "gif" }
            ]);
        }
        // Filtros de pantalla (SUPER+ALT+S → modulos/shaders.lua)
        function shaders(): void {
            cerrarTodo();
            const h = n => `hyprctl dispatch 'shader.poner("${n}") or hl.dsp.no_op()'`;
            cargar(loaderMenu).abrirCon("Filtro de pantalla", [
                { icono: 0xF0156, texto: "Ninguno",              cmd: h("") },
                { icono: 0xF0E4D, texto: "Escala de grises",     cmd: h("grises") },
                { icono: 0xF00BA, texto: "Papel (sepia)",        cmd: h("papel") },
                { icono: 0xF03D8, texto: "Colores vivos",        cmd: h("vivo") },
                { icono: 0xF0594, texto: "Invertido",            cmd: h("invertido") }
            ]);
        }
        // Mejora de sonido (SUPER+ALT+E → scripts/sonido.sh, EasyEffects)
        function sonido(actual: string): void {
            cerrarTodo();
            const c = "~/.config/hypr/scripts/sonido.sh ";
            const m = (n, t) => (actual === n ? "● " : "") + t;
            cargar(loaderMenu).abrirCon("Sonido de las bocinas", [
                { icono: 0xF075A, texto: m("Portatil", "Música (más cuerpo y brillo)"), cmd: c + "Portatil" },
                { icono: 0xF036C, texto: m("Voz", "Voz (clases, vídeos, llamadas)"),    cmd: c + "Voz" },
                { icono: 0xF0581, texto: m("off", "Sin efectos"),                       cmd: c + "off" }
            ]);
        }
        function capturas(): void {
            cerrarTodo();
            const c = "~/.config/hypr/scripts/capturas.sh ";
            cargar(loaderMenu).abrirCon("Capturas", [
                { icono: 0xF0A6D, texto: "Región",            cmd: c + "region" },
                { icono: 0xF0E51, texto: "Pantalla completa", cmd: c + "pantalla" },
                { icono: 0xF10AC, texto: "Ventana activa",    cmd: c + "ventana" },
                { icono: 0xF051B, texto: "Pantalla en 5 s",   cmd: c + "temporizador" },
                { icono: 0xF03EB, texto: "Región y anotar",   cmd: c + "anotar" },
                { icono: 0xF0EF1, texto: "Copiar texto (OCR)", cmd: "~/.config/hypr/scripts/ocr.sh" }
            ]);
        }
    }

    // Wi-Fi y Bluetooth (clic en la red de la barra, clic derecho en los botones del centro):
    // la pestaña Conexiones del centro de control.  qs ipc call conexiones toggle · wifi · bluetooth · estado
    IpcHandler {
        target: "conexiones"
        function toggle(): void { const a = centro.abierto && centro.seccion === "conexiones"; cerrarTodo(); if (!a) centro.abrirEn("conexiones"); }
        function wifi(): void { cerrarTodo(); centro.abrirEn("conexiones", "wifi"); }
        function bluetooth(): void { cerrarTodo(); centro.abrirEn("conexiones", "bluetooth"); }
        function estado(): string {
            const l = centro.listaConexiones;
            return `wifi=${l.wifi ? "si" : "no"} redes=${l.redes.length} bt=${l.adaptador?.enabled ?? false} dispositivos=${l.dispositivos.length}`;
        }
    }

    // Recordatorios (también: «recordar 20m …» en el lanzador)
    IpcHandler {
        target: "recordatorios"
        function agregar(texto: string): string {
            const r = Recordatorios.interpretar(texto);
            if (!r) return "no entendí la hora";
            Recordatorios.agregar(r.cuando, r.texto); return "ok: " + Recordatorios.cuandoTexto(r.cuando);
        }
        function lista(): string { return Recordatorios.lista.map(x => `${x.id}  ${Recordatorios.cuandoTexto(x.cuando)}  ${x.texto}`).join("\n"); }
        function borrar(id: string): void { Recordatorios.borrar(id); }
    }

    // Vista general (SUPER+ESPACIO, SUPER + 3 dedos arriba): qs ipc call vista toggle
    IpcHandler {
        target: "vista"
        function toggle(): void { const a = loaderVista.item?.abierto ?? false; cerrarTodo(); if (!a) cargar(loaderVista).alternar(); }   // alternar(): captura para el zoom y abre
        function datos(): string {   // diagnóstico: monitor y ventanas
            const m = Hyprland.focusedMonitor;
            return `monitor ${m?.name} ${m?.width}x${m?.height} @${m?.x},${m?.y} escala ${m?.scale} · ` +
                   Hyprland.toplevels.values.slice(0, 3).map(t => `${t.address} ws${t.workspace?.id} at=${t.lastIpcObject?.at} size=${t.lastIpcObject?.size}`).join(" | ");
        }
    }

    // Asistente local, nota rápida, resumen del día, actualizaciones y pausas
    IpcHandler {
        target: "ia"
        function abrir(accion: string, pregunta: string): void { cerrarTodo(); cargar(loaderIA).abrirCon(accion, pregunta); }
        function estado(): string {
            const x = loaderIA.item;
            return `${x?.accion ?? ""} pensando=${x?.pensando ?? false} caracteres=${x?.respuesta.length ?? 0} error=${x?.error ?? ""}`;
        }
    }
    IpcHandler {
        target: "nota"
        function abrir(): void { const a = loaderNota.item?.abierto ?? false; cerrarTodo(); if (!a) cargar(loaderNota).abierto = true; }
    }
    IpcHandler {
        target: "resumen"
        function mostrar(): void { cerrarTodo(); resumen.mostrar(); }
    }
    IpcHandler {
        target: "actualizaciones"
        function refrescar(): void { Actualizaciones.refrescar(); }
        function estado(): string { return `repos=${Actualizaciones.repos} aur=${Actualizaciones.aur} noticias=${Actualizaciones.noticias} vulnerables=${Actualizaciones.vulnerables}`; }
        function simular(n: int): void { Actualizaciones.repos = n; Actualizaciones.listo = true; }   // para ver el módulo de la barra
    }
    IpcHandler {
        target: "pausas"
        function estado(): string { return `${Pausas.seguidos} min seguidos de ${Pausas.minutos}`; }
    }

    // Chuleta de atajos (SUPER+H): qs ipc call chuleta toggle
    IpcHandler {
        target: "chuleta"
        function toggle(): void { const a = chuleta.abierto; cerrarTodo(); chuleta.abierto = !a; }
        function buscar(texto: string): void { cerrarTodo(); chuleta.abierto = true; chuleta.buscar(texto); }
    }

    // Ayuda al mantener SUPER sola (atajos.lua avisa al pulsar y al soltar)
    IpcHandler {
        target: "ayudaSuper"
        function mantener(): void { if (!chuleta.abierto) ayudaSuper.mantener(); }
        function soltar(): void { ayudaSuper.soltar(); }
        function estado(): string { return JSON.stringify({ visible: ayudaSuper.visible, pulsada: ayudaSuper.pulsada, interrumpida: ayudaSuper.interrumpida, motivo: ayudaSuper.motivo, cursor: ayudaSuper.cursorAntes, esenciales: ayudaSuper.esenciales.length }); }
    }

    // Cargador.qml (enchufar/desenchufar)
    IpcHandler {
        target: "cargador"
        function estado(): string { return Cargador.conBateria ? `batería · antes ${Cargador.perfilAntes}` : "cargador"; }
        function simular(que: string): void { que === "bat" ? Cargador.alDesenchufar() : Cargador.alEnchufar(); }
    }

    IpcHandler {
        target: "concentracion"
        function empezar(minutos: int): void { Concentracion.empezar(minutos); }
        function sumar(minutos: int): void { Concentracion.sumar(minutos); }
        function terminar(): void { Concentracion.terminar(false); }
        function estado(): string { return Concentracion.activo ? "quedan " + Concentracion.texto() : "inactivo"; }
    }

    // Avisar a las barras de que algo cambió:  qs ipc call barra refrescar buds
    // (buds, modo-juego, red, brillo o todo). Lo usan modo_juego.lua, tema.sh y Buds Manager.
    IpcHandler {
        target: "barra"
        function refrescar(que: string): void {
            for (const b of barras.instances) b.refrescar(que);
        }
    }
}
