// IslaBarra: una "isla" de cristal óptico de la barra superior (Obsidian Atelier).
import QtQuick
import QtQuick.Effects

Item {
    id: isla
    property color acento: Paleta.acento
    property real tinte: .045            // sutil presencia del acento en el degradado
    implicitHeight: 34
    readonly property real solidez: !EstiloPanel.conBlur ? 1 : EstiloPanel.fondoClaro ? .86 : .78

    transform: Translate { id: caida }
    property real aparicion: 1
    property bool atenuada: false
    opacity: aparicion * (atenuada ? .3 : 1)
    Behavior on opacity { enabled: !entradaIsla.running; NumberAnimation { duration: EstiloPanel.lento; easing.type: Easing.OutCubic } }
    Component.onCompleted: if (Isla.bienvenida) { caida.y = -56; aparicion = 0; colocar.start(); }
    Timer {
        id: colocar
        interval: 60
        onTriggered: {
            espera.duration = 280 + Math.max(0, Math.min(1, isla.mapToItem(null, 0, 0).x / Math.max(1, isla.Window.width ?? 1280))) * 420;
            entradaIsla.start();
        }
    }
    SequentialAnimation {
        id: entradaIsla
        PauseAnimation { id: espera }
        ParallelAnimation {
            NumberAnimation { target: caida; property: "y"; to: 0; duration: 600; easing.type: Easing.OutBack; easing.overshoot: 1.4 }
            NumberAnimation { target: isla; property: "aparicion"; to: 1; duration: EstiloPanel.normal }
        }
    }

    RectangularShadow {
        anchors.fill: parent
        visible: EstiloPanel.profundidad
        radius: height / 2
        offset.y: 4
        blur: 18
        spread: -4
        color: EstiloPanel.sombraSuave
    }
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        gradient: Gradient {
            GradientStop {
                position: 0
                color: Qt.alpha(Qt.tint(EstiloPanel.elevada, Qt.alpha(isla.acento, EstiloPanel.profundidad ? isla.tinte : 0)), isla.solidez)
            }
            GradientStop {
                position: 1
                color: Qt.alpha(Paleta.fondo, Math.min(1, isla.solidez + .08))
            }
        }
        border { width: 1; color: EstiloPanel.bordeFuerte }
    }
    // Filo especular prismático superior
    Rectangle {
        visible: EstiloPanel.profundidad
        x: isla.height * .6; y: 1
        width: Math.max(0, isla.width - isla.height * 1.2); height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: .25; color: Qt.alpha(isla.acento, .42) }
            GradientStop { position: .50; color: EstiloPanel.brilloSuperior }
            GradientStop { position: .75; color: Qt.alpha(Paleta.acento2, .34) }
            GradientStop { position: 1; color: "transparent" }
        }
    }
}
