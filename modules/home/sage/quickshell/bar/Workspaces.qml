import QtQuick
import Quickshell.Hyprland

Rectangle {
	id: root
	color: Theme.bg
	height: Theme.moduleHeight
	implicitHeight: height

	readonly property int barThin: 4
	readonly property int barThick: 12
	readonly property int barHeight: 8
	readonly property int barSpacing: 6

	// Only populated workspaces get a bar, plus the active one so an empty
	// active workspace still shows where you are.
	readonly property var shownWorkspaces: Hyprland.workspaces.values.filter(function (ws) {
		return ws.toplevels.values.length > 0 || ws.active
	})

	width: shownWorkspaces.length === 0
		? 2 * Theme.modulePadX
		: shownWorkspaces.reduce(function (w, ws) {
			return w + (ws.active ? barThick : barThin) + barSpacing
		}, -barSpacing) + 2 * Theme.modulePadX
	implicitWidth: width

	Row {
		id: row
		anchors.centerIn: parent
		spacing: barSpacing
		height: barHeight

		Repeater {
			model: root.shownWorkspaces

			Rectangle {
				id: wsBar
				required property var modelData

				width: modelData.active ? root.barThick : root.barThin
				implicitWidth: width
				height: root.barHeight
				implicitHeight: height
				color: modelData.urgent
					? Theme.base08
					: (modelData.active ? Theme.base0E : Theme.inactive)

				Behavior on width {
					NumberAnimation {
						duration: 150
						easing.type: Easing.OutCubic
					}
				}
				Behavior on color {
					ColorAnimation {
						duration: 150
					}
				}

				MouseArea {
					anchors.fill: parent
					cursorShape: Qt.PointingHandCursor
					onClicked: wsBar.modelData.activate()
				}
			}
		}
	}
}