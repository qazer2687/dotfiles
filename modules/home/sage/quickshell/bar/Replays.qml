import QtQuick
import Quickshell.Io

// Mirrors the old waybar custom/replays widget: reads /tmp/replays (written by
// the replays systemd service), colors ok/error/waiting, keeps the same tooltip
// content minus the tooltip itself (no tooltip widget in this bar yet).
Rectangle {
	id: root
	color: Theme.bg
	height: Theme.moduleHeight
	implicitHeight: height

	property string status: "waiting"
	property string message: ""
	property string formatted: ""

	width: label.implicitWidth + 2 * Theme.modulePadX
	implicitWidth: width

	Text {
		id: label
		anchors.centerIn: parent
		text: "REPLAYS"
		color: root.status === "ok"
			? Theme.base0B
			: (root.status === "error" ? Theme.base08 : Theme.base04)
		font.family: Theme.fontFamily
		font.pixelSize: Theme.fontSize

		Behavior on color {
			ColorAnimation {
				duration: 200
			}
		}
	}

	Process {
		id: proc
		command: ["cat", "/tmp/replays"]

		stdout: StdioCollector {
			onStreamFinished: {
				const trimmed = text.trim()
				if (trimmed === "") {
					root.status = "waiting"
					return
				}
				const lines = trimmed.split("\n")
				root.status = lines[0] === "ok" ? "ok" : "error"
				root.message = lines[1] || ""
				root.formatted = formatTs(lines[2] || "")
			}
		}
	}

	Timer {
		interval: 30000
		running: true
		repeat: true
		triggeredOnStart: true
		onTriggered: proc.running = true
	}

	function formatTs(ts) {
		const d = new Date(ts)
		if (isNaN(d.getTime())) return "--"
		const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
		const pad = function (n) { return (n < 10 ? "0" : "") + n }
		return `${pad(d.getDate())} ${months[d.getMonth()]}, ${pad(d.getHours())}:${pad(d.getMinutes())}`
	}
}