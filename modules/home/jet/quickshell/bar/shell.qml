//@ pragma UseQApplication
import QtQuick
import Quickshell

Variants {
	model: Quickshell.screens

	PanelWindow {
		id: bar
		required property var modelData
		screen: modelData

		anchors {
			top: true
			left: true
			right: true
		}

		implicitHeight: Theme.barHeight
		exclusiveZone: Theme.barHeight
		color: "transparent"

		Rectangle {
			anchors.fill: parent
			color: Theme.base00
		}

		Row {
			id: leftGroup
			anchors.left: parent.left
			anchors.leftMargin: Theme.moduleMargin
			anchors.verticalCenter: parent.verticalCenter
			spacing: Theme.moduleGap
			height: Theme.moduleHeight

			Workspaces {}
		}

		Row {
			id: rightGroup
			anchors.right: parent.right
			anchors.rightMargin: Theme.moduleMargin
			anchors.verticalCenter: parent.verticalCenter
			spacing: Theme.moduleGap
			height: Theme.moduleHeight

			Stats {
				id: stats
			}
			Tray {}
		}

		Clock {
			anchors.centerIn: parent
		}

		// Battery hover popup: shows just the charge percentage below the BAT
		// cell. Item-anchored popups compute their position when shown, so the
		// anchor is refreshed on every show in case the cell moved.
		PopupWindow {
			id: battPopup
			anchor.item: stats.battCell
			anchor.edges: Edges.Bottom
			anchor.gravity: Edges.Bottom
			visible: stats.battCell !== null && stats.battHovered
			onVisibleChanged: if (visible) anchor.updateAnchor()

			implicitWidth: battPopupText.implicitWidth + 2 * Theme.modulePadX
			implicitHeight: battPopupText.implicitHeight + 2 * Theme.moduleMargin

			Rectangle {
				anchors.fill: parent
				color: Theme.bg
			}
			Text {
				id: battPopupText
				anchors.centerIn: parent
				text: stats.battText
				color: Theme.fg
				font.family: Theme.fontFamily
				font.pixelSize: Theme.fontSize
			}
		}
	}
}