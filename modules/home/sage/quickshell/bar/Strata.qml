import QtQuick
import QtQuick.Layouts
import Quickshell.Io

// Strata status box: state dot, live prompts N/parallel, queue when something is
// waiting, and composite tok/s. Polls /metrics every 1s. live.tok_s is already the
// composite (sum over all live prompts) over a 2s window; the last two samples are
// kept and averaged so the number doesn't drop to 0 in the gaps between bursts.
Rectangle {
	id: root
	color: Theme.bg
	height: Theme.moduleHeight
	implicitHeight: height

	readonly property string url: "http://127.0.0.1:8080/metrics"
	readonly property int textSize: 10

	property bool online: false
	property int running: 0
	property int parallel: 0
	property int queued: 0
	property string state: "unloaded"

	// Rolling average of composite tok/s: newest + previous sample. tokPrev -1 means
	// no sample yet, so the first reading shows as-is.
	property real tokNow: 0
	property real tokPrev: -1

	function setOffline() {
		root.online = false
		root.running = 0
		root.parallel = 0
		root.queued = 0
		root.state = "unloaded"
		root.tokNow = 0
		root.tokPrev = -1
	}

	function pushTok(v) {
		root.tokPrev = root.tokNow
		root.tokNow = v
	}

	readonly property real tokAvg: root.tokPrev >= 0 ? (root.tokNow + root.tokPrev) / 2 : root.tokNow

	// Dot: red = server down, fg = generating, base0A = reading the prompt,
	// inactive = up but idle.
	readonly property color dotColor: {
		if (!root.online) return Theme.base08
		if (root.state === "generating") return Theme.fg
		if (root.state === "reading") return Theme.base0A
		return Theme.inactive
	}

	width: row.implicitWidth + 2 * Theme.modulePadX
	implicitWidth: width

	Process {
		id: pollProc
		command: ["curl", "-s", "--connect-timeout", "1", "--max-time", "2", root.url]

		stdout: StdioCollector {
			onStreamFinished: {
				const t = text.trim()
				if (!t) { root.setOffline(); return }
				let m
				try { m = JSON.parse(t) } catch (e) { root.setOffline(); return }
				const live = m.live || {}
				root.online = true
				root.running = live.running || 0
				root.parallel = live.parallel || 0
				root.queued = (live.queued || 0) + (live.waiting || 0)
				root.state = live.state || "idle"
				root.pushTok(live.state === "generating" ? (live.tok_s || 0) : 0)
			}
		}

		onExited: exitCode => { if (exitCode !== 0) root.setOffline() }
	}

	Timer {
		interval: 1000
		running: true
		repeat: true
		triggeredOnStart: true
		onTriggered: if (!pollProc.running) pollProc.running = true
	}

	RowLayout {
		id: row
		anchors.centerIn: parent
		spacing: 6

		Rectangle {
			Layout.alignment: Qt.AlignVCenter
			width: 5
			height: 5
			radius: 2.5
			color: root.dotColor

			Behavior on color {
				ColorAnimation {
					duration: 200
				}
			}
		}

		Text {
			Layout.alignment: Qt.AlignVCenter
			text: root.online ? root.running + "/" + root.parallel : "off"
			color: root.online ? Theme.fg : Theme.base08
			font.family: Theme.fontFamily
			font.pixelSize: root.textSize
		}

		Text {
			Layout.alignment: Qt.AlignVCenter
			visible: root.online && root.queued > 0
			text: "q" + root.queued
			color: Theme.fg
			font.family: Theme.fontFamily
			font.pixelSize: root.textSize
		}

		Text {
			Layout.alignment: Qt.AlignVCenter
			visible: root.online
			text: Math.round(root.tokAvg) + "t/s"
			color: Theme.fg
			font.family: Theme.fontFamily
			font.pixelSize: root.textSize
		}
	}
}