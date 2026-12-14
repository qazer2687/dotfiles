import QtQuick
import Quickshell

// Clock for the left group (after the workspaces): dd/MM/yy | HH:mm:ss.
Item {
	id: root
	implicitWidth: clockText.implicitWidth
	// Full module height: Row top-aligns its children, so a text-sized item
	// sits high in the row. Filling the height centers it like the other modules.
	height: Theme.moduleHeight
	implicitHeight: height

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
		font.pixelSize: 12
	}
}