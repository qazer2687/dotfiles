import QtQuick
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Networking

// Six stats in 3 columns of 2: CPU·MEM | DISK·NET | VOL·BAT.
// Each stat is a small all-caps label on the left and a fill bar on the right.
// Red fill thresholds: cpu/mem/disk over 80%, vol fully red when muted. The fill
// width always shows the real level. The VOL cell is the audio control: scroll
// changes volume, click toggles mute. BAT reads the battery from sysfs (Asahi
// exposes it as macsmc-battery; UPower misreports it on Apple Silicon): green
// when charging (charging dominates every level state, including under 20%),
// yellow below 40%, red below 30%, and under 20% the whole bar hard-flashes
// white/red at 0.5s with no transition and no level shown. Hovering BAT shows
// the charge percentage in the popup declared in shell.qml.
Rectangle {
	id: root
	color: Theme.bg
	height: Theme.moduleHeight
	implicitHeight: height

	readonly property int labelWidth: 22
	readonly property int labelSize: 8
	readonly property int trackWidth: 32
	readonly property int trackHeight: 3
	readonly property int labelTrackSpacing: 4
	readonly property int colSpacing: 8
	// 2 rows of 11 + 2 gap = 24 = moduleHeight, so the content sits on integer
	// pixels: centered at y=0 and each 3px track lands at a whole-pixel offset
	// ((11-3)/2 = 4). Odd sizes (23px content in 24px) center at y=0.5, which
	// rasterizes 1px high.
	readonly property int rowSpacing: 2
	readonly property int rowHeight: 11
	readonly property int colWidth: labelWidth + labelTrackSpacing + trackWidth

	property real cpu: 0
	property real mem: 0
	property real disk: 0

	property real battCapacity: 0
	property string battStatus: ""

	property int prevCpuTotal: 0
	property int prevCpuIdle: 0

	// Volume: only valid once the sink node is bound by the tracker below.
	readonly property var audio: Pipewire.defaultAudioSink ? Pipewire.defaultAudioSink.audio : null
	readonly property real vol: audio ? audio.volume : 0
	readonly property bool muted: audio ? audio.muted : false

	PwObjectTracker {
		objects: Pipewire.defaultAudioSink ? [Pipewire.defaultAudioSink] : []
	}

	// Network: connected -> 1, disconnected -> 0. Same device choice as Net.qml.
	readonly property var netDevice: {
		const devs = Networking.devices.values
		return devs.find(function (d) { return d.connected }) || devs[0] || null
	}
	readonly property real net: netDevice ? (netDevice.state === ConnectionState.Connected ? 1 : 0) : 0

	// Battery: charging dominates every level state, including under 20%.
	readonly property bool charging: battStatus === "Charging" || battStatus === "Full"
	readonly property bool flashing: !charging && battCapacity > 0 && battCapacity < 20
	property bool flashOn: false
	readonly property real battNorm: battCapacity / 100

	// Exposed for the hover popup in shell.qml.
	property Item battCell: null
	property bool battHovered: false
	readonly property string battText: Math.round(battCapacity) + "%"

	// Column-major order: 0,1 -> col 0; 2,3 -> col 1; 4,5 -> col 2.
	readonly property var statLabels: ["CPU", "MEM", "DISK", "NET", "VOL", "BAT"]
	readonly property var statValues: [root.cpu, root.mem, root.disk, root.net, root.vol, root.battNorm]

	function fillColor(i) {
		if (i === 4) return root.muted ? Theme.base08 : Theme.fg
		if (i === 5) return root.battFillColor()
		if (i === 3) return Theme.fg
		return root.statValues[i] > 0.8 ? Theme.base08 : Theme.fg
	}

	function battFillColor() {
		if (root.charging) return Theme.base0B
		if (root.flashing) return root.flashOn ? "#ffffff" : Theme.base08
		if (root.battCapacity < 30) return Theme.base08
		if (root.battCapacity < 40) return Theme.base0A
		return Theme.fg
	}

	function fillWidth(i) {
		if (i === 4) return root.muted ? 1 : root.vol
		if (i === 5) return root.flashing ? 1 : root.battNorm
		return root.statValues[i]
	}

	width: 3 * colWidth + 2 * colSpacing + 2 * Theme.modulePadX
	implicitWidth: width

	// CPU usage from /proc/stat deltas, 2s interval like waybar.
	Process {
		id: cpuProc
		command: ["cat", "/proc/stat"]

		stdout: StdioCollector {
			onStreamFinished: {
				const f = text.split("\n", 1)[0].trim().split(/\s+/).slice(1).map(Number)
				if (f.length < 5) return
				const idle = f[3] + f[4]
				const total = f.slice(0, 8).reduce(function (a, b) { return a + b }, 0)
				if (root.prevCpuTotal > 0) {
					const dTotal = total - root.prevCpuTotal
					const dIdle = idle - root.prevCpuIdle
					if (dTotal > 0) root.cpu = Math.max(0, Math.min(1, 1 - dIdle / dTotal))
				}
				root.prevCpuTotal = total
				root.prevCpuIdle = idle
			}
		}
	}

	// mem / disk / battery sysfs+df, 5s interval like waybar.
	Process {
		id: statsProc
		command: ["sh", "-c", [
			"awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2} END{printf \"MEM %d %d\\n\", t, a}' /proc/meminfo",
			"df -B1 --output=used,size / | awk 'END{printf \"DISK %d %d\\n\", $1, $2}'",
			"for p in /sys/class/power_supply/*/; do",
			"  if [ -f \"$p/capacity\" ] && [ \"$(cat \"$p/type\" 2>/dev/null)\" = \"Battery\" ]; then",
			"    echo \"BAT $(cat \"$p/capacity\" 2>/dev/null) $(cat \"$p/status\" 2>/dev/null)\"",
			"  fi",
			"done"
		].join("\n")]

		stdout: StdioCollector {
			onStreamFinished: {
				for (const line of text.trim().split("\n")) {
					const p = line.split(/\s+/)
					if (p[0] === "MEM" && p[2]) {
						const t = Number(p[1])
						const a = Number(p[2])
						if (t > 0) root.mem = Math.max(0, Math.min(1, 1 - a / t))
					} else if (p[0] === "DISK" && p[2]) {
						const used = Number(p[1])
						const tot = Number(p[2])
						root.disk = tot > 0 ? Math.max(0, Math.min(1, used / tot)) : 0
					} else if (p[0] === "BAT" && p[1]) {
						root.battCapacity = Number(p[1])
						root.battStatus = p[2] || ""
					}
				}
			}
		}
	}

	Timer {
		interval: 2000
		running: true
		repeat: true
		triggeredOnStart: true
		onTriggered: cpuProc.running = true
	}

	Timer {
		interval: 5000
		running: true
		repeat: true
		triggeredOnStart: true
		onTriggered: statsProc.running = true
	}

	// Hard flash under 20%: white/red swap every 500ms while discharging.
	Timer {
		interval: 500
		running: root.flashing
		repeat: true
		onTriggered: root.flashOn = !root.flashOn
	}

	Item {
		anchors.centerIn: parent
		width: 3 * root.colWidth + 2 * root.colSpacing
		height: 2 * root.rowHeight + root.rowSpacing

		Repeater {
			model: 6

			delegate: Item {
				id: cell
				x: Math.floor(index / 2) * (root.colWidth + root.colSpacing)
				y: (index % 2) * (root.rowHeight + root.rowSpacing)
				width: root.colWidth
				height: root.rowHeight

				Component.onCompleted: {
					if (index === 5) root.battCell = cell
				}

				Text {
					text: root.statLabels[index]
					font.family: Theme.fontFamily
					font.pixelSize: root.labelSize
					color: Theme.base04
					width: root.labelWidth
					height: root.rowHeight
					verticalAlignment: Text.AlignVCenter
				}

				Rectangle {
					anchors.verticalCenter: parent.verticalCenter
					x: root.labelWidth + root.labelTrackSpacing
					width: root.trackWidth
					height: root.trackHeight
					color: Theme.track

					Rectangle {
						height: parent.height
						width: parent.width * root.fillWidth(index)
						color: root.fillColor(index)

						// The flash must be sharp: no transitions while it runs.
						Behavior on width {
							NumberAnimation {
								duration: (index === 5 && root.flashing) ? 0 : 400
								easing.type: Easing.OutCubic
							}
						}
						Behavior on color {
							ColorAnimation {
								duration: (index === 5 && root.flashing) ? 0 : 200
							}
						}
					}
				}

				// VOL cell is the audio control: scroll changes volume, click
				// toggles mute. Covers the whole cell (label + bar) as hit area.
				MouseArea {
					anchors.fill: parent
					visible: index === 4
					cursorShape: Qt.PointingHandCursor
					onClicked: {
						if (root.audio) root.audio.muted = !root.muted
					}
					onWheel: wheel => {
						if (!root.audio) return
						const delta = wheel.angleDelta.y > 0 ? 0.05 : -0.05
						root.audio.volume = Math.max(0, Math.min(1, root.vol + delta))
					}
				}

				// BAT cell: hover drives the popup in shell.qml.
				MouseArea {
					anchors.fill: parent
					visible: index === 5
					hoverEnabled: true
					onEntered: root.battHovered = true
					onExited: root.battHovered = false
				}
			}
		}
	}
}