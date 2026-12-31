// Isla viva: la isla del reloj se transforma según lo que pasa (estado compartido en Isla.qml).
//   reposo   ◷ 23:43 │ mar 24 nov          (o la cita cercana en lugar de la fecha)
//   música   carátula · canción · ondas │ 23:43       (pasa el ratón: se abre el minirreproductor)
//   aviso    icono ━━━━━━○── 41 %   o   icono texto   (volumen, brillo, micro, carga… durante 1,6 s)
// El ancho cambia con un pequeño rebote y el contenido entra deslizándose.
// Clic: Brújula · clic central con música: pausa / reanuda.
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Widgets

IslaBarra {
    id: reloj
    required property date fecha
    property var cita: null
    property real anchoDisponible: 0
    property var ayuda: null
    property var ventana: null          // la barra (para anclar el minirreproductor)
    property bool avisos: true          // esta isla enseña los avisos (la del monitor enfocado)
    signal pulsado()

    readonly property string hora: Qt.formatTime(fecha, "HH:mm")
    readonly property string fechaBreve: fecha.toLocaleDateString(Qt.locale("es_CO"), "ddd d MMM").replace(/\./g, "")
    readonly property string fechaCompleta: fecha.toLocaleDateString(Qt.locale("es_CO"), "dddd, d 'de' MMMM")
    readonly property bool conFecha: !cita && anchoDisponible >= 180
    readonly property bool conCita: !!cita && anchoDisponible >= 130

    readonly property bool privado: EstadoEscritorio.privacidad || EstadoEscritorio.capturaPrivada
    readonly property string modo: avisos && Isla.aviso && Isla.enBarra ? "aviso"
                                 : Concentracion.activo ? "zen"
                                 : Isla.suena && !privado && anchoDisponible >= 300 ? "musica"
                                 : "reposo"
    readonly property Item capa: modo === "aviso" ? capaAviso : modo === "zen" ? capaZen : modo === "musica" ? capaMusica : capaReposo
    // Modo zen: lo que queda de la sesión de concentración (puede pasar de 1 si se añadió tiempo)
    readonly property real fraccionZen: Math.max(0, Math.min(1, Concentracion.restante / Math.max(1, Concentracion.minutos * 60)))

    function g(cp) { return String.fromCodePoint(cp); }
    // segundos → «3:07» (o «1:02:45» si pasa de una hora)
    function tiempo(seg) {
        const t = Math.max(0, Math.floor(seg)), h = Math.floor(t / 3600), m = Math.floor(t % 3600 / 60), s = t % 60;
        return (h > 0 ? h + ":" + String(m).padStart(2, "0") : m) + ":" + String(s).padStart(2, "0");
    }




    tinte: modo === "aviso" ? .10 : zona.containsMouse ? .09 : modo === "musica" ? .06 : .04
    acento: modo === "aviso" ? Isla.tono : Paleta.acento
    implicitWidth: capa.implicitWidth + 24
    Behavior on implicitWidth {
        enabled: EstiloPanel.movimiento
        NumberAnimation { duration: EstiloPanel.lento; easing.type: Easing.OutBack; easing.overshoot: 1.3 }
    }
    Behavior on tinte { NumberAnimation { duration: EstiloPanel.normal } }

    Accessible.role: Accessible.Button
    Accessible.name: modo === "aviso" ? Isla.texto + (Isla.detalle ? ", " + Isla.detalle : "")
                   : modo === "musica" ? hora + ", sonando " + Isla.titulo + (Isla.artista ? " de " + Isla.artista : "")
                   : hora + ", " + fechaCompleta + (conCita ? ", " + cita.titulo + ", " + cita.cuando : "")
    Accessible.onPressAction: reloj.pulsado()

    // Halo del acento que destella con cada aviso
    RectangularShadow {
        id: destello
        anchors.fill: parent; z: -1
        visible: EstiloPanel.profundidad && opacity > 0
        radius: height / 2; blur: 18; spread: -2
        color: Qt.alpha(Isla.tono, .55)
        opacity: 0
    }
    Connections {
        target: Isla
        function onNumeroChanged() {
            if (reloj.modo !== "aviso" || !EstiloPanel.movimiento) return;
            latido.restart();
        }
    }
    ParallelAnimation {
        id: latido
        SequentialAnimation {
            NumberAnimation { target: iconoAviso; property: "scale"; to: 1.25; duration: 70; easing.type: Easing.OutCubic }
            NumberAnimation { target: iconoAviso; property: "scale"; to: 1; duration: EstiloPanel.lento; easing.type: Easing.OutBack }
        }
        SequentialAnimation {
            NumberAnimation { target: destello; property: "opacity"; to: 1; duration: 70 }
            NumberAnimation { target: destello; property: "opacity"; to: 0; duration: 600; easing.type: Easing.OutCubic }
        }
    }

    // Halo atmosférico difuminado de la carátula dentro de la isla de música
    ClippingRectangle {
        anchors { fill: parent; margins: 1 }
        radius: height / 2
        color: "transparent"
        visible: EstiloPanel.profundidad && reloj.modo === "musica" && Isla.caratula !== "" && !reloj.privado
        Image {
            id: haloBarraCaratula
            anchors.fill: parent
            source: Isla.caratula
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(64, 64)
            asynchronous: true
            visible: false
        }
        MultiEffect {
            anchors.fill: parent
            source: haloBarraCaratula
            visible: haloBarraCaratula.status === Image.Ready
            blurEnabled: true; blur: 1; blurMax: 32
            saturation: .55
            opacity: EstiloPanel.fondoClaro ? .18 : .24
        }
    }

    Item {
        anchors { fill: parent; leftMargin: 4; rightMargin: 4 }
        clip: true

        // ── Reposo: punto vivo con pulso, hora duotono y fecha (o cita cercana) ──
        IslaCapa {
            id: capaReposo
            activa: reloj.modo === "reposo"
            Item {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: 6; implicitHeight: 6
                property real pulso: 1
                SequentialAnimation on pulso {
                    running: reloj.modo === "reposo" && EstiloPanel.movimiento
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.45; duration: 1800; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1.0; duration: 1800; easing.type: Easing.InOutSine }
                }
                RectangularShadow {
                    anchors.fill: parent
                    visible: EstiloPanel.profundidad
                    radius: width / 2; blur: 8; spread: 0
                    color: Qt.alpha(Paleta.acento, .65 * parent.pulso)
                }
                Rectangle {
                    anchors.fill: parent; radius: height / 2
                    color: Paleta.acento
                    opacity: .65 + .35 * parent.pulso
                }
            }
            Row {
                spacing: 0
                Text {
                    text: Qt.formatTime(reloj.fecha, "HH")
                    color: Paleta.texto
                    font { family: Paleta.fuente; pixelSize: 13; bold: true; features: { "tnum": 1 } }
                }
                Text {
                    text: ":"
                    color: Paleta.acento
                    font { family: Paleta.fuente; pixelSize: 13; bold: true }
                }
                Text {
                    text: Qt.formatTime(reloj.fecha, "mm")
                    color: Paleta.texto
                    font { family: Paleta.fuente; pixelSize: 13; weight: Font.DemiBold; features: { "tnum": 1 } }
                }
            }
            Rectangle {
                visible: reloj.conFecha || reloj.conCita
                implicitWidth: 1; implicitHeight: 12
                color: EstiloPanel.bordeFuerte
            }
            Text {
                visible: reloj.conFecha
                text: reloj.fechaBreve
                color: EstiloPanel.secundario
                font { family: Paleta.fuente; pixelSize: 12; weight: Font.Medium }
            }
            Text {
                visible: reloj.conCita
                Layout.preferredWidth: Math.min(implicitWidth, Math.max(36, Math.min(170, reloj.anchoDisponible - 112)))
                text: reloj.cita ? (reloj.anchoDisponible >= 210 ? reloj.cita.titulo + " · " : "") + reloj.cita.cuando : ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Paleta.acento
                font { family: Paleta.fuente; pixelSize: 12; weight: Font.DemiBold }
            }
        }

        // ── Música: carátula, canción, ondas y la hora ──
        IslaCapa {
            id: capaMusica
            activa: reloj.modo === "musica"
            RowLayout {   // la canción: solo aquí se abre el minirreproductor (la hora no)
                id: cancion
                spacing: 8
                IslaCaratula { lado: 22; Layout.alignment: Qt.AlignVCenter }
                Text {
                    Layout.maximumWidth: Math.max(60, Math.min(200, reloj.anchoDisponible - 260))
                    text: Isla.titulo
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Paleta.texto
                    font { family: Paleta.fuente; pixelSize: 12; weight: Font.DemiBold }
                }
                Row {   // ondas de cava (las mismas que antes iban a la derecha de la barra)
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 2
                    Repeater {
                        model: 6
                        Rectangle {
                            required property int index
                            width: 3; radius: width / 2
                            height: 3 + (Isla.ondas[index + 2] / 100) * 13
                            anchors.verticalCenter: parent.verticalCenter
                            gradient: Gradient {
                                GradientStop { position: 0; color: Paleta.acento }
                                GradientStop { position: 1; color: Paleta.acento2 }
                            }
                            // cava llega a 60 fps; SmoothedAnimation conserva la velocidad al cambiar de destino
                            Behavior on height { SmoothedAnimation { velocity: -1; duration: 90 } }
                        }
                    }
                }
            }
            Rectangle { implicitWidth: 1; implicitHeight: 12; color: EstiloPanel.bordeFuerte }
            Text {
                text: reloj.hora
                color: Paleta.texto
                font { family: Paleta.fuente; pixelSize: 13; bold: true; features: { "tnum": 1 } }
            }
        }

        // ── Zen: anillo que se vacía con la sesión de concentración, cuenta atrás y hora ──
        IslaCapa {
            id: capaZen
            activa: reloj.modo === "zen"
            Item {
                implicitWidth: 18; implicitHeight: 18
                Layout.alignment: Qt.AlignVCenter
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: "transparent"; strokeColor: EstiloPanel.velo; strokeWidth: 2
                        PathAngleArc { centerX: 9; centerY: 9; radiusX: 7.5; radiusY: 7.5; startAngle: 0; sweepAngle: 360 }
                    }
                    ShapePath {
                        fillColor: "transparent"; strokeColor: Paleta.acento; strokeWidth: 2
                        capStyle: ShapePath.RoundCap
                        PathAngleArc {
                            centerX: 9; centerY: 9; radiusX: 7.5; radiusY: 7.5; startAngle: -90
                            sweepAngle: 360 * reloj.fraccionZen
                            Behavior on sweepAngle { NumberAnimation { duration: 900 } }
                        }
                    }
                }
            }
            Text {
                text: Concentracion.texto()
                color: Qt.lighter(Paleta.acento, 1.08)
                font { family: Paleta.fuente; pixelSize: 13; bold: true; features: { "tnum": 1 } }
            }
            Rectangle { implicitWidth: 1; implicitHeight: 12; color: EstiloPanel.bordeFuerte }
            Text {
                text: reloj.hora
                color: EstiloPanel.tenue
                font { family: Paleta.fuente; pixelSize: 12; weight: Font.Medium; features: { "tnum": 1 } }
            }
        }

        // ── Aviso: volumen, brillo, micro, mensajes y notificaciones ──
        IslaCapa {
            id: capaAviso
            activa: reloj.modo === "aviso"
            spacing: Isla.valor >= 0 ? 12 : 8
            IconImage {   // notificaciones: el icono de la app
                visible: Isla.imagen !== ""
                implicitSize: 18
                source: Isla.imagen
                scale: iconoAviso.scale
            }
            Glifo {
                id: iconoAviso
                visible: Isla.imagen === ""
                text: Isla.icono
                color: Isla.apagado ? Paleta.gris : Qt.lighter(Isla.tono, 1.08)
                font { family: Paleta.mono; pixelSize: 16 }
            }
            Rectangle {   // barra con punta luminosa
                visible: Isla.valor >= 0
                implicitWidth: 120; implicitHeight: 4
                radius: height / 2
                color: EstiloPanel.velo
                Rectangle {
                    id: relleno
                    height: parent.height; radius: height / 2
                    width: parent.width * Math.min(1, Math.max(0, Isla.valor))
                    color: Isla.tono
                    Behavior on width { NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutCubic } }
                }
                Rectangle {
                    visible: !Isla.apagado
                    x: relleno.width - width / 2; anchors.verticalCenter: parent.verticalCenter
                    width: 10; height: 10; radius: height / 2
                    color: Qt.lighter(Isla.tono, 1.25)
                    RectangularShadow {
                        anchors.fill: parent; z: -1
                        visible: EstiloPanel.profundidad
                        radius: parent.radius; blur: 8
                        color: Qt.alpha(Isla.tono, .7)
                    }
                }
            }
            Text {
                visible: Isla.valor >= 0
                Layout.preferredWidth: 38
                horizontalAlignment: Text.AlignRight
                text: Math.round(Isla.valor * 100) + " %"
                color: Isla.apagado ? Paleta.gris : Paleta.texto
                font { family: Paleta.fuente; pixelSize: 12; bold: true; features: { "tnum": 1 } }
            }
            RowLayout {
                id: textoAviso
                visible: Isla.valor < 0 && (Isla.texto !== "" || Isla.detalle !== "")
                spacing: 4
                readonly property real maxTotal: Math.max(100, Math.min(480, reloj.anchoDisponible - 92))
                readonly property real maxTitulo: Isla.detalle !== "" ? Math.max(60, Math.min(180, maxTotal * 0.4)) : Math.min(320, maxTotal)
                Text {
                    id: tituloAviso
                    visible: Isla.texto !== ""
                    Layout.maximumWidth: textoAviso.maxTitulo
                    text: Isla.texto
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Isla.apagado ? EstiloPanel.tenue : Paleta.texto
                    font { family: Paleta.fuente; pixelSize: 12; weight: Font.DemiBold }
                }
                Text {
                    visible: Isla.texto !== "" && Isla.detalle !== ""
                    text: "—"
                    textFormat: Text.PlainText
                    color: EstiloPanel.tenue
                    font { family: Paleta.fuente; pixelSize: 12 }
                }
                Text {
                    id: detalleAviso
                    visible: Isla.detalle !== ""
                    Layout.maximumWidth: Math.max(60, textoAviso.maxTotal - (tituloAviso.visible ? Math.min(tituloAviso.implicitWidth, textoAviso.maxTitulo) + 20 : 0))
                    text: Isla.detalle
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: EstiloPanel.secundario
                    font { family: Paleta.fuente; pixelSize: 12 }
                }
                Text {
                    visible: Isla.pendientes > 0
                    text: "+" + Isla.pendientes
                    textFormat: Text.PlainText
                    color: Isla.tono
                    font { family: Paleta.fuente; pixelSize: 11; bold: true; features: { "tnum": 1 } }
                }
            }
        }
    }

    // Progreso de la canción: un hilo de luz en el borde inferior de la isla
    Rectangle {
        visible: reloj.modo === "musica" && (Isla.jugador?.lengthSupported ?? false) && Isla.jugador.length >= 1
        anchors { left: parent.left; bottom: parent.bottom; leftMargin: 16; bottomMargin: 2 }
        height: 1.5; radius: height / 2
        width: (parent.width - 32) * Math.min(1, (Isla.jugador?.position ?? 0) / Math.max(1, Isla.jugador?.length ?? 1))
        color: Qt.alpha(Paleta.acento, .7)
        Behavior on width { NumberAnimation { duration: 900 } }
    }
    Timer {   // la posición no se actualiza sola
        interval: 1000; repeat: true
        running: (reloj.modo === "musica" || mini.visible) && Isla.suena
        onTriggered: Isla.jugador?.positionChanged()
    }

    MouseArea {
        id: zona
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: (e) => {
            if (e.button === Qt.RightButton) {
                if (reloj.modo === "aviso" && Isla.notificacion) { Isla.cerrarAviso(); reloj.ayuda?.ocultar(); }
                return;
            }
            if (e.button === Qt.MiddleButton) { if (Isla.jugador?.canTogglePlaying) Isla.jugador.togglePlaying(); return; }
            if (reloj.modo === "aviso" && Isla.notificacion) {
                const n = Isla.notificacion;
                const accion = (!reloj.privado && n && n.actions) ? Array.from(n.actions).find(a => a.identifier === "default") : null;
                Isla.cerrarAviso();
                reloj.ayuda?.ocultar();
                if (accion) accion.invoke();
                else {
                    Origen.marcar(reloj, reloj.ventana?.screen?.name ?? "");
                    Quickshell.execDetached(["qs", "ipc", "call", "notificaciones", "toggle"]);
                }
                return;
            }
            mini.cerrar();
            Origen.marcar(reloj, reloj.ventana?.screen?.name ?? "");   // Brújula (o el menú) nace de la isla
            if (reloj.modo === "zen") { Quickshell.execDetached(["qs", "ipc", "call", "menu", "concentracion"]); return; }
            reloj.pulsado();
        }
        onEntered: {
            if (reloj.modo === "aviso" && Isla.notificacion) {
                Isla.pausar(true);
                const d = Isla.detalle.length > 160 ? Isla.detalle.slice(0, 159) + "…" : Isla.detalle;
                const txt = Isla.texto + (d ? "\n" + d : "");
                if (txt) reloj.ayuda?.mostrar(reloj, txt);
            } else if (reloj.modo !== "musica") {
                reloj.ayuda?.mostrar(reloj, reloj.fechaCompleta);
            }
        }
        onPositionChanged: (m) => {
            const p = cancion.mapFromItem(zona, m.x, m.y);
            reloj.sobreCancion = reloj.modo === "musica" && p.x >= -4 && p.x <= cancion.width + 4;
        }
        onExited: {
            if (Isla.pausado) Isla.pausar(false);
            reloj.sobreCancion = false;
            reloj.ayuda?.ocultar();
        }
    }
    // El minirreproductor sale al dejar el puntero sobre la canción y se va al salir de ella (y de él)
    property bool sobreCancion: false
    onSobreCancionChanged: { if (sobreCancion) { cerrarMini.stop(); abrirMini.restart(); } else { abrirMini.stop(); cerrarMini.restart(); } }
    Timer { id: abrirMini; interval: 350; onTriggered: if (reloj.modo === "musica" && reloj.sobreCancion) mini.abrir() }
    Timer { id: cerrarMini; interval: 300; onTriggered: if (!reloj.sobreCancion && !sobreMini.hovered) mini.cerrar() }
    onModoChanged: {
        if (modo !== "musica") mini.cerrar();
        if (modo !== "aviso") {
            if (Isla.pausado) Isla.pausar(false);
            if (zona.containsMouse) reloj.ayuda?.ocultar();
        }
    }

    // ── Minirreproductor: la isla «se abre» hacia abajo ──
    PopupWindow {
        id: mini
        property bool abierto: false
        function abrir() { if (!reloj.ventana) return; cerrando.stop(); visible = true; abierto = true; }
        function cerrar() { if (!abierto) return; abierto = false; cerrando.restart(); }
        Timer { id: cerrando; interval: EstiloPanel.normal + 20; onTriggered: if (!mini.abierto) mini.visible = false }

        anchor.window: reloj.ventana
        anchor.rect.x: reloj.mapToItem(null, 0, 0).x + reloj.width / 2 - implicitWidth / 2
        anchor.rect.y: reloj.mapToItem(null, 0, 0).y + reloj.height + 6   // debajo de la isla, sin taparla
        implicitWidth: 360
        implicitHeight: 168
        color: "transparent"

        Item {
            id: tarjetaMini
            x: 12; y: 0
            width: parent.width - 24; height: 146
            transformOrigin: Item.Top
            // nace con el tamaño de la isla y crece con rebote
            scale: mini.abierto ? 1 : .55
            opacity: mini.abierto ? 1 : 0
            Behavior on scale { NumberAnimation { duration: EstiloPanel.lento; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }
            Behavior on opacity { NumberAnimation { duration: EstiloPanel.rapido } }

            FondoPanel { anchors.fill: parent; radio: EstiloPanel.rPanel; acento: Paleta.acento; opacidad: EstiloPanel.opacidadPanel }
            // Halo atmosférico difuminado de la carátula, recortado dentro de la tarjeta
            ClippingRectangle {
                anchors { fill: parent; margins: 1 }
                radius: EstiloPanel.rPanel - 1
                color: "transparent"
                visible: EstiloPanel.profundidad && Isla.caratula !== "" && !reloj.privado
                Image {
                    id: fondoCaratula
                    anchors.fill: parent
                    source: Isla.caratula
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(96, 96)
                    asynchronous: true
                    visible: false
                }
                MultiEffect {
                    anchors.fill: parent
                    source: fondoCaratula
                    visible: fondoCaratula.status === Image.Ready
                    blurEnabled: true; blur: 1; blurMax: 48
                    saturation: .45
                    opacity: EstiloPanel.fondoClaro ? .18 : .26
                }
            }

            MouseArea {
                anchors.fill: parent   // solo para que los clics no atraviesen la tarjeta
            }
            // HoverHandler (no MouseArea): sigue viendo el puntero encima de los botones, así el
            // minirreproductor se queda abierto mientras el ratón esté en cualquier parte de la tarjeta
            HoverHandler {
                id: sobreMini
                onHoveredChanged: hovered ? cerrarMini.stop() : cerrarMini.restart()
            }

            RowLayout {
                anchors { fill: parent; margins: 16 }
                spacing: 16
                IslaCaratula { lado: 80; Layout.alignment: Qt.AlignVCenter }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Text {
                        Layout.fillWidth: true
                        text: Isla.titulo
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Paleta.texto
                        font { family: Paleta.fuente; pixelSize: 14; bold: true }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: text !== ""
                        text: Isla.artista
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: EstiloPanel.tenue
                        font { family: Paleta.fuente; pixelSize: 12 }
                    }
                    RowLayout {
                        Layout.topMargin: 4
                        spacing: 8
                        IslaBoton { glifo: reloj.g(0xF04AE); onPulsado: Isla.jugador?.previous() }
                        IslaBoton { glifo: reloj.g((Isla.jugador?.isPlaying ?? false) ? 0xF03E4 : 0xF040A); principal: true; onPulsado: Isla.jugador?.togglePlaying() }
                        IslaBoton { glifo: reloj.g(0xF04AD); onPulsado: Isla.jugador?.next() }
                        Item { Layout.fillWidth: true }
                        IslaBoton {
                            glifo: reloj.g(0xF0CB8)
                            Accessible.name: "Abrir letras en modo cine"
                            onPulsado: {
                                mini.cerrar();
                                Quickshell.execDetached(["qs", "ipc", "call", "letras", "toggle"]);
                            }
                        }
                    }
                    Item {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        visible: (Isla.jugador?.lengthSupported ?? false) && Isla.jugador.length >= 1
                        implicitHeight: 14
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: zonaSeek.containsMouse ? 6 : 4
                            radius: height / 2
                            color: EstiloPanel.velo
                            Behavior on height { NumberAnimation { duration: EstiloPanel.rapido } }
                            Rectangle {
                                height: parent.height; radius: height / 2
                                width: parent.width * Math.min(1, (Isla.jugador?.position ?? 0) / Math.max(1, Isla.jugador?.length ?? 1))
                                color: Paleta.acento
                                Behavior on width { enabled: !zonaSeek.pressed; NumberAnimation { duration: 900 } }
                            }
                        }
                        MouseArea {
                            id: zonaSeek
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: (Isla.jugador?.canSeek ?? false) ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: (m) => {
                                if (!(Isla.jugador?.canSeek ?? false) || Isla.jugador.length < 1) return;
                                const frac = Math.max(0, Math.min(1, m.x / Math.max(1, width)));
                                Isla.jugador.position = frac * Isla.jugador.length;
                                Isla.jugador.positionChanged();
                            }
                        }
                    }
                    RowLayout {   // tiempos: transcurrido · total
                        Layout.fillWidth: true
                        visible: (Isla.jugador?.lengthSupported ?? false) && Isla.jugador.length >= 1
                        Text {
                            text: reloj.tiempo(Isla.jugador?.position ?? 0)
                            color: EstiloPanel.tenue
                            font { family: Paleta.fuente; pixelSize: 11; weight: Font.Medium; features: { "tnum": 1 } }
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: reloj.tiempo(Isla.jugador?.length ?? 0)
                            color: EstiloPanel.tenue
                            font { family: Paleta.fuente; pixelSize: 11; weight: Font.Medium; features: { "tnum": 1 } }
                        }
                    }
                }
            }
        }
    }


}
