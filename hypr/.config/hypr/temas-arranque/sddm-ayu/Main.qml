// Inicio de sesión de SDDM · Obsidian Atelier (Ayu Glass).
// sincronizar-sddm.sh publica el fondo, la foto y los colores activos de tema.sh.
// Compatible con Qt 6 puro (sin dependencias de Quickshell).
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts

Rectangle {
    id: root
    width: 1920
    height: 1080
    color: cFondo

    Tema { id: tema }
    readonly property color cFondo: tema.fondo
    readonly property color cTexto: tema.texto
    readonly property color cAcento: tema.acento
    readonly property color cAcento2: tema.acento2
    readonly property color cExito: tema.exito
    readonly property color cAviso: tema.aviso
    readonly property color cPeligro: tema.peligro
    readonly property color cTenue: Qt.tint(cFondo, Qt.alpha(cTexto, tema.claro ? .82 : .68))
    readonly property color cSuperficie: tema.claro
        ? Qt.tint(cFondo, Qt.alpha("white", .72))
        : Qt.tint(cFondo, Qt.alpha(cTexto, .06))
    readonly property color cElevada: tema.claro
        ? Qt.tint(cFondo, Qt.alpha("white", .90))
        : Qt.tint(cFondo, Qt.alpha(cTexto, .09))
    readonly property color cBorde: Qt.alpha(tema.claro ? "black" : cTexto, tema.claro ? .12 : .13)
    readonly property color cBordeFuerte: Qt.alpha(tema.claro ? "black" : cTexto, tema.claro ? .18 : .20)
    readonly property color cImagen: "#f3efe0"
    readonly property color cLuz: Qt.tint(cAcento, Qt.alpha(cImagen, tema.claro ? .58 : .24))
    readonly property color cReflejo: Qt.tint(cAcento2, Qt.alpha(cImagen, tema.claro ? .58 : .24))
    readonly property color cSobreAcento: tema.claro ? "#f7f8fa" : cFondo
    readonly property string fuente: config.font || "Adwaita Sans"
    readonly property string mono: "JetBrainsMono Nerd Font"
    readonly property bool conGpu: GraphicsInfo.api !== GraphicsInfo.Software
    readonly property bool horizontal: width >= 820 && height >= 460
    readonly property bool compacto: !horizontal || height < 620 || width < 1040
    readonly property real margen: compacto ? 20 : Math.round(Math.min(72, width * .045))

    // Estado de sesión, usuario, teclado y confirmación de energía
    property var users: []
    property var sessions: []
    property int userIndex: {
        const last = userModel.lastUser;
        if (last && users.length) {
            const idx = users.indexOf(last);
            if (idx >= 0) return idx;
        }
        return 0;
    }
    property string userName: users.length > 0 ? users[Math.max(0, Math.min(userIndex, users.length - 1))]
                                               : (userModel.lastUser || "")
    property int sessionIndex: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0
    property bool busy: false
    property int attempts: 0
    property bool error: false
    property bool showPassword: false
    property string confirmPower: ""
    property date now: new Date()
    property bool colonVisible: true

    readonly property string saludo: {
        const h = root.now.getHours();
        return h < 6 ? "Dulces sueños" : h < 13 ? "Buenos días" : h < 20 ? "Buenas tardes" : "Buenas noches";
    }
    readonly property string hostLabel: {
        try { return sddm.hostName || ""; } catch (e) { return ""; }
    }
    readonly property string layoutLabel: {
        const cur = keyboard.layouts[keyboard.currentLayout];
        return cur ? (cur.shortName || cur.longName || "latam") : "latam";
    }
    readonly property int layoutCount: Math.max(1, keyboard.layouts ? keyboard.layouts.length : 1)
    readonly property int sessionCount: Math.max(1, sessionModel.rowCount())

    Repeater {
        model: userModel
        delegate: Item {
            required property string name
            Component.onCompleted: {
                if (root.users.indexOf(name) < 0) root.users = root.users.concat([name]);
            }
        }
    }
    Repeater {
        model: sessionModel
        delegate: Item {
            required property string name
            required property int index
            Component.onCompleted: {
                var s = root.sessions.slice();
                s[index] = name;
                root.sessions = s;
            }
        }
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: {
            root.now = new Date();
            root.colonVisible = !root.colonVisible;
        }
    }

    Timer { id: failTimer; interval: 2600; onTriggered: root.error = false }
    Timer { id: cancelConfirmTimer; interval: 4000; onTriggered: root.confirmPower = "" }

    Connections {
        target: sddm
        function onLoginFailed() {
            root.busy = false;
            root.showPassword = false;
            root.attempts++;
            root.error = true;
            password.text = "";
            password.forceActiveFocus();
            sacudida.restart();
            failTimer.restart();
        }
        function onLoginSucceeded() {
            root.busy = false;
            root.showPassword = false;
        }
    }

    function doLogin() {
        if (password.text === "" || busy || !userName) return;
        confirmPower = "";
        showPassword = false;
        busy = true;
        sddm.login(userName, password.text, sessionIndex);
    }

    function cycleUser() {
        if (users.length <= 1) return;
        userIndex = (userIndex + 1) % users.length;
        password.forceActiveFocus();
    }

    function cycleSession() {
        if (sessionCount <= 1) return;
        sessionIndex = (sessionIndex + 1) % sessionCount;
        password.forceActiveFocus();
    }

    function cycleLayout() {
        if (layoutCount <= 1) return;
        keyboard.currentLayout = (keyboard.currentLayout + 1) % layoutCount;
        password.forceActiveFocus();
    }

    function triggerPower(id, needsConfirm, action) {
        if (needsConfirm && root.confirmPower !== id) {
            root.confirmPower = id;
            cancelConfirmTimer.restart();
            return;
        }
        root.confirmPower = "";
        cancelConfirmTimer.stop();
        action();
    }

    function cancelar() {
        if (root.confirmPower !== "") {
            root.confirmPower = "";
            cancelConfirmTimer.stop();
        }
        password.text = "";
        password.forceActiveFocus();
    }

    Shortcut { sequence: "F1"; onActivated: root.cycleSession() }
    Shortcut { sequence: "F2"; onActivated: root.cycleLayout() }
    Shortcut { sequence: "Escape"; onActivated: root.cancelar() }

    Item {
        id: escena
        anchors.fill: parent
        opacity: 0
        Component.onCompleted: opacity = 1
        Behavior on opacity { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }

        // ── Capa de fondo cinematográfica a pantalla completa ────────────
        Item {
            id: fondoCapa
            anchors.fill: parent
            clip: true

            Image {
                id: fondoImagen
                anchors.fill: parent
                source: config.background
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
                scale: 1.0
                transformOrigin: Item.Center

                SequentialAnimation on scale {
                    running: root.conGpu
                    loops: Animation.Infinite
                    NumberAnimation { to: 1.025; duration: 26000; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1.0; duration: 26000; easing.type: Easing.InOutSine }
                }
            }

            // Velo atmosférico asimétrico (unificado con PantallaBloqueo.qml)
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    orientation: root.horizontal ? Gradient.Horizontal : Gradient.Vertical
                    GradientStop { position: 0; color: Qt.alpha("black", root.horizontal ? .76 : .82) }
                    GradientStop { position: .42; color: Qt.alpha("black", root.horizontal ? .52 : .64) }
                    GradientStop { position: .78; color: Qt.alpha("black", root.horizontal ? .62 : .72) }
                    GradientStop { position: 1; color: Qt.alpha("black", .86) }
                }
            }

            // Refracción ambiental sutil de acento y segundo acento
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Qt.alpha(root.cAcento, .09) }
                    GradientStop { position: .45; color: "transparent" }
                    GradientStop { position: 1; color: Qt.alpha(root.cAcento2, .11) }
                }
            }

            // Viñeta inferior para máxima legibilidad del dock
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: parent.height * .32
                gradient: Gradient {
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 1; color: Qt.alpha("black", .78) }
                }
            }
        }

        // ── Insignia superior izquierda (ORION · host) ───────────────────
        Rectangle {
            id: insignia
            anchors { left: parent.left; top: parent.top; leftMargin: root.margen; topMargin: root.compacto ? 18 : 30 }
            implicitWidth: filaInsignia.implicitWidth + 24
            implicitHeight: 30
            radius: height / 2
            color: Qt.alpha("black", .34)
            border { width: 1; color: Qt.alpha("white", .14) }

            RowLayout {
                id: filaInsignia
                anchors.centerIn: parent
                spacing: 8

                Rectangle {
                    implicitWidth: 7; implicitHeight: 7; radius: height / 2
                    color: root.cLuz
                }
                Text {
                    text: "ORION"
                    color: root.cImagen
                    font { family: root.fuente; pixelSize: 11; weight: Font.Bold; letterSpacing: 1.8 }
                }
                Rectangle {
                    visible: root.hostLabel !== ""
                    implicitWidth: 1; implicitHeight: 11
                    color: Qt.alpha("white", .24)
                }
                Text {
                    visible: root.hostLabel !== ""
                    text: root.hostLabel
                    textFormat: Text.PlainText
                    color: Qt.alpha(root.cImagen, .76)
                    font { family: root.mono; pixelSize: 11 }
                }
            }
        }

        // ── Hero editorial (reloj, línea de acento, fecha y saludo) ──────
        ColumnLayout {
            id: hero
            x: root.horizontal ? root.margen : (parent.width - width) / 2
            y: root.horizontal
                ? Math.round((parent.height - height) * .46)
                : Math.max(insignia.y + insignia.height + 16, Math.round(parent.height * .12))
            width: root.horizontal
                ? Math.max(240, tarjeta.x - root.margen - 48)
                : Math.max(1, Math.min(440, parent.width - root.margen * 2))
            spacing: root.compacto ? 8 : 14

            Row {
                Layout.alignment: root.horizontal ? Qt.AlignLeft : Qt.AlignHCenter
                readonly property int tam: root.width < 460 ? 60 : root.compacto ? 82 : root.width < 1300 ? 112 : 144
                spacing: 2
                Accessible.name: Qt.formatTime(root.now, "HH:mm")

                Text {
                    text: Qt.formatTime(root.now, "HH")
                    color: root.cImagen
                    topPadding: -Math.round(parent.tam * .18)
                    bottomPadding: -Math.round(parent.tam * .15)
                    font {
                        family: root.fuente
                        pixelSize: parent.tam
                        weight: Font.DemiBold
                        letterSpacing: -3
                        features: { "tnum": 1 }
                    }
                }
                Text {
                    text: ":"
                    color: root.cImagen
                    opacity: root.colonVisible ? .72 : .30
                    Behavior on opacity { NumberAnimation { duration: 900; easing.type: Easing.InOutSine } }
                    topPadding: -Math.round(parent.tam * .22)
                    bottomPadding: -Math.round(parent.tam * .15)
                    font {
                        family: root.fuente
                        pixelSize: parent.tam
                        weight: Font.Light
                        letterSpacing: -2
                    }
                }
                Text {
                    text: Qt.formatTime(root.now, "mm")
                    color: Qt.alpha(root.cImagen, .92)
                    topPadding: -Math.round(parent.tam * .18)
                    bottomPadding: -Math.round(parent.tam * .15)
                    font {
                        family: root.fuente
                        pixelSize: parent.tam
                        weight: Font.Light
                        letterSpacing: -3
                        features: { "tnum": 1 }
                    }
                }
            }

            Rectangle {
                Layout.alignment: root.horizontal ? Qt.AlignLeft : Qt.AlignHCenter
                implicitWidth: root.compacto ? 48 : 72
                implicitHeight: 2
                radius: height / 2
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: root.cLuz }
                    GradientStop { position: 1; color: "transparent" }
                }
            }

            Text {
                Layout.fillWidth: true
                horizontalAlignment: root.horizontal ? Text.AlignLeft : Text.AlignHCenter
                readonly property string fecha: root.now.toLocaleDateString(Qt.locale("es_CO"), "dddd, d 'de' MMMM")
                text: fecha.charAt(0).toUpperCase() + fecha.slice(1)
                color: root.cImagen
                elide: Text.ElideRight
                font { family: root.fuente; pixelSize: root.compacto ? 15 : 22; weight: Font.Medium }
            }

            Text {
                Layout.fillWidth: true
                horizontalAlignment: root.horizontal ? Text.AlignLeft : Text.AlignHCenter
                text: root.saludo + (root.userName ? ", " + root.userName.charAt(0).toUpperCase() + root.userName.slice(1) : "")
                textFormat: Text.PlainText
                color: Qt.alpha(root.cImagen, .74)
                elide: Text.ElideRight
                font { family: root.fuente; pixelSize: root.compacto ? 13 : 15 }
            }
        }

        // ── Tarjeta flotante Obsidian Atelier (cristal esmerilado) ───────
        Item {
            id: tarjeta
            readonly property real anchoBase: root.compacto ? 348 : 396
            width: Math.max(260, Math.min(anchoBase, parent.width - root.margen * 2))
            height: formulario.implicitHeight + (root.compacto ? 44 : 56)
            x: root.horizontal ? parent.width - width - root.margen : (parent.width - width) / 2
            y: root.horizontal
                ? Math.round((parent.height - height) * .48)
                : Math.min(parent.height - height - 74, hero.y + hero.height + 24)

            // Doble sombra calibrada (elevación + contacto)
            RectangularShadow {
                anchors.fill: parent
                visible: root.conGpu
                radius: 24
                offset.y: 18
                blur: 54
                spread: -6
                color: Qt.alpha("black", .50)
            }
            RectangularShadow {
                anchors.fill: parent
                visible: root.conGpu
                radius: 24
                offset.y: 4
                blur: 18
                spread: -4
                color: Qt.alpha("black", .32)
            }

            // Cristal esmerilado real sobre el fondo
            Rectangle {
                id: mascaraTarjeta
                anchors.fill: parent
                radius: 24
                visible: false
                layer.enabled: true
            }
            ShaderEffectSource {
                id: blurSource
                anchors.fill: parent
                sourceItem: fondoCapa
                sourceRect: Qt.rect(tarjeta.x, tarjeta.y, tarjeta.width, tarjeta.height)
                hideSource: false
                live: root.conGpu
                visible: false
            }
            MultiEffect {
                anchors.fill: parent
                source: blurSource
                visible: root.conGpu
                blurEnabled: true
                blur: 0.78
                blurMax: 42
                maskEnabled: true
                maskSource: mascaraTarjeta
            }

            // Cuerpo translúcido + contorno cristalino
            Rectangle {
                anchors.fill: parent
                radius: 24
                gradient: Gradient {
                    GradientStop {
                        position: 0
                        color: Qt.alpha(tema.claro ? Qt.tint(root.cFondo, Qt.alpha("white", .90))
                                                   : Qt.tint(root.cFondo, Qt.alpha(root.cTexto, .08)),
                                        root.conGpu ? (tema.claro ? .80 : .76) : .95)
                    }
                    GradientStop {
                        position: 1
                        color: Qt.alpha(tema.claro ? root.cFondo
                                                   : Qt.tint(root.cFondo, Qt.alpha("black", .18)),
                                        root.conGpu ? (tema.claro ? .86 : .84) : .97)
                    }
                }
                border { width: 1; color: root.cBorde }
            }

            // Filo especular superior
            Rectangle {
                x: 20; y: 1
                width: Math.max(0, parent.width - 40); height: 1
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: .32; color: Qt.alpha(root.cLuz, .42) }
                    GradientStop { position: .68; color: Qt.alpha(tema.claro ? "white" : root.cTexto, .28) }
                    GradientStop { position: 1; color: "transparent" }
                }
            }

            ColumnLayout {
                id: formulario
                anchors {
                    top: parent.top; left: parent.left; right: parent.right
                    margins: root.compacto ? 22 : 28
                }
                spacing: root.compacto ? 14 : 18

                // Cabecera de usuario (avatar con halo + saludo + cambio si hay >1 usuario)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14

                    Item {
                        implicitWidth: root.compacto ? 46 : 54
                        implicitHeight: implicitWidth

                        RectangularShadow {
                            anchors.fill: parent
                            visible: root.conGpu
                            radius: height / 2
                            blur: 18; spread: -2
                            color: Qt.alpha(root.cAcento, password.text.length > 0 ? .36 : .20)
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: height / 2
                            color: root.cElevada
                            border { width: 1.5; color: Qt.alpha(root.cAcento, password.text.length > 0 ? .65 : .32) }
                            Behavior on border.color { ColorAnimation { duration: 150 } }
                        }
                        Text {
                            anchors.centerIn: parent
                            visible: !retrato.visible
                            text: (root.userName || "?").charAt(0).toUpperCase()
                            color: root.cAcento
                            font { family: root.fuente; pixelSize: 22; weight: Font.Bold }
                        }
                        Image {
                            id: foto
                            anchors { fill: parent; margins: 3 }
                            source: Qt.resolvedUrl("avatar")
                            fillMode: Image.PreserveAspectCrop
                            sourceSize { width: 112; height: 112 }
                            asynchronous: true
                            visible: false
                        }
                        Rectangle {
                            id: mascaraAvatar
                            anchors.fill: foto
                            radius: height / 2
                            visible: false
                            layer.enabled: true
                        }
                        MultiEffect {
                            id: retrato
                            anchors.fill: foto
                            source: foto
                            maskEnabled: true
                            maskSource: mascaraAvatar
                            visible: foto.status === Image.Ready && root.conGpu
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            Layout.fillWidth: true
                            text: root.userName ? root.userName.charAt(0).toUpperCase() + root.userName.slice(1) : "Inicia sesión"
                            textFormat: Text.PlainText
                            color: root.cTexto
                            font { family: root.fuente; pixelSize: root.compacto ? 18 : 20; weight: Font.DemiBold }
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            text: root.saludo + " · escribe tu contraseña"
                            color: root.cTenue
                            font { family: root.fuente; pixelSize: 12 }
                            elide: Text.ElideRight
                        }
                    }

                    Button {
                        visible: root.users.length > 1
                        implicitWidth: 32; implicitHeight: 32
                        padding: 0
                        hoverEnabled: true
                        ToolTip.visible: hovered
                        ToolTip.delay: 450
                        ToolTip.text: "Cambiar usuario"
                        background: Rectangle {
                            radius: height / 2
                            color: parent.hovered ? root.cElevada : root.cSuperficie
                            border { width: 1; color: root.cBorde }
                        }
                        contentItem: Text {
                            text: String.fromCodePoint(0xF0014)
                            color: root.cTenue
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            font { family: root.mono; pixelSize: 14 }
                        }
                        onClicked: root.cycleUser()
                    }
                }

                // Campo de contraseña con puntos animados, ojo y botón inline ↵
                Item {
                    id: campo
                    Layout.fillWidth: true
                    implicitHeight: root.compacto ? 46 : 52
                    readonly property color tono: root.error ? root.cPeligro : root.busy ? root.cAviso : root.cAcento

                    transform: Translate { id: desplazar }
                    SequentialAnimation {
                        id: sacudida
                        NumberAnimation { target: desplazar; property: "x"; to: -8; duration: 45 }
                        NumberAnimation { target: desplazar; property: "x"; to: 6; duration: 60 }
                        NumberAnimation { target: desplazar; property: "x"; to: -3; duration: 60 }
                        NumberAnimation { target: desplazar; property: "x"; to: 0; duration: 45 }
                    }

                    RectangularShadow {
                        anchors.fill: parent
                        visible: root.conGpu && (root.error || root.busy || password.text.length > 0)
                        radius: 12
                        blur: 18; spread: -3
                        color: Qt.alpha(campo.tono, .26)
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: 12
                        color: tema.claro ? root.cElevada : Qt.alpha(root.cFondo, .62)
                        border {
                            width: 1
                            color: (root.error || root.busy || password.text.length > 0)
                                ? Qt.alpha(campo.tono, .70) : root.cBordeFuerte
                        }
                        Behavior on border.color { ColorAnimation { duration: 130 } }
                    }

                    RowLayout {
                        anchors { fill: parent; leftMargin: 14; rightMargin: 8 }
                        spacing: 8

                        Text {
                            text: String.fromCodePoint(root.error ? 0xF0026 : 0xF033E)
                            color: campo.tono
                            font { family: root.mono; pixelSize: 16 }
                        }

                        // Puntos animados o texto plano cuando showPassword está activo
                        Item {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.fillHeight: true
                            clip: true
                            visible: !root.busy && password.text.length > 0

                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !root.showPassword
                                spacing: 5
                                Repeater {
                                    model: Math.min(password.text.length, Math.floor(parent.width / 13), 24)
                                    Rectangle {
                                        width: 8; height: 8; radius: height / 2
                                        color: root.cTexto
                                        scale: 0.35
                                        Component.onCompleted: scale = 1
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                    }
                                }
                            }
                            Text {
                                anchors { verticalCenter: parent.verticalCenter; left: parent.left; right: parent.right }
                                visible: root.showPassword
                                text: password.text
                                textFormat: Text.PlainText
                                color: root.cTexto
                                elide: Text.ElideLeft
                                font { family: root.mono; pixelSize: 13 }
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            visible: root.busy || password.text.length === 0
                            text: root.busy ? "Verificando…" : root.error ? "Contraseña incorrecta" : "Contraseña"
                            color: root.error && !root.busy ? root.cPeligro : root.cTenue
                            font { family: root.fuente; pixelSize: 14 }
                            elide: Text.ElideRight
                        }

                        // Botón ojo (mostrar/ocultar contraseña)
                        Button {
                            id: btnOjo
                            visible: !root.busy && password.text.length > 0
                            implicitWidth: 30; implicitHeight: 30
                            padding: 0
                            hoverEnabled: true
                            focusPolicy: Qt.NoFocus
                            ToolTip.visible: hovered
                            ToolTip.delay: 400
                            ToolTip.text: root.showPassword ? "Ocultar contraseña" : "Mostrar contraseña"
                            background: Rectangle {
                                radius: height / 2
                                color: btnOjo.hovered ? Qt.alpha(root.cTexto, .10) : "transparent"
                            }
                            contentItem: Text {
                                text: String.fromCodePoint(root.showPassword ? 0xF0209 : 0xF0208)
                                color: root.showPassword ? root.cAcento : root.cTenue
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                font { family: root.mono; pixelSize: 15 }
                            }
                            onClicked: {
                                root.showPassword = !root.showPassword;
                                password.forceActiveFocus();
                            }
                        }

                        // Botón circular inline ↵
                        Rectangle {
                            visible: !root.busy
                            implicitWidth: 32; implicitHeight: 32
                            radius: height / 2
                            readonly property bool listo: password.text.length > 0
                            color: listo ? root.cAcento : Qt.alpha(root.cTexto, .08)
                            Behavior on color { ColorAnimation { duration: 130 } }
                            Text {
                                anchors.centerIn: parent
                                text: "↵"
                                color: parent.listo ? root.cSobreAcento : root.cTenue
                                font { family: root.mono; pixelSize: 14; weight: Font.Bold }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: parent.listo ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: {
                                    if (parent.listo) root.doLogin();
                                    else password.forceActiveFocus();
                                }
                            }
                        }
                    }

                    // TextInput oculto detrás del área de botones (z: 0, botones encima)
                    TextInput {
                        id: password
                        anchors { fill: parent; rightMargin: 78 }
                        opacity: 0
                        focus: true
                        echoMode: TextInput.Password
                        Accessible.name: "Contraseña"
                        enabled: !root.busy
                        Keys.onReturnPressed: root.doLogin()
                        Keys.onEnterPressed: root.doLogin()
                        Component.onCompleted: forceActiveFocus()
                    }
                }

                // Aviso de Bloq Mayús o intentos fallidos
                Text {
                    Layout.fillWidth: true
                    visible: keyboard.capsLock || root.error
                    text: keyboard.capsLock
                        ? "󰪛  Bloq Mayús activado"
                        : root.attempts + (root.attempts === 1 ? " intento fallido" : " intentos fallidos")
                    color: keyboard.capsLock ? root.cAviso : root.cPeligro
                    font { family: root.fuente; pixelSize: 12; weight: Font.Medium }
                    elide: Text.ElideRight
                }

                // Botón principal Entrar
                Button {
                    id: entrar
                    Layout.fillWidth: true
                    implicitHeight: root.compacto ? 40 : 46
                    text: root.busy ? "Verificando…" : "Entrar"
                    enabled: !root.busy
                    hoverEnabled: true
                    background: Rectangle {
                        radius: 12
                        color: entrar.down ? Qt.tint(root.cAcento, Qt.alpha(root.cFondo, .22))
                            : entrar.hovered ? Qt.tint(root.cAcento, Qt.alpha("white", .12))
                            : root.cAcento
                        opacity: entrar.enabled ? 1 : .62
                        border { width: entrar.activeFocus ? 2 : 0; color: root.cTexto }
                        Behavior on color { ColorAnimation { duration: 130 } }
                        Rectangle {
                            x: 12; y: 1
                            width: Math.max(0, parent.width - 24); height: 1
                            color: Qt.alpha("white", .30)
                        }
                    }
                    contentItem: Text {
                        text: entrar.text
                        color: root.cSobreAcento
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        font { family: root.fuente; pixelSize: 14; weight: Font.Bold }
                    }
                    onClicked: {
                        if (password.text.length > 0) root.doLogin();
                        else password.forceActiveFocus();
                    }
                }
            }
        }

        // ── Dock inferior flotante de cristal ────────────────────────────
        RowLayout {
            anchors {
                left: parent.left; right: parent.right; bottom: parent.bottom
                leftMargin: root.margen; rightMargin: root.margen
                bottomMargin: root.compacto ? 14 : 28
            }
            spacing: 10

            // Píldora izquierda: teclado (F2) + sesión (F1)
            Rectangle {
                implicitWidth: filaInfo.implicitWidth + 12
                implicitHeight: 38
                radius: height / 2
                color: Qt.alpha("black", .36)
                border { width: 1; color: Qt.alpha("white", .14) }

                RowLayout {
                    id: filaInfo
                    anchors.centerIn: parent
                    spacing: 4

                    Button {
                        id: btnTeclado
                        hoverEnabled: true
                        implicitHeight: 28
                        leftPadding: 10; rightPadding: 10
                        Accessible.name: "Cambiar distribución de teclado"
                        ToolTip.visible: hovered
                        ToolTip.delay: 400
                        ToolTip.text: root.layoutCount > 1 ? "Cambiar teclado (F2)" : "Distribución de teclado"
                        background: Rectangle {
                            radius: height / 2
                            color: btnTeclado.hovered || btnTeclado.activeFocus ? Qt.alpha("white", .14) : "transparent"
                        }
                        contentItem: Row {
                            spacing: 6
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: String.fromCodePoint(0xF030C)
                                color: root.cReflejo
                                font { family: root.mono; pixelSize: 13 }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.layoutLabel
                                textFormat: Text.PlainText
                                color: root.cImagen
                                font { family: root.fuente; pixelSize: 12; weight: Font.Medium }
                            }
                        }
                        onClicked: root.cycleLayout()
                    }

                    Rectangle {
                        visible: textoSesion.text !== ""
                        implicitWidth: 1; implicitHeight: 14
                        color: Qt.alpha("white", .18)
                    }

                    Button {
                        id: btnSesion
                        visible: textoSesion.text !== ""
                        hoverEnabled: true
                        implicitHeight: 28
                        leftPadding: 10; rightPadding: 10
                        Layout.maximumWidth: Math.min(240, root.width * .32)
                        Accessible.name: "Cambiar sesión"
                        ToolTip.visible: hovered
                        ToolTip.delay: 400
                        ToolTip.text: root.sessionCount > 1 ? "Cambiar sesión (F1)" : "Sesión"
                        background: Rectangle {
                            radius: height / 2
                            color: btnSesion.hovered || btnSesion.activeFocus ? Qt.alpha("white", .14) : "transparent"
                        }
                        contentItem: Row {
                            spacing: 6
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: String.fromCodePoint(0xF0379)
                                color: root.cLuz
                                font { family: root.mono; pixelSize: 13 }
                            }
                            Text {
                                id: textoSesion
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.sessions[root.sessionIndex] || ""
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: root.cImagen
                                font { family: root.fuente; pixelSize: 12; weight: Font.DemiBold }
                            }
                        }
                        onClicked: root.cycleSession()
                    }
                }
            }

            Item { Layout.fillWidth: true }

            // Píldora derecha: energía (Suspender · Hibernar · Reiniciar · Apagar con 2 clics)
            Rectangle {
                implicitWidth: filaEnergia.implicitWidth + 12
                implicitHeight: 38
                radius: height / 2
                color: Qt.alpha("black", .36)
                border { width: 1; color: Qt.alpha("white", .14) }

                RowLayout {
                    id: filaEnergia
                    anchors.centerIn: parent
                    spacing: 4

                    Repeater {
                        model: [
                            { id: "suspend", icon: 0xF0904, color: root.cReflejo, available: sddm.canSuspend, label: "Suspender", confirm: false, confirmText: "", action: () => sddm.suspend() },
                            { id: "hibernate", icon: 0xF0717, color: root.cReflejo, available: sddm.canHibernate, label: "Hibernar", confirm: false, confirmText: "", action: () => sddm.hibernate() },
                            { id: "reboot", icon: 0xF0709, color: root.cAviso, available: sddm.canReboot, label: "Reiniciar", confirm: true, confirmText: "¿Reiniciar?", action: () => sddm.reboot() },
                            { id: "poweroff", icon: 0xF0425, color: root.cPeligro, available: sddm.canPowerOff, label: "Apagar", confirm: true, confirmText: "¿Apagar?", action: () => sddm.powerOff() }
                        ]
                        Button {
                            id: btnEnergia
                            required property var modelData
                            readonly property bool esperando: root.confirmPower === modelData.id
                            visible: modelData.available
                            implicitWidth: esperando ? rowBtn.implicitWidth + 20 : 30
                            implicitHeight: 30
                            padding: 0
                            hoverEnabled: true
                            focusPolicy: Qt.TabFocus
                            Accessible.name: esperando ? modelData.confirmText : modelData.label
                            ToolTip.visible: hovered && !esperando
                            ToolTip.delay: 400
                            ToolTip.text: modelData.label
                            Behavior on implicitWidth { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                            background: Rectangle {
                                radius: height / 2
                                color: btnEnergia.esperando ? Qt.alpha(btnEnergia.modelData.color, .28)
                                    : (btnEnergia.hovered || btnEnergia.activeFocus) ? Qt.alpha("white", .14) : "transparent"
                                border {
                                    width: btnEnergia.esperando || btnEnergia.activeFocus ? 1 : 0
                                    color: btnEnergia.esperando ? Qt.alpha(btnEnergia.modelData.color, .75) : root.cLuz
                                }
                                Behavior on color { ColorAnimation { duration: 120 } }
                            }
                            contentItem: Row {
                                id: rowBtn
                                anchors.centerIn: parent
                                spacing: 5
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: String.fromCodePoint(btnEnergia.modelData.icon)
                                    color: (btnEnergia.hovered || btnEnergia.esperando) ? btnEnergia.modelData.color : Qt.alpha(root.cImagen, .82)
                                    font { family: root.mono; pixelSize: 15 }
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: btnEnergia.esperando
                                    text: btnEnergia.modelData.confirmText
                                    color: root.cImagen
                                    font { family: root.fuente; pixelSize: 12; weight: Font.DemiBold }
                                }
                            }
                            onClicked: root.triggerPower(modelData.id, modelData.confirm, modelData.action)
                        }
                    }
                }
            }
        }
    }
}
