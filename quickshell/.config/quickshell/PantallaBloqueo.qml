// Una superficie por monitor. Bloqueo.qml comparte la entrada y coordina la sesión.
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import Quickshell.Services.UPower

WlSessionLockSurface {
    id: superficie
    required property var estado
    color: Paleta.fondo

    property string confirmarEnergia: ""
    Timer { id: cancelarEnergia; interval: 4000; onTriggered: superficie.confirmarEnergia = "" }
    function pedirEnergia(id, accion) {
        if (id !== "suspend" && confirmarEnergia !== id) {
            confirmarEnergia = id;
            cancelarEnergia.restart();
            return;
        }
        confirmarEnergia = "";
        cancelarEnergia.stop();
        accion();
    }

    SystemClock { id: reloj; precision: SystemClock.Minutes }
    // El escritorio se aleja al bloquear y vuelve al desbloquear (encima de todo, solo durante la transición)
    TransicionBloqueo { anchors.fill: parent; z: 100; estado: superficie.estado; pantalla: superficie.screen?.name ?? "" }

    Item {
        id: escena
        anchors.fill: parent
        readonly property bool compacto: width < 760 || height < 620
        readonly property bool horizontal: width >= 760
        readonly property real margen: compacto ? EstiloPanel.e5 : Math.round(Math.min(136, width * .077))
        readonly property color claro: Paleta.sobreImagen
        readonly property color tenue: Qt.alpha(claro, .78)
        readonly property color luz: Qt.tint(Paleta.acento, Qt.alpha(claro, EstiloPanel.fondoClaro ? .58 : .24))
        readonly property color reflejo: Qt.tint(Paleta.acento2, Qt.alpha(claro, EstiloPanel.fondoClaro ? .58 : .24))
        readonly property bool privado: EstadoEscritorio.privacidad
        readonly property var citaCercana: {
            if (privado) return null;
            const ahora = reloj.date;
            const e = Eventos.proximos(1)[0];
            if (!e || e.todoDia) return null;
            const min = Math.round((e.inicio - ahora) / 60000);
            if (e.inicio <= ahora && e.fin > ahora) return { titulo: e.titulo, cuando: "ahora" };
            return min >= 0 && min <= 120 ? { titulo: e.titulo, cuando: min <= 1 ? "ya" : "en " + min + " min" } : null;
        }

        opacity: 0
        Component.onCompleted: opacity = 1
        Behavior on opacity { NumberAnimation { duration: EstiloPanel.lento; easing.type: Easing.OutCubic } }
        states: State { when: superficie.estado.saliendo; PropertyChanges { target: escena; opacity: 0 } }

        Image {
            anchors.fill: parent
            source: "file://" + Quickshell.env("HOME") + "/.local/state/tema/wallpaper"
            sourceSize.width: Math.max(1280, Math.min(2560, escena.width))
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: escena.horizontal ? Gradient.Horizontal : Gradient.Vertical
                GradientStop { position: 0; color: Qt.alpha("black", .90) }
                GradientStop { position: .37; color: Qt.alpha("black", escena.horizontal ? .78 : .67) }
                GradientStop { position: .72; color: Qt.alpha("black", escena.horizontal ? .26 : .58) }
                GradientStop { position: 1; color: Qt.alpha("black", escena.horizontal ? .08 : .80) }
            }
        }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: parent.height * .34
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 1; color: Qt.alpha("black", .75) }
            }
        }

        ColumnLayout {
            id: centro
            x: escena.horizontal ? escena.margen : (parent.width - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: escena.compacto ? -12 : -24
            width: Math.max(1, Math.min(480, parent.width - escena.margen * 2))
            spacing: escena.compacto ? EstiloPanel.e2 : EstiloPanel.e4

            RowLayout {
                spacing: 8
                Glifo {
                    text: String.fromCodePoint(0xF033E)
                    alto: 20
                    color: escena.luz
                    font.pixelSize: 14
                }
                Text {
                    text: "SESIÓN BLOQUEADA"
                    color: escena.claro
                    font { family: Paleta.fuente; pixelSize: 11; bold: true; letterSpacing: 1.4 }
                }
            }

            Row {
                id: cifras
                readonly property int tam: escena.width < 400 ? 62 : escena.compacto ? 104 : 150
                spacing: 2
                Accessible.name: Qt.formatTime(reloj.date, "HH:mm")

                Text {
                    text: Qt.formatTime(reloj.date, "HH")
                    color: escena.claro
                    topPadding: -Math.round(cifras.tam * .18)
                    bottomPadding: -Math.round(cifras.tam * .15)
                    font {
                        family: Paleta.fuente
                        pixelSize: cifras.tam
                        weight: Font.DemiBold
                        letterSpacing: -3
                        features: { "tnum": 1 }
                    }
                }
                Text {
                    id: dosPuntos
                    text: ":"
                    color: escena.claro
                    opacity: .64
                    topPadding: -Math.round(cifras.tam * .18)
                    bottomPadding: -Math.round(cifras.tam * .15)
                    font {
                        family: Paleta.fuente
                        pixelSize: cifras.tam
                        weight: Font.Light
                        letterSpacing: -3
                    }
                    SequentialAnimation on opacity {
                        running: EstiloPanel.movimiento && !superficie.estado.saliendo
                        loops: Animation.Infinite
                        NumberAnimation { to: .26; duration: 900; easing.type: Easing.InOutSine }
                        NumberAnimation { to: .68; duration: 900; easing.type: Easing.InOutSine }
                    }
                }
                Text {
                    text: Qt.formatTime(reloj.date, "mm")
                    color: Qt.tint(escena.claro, Qt.alpha(escena.reflejo, .48))
                    topPadding: -Math.round(cifras.tam * .18)
                    bottomPadding: -Math.round(cifras.tam * .15)
                    font {
                        family: Paleta.fuente
                        pixelSize: cifras.tam
                        weight: Font.Light
                        letterSpacing: -3
                        features: { "tnum": 1 }
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                readonly property string fecha: reloj.date.toLocaleDateString(Qt.locale("es_CO"), "dddd, d 'de' MMMM")
                text: fecha.charAt(0).toUpperCase() + fecha.slice(1)
                color: escena.claro
                elide: Text.ElideRight
                font { family: Paleta.fuente; pixelSize: escena.compacto ? 16 : 20; weight: Font.Medium }
            }

            Rectangle {
                implicitWidth: 56
                implicitHeight: 2
                radius: EstiloPanel.rPunto
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: escena.luz }
                    GradientStop { position: 1; color: "transparent" }
                }
            }

            // Vistazo contextual (clima + próxima cita, o indicador de privacidad)
            Flow {
                Layout.fillWidth: true
                spacing: 8
                visible: escena.privado || Clima.listo || !!escena.citaCercana

                Rectangle {
                    visible: escena.privado
                    implicitWidth: filaPriv.implicitWidth + 24; implicitHeight: 28; radius: height / 2
                    color: Qt.alpha("black", .34)
                    border { width: 1; color: Qt.alpha(escena.reflejo, .42) }
                    RowLayout {
                        id: filaPriv
                        anchors.centerIn: parent
                        spacing: 8
                        Glifo { text: String.fromCodePoint(0xF0483); alto: 16; color: escena.reflejo; font.pixelSize: 13 }
                        Text {
                            text: "Modo privacidad"
                            color: escena.claro
                            font { family: Paleta.fuente; pixelSize: 12; weight: Font.Medium }
                        }
                    }
                }

                Rectangle {
                    visible: !escena.privado && Clima.listo
                    implicitWidth: filaClima.implicitWidth + 24; implicitHeight: 28; radius: height / 2
                    color: Qt.alpha("black", .30)
                    border { width: 1; color: Qt.alpha("white", .14) }
                    RowLayout {
                        id: filaClima
                        anchors.centerIn: parent
                        spacing: 8
                        Text {
                            text: Clima.icono(Clima.codigo, Clima.deDia)
                            color: escena.luz
                            font { family: Paleta.mono; pixelSize: 13 }
                        }
                        Text {
                            text: Math.round(Clima.temp) + "° · " + Clima.texto(Clima.codigo)
                            color: escena.claro
                            font { family: Paleta.fuente; pixelSize: 12; weight: Font.Medium }
                        }
                    }
                }

                Rectangle {
                    visible: !escena.privado && !!escena.citaCercana
                    implicitWidth: Math.min(centro.width, filaCita.implicitWidth + 24); implicitHeight: 28; radius: height / 2
                    color: Qt.alpha("black", .30)
                    border { width: 1; color: Qt.alpha(escena.luz, .38) }
                    RowLayout {
                        id: filaCita
                        anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                        spacing: 8
                        Glifo { text: String.fromCodePoint(0xF00F0); alto: 16; color: escena.luz; font.pixelSize: 13 }
                        Text {
                            Layout.fillWidth: true
                            text: escena.citaCercana ? escena.citaCercana.titulo + " · " + escena.citaCercana.cuando : ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: escena.claro
                            font { family: Paleta.fuente; pixelSize: 12; weight: Font.Medium }
                        }
                    }
                }
            }

            Item {
                id: tarjeta
                Layout.fillWidth: true
                Layout.topMargin: escena.compacto ? EstiloPanel.e1 : EstiloPanel.e2
                readonly property int margen: escena.compacto ? EstiloPanel.e3 : EstiloPanel.e4
                implicitHeight: formulario.implicitHeight + margen * 2

                FondoPanel {
                    anchors.fill: parent
                    radio: EstiloPanel.rPanel
                    opacidad: EstiloPanel.opacidadPanel
                }
                ColumnLayout {
                    id: formulario
                    anchors { top: parent.top; left: parent.left; right: parent.right; margins: tarjeta.margen }
                    spacing: escena.compacto ? EstiloPanel.e2 : EstiloPanel.e3

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Item {
                            id: avatar
                            implicitWidth: escena.compacto ? 36 : 48
                            implicitHeight: implicitWidth
                            readonly property string usuario: Quickshell.env("USER") || "?"
                            FileView {
                                id: hayCara
                                path: Quickshell.env("HOME") + "/.face"
                                printErrors: false
                            }
                            Connections {
                                target: superficie.estado
                                function onVersionAvatarChanged() { hayCara.reload(); }
                            }
                            Rectangle {
                                anchors.fill: parent
                                radius: height / 2
                                color: EstiloPanel.elevada
                                border {
                                    width: 1
                                    color: superficie.estado.clave.length > 0
                                        ? Qt.alpha(Paleta.acento, .62) : EstiloPanel.bordeFuerte
                                }
                                Behavior on border.color { ColorAnimation { duration: EstiloPanel.rapido } }
                            }
                            MarcoFondo {
                                anchors { fill: parent; margins: 2 }
                                radio: height / 2
                                Image {
                                    id: foto
                                    anchors.fill: parent
                                    source: hayCara.loaded
                                        ? "file://" + Quickshell.env("HOME") + "/.face?v=" + superficie.estado.versionAvatar
                                        : ""
                                    cache: false
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    sourceSize { width: 96; height: 96 }
                                }
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: foto.status !== Image.Ready
                                text: avatar.usuario.charAt(0).toUpperCase()
                                color: Paleta.acento
                                font { family: Paleta.fuente; pixelSize: 20; weight: Font.Bold }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                Layout.fillWidth: true
                                text: {
                                    const h = reloj.date.getHours();
                                    return h < 6 ? "Dulces sueños" : h < 13 ? "Buenos días" : h < 20 ? "Buenas tardes" : "Buenas noches";
                                }
                                color: EstiloPanel.tenue
                                font { family: Paleta.fuente; pixelSize: 12 }
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.fillWidth: true
                                text: avatar.usuario.charAt(0).toUpperCase() + avatar.usuario.slice(1)
                                textFormat: Text.PlainText
                                color: Paleta.texto
                                font { family: Paleta.fuente; pixelSize: 16; weight: Font.DemiBold }
                                elide: Text.ElideRight
                            }
                        }
                    }

                    Item {
                        id: campo
                        Layout.fillWidth: true
                        implicitHeight: escena.compacto ? 44 : 52
                        readonly property color tono: superficie.estado.error ? Paleta.peligro
                            : superficie.estado.comprobando ? Paleta.aviso : Paleta.acento

                        transform: Translate { id: desplazar; x: 0 }
                        SequentialAnimation {
                            id: sacudida
                            NumberAnimation { target: desplazar; property: "x"; to: -8; duration: 45 }
                            NumberAnimation { target: desplazar; property: "x"; to: 6; duration: 60 }
                            NumberAnimation { target: desplazar; property: "x"; to: -3; duration: 60 }
                            NumberAnimation { target: desplazar; property: "x"; to: 0; duration: 45 }
                        }
                        Connections {
                            target: superficie.estado
                            function onErrorChanged() {
                                if (superficie.estado.error && EstiloPanel.movimiento) sacudida.restart();
                            }
                            function onClaveChanged() {
                                if (entrada.text !== superficie.estado.clave) entrada.text = superficie.estado.clave;
                            }
                        }

                        RectangularShadow {
                            anchors.fill: parent
                            visible: EstiloPanel.profundidad && (superficie.estado.error || superficie.estado.comprobando || superficie.estado.clave.length > 0)
                            radius: EstiloPanel.rControl
                            blur: 16; spread: -3
                            color: Qt.alpha(campo.tono, .24)
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: EstiloPanel.rControl
                            color: EstiloPanel.fondoClaro ? EstiloPanel.elevada : Qt.alpha(Paleta.fondo, .55)
                            border {
                                width: 1
                                color: (superficie.estado.error || superficie.estado.comprobando || superficie.estado.clave.length > 0)
                                    ? Qt.alpha(campo.tono, .65) : EstiloPanel.bordeFuerte
                            }
                            Behavior on border.color { ColorAnimation { duration: EstiloPanel.rapido } }
                        }

                        RowLayout {
                            anchors { fill: parent; leftMargin: 12; rightMargin: 8 }
                            spacing: 8

                            Glifo {
                                text: String.fromCodePoint(superficie.estado.error ? 0xF0026 : 0xF033E)
                                alto: campo.height
                                color: campo.tono
                                font.pixelSize: 16
                            }
                            Item {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.fillHeight: true
                                clip: true
                                visible: !superficie.estado.comprobando && superficie.estado.clave.length > 0

                                Row {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: !superficie.estado.mostrarClave
                                    spacing: 4
                                    Repeater {
                                        model: Math.min(superficie.estado.clave.length, Math.floor(parent.width / 12), 22)
                                        Rectangle {
                                            width: 8; height: width
                                            radius: height / 2
                                            color: Paleta.texto
                                            scale: EstiloPanel.movimiento ? 0.4 : 1
                                            Component.onCompleted: scale = 1
                                            Behavior on scale {
                                                NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutBack }
                                            }
                                        }
                                    }
                                }
                                Text {
                                    anchors { verticalCenter: parent.verticalCenter; left: parent.left; right: parent.right }
                                    visible: superficie.estado.mostrarClave
                                    text: superficie.estado.clave
                                    textFormat: Text.PlainText
                                    elide: Text.ElideLeft
                                    color: Paleta.texto
                                    font { family: Paleta.mono; pixelSize: 13 }
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                visible: superficie.estado.comprobando || superficie.estado.clave.length === 0
                                text: superficie.estado.comprobando ? "Verificando…"
                                    : superficie.estado.error ? "Contraseña incorrecta" : "Contraseña"
                                color: superficie.estado.error ? Paleta.peligro : EstiloPanel.tenue
                                font { family: Paleta.fuente; pixelSize: 14 }
                                elide: Text.ElideRight
                            }
                            Rectangle {
                                id: botonOjo
                                visible: !superficie.estado.comprobando && superficie.estado.clave.length > 0 && campo.width >= 200
                                implicitWidth: 32; implicitHeight: 32
                                radius: height / 2
                                color: zonaOjo.containsMouse ? EstiloPanel.rellenoActivo : "transparent"
                                Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
                                Glifo {
                                    anchors.centerIn: parent
                                    text: String.fromCodePoint(superficie.estado.mostrarClave ? 0xF0209 : 0xF0208)
                                    alto: 20
                                    color: superficie.estado.mostrarClave ? Paleta.acento : EstiloPanel.tenue
                                    font.pixelSize: 14
                                }
                                MouseArea {
                                    id: zonaOjo
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        superficie.estado.mostrarClave = !superficie.estado.mostrarClave;
                                        entrada.forceActiveFocus();
                                    }
                                }
                            }
                            Rectangle {
                                id: botonEntrar
                                visible: !superficie.estado.comprobando && campo.width >= 172
                                implicitWidth: 32; implicitHeight: 32
                                radius: height / 2
                                readonly property bool listo: superficie.estado.clave.length > 0
                                color: listo ? Paleta.acento : EstiloPanel.rellenoActivo
                                Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
                                Text {
                                    anchors.centerIn: parent
                                    text: "↵"
                                    color: parent.listo ? Paleta.sobreAcento : EstiloPanel.tenue
                                    font { family: Paleta.mono; pixelSize: 14; weight: Font.Bold }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: parent.listo ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: if (parent.listo) superficie.estado.enviar()
                                }
                            }
                        }

                        TextInput {
                            id: entrada
                            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                            width: Math.max(0, parent.width - (botonOjo.visible ? 80 : botonEntrar.visible ? 44 : 0))
                            opacity: 0
                            focus: true
                            echoMode: TextInput.Password
                            Accessible.name: "Contraseña"
                            enabled: !superficie.estado.comprobando
                            onTextChanged: superficie.estado.clave = text
                            Keys.onReturnPressed: superficie.estado.enviar()
                            Keys.onEnterPressed: superficie.estado.enviar()
                            Keys.onEscapePressed: {
                                superficie.confirmarEnergia = "";
                                superficie.estado.clave = "";
                            }
                            Keys.onPressed: (e) => { if (e.key === Qt.Key_CapsLock) avisoMayus.restart(); }
                            Component.onCompleted: forceActiveFocus()
                        }
                        Timer { id: avisoMayus; interval: 150; onTriggered: superficie.estado.leerMayus() }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: superficie.estado.bloqMayus ? "Bloq Mayús activado"
                            : superficie.estado.error ? superficie.estado.intentos + (superficie.estado.intentos === 1 ? " intento fallido" : " intentos fallidos")
                            : "Enter para desbloquear"
                        color: superficie.estado.bloqMayus ? Paleta.aviso : EstiloPanel.tenue
                        font { family: Paleta.fuente; pixelSize: 12 }
                        elide: Text.ElideRight
                    }
                }
            }
        }

        // ── Barra inferior: estado, energía (2 clics) y música interactiva ─
        RowLayout {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom
                leftMargin: escena.margen; rightMargin: escena.margen; bottomMargin: escena.compacto ? 12 : 32 }
            spacing: 8
            visible: escena.height >= 360

            // Batería con icono y color dinámico
            Rectangle {
                readonly property var bat: UPower.displayDevice
                readonly property int pct: Math.round(bat ? (bat.percentage > 1 ? bat.percentage : bat.percentage * 100) : 0)
                readonly property bool cargando: !UPower.onBattery
                readonly property color tono: cargando ? Paleta.exito : pct <= 10 ? Paleta.peligro : pct <= 20 ? Paleta.aviso : escena.luz
                visible: bat?.isLaptopBattery ?? false
                implicitWidth: filaBat.implicitWidth + 24; implicitHeight: 32; radius: height / 2
                color: Qt.alpha("black", .32)
                border { width: 1; color: Qt.alpha("white", .12) }
                RowLayout {
                    id: filaBat
                    anchors.centerIn: parent
                    spacing: 8
                    Glifo {
                        text: String.fromCodePoint(parent.parent.cargando ? 0xF0084 : parent.parent.pct >= 95 ? 0xF0079
                            : 0xF007A + Math.max(0, Math.min(8, Math.floor(parent.parent.pct / 10) - 1)))
                        alto: 20
                        color: parent.parent.tono
                        font.pixelSize: 14
                    }
                    Text {
                        text: parent.parent.pct + " %"
                        color: escena.claro
                        font { family: Paleta.fuente; pixelSize: 12; weight: Font.DemiBold; features: { "tnum": 1 } }
                    }
                }
            }

            // Distribución real de teclado
            Rectangle {
                implicitWidth: filaTec.implicitWidth + 24; implicitHeight: 32; radius: height / 2
                color: Qt.alpha("black", .32)
                border { width: 1; color: Qt.alpha("white", .12) }
                RowLayout {
                    id: filaTec
                    anchors.centerIn: parent
                    spacing: 8
                    Glifo { text: String.fromCodePoint(0xF030C); alto: 20; color: escena.reflejo; font.pixelSize: 14 }
                    Text {
                        text: superficie.estado.distribucion
                        textFormat: Text.PlainText
                        color: escena.claro
                        font { family: Paleta.fuente; pixelSize: 12 }
                    }
                }
            }

            // Controles rápidos de energía (Reiniciar y Apagar con confirmación de 2 clics)
            Rectangle {
                implicitWidth: filaEnergia.implicitWidth + 8
                implicitHeight: 32; radius: height / 2
                color: Qt.alpha("black", .32)
                border { width: 1; color: Qt.alpha("white", .12) }
                RowLayout {
                    id: filaEnergia
                    anchors.centerIn: parent
                    spacing: 4
                    Repeater {
                        model: [
                            { id: "suspend", icon: 0xF0904, tono: escena.reflejo, texto: "¿Suspender?", fn: () => superficie.estado.suspender() },
                            { id: "reboot",  icon: 0xF0709, tono: Paleta.aviso,   texto: "¿Reiniciar?", fn: () => superficie.estado.reiniciar() },
                            { id: "power",   icon: 0xF0425, tono: Paleta.peligro, texto: "¿Apagar?",    fn: () => superficie.estado.apagar() }
                        ]
                        Rectangle {
                            id: btnE
                            required property var modelData
                            readonly property bool esperando: superficie.confirmarEnergia === modelData.id
                            implicitWidth: esperando ? rowE.implicitWidth + 16 : 24
                            implicitHeight: 24; radius: height / 2
                            color: esperando ? Qt.alpha(modelData.tono, .30)
                                : zonaE.containsMouse ? Qt.alpha("white", .14) : "transparent"
                            border { width: esperando ? 1 : 0; color: Qt.alpha(modelData.tono, .72) }
                            Behavior on implicitWidth { NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutCubic } }
                            Row {
                                id: rowE
                                anchors.centerIn: parent
                                spacing: 4
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: String.fromCodePoint(btnE.modelData.icon)
                                    color: zonaE.containsMouse || btnE.esperando ? btnE.modelData.tono : escena.tenue
                                    font { family: Paleta.mono; pixelSize: 13 }
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: btnE.esperando
                                    text: btnE.modelData.texto
                                    color: escena.claro
                                    font { family: Paleta.fuente; pixelSize: 11; weight: Font.DemiBold }
                                }
                            }
                            MouseArea {
                                id: zonaE
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: superficie.pedirEnergia(btnE.modelData.id, btnE.modelData.fn)
                            }
                        }
                    }
                }
            }

            Item { Layout.fillWidth: true }

            // Tarjeta interactiva de música (MPRIS)
            Rectangle {
                id: musica
                readonly property var j: Mpris.players.values.find(p => p.isPlaying)
                    ?? Mpris.players.values.find(p => !!p.trackTitle) ?? null
                readonly property real progreso: (j?.lengthSupported && j.length >= 1)
                    ? Math.max(0, Math.min(1, (j.position ?? 0) / j.length)) : 0
                visible: !!j && !escena.privado && escena.height >= 440
                implicitWidth: Math.min(360, Math.max(220, escena.width * .42))
                Layout.preferredWidth: implicitWidth
                Layout.maximumWidth: 360
                implicitHeight: 56; radius: EstiloPanel.rTarjeta
                color: Qt.alpha("black", .38)
                border { width: 1; color: Qt.alpha("white", .14) }
                clip: true

                Timer {
                    interval: 1000; repeat: true
                    running: musica.visible && (musica.j?.isPlaying ?? false)
                    onTriggered: musica.j?.positionChanged()
                }

                RowLayout {
                    anchors { fill: parent; leftMargin: 8; rightMargin: 8; topMargin: 4; bottomMargin: 4 }
                    spacing: 8

                    MarcoFondo {
                        implicitWidth: 40; implicitHeight: 40
                        radio: EstiloPanel.rChip
                        Rectangle {
                            anchors.fill: parent
                            radius: EstiloPanel.rChip
                            color: Qt.alpha("white", .08)
                        }
                        Image {
                            id: caratula
                            anchors.fill: parent
                            source: musica.j?.trackArtUrl ?? ""
                            fillMode: Image.PreserveAspectCrop
                            sourceSize { width: 80; height: 80 }
                            asynchronous: true
                        }
                        Glifo {
                            anchors.centerIn: parent
                            visible: caratula.status !== Image.Ready
                            text: String.fromCodePoint(0xF075A)
                            alto: 20
                            color: escena.reflejo
                            font.pixelSize: 16
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 0
                        Text {
                            Layout.fillWidth: true
                            text: musica.j?.trackTitle || musica.j?.identity || ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: escena.claro
                            font { family: Paleta.fuente; pixelSize: 12; weight: Font.DemiBold }
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: text !== ""
                            text: musica.j?.trackArtist ?? ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: escena.tenue
                            font { family: Paleta.fuente; pixelSize: 11 }
                        }
                    }

                    Row {
                        spacing: 2
                        Repeater {
                            model: [
                                { icon: 0xF04AE, ok: musica.j?.canGoPrevious ?? false, fn: () => musica.j?.previous() },
                                { icon: (musica.j?.isPlaying ?? false) ? 0xF03E4 : 0xF040A, ok: musica.j?.canTogglePlaying ?? false, fn: () => musica.j?.togglePlaying(), principal: true },
                                { icon: 0xF04AD, ok: musica.j?.canGoNext ?? false, fn: () => musica.j?.next() }
                            ]
                            Rectangle {
                                id: btnM
                                required property var modelData
                                implicitWidth: modelData.principal ? 30 : 26
                                implicitHeight: implicitWidth
                                radius: height / 2
                                color: modelData.principal ? Qt.alpha(escena.luz, zonaM.containsMouse ? .38 : .24)
                                    : zonaM.containsMouse ? Qt.alpha("white", .14) : "transparent"
                                opacity: modelData.ok ? 1 : .40
                                Text {
                                    anchors.centerIn: parent
                                    text: String.fromCodePoint(btnM.modelData.icon)
                                    color: escena.claro
                                    font { family: Paleta.mono; pixelSize: btnM.modelData.principal ? 14 : 12 }
                                }
                                MouseArea {
                                    id: zonaM
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: btnM.modelData.ok
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: btnM.modelData.fn()
                                }
                            }
                        }
                    }
                }

                // Hilo sutil de progreso
                Rectangle {
                    visible: (musica.j?.lengthSupported ?? false) && musica.j.length >= 1
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 12; rightMargin: 12; bottomMargin: 2 }
                    height: 2; radius: height / 2
                    color: Qt.alpha("white", .14)
                    Rectangle {
                        height: parent.height; radius: height / 2
                        width: parent.width * musica.progreso
                        color: escena.luz
                        Behavior on width { NumberAnimation { duration: 900 } }
                    }
                }
            }
        }
    }
}
