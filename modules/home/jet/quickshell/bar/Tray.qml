import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets

Rectangle {
	id: root
	// Hidden entirely when no tray icons are registered; the Row then drops
	// the tray (and its spacing) so Stats sits flush at the right edge.
	visible: SystemTray.items.values.length > 0
	color: Theme.bg
	height: Theme.moduleHeight
	implicitHeight: height

	readonly property int iconSize: 18

	width: row.implicitWidth + 2 * Theme.modulePadX
	implicitWidth: width

	RowLayout {
		id: row
		anchors.centerIn: parent
		spacing: 8

		Repeater {
			model: SystemTray.items

			delegate: MouseArea {
				id: trayItem
				required property var modelData

				implicitWidth: root.iconSize
				implicitHeight: root.iconSize
				Layout.alignment: Qt.AlignVCenter
				acceptedButtons: Qt.LeftButton | Qt.RightButton
				cursorShape: Qt.PointingHandCursor

				IconImage {
					anchors.centerIn: parent
					source: trayItem.modelData.icon
					implicitSize: root.iconSize
				}

				QsMenuAnchor {
					id: trayMenu
					menu: trayItem.modelData.hasMenu ? trayItem.modelData.menu : null
					anchor.item: trayItem
					anchor.edges: Edges.Bottom
					anchor.gravity: Edges.Bottom
				}

				onClicked: mouse => {
					if (mouse.button === Qt.RightButton && trayItem.modelData.hasMenu) {
						trayMenu.open()
					} else if (mouse.button === Qt.LeftButton && !trayItem.modelData.onlyMenu) {
						trayItem.modelData.activate()
					}
				}
			}
		}
	}
}