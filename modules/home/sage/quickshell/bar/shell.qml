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
			Replays {}
		}

		Row {
			id: rightGroup
			anchors.right: parent.right
			anchors.rightMargin: Theme.moduleMargin
			anchors.verticalCenter: parent.verticalCenter
			spacing: Theme.moduleGap
			height: Theme.moduleHeight

			Strata {}
			Stats {}
			Tray {}
		}

		Clock {
			anchors.centerIn: parent
		}
	}
}