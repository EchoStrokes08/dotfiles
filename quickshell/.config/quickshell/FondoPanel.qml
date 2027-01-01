// FondoPanel: superficie arquitectónica de grafito para ventanas flotantes (Grafito Editorial).
//   · una sombra sobria de anclaje
//   · relleno grafito neutro limpio con opacidad 0.88 (0.90 en claro)
//   · contorno fino de 1px y un filo superior monocromático muy discreto
// En los perfiles mínimo/rendimiento o jugando (EstiloPanel.profundidad) quita sombra y filo.
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

Item {
    id: f
    property color acento: Paleta.acento
    property real radio: EstiloPanel.rPanel
    property real opacidad: EstiloPanel.opacidadPanel
    property bool luces: EstiloPanel.profundidad
    property bool cachear: false
    property color acento2: Paleta.acento2

    // Cachea en GPU durante animaciones de escala para evitar recalcular sombra y curvas cada frame
    layer.enabled: f.cachear
    layer.smooth: true

    // Sombra sobria de elevación
    RectangularShadow {
        anchors.fill: parent
        visible: f.luces
        radius: f.radio
        offset.y: 8
        blur: 24
        spread: -6
        color: EstiloPanel.sombra
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        // Cuerpo: grafito limpio a opacidad unificada (sin refracciones de color)
        ShapePath {
            strokeWidth: 1
            strokeColor: EstiloPanel.bordeFuerte
            fillGradient: LinearGradient {
                x1: 0; y1: 0; x2: 0; y2: f.height
                GradientStop {
                    position: 0
                    color: Qt.alpha(EstiloPanel.fondoClaro
                        ? Qt.tint(Paleta.fondo, Qt.alpha("white", .90))
                        : Qt.tint(Paleta.fondo, Qt.alpha(Paleta.texto, .045)), f.opacidad)
                }
                GradientStop {
                    position: 1
                    color: Qt.alpha(Paleta.fondo, f.opacidad)
                }
            }
            PathRectangle { x: .5; y: .5; width: f.width - 1; height: f.height - 1; radius: f.radio }
        }
    }

    // Filo superior monocromático discreto
    Rectangle {
        visible: f.luces
        x: Math.max(8, f.radio * .75); y: 1
        width: Math.max(0, f.width - Math.max(16, f.radio * 1.5)); height: 1
        color: EstiloPanel.brilloSuperior
    }
}
