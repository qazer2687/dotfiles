import QtQuick
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Networking

// Eight stats in 4 columns of 2: CPU·MEM | TEMP·GPU | VRAM·DISK | VOL·NET.
// Each stat is a small all-caps label on the left and a fill bar on the right.
// Red fill thresholds: cpu/mem/gpu/vram/disk over 80%, temp over 70°C, vol
// fully red when muted. The fill width always shows the real level. The VOL
// cell is the audio control: scroll changes volume, click toggles mute.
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
	property real temp: 0
	property real vram: 0
	property real gpu: 0
	property real disk: 0

	property int prevCpuTotal: 0
	property int prevCpuIdle: 0

	property string cpuTempPath: ""
	property string gpuTempPath: ""
	property string gpuDir: ""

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

	// Column-major order: 0,1 -> col 0; 2,3 -> col 1; 4,5 -> col 2; 6,7 -> col 3.
	readonly property var statLabels: ["CPU", "MEM", "TEMP", "GPU", "VRAM", "DISK", "VOL", "NET"]
	readonly property var statValues: [root.cpu, root.mem, root.temp, root.gpu, root.vram, root.disk, root.vol, root.net]

	function fillColor(i) {
		if (i === 6) return root.muted ? Theme.base08 : Theme.fg
		if (i === 2) return root.temp > 0.7 ? Theme.base08 : Theme.fg
		if (i === 7) return Theme.fg
		return root.statValues[i] > 0.8 ? Theme.base08 : Theme.fg
	}

	function fillWidth(i) {
		if (i === 6) return root.muted ? 1 : root.vol
		return root.statValues[i]
	}

	width: 4 * colWidth + 3 * colSpacing + 2 * Theme.modulePadX
	implicitWidth: width

	// Resolve sensor paths by name once; hwmon numbering shifts across boots.
	Process {
		id: resolveProc
		command: ["sh", "-c", [
			"for h in /sys/class/hwmon/hwmon*; do",
			"  n=$(cat \"$h/name\" 2>/dev/null)",
			"  case \"$n\" in",
			"    k10temp) echo \"CPU:$h/temp1_input\" ;;",
			"    amdgpu)  echo \"GPU:$h/temp1_input\" ;;",
			"  esac",
			"done",
			"for d in /sys/class/drm/card*/device; do",
			"  if [ -f \"$d/gpu_busy_percent\" ]; then echo \"DIR:$d\"; break; fi",
			"done"
		].join("\n")]

		stdout: StdioCollector {
			onStreamFinished: {
				for (const line of text.trim().split("\n")) {
					if (line.startsWith("CPU:")) root.cpuTempPath = line.slice(4)
					else if (line.startsWith("GPU:")) root.gpuTempPath = line.slice(4)
					else if (line.startsWith("DIR:")) root.gpuDir = line.slice(4)
				}
			}
		}
	}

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

	// mem / temps / gpu / disk sysfs+df, 5s interval like waybar.
	Process {
		id: statsProc
		command: ["sh", "-c", [
			`[ -n "${root.cpuTempPath}" ] && echo "TC $(cat "${root.cpuTempPath}" 2>/dev/null)"`,
			`[ -n "${root.gpuTempPath}" ] && echo "TG $(cat "${root.gpuTempPath}" 2>/dev/null)"`,
			"awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2} END{printf \"MEM %d %d\\n\", t, a}' /proc/meminfo",
			`[ -n "${root.gpuDir}" ] && echo "GPU $(cat "${root.gpuDir}/gpu_busy_percent" 2>/dev/null) $(cat "${root.gpuDir}/mem_info_vram_used" 2>/dev/null) $(cat "${root.gpuDir}/mem_info_vram_total" 2>/dev/null)"`,
			"df -B1 --output=used,size / | awk 'END{printf \"DISK %d %d\\n\", $1, $2}'"
		].join("\n")]

		stdout: StdioCollector {
			onStreamFinished: {
				for (const line of text.trim().split("\n")) {
					const p = line.split(/\s+/)
					if (p[0] === "TC" && p[1]) {
						root.temp = Math.max(0, Math.min(1, Number(p[1]) / 1000 / 100))
					} else if (p[0] === "MEM" && p[2]) {
						const t = Number(p[1])
						const a = Number(p[2])
						if (t > 0) root.mem = Math.max(0, Math.min(1, 1 - a / t))
					} else if (p[0] === "GPU" && p[3]) {
						root.gpu = Math.max(0, Math.min(1, Number(p[1]) / 100))
						const used = Number(p[2])
						const tot = Number(p[3])
						root.vram = tot > 0 ? Math.max(0, Math.min(1, used / tot)) : 0
					} else if (p[0] === "DISK" && p[2]) {
						const used = Number(p[1])
						const tot = Number(p[2])
						root.disk = tot > 0 ? Math.max(0, Math.min(1, used / tot)) : 0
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

	Component.onCompleted: resolveProc.running = true

	Item {
		anchors.centerIn: parent
		width: 4 * root.colWidth + 3 * root.colSpacing
		height: 2 * root.rowHeight + root.rowSpacing

		Repeater {
			model: 8

			delegate: Item {
				x: Math.floor(index / 2) * (root.colWidth + root.colSpacing)
				y: (index % 2) * (root.rowHeight + root.rowSpacing)
				width: root.colWidth
				height: root.rowHeight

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

						Behavior on width {
							NumberAnimation {
								duration: 400
								easing.type: Easing.OutCubic
							}
						}
						Behavior on color {
							ColorAnimation {
								duration: 200
							}
						}
					}
				}

				// VOL cell is the audio control: scroll changes volume, click
				// toggles mute. Covers the whole cell (label + bar) as hit area.
				MouseArea {
					anchors.fill: parent
					visible: index === 6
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
			}
		}
	}
}