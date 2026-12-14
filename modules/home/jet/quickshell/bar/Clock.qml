import QtQuick
import Quickshell

// Clock for the left group (after the workspaces): dd/MM/yy | HH:mm:ss.
Item {
	id: root
	implicitWidth: clockText.implicitWidth
	implicitHeight: clockText.implicitHeight

	SystemClock {
		id: clock
		precision: SystemClock.Seconds
	}

	Text {
		id: clockText
		anchors.centerIn: parent
		text: Qt.formatDateTime(clock.date, "dd/MM/yy | HH:mm:ss")
		color: Theme.fg
		font.family: Theme.fontFamily
		font.pixelSize: Theme.fontSize
	}
}