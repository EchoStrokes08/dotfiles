// IslaBarra: isla arquitectónica de grafito de la barra superior (Grafito Editorial).
import QtQuick
import QtQuick.Effects

Item {
    id: isla
    property color acento: Paleta.acento
    property real tinte: 0               // sutil presencia opcional del acento
    implicitHeight: 32
    readonly property real solidez: !EstiloPanel.conBlur ? 1 : EstiloPanel.fondoClaro ? .90 : .88

    transform: Translate { id: caida }
    property real aparicion: 1
    property bool atenuada: false
    opacity: aparicion * (atenuada ? .3 : 1)
    Behavior on opacity { enabled: !entradaIsla.running; NumberAnimation { duration: EstiloPanel.lento; easing.type: Easing.OutCubic } }
    Component.onCompleted: if (Isla.bienvenida) { caida.y = -48; aparicion = 0; colocar.start(); }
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
            NumberAnimation { target: caida; property: "y"; to: 0; duration: EstiloPanel.lento; easing.type: Easing.OutCubic }
            NumberAnimation { target: isla; property: "aparicion"; to: 1; duration: EstiloPanel.normal }
        }
    }

    RectangularShadow {
        anchors.fill: parent
        visible: EstiloPanel.profundidad
        radius: 10
        offset.y: 2
        blur: 10
        spread: -4
        color: EstiloPanel.sombraSuave
    }
    Rectangle {
        anchors.fill: parent
        radius: 10
        gradient: Gradient {
            GradientStop {
                position: 0
                color: Qt.alpha(isla.tinte > 0 && EstiloPanel.profundidad
                    ? Qt.tint(EstiloPanel.superficie, Qt.alpha(isla.acento, isla.tinte))
                    : EstiloPanel.superficie, isla.solidez)
            }
            GradientStop {
                position: 1
                color: Qt.alpha(Paleta.fondo, isla.solidez)
            }
        }
        border { width: 1; color: EstiloPanel.bordeFuerte }
    }
    // Filo superior monocromático muy sutil (profundidad discreta sin brillos de color)
    Rectangle {
        visible: EstiloPanel.profundidad
        x: 10; y: 1
        width: Math.max(0, isla.width - 20); height: 1
        color: EstiloPanel.brilloSuperior
    }
}
