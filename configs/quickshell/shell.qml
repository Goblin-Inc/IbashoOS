import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.SystemTray

// =============================================================================
// IbashoOS (Komorebi) — Seamless Wabi-Sabi "Flow" Shell (Quickshell)
// Unified top ribbon + Launcher + Control Center + Power Drawer + Bottom OSD
// Laptop-aware: battery, brightness, Bluetooth & power profiles adapt cleanly.
// =============================================================================
ShellRoot {
    id: root

    // Unified Wabi-Sabi / Everforest Japanese palette
    readonly property color colBgTop:     "#cc161a18"
    readonly property color colBgBottom:  "#9c161a18"
    readonly property color colDrawerBg:  "#de161a18"
    readonly property color colCardBg:    "#1fe6e2d3"
    readonly property color colHairline:  "#24e6e2d3"
    readonly property color colText:      "#e6e2d3"
    readonly property color colMuted:     "#8f998e"
    readonly property color colSage:      "#a7c080"
    readonly property color colGold:      "#dbbc7f"
    readonly property color colTerra:     "#e67e80"
    readonly property color colHover:     "#1fe6e2d3"
    readonly property color colSelect:    "#28a7c080"

    readonly property var kanjiLabels: ["一", "二", "三", "四", "五", "六", "七", "八", "九"]

    // Drawer state: "" | "launcher" | "control" | "power"
    property string activeMenu: ""
    property string searchQuery: ""
    property int    selectedIndex: 0
    property int    powerIndex: 0
    property var    allApps: []
    property var    filteredApps: []

    // Live hardware/telemetry state (updated by ibasho-sysinfo)
    property int    volPct: 50
    property bool   volMuted: false
    property string kbLayout: "EN"
    property string sysMem: "0.0G"
    property string netType: "none"       // "wifi" | "eth" | "none"
    property string netName: "Offline"
    property bool   wifiOn: true
    property bool   btPresent: false
    property bool   btOn: false
    property string btDev: ""
    property bool   batPresent: false
    property int    batPct: 100
    property string batStatus: ""
    property bool   batWarned: false
    property bool   brightPresent: false
    property int    brightPct: 80
    property bool   pwrPresent: false
    property string pwrProfile: "balanced"
    property string clockStr: ""

    // Floating bottom-center OSD capsule state
    property bool   osdVisible: false
    property string osdKind: "vol"        // "vol" | "mute" | "bright"
    property int    osdValue: 50

    readonly property var powerItems: [
        { glyph: "󰌾", label: "Lock",     hint: "L", cmd: ["hyprlock"],                             accent: "#a7c080" },
        { glyph: "󰗽", label: "Logout",   hint: "E", cmd: ["hyprctl", "dispatch", "hl.dsp.exit()"], accent: "#dbbc7f" },
        { glyph: "󰜉", label: "Reboot",   hint: "R", cmd: ["systemctl", "reboot"],                  accent: "#dbbc7f" },
        { glyph: "⏻", label: "Shutdown", hint: "S", cmd: ["systemctl", "poweroff"],                accent: "#e67e80" }
    ]

    function showOsd(kind, value) {
        root.osdKind = kind
        root.osdValue = Math.max(0, Math.min(120, value))
        root.osdVisible = true
        osdHideTimer.restart()
    }

    Timer {
        id: osdHideTimer
        interval: 1500
        repeat: false
        onTriggered: root.osdVisible = false
    }

    function batteryGlyph() {
        if (root.batStatus === "Charging") return "󰂄"
        if (root.batPct >= 90) return "󰁹"
        if (root.batPct >= 70) return "󰂀"
        if (root.batPct >= 50) return "󰁾"
        if (root.batPct >= 25) return "󰁼"
        return "󰁺"
    }

    function batteryColor() {
        if (root.batStatus === "Charging") return root.colSage
        if (root.batPct <= 15) return root.colTerra
        if (root.batPct <= 25) return root.colGold
        return root.colText
    }

    function netGlyph() {
        if (root.netType === "wifi") return "󰤨"
        if (root.netType === "eth")  return "󰈀"
        return "󰤭"
    }

    function updateFilter() {
        let q = root.searchQuery.trim().toLowerCase()
        let out = []
        for (let i = 0; i < root.allApps.length; i++) {
            let a = root.allApps[i]
            if (q === "" ||
                a.name.toLowerCase().indexOf(q) !== -1 ||
                (a.desc && a.desc.toLowerCase().indexOf(q) !== -1)) {
                out.push(a)
            }
        }
        root.filteredApps = out
        root.selectedIndex = 0
    }

    function toggleMenu(which) {
        if (root.activeMenu === which) {
            root.activeMenu = ""
            return
        }
        if (which === "launcher") {
            root.searchQuery = ""
            root.selectedIndex = 0
            root.updateFilter()
            if (!appsProc.running) appsProc.running = true
        } else if (which === "control") {
            if (!sysProc.running) sysProc.running = true
        } else if (which === "power") {
            root.powerIndex = 0
        }
        root.activeMenu = which
    }

    function launchApp(app) {
        if (!app) return
        root.activeMenu = ""
        root.runCmd(["sh", "-c", "nohup " + app.exec + " >/dev/null 2>&1 &"])
    }

    function triggerPower(idx) {
        if (idx < 0 || idx >= root.powerItems.length) return
        let item = root.powerItems[idx]
        root.activeMenu = ""
        root.runCmd(item.cmd)
    }

    function setVolumePct(pct) {
        let clamped = Math.max(0, Math.min(100, Math.round(pct)))
        root.volPct = clamped
        root.volMuted = false
        root.runCmd(["sh", "-c", "wpctl set-mute @DEFAULT_AUDIO_SINK@ 0 && wpctl set-volume @DEFAULT_AUDIO_SINK@ " + clamped + "%"])
    }

    function setBrightnessPct(pct) {
        let clamped = Math.max(5, Math.min(100, Math.round(pct)))
        root.brightPct = clamped
        root.runCmd(["brightnessctl", "set", clamped + "%"])
    }

    // --- FIFO listener for instant drawer & OSD triggers (0% idle CPU) ---
    Process {
        id: ipcListener
        running: true
        command: ["sh", "-c", "p=\"${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/ibasho-qs.fifo\"; rm -f \"$p\"; mkfifo \"$p\"; while true; do cat \"$p\"; done"]
        stdout: SplitParser {
            onRead: data => {
                let cmd = data.trim()
                if (cmd === "launcher" || cmd === "control" || cmd === "power") {
                    root.toggleMenu(cmd)
                } else if (cmd === "close") {
                    root.activeMenu = ""
                } else if (cmd.indexOf("osd:") === 0) {
                    let parts = cmd.split(":")
                    if (parts.length >= 3) {
                        let kind = parts[1]
                        let val = parseInt(parts[2], 10)
                        if (isNaN(val)) val = 0
                        if (kind === "vol") {
                            root.volPct = val
                            root.volMuted = false
                        } else if (kind === "mute") {
                            root.volPct = val
                            root.volMuted = true
                        } else if (kind === "bright") {
                            root.brightPct = val
                        }
                        root.showOsd(kind, val)
                    }
                }
            }
        }
    }

    // --- Load installed .desktop apps ---
    Process {
        id: appsProc
        running: true
        command: ["ibasho-apps"]
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => {
                try {
                    let parsed = JSON.parse(data)
                    if (Array.isArray(parsed)) {
                        root.allApps = parsed
                        root.updateFilter()
                    }
                } catch (e) {}
            }
        }
    }

    // --- Single unified telemetry poll ---
    Process {
        id: sysProc
        command: ["ibasho-sysinfo"]
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => {
                try {
                    let d = JSON.parse(data)
                    root.volPct        = d.vol
                    root.volMuted      = d.muted
                    root.kbLayout      = d.kb
                    root.sysMem        = d.mem
                    root.netType       = d.net_type
                    root.netName       = d.net_name
                    root.wifiOn        = d.wifi_on
                    root.btPresent     = d.bt_present
                    root.btOn          = d.bt_on
                    root.btDev         = d.bt_dev
                    root.batPresent    = d.bat_present
                    root.batPct        = d.bat_pct
                    root.batStatus     = d.bat_status
                    root.brightPresent = d.bright_present
                    root.brightPct     = d.bright_pct
                    root.pwrPresent    = d.pwr_present
                    root.pwrProfile    = d.pwr_profile

                    // Gentle low-battery alert once below 15% when discharging
                    if (root.batPresent && root.batStatus === "Discharging" && root.batPct <= 15) {
                        if (!root.batWarned) {
                            root.batWarned = true
                            root.runCmd(["notify-send", "-u", "critical", "居場所  Low Battery", "Battery at " + root.batPct + "% — plug in charger"])
                        }
                    } else if (root.batPct > 20 || root.batStatus === "Charging") {
                        root.batWarned = false
                    }
                } catch (e) {}
            }
        }
    }

    Timer {
        interval: 2000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!sysProc.running) sysProc.running = true
        }
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.clockStr = Qt.formatDateTime(new Date(), "hh:mm  ·  ddd, dd MMM")
        }
    }

    Process { id: actionProc }
    function runCmd(cmdList) {
        actionProc.command = cmdList
        actionProc.running = false
        actionProc.running = true
    }

    function hasWorkspace(wsId) {
        let list = Hyprland.workspaces.values
        if (!list) return false
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === wsId) return true
        }
        return false
    }

    // =========================================================================
    // 1. TOP FLOW RIBBON
    // =========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: barWin
            required property var modelData
            screen: modelData

            anchors {
                top: true
                left: true
                right: true
            }

            implicitHeight: 34
            color: "transparent"

            WlrLayershell.namespace: "ibasho-flow-bar"
            WlrLayershell.layer: WlrLayer.Top

            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: root.colBgTop }
                    GradientStop { position: 1.0; color: root.colBgBottom }
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 1
                    color: root.colHairline
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 12

                    // === LEFT: 居場所 Launcher Toggle + Kanji Workspaces ===
                    RowLayout {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 12

                        Item {
                            implicitWidth: brandText.implicitWidth + 12
                            implicitHeight: 24

                            Rectangle {
                                anchors.fill: parent
                                radius: 6
                                color: (root.activeMenu === "launcher") ? root.colSelect
                                     : (brandMa.containsMouse ? root.colHover : "transparent")
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }

                            Text {
                                id: brandText
                                anchors.centerIn: parent
                                text: "居場所"
                                color: (root.activeMenu === "launcher" || brandMa.containsMouse) ? root.colGold : root.colText
                                font.family: "Noto Sans CJK JP"
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }

                            MouseArea {
                                id: brandMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleMenu("launcher")
                            }
                        }

                        Text { text: "·"; color: root.colMuted; font.pixelSize: 14 }

                        Row {
                            spacing: 4

                            Repeater {
                                model: 5

                                Item {
                                    required property int index
                                    readonly property int wsId: index + 1
                                    readonly property bool isActive: Hyprland.focusedWorkspace !== null && Hyprland.focusedWorkspace.id === wsId
                                    readonly property bool isOccupied: root.hasWorkspace(wsId)

                                    width: isActive ? 32 : 24
                                    height: 26
                                    Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.topMargin: 2
                                        anchors.bottomMargin: 2
                                        radius: 6
                                        color: isActive ? "#26a7c080" : (wsMa.containsMouse ? root.colHover : "transparent")
                                        Behavior on color { ColorAnimation { duration: 150 } }
                                    }

                                    Text {
                                        anchors.centerIn: parent
                                        text: root.kanjiLabels[index]
                                        color: isActive ? root.colText : (isOccupied ? "#c5c3b5" : root.colMuted)
                                        font.family: "Noto Sans CJK JP"
                                        font.pixelSize: 12
                                        font.weight: isActive ? Font.DemiBold : Font.Normal
                                        Behavior on color { ColorAnimation { duration: 150 } }
                                    }

                                    Rectangle {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.bottom: parent.bottom
                                        anchors.bottomMargin: 1
                                        width: isActive ? 14 : (isOccupied ? 4 : 0)
                                        height: 2
                                        radius: 1
                                        color: isActive ? root.colSage : root.colMuted
                                        Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                    }

                                    MouseArea {
                                        id: wsMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: Hyprland.dispatch("hl.dsp.focus({ workspace = " + wsId + " })")
                                    }
                                }
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // === CENTER: Quiet Clock ===
                    Text {
                        Layout.alignment: Qt.AlignVCenter
                        text: root.clockStr
                        color: root.colText
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 12
                        font.letterSpacing: 0.4
                    }

                    Item { Layout.fillWidth: true }

                    // === RIGHT: System Tray + Quiet Flow Telemetry + Unified Control Cluster + Power ===
                    RowLayout {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 10

                        // Native System Tray (Telegram, Steam, Vesktop, nm-applet, etc.)
                        Row {
                            id: trayRow
                            visible: trayRepeater.count > 0
                            spacing: 4

                            Repeater {
                                id: trayRepeater
                                model: SystemTray.items

                                Item {
                                    id: trayItem
                                    required property var modelData
                                    width: 22
                                    height: 22

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 5
                                        color: trayMa.containsMouse ? root.colHover : "transparent"
                                        Behavior on color { ColorAnimation { duration: 120 } }
                                    }

                                    Image {
                                        anchors.centerIn: parent
                                        width: 15
                                        height: 15
                                        source: trayItem.modelData.icon
                                        sourceSize.width: 15
                                        sourceSize.height: 15
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true
                                    }

                                    MouseArea {
                                        id: trayMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                        onClicked: mouse => {
                                            let pt = trayItem.mapToItem(null, trayItem.width / 2, barWin.height)
                                            if (mouse.button === Qt.LeftButton) {
                                                if (trayItem.modelData.onlyMenu) {
                                                    trayItem.modelData.display(barWin, pt.x, pt.y)
                                                } else {
                                                    trayItem.modelData.activate()
                                                }
                                            } else if (mouse.button === Qt.RightButton) {
                                                if (trayItem.modelData.hasMenu) {
                                                    trayItem.modelData.display(barWin, pt.x, pt.y)
                                                } else {
                                                    trayItem.modelData.secondaryActivate()
                                                }
                                            } else if (mouse.button === Qt.MiddleButton) {
                                                trayItem.modelData.secondaryActivate()
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Text { visible: trayRepeater.count > 0; text: "·"; color: "#558f998e"; font.pixelSize: 12 }

                        // Wallpaper switcher
                        Text {
                            text: "󰸉"
                            color: wallMa.containsMouse ? root.colGold : root.colMuted
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 14
                            Behavior on color { ColorAnimation { duration: 140 } }

                            MouseArea {
                                id: wallMa
                                anchors.fill: parent
                                anchors.margins: -4
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.runCmd(["ibasho-wallpaper"])
                            }
                        }

                        Text { text: "·"; color: "#558f998e"; font.pixelSize: 12 }

                        // Keyboard layout
                        Text {
                            text: root.kbLayout
                            color: root.kbLayout === "RU" ? root.colGold : root.colMuted
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }

                        Text { text: "·"; color: "#558f998e"; font.pixelSize: 12 }

                        // Unified Control Center Trigger (Network + Bluetooth + Volume + Battery)
                        Rectangle {
                            implicitWidth: ctrlRow.implicitWidth + 14
                            implicitHeight: 24
                            radius: 6
                            color: (root.activeMenu === "control") ? root.colSelect
                                 : (ctrlMa.containsMouse ? root.colHover : "transparent")
                            Behavior on color { ColorAnimation { duration: 140 } }

                            RowLayout {
                                id: ctrlRow
                                anchors.centerIn: parent
                                spacing: 9

                                // Network icon (Wi-Fi / ETH / Offline)
                                Text {
                                    text: root.netGlyph()
                                    color: root.netType === "none" ? root.colTerra
                                         : (root.activeMenu === "control" ? root.colGold : root.colText)
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 13
                                }

                                // Bluetooth icon (only when BT adapter exists)
                                Text {
                                    visible: root.btPresent
                                    text: root.btOn ? "󰂯" : "󰂲"
                                    color: root.btOn ? root.colSage : root.colMuted
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 13
                                }

                                // Volume icon + %
                                Text {
                                    text: root.volMuted ? "󰝟 mute" : ("󰕾 " + root.volPct + "%")
                                    color: root.volMuted ? root.colMuted : root.colText
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 12
                                }

                                // Battery icon + % (auto-hidden on desktop PCs, visible on laptops!)
                                Text {
                                    visible: root.batPresent
                                    text: root.batteryGlyph() + " " + root.batPct + "%"
                                    color: root.batteryColor()
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 12
                                }
                            }

                            MouseArea {
                                id: ctrlMa
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                cursorShape: Qt.PointingHandCursor
                                onClicked: mouse => {
                                    if (mouse.button === Qt.RightButton) {
                                        root.runCmd(["ibasho-osd", "vol-mute"])
                                    } else {
                                        root.toggleMenu("control")
                                    }
                                }
                                onWheel: wheel => {
                                    if (wheel.angleDelta.y > 0) {
                                        root.runCmd(["ibasho-osd", "vol-up"])
                                    } else {
                                        root.runCmd(["ibasho-osd", "vol-down"])
                                    }
                                }
                            }
                        }

                        Text { text: "·"; color: "#558f998e"; font.pixelSize: 12 }

                        // Quiet RAM telemetry
                        Text {
                            text: " " + root.sysMem
                            color: root.colMuted
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 12
                        }

                        Text { text: "·"; color: "#558f998e"; font.pixelSize: 12 }

                        // Power drawer trigger
                        Item {
                            implicitWidth: 24
                            implicitHeight: 24

                            Rectangle {
                                anchors.fill: parent
                                radius: 6
                                color: (root.activeMenu === "power") ? "#2ce67e80"
                                     : (pwrMa.containsMouse ? root.colHover : "transparent")
                                Behavior on color { ColorAnimation { duration: 140 } }
                            }

                            Text {
                                anchors.centerIn: parent
                                text: "⏻"
                                color: (root.activeMenu === "power" || pwrMa.containsMouse) ? root.colTerra : root.colMuted
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 13
                                Behavior on color { ColorAnimation { duration: 140 } }
                            }

                            MouseArea {
                                id: pwrMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleMenu("power")
                            }
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // 2. SEAMLESS TOP-CONNECTED FLOW DRAWERS (Launcher, Control Center, Power)
    // =========================================================================
    PanelWindow {
        id: drawerOverlay
        visible: root.activeMenu !== ""

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        color: "#22101412"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "ibasho-flow-drawer"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.activeMenu !== "" ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        MouseArea {
            anchors.fill: parent
            onClicked: root.activeMenu = ""
        }

        // ---------------------------------------------------------------------
        // A. LAUNCHER DRAWER — pours down from top-left under 居場所
        // ---------------------------------------------------------------------
        Rectangle {
            id: launcherDrawer
            visible: root.activeMenu === "launcher"
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.topMargin: 34
            anchors.leftMargin: 12
            width: 400
            height: Math.min(460, 74 + Math.max(1, Math.min(10, root.filteredApps.length)) * 38)

            color: root.colDrawerBg
            topLeftRadius: 0
            topRightRadius: 0
            bottomLeftRadius: 14
            bottomRightRadius: 14
            border.color: root.colHairline
            border.width: 1

            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 1
                anchors.rightMargin: 1
                height: 2
                color: root.colDrawerBg
            }

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    height: 36
                    radius: 8
                    color: "#24e6e2d3"
                    border.color: "#2ea7c080"
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8

                        Text {
                            text: "󰍉"
                            color: root.colGold
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 14
                        }

                        TextInput {
                            id: searchInput
                            Layout.fillWidth: true
                            color: root.colText
                            selectionColor: root.colSage
                            selectedTextColor: "#161a18"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 13
                            text: root.searchQuery
                            clip: true
                            focus: root.activeMenu === "launcher"

                            onTextChanged: {
                                root.searchQuery = text
                                root.updateFilter()
                            }

                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                text: "Search applications..."
                                color: root.colMuted
                                font: searchInput.font
                                visible: searchInput.text.length === 0
                            }

                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Escape) {
                                    root.activeMenu = ""
                                    event.accepted = true
                                } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
                                    if (root.filteredApps.length > 0) {
                                        root.selectedIndex = (root.selectedIndex + 1) % root.filteredApps.length
                                        appListView.positionViewAtIndex(root.selectedIndex, ListView.Contain)
                                    }
                                    event.accepted = true
                                } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) {
                                    if (root.filteredApps.length > 0) {
                                        root.selectedIndex = (root.selectedIndex - 1 + root.filteredApps.length) % root.filteredApps.length
                                        appListView.positionViewAtIndex(root.selectedIndex, ListView.Contain)
                                    }
                                    event.accepted = true
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    if (root.filteredApps.length > 0) {
                                        root.launchApp(root.filteredApps[root.selectedIndex])
                                    }
                                    event.accepted = true
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: "#18e6e2d3"
                }

                ListView {
                    id: appListView
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 2
                    boundsBehavior: Flickable.StopAtBounds
                    flickDeceleration: 3000
                    model: root.filteredApps
                    currentIndex: root.selectedIndex

                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        readonly property bool isSel: index === root.selectedIndex

                        width: appListView.width
                        height: 36
                        radius: 8
                        color: isSel ? root.colSelect : (appMa.containsMouse ? root.colHover : "transparent")

                        Rectangle {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 3
                            width: isSel ? 2 : 0
                            height: 16
                            radius: 1
                            color: root.colSage
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 14
                            spacing: 10

                            Text {
                                text: modelData.glyph
                                color: isSel ? root.colGold : root.colMuted
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 15
                            }

                            Text {
                                text: modelData.name
                                color: isSel ? root.colText : "#d2cec0"
                                font.family: "Noto Sans"
                                font.pixelSize: 13
                                font.weight: isSel ? Font.Medium : Font.Normal
                                elide: Text.ElideRight
                                Layout.maximumWidth: 190
                            }

                            Item { Layout.fillWidth: true }

                            Text {
                                text: modelData.desc
                                color: root.colMuted
                                font.family: "Noto Sans"
                                font.pixelSize: 11
                                elide: Text.ElideRight
                                Layout.maximumWidth: 115
                            }
                        }

                        MouseArea {
                            id: appMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.selectedIndex = index
                            onClicked: root.launchApp(modelData)
                        }
                    }

                    Rectangle {
                        visible: appListView.contentHeight > appListView.height
                        anchors.right: parent.right
                        anchors.rightMargin: 1
                        y: appListView.visibleArea.yPosition * appListView.height
                        width: 3
                        height: Math.max(20, appListView.visibleArea.heightRatio * appListView.height)
                        radius: 1.5
                        color: "#44a7c080"
                    }

                    Text {
                        visible: root.filteredApps.length === 0
                        anchors.centerIn: parent
                        text: "No matching applications"
                        color: root.colMuted
                        font.family: "Noto Sans"
                        font.pixelSize: 12
                    }
                }
            }
        }

        // ---------------------------------------------------------------------
        // B. CONTROL CENTER DRAWER — pours down from top-right (Wi-Fi/BT/Vol/Bright/Power)
        // ---------------------------------------------------------------------
        Rectangle {
            id: controlDrawer
            visible: root.activeMenu === "control"
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 34
            anchors.rightMargin: 44
            width: 320
            height: ctrlCol.implicitHeight + 28

            color: root.colDrawerBg
            topLeftRadius: 0
            topRightRadius: 0
            bottomLeftRadius: 14
            bottomRightRadius: 14
            border.color: root.colHairline
            border.width: 1

            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 1
                anchors.rightMargin: 1
                height: 2
                color: root.colDrawerBg
            }

            MouseArea { anchors.fill: parent }

            FocusScope {
                id: controlKeyHandler
                anchors.fill: parent
                focus: root.activeMenu === "control"
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        root.activeMenu = ""
                        event.accepted = true
                    }
                }
            }

            ColumnLayout {
                id: ctrlCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                spacing: 12

                // Quick Toggle Tiles: Network & Bluetooth
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    // Network Tile
                    Rectangle {
                        Layout.fillWidth: true
                        height: 54
                        radius: 10
                        color: root.netType !== "none" ? "#26a7c080" : root.colCardBg
                        border.color: root.netType !== "none" ? "#3ea7c080" : "#18e6e2d3"
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 8
                            spacing: 8

                            Text {
                                text: root.netGlyph()
                                color: root.netType !== "none" ? root.colSage : root.colMuted
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 16
                            }

                            Column {
                                Layout.fillWidth: true
                                Text {
                                    text: root.netType === "eth" ? "Ethernet" : "Wi-Fi"
                                    color: root.colText
                                    font.family: "Noto Sans"
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                }
                                Text {
                                    text: root.netName
                                    color: root.colMuted
                                    font.family: "Noto Sans"
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                    width: 78
                                }
                            }

                            // Settings gear -> nm-connection-editor
                            Text {
                                text: "󰒓"
                                color: netCfgMa.containsMouse ? root.colGold : root.colMuted
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 13
                                MouseArea {
                                    id: netCfgMa
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.activeMenu = ""
                                        root.runCmd(["sh", "-c", "nohup nm-connection-editor >/dev/null 2>&1 &"])
                                    }
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            anchors.rightMargin: 24
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.netType === "eth") {
                                    root.activeMenu = ""
                                    root.runCmd(["sh", "-c", "nohup nm-connection-editor >/dev/null 2>&1 &"])
                                } else {
                                    let target = root.wifiOn ? "off" : "on"
                                    root.wifiOn = !root.wifiOn
                                    root.runCmd(["nmcli", "radio", "wifi", target])
                                }
                            }
                        }
                    }

                    // Bluetooth Tile
                    Rectangle {
                        Layout.fillWidth: true
                        height: 54
                        radius: 10
                        color: root.btOn ? "#26a7c080" : root.colCardBg
                        border.color: root.btOn ? "#3ea7c080" : "#18e6e2d3"
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 8
                            spacing: 8

                            Text {
                                text: root.btOn ? "󰂯" : "󰂲"
                                color: root.btOn ? root.colSage : root.colMuted
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 16
                            }

                            Column {
                                Layout.fillWidth: true
                                Text {
                                    text: "Bluetooth"
                                    color: root.colText
                                    font.family: "Noto Sans"
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                }
                                Text {
                                    text: !root.btPresent ? "No adapter"
                                        : (root.btDev !== "" ? root.btDev : (root.btOn ? "On" : "Off"))
                                    color: root.colMuted
                                    font.family: "Noto Sans"
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                    width: 78
                                }
                            }

                            Text {
                                text: "󰒓"
                                color: btCfgMa.containsMouse ? root.colGold : root.colMuted
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 13
                                MouseArea {
                                    id: btCfgMa
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.activeMenu = ""
                                        root.runCmd(["sh", "-c", "nohup blueman-manager >/dev/null 2>&1 &"])
                                    }
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            anchors.rightMargin: 24
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!root.btPresent) return
                                let target = root.btOn ? "off" : "on"
                                root.btOn = !root.btOn
                                root.runCmd(["bluetoothctl", "power", target])
                            }
                        }
                    }
                }

                // Volume Slider
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: root.volMuted ? "󰝟" : "󰕾"
                            color: root.volMuted ? root.colMuted : root.colSage
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 14
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -4
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.volMuted = !root.volMuted
                                    root.runCmd(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
                                }
                            }
                        }
                        Text {
                            text: "Volume"
                            color: root.colText
                            font.family: "Noto Sans"
                            font.pixelSize: 12
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: root.volMuted ? "Muted" : (root.volPct + "%")
                            color: root.colMuted
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 11
                        }
                        Text {
                            text: "󰒓"
                            color: pavuMa.containsMouse ? root.colGold : root.colMuted
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 12
                            MouseArea {
                                id: pavuMa
                                anchors.fill: parent
                                anchors.margins: -4
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.activeMenu = ""
                                    root.runCmd(["sh", "-c", "nohup pavucontrol >/dev/null 2>&1 &"])
                                }
                            }
                        }
                    }

                    Item {
                        id: volSlider
                        Layout.fillWidth: true
                        height: 18

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: 6
                            radius: 3
                            color: "#26e6e2d3"

                            Rectangle {
                                width: Math.min(parent.width, parent.width * (root.volPct / 100.0))
                                height: parent.height
                                radius: 3
                                color: root.volMuted ? root.colMuted : root.colSage
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onPressed: mouse => root.setVolumePct((mouse.x / width) * 100)
                            onPositionChanged: mouse => {
                                if (pressed) root.setVolumePct((mouse.x / width) * 100)
                            }
                        }
                    }
                }

                // Brightness Slider (auto-shown on laptops only!)
                ColumnLayout {
                    visible: root.brightPresent
                    Layout.fillWidth: true
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: "󰃟"
                            color: root.colGold
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 14
                        }
                        Text {
                            text: "Brightness"
                            color: root.colText
                            font.family: "Noto Sans"
                            font.pixelSize: 12
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: root.brightPct + "%"
                            color: root.colMuted
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 11
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        height: 18

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: 6
                            radius: 3
                            color: "#26e6e2d3"

                            Rectangle {
                                width: Math.min(parent.width, parent.width * (root.brightPct / 100.0))
                                height: parent.height
                                radius: 3
                                color: root.colGold
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onPressed: mouse => root.setBrightnessPct((mouse.x / width) * 100)
                            onPositionChanged: mouse => {
                                if (pressed) root.setBrightnessPct((mouse.x / width) * 100)
                            }
                        }
                    }
                }

                // Power Profiles (Eco / Balanced / Perf — auto-shown when power-profiles-daemon active)
                ColumnLayout {
                    visible: root.pwrPresent
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: "Power Profile"
                        color: root.colMuted
                        font.family: "Noto Sans"
                        font.pixelSize: 11
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 32
                        radius: 8
                        color: root.colCardBg

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 3
                            spacing: 4

                            Repeater {
                                model: [
                                    { id: "power-saver", label: "󰌪 Eco" },
                                    { id: "balanced",    label: "󰗑 Balanced" },
                                    { id: "performance", label: "󱐋 Perf" }
                                ]

                                Rectangle {
                                    required property var modelData
                                    readonly property bool isCur: root.pwrProfile === modelData.id
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: 6
                                    color: isCur ? root.colSelect : (ppMa.containsMouse ? root.colHover : "transparent")

                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        color: isCur ? root.colText : root.colMuted
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: 11
                                        font.weight: isCur ? Font.DemiBold : Font.Normal
                                    }

                                    MouseArea {
                                        id: ppMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.pwrProfile = modelData.id
                                            root.runCmd(["powerprofilesctl", "set", modelData.id])
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Battery Footer (laptops only)
                RowLayout {
                    visible: root.batPresent
                    Layout.fillWidth: true
                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: "#18e6e2d3"
                    }
                }
                RowLayout {
                    visible: root.batPresent
                    Layout.fillWidth: true
                    Text {
                        text: root.batteryGlyph() + "  Battery " + root.batPct + "%"
                        color: root.batteryColor()
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 12
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: root.batStatus
                        color: root.colMuted
                        font.family: "Noto Sans"
                        font.pixelSize: 11
                    }
                }
            }
        }

        // ---------------------------------------------------------------------
        // C. POWER DRAWER — pours down from top-right under ⏻
        // ---------------------------------------------------------------------
        Rectangle {
            id: powerDrawer
            visible: root.activeMenu === "power"
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 34
            anchors.rightMargin: 12
            width: 230
            height: 184

            color: root.colDrawerBg
            topLeftRadius: 0
            topRightRadius: 0
            bottomLeftRadius: 14
            bottomRightRadius: 14
            border.color: root.colHairline
            border.width: 1

            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 1
                anchors.rightMargin: 1
                height: 2
                color: root.colDrawerBg
            }

            MouseArea { anchors.fill: parent }

            FocusScope {
                id: powerKeyHandler
                anchors.fill: parent
                focus: root.activeMenu === "power"

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        root.activeMenu = ""
                        event.accepted = true
                    } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
                        root.powerIndex = (root.powerIndex + 1) % root.powerItems.length
                        event.accepted = true
                    } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) {
                        root.powerIndex = (root.powerIndex - 1 + root.powerItems.length) % root.powerItems.length
                        event.accepted = true
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        root.triggerPower(root.powerIndex)
                        event.accepted = true
                    } else if (event.key === Qt.Key_L) {
                        root.triggerPower(0); event.accepted = true
                    } else if (event.key === Qt.Key_E) {
                        root.triggerPower(1); event.accepted = true
                    } else if (event.key === Qt.Key_R) {
                        root.triggerPower(2); event.accepted = true
                    } else if (event.key === Qt.Key_S) {
                        root.triggerPower(3); event.accepted = true
                    }
                }
            }

            Column {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 4

                Repeater {
                    model: root.powerItems

                    Rectangle {
                        required property var modelData
                        required property int index
                        readonly property bool isSel: index === root.powerIndex

                        width: parent.width
                        height: 38
                        radius: 8
                        color: isSel ? "#24e6e2d3" : (piMa.containsMouse ? root.colHover : "transparent")

                        Rectangle {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 3
                            width: isSel ? 2 : 0
                            height: 16
                            radius: 1
                            color: modelData.accent
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10

                            Text {
                                text: modelData.glyph
                                color: isSel ? modelData.accent : root.colMuted
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 15
                            }

                            Text {
                                text: modelData.label
                                color: isSel ? root.colText : "#cfcbbd"
                                font.family: "Noto Sans"
                                font.pixelSize: 13
                                font.weight: isSel ? Font.Medium : Font.Normal
                            }

                            Item { Layout.fillWidth: true }

                            Text {
                                text: modelData.hint
                                color: "#6e786e"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 11
                            }
                        }

                        MouseArea {
                            id: piMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.powerIndex = index
                            onClicked: root.triggerPower(index)
                        }
                    }
                }
            }
        }

        onVisibleChanged: {
            if (visible) {
                if (root.activeMenu === "launcher") searchInput.forceActiveFocus()
                else if (root.activeMenu === "control") controlKeyHandler.forceActiveFocus()
                else if (root.activeMenu === "power") powerKeyHandler.forceActiveFocus()
            }
        }
    }

    // =========================================================================
    // 3. FLOATING BOTTOM-CENTER OSD CAPSULE (Volume & Brightness)
    // =========================================================================
    PanelWindow {
        visible: root.osdVisible
        anchors {
            bottom: true
        }
        margins {
            bottom: 42
        }
        implicitWidth: 248
        implicitHeight: 44
        color: "transparent"

        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "ibasho-flow-osd"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
            anchors.fill: parent
            radius: 22
            color: root.colDrawerBg
            border.color: root.colHairline
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 12

                Text {
                    text: root.osdKind === "bright" ? "󰃟" : (root.osdKind === "mute" ? "󰝟" : "󰕾")
                    color: root.osdKind === "bright" ? root.colGold : (root.osdKind === "mute" ? root.colMuted : root.colSage)
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 16
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 6
                    radius: 3
                    color: "#26e6e2d3"

                    Rectangle {
                        width: Math.min(parent.width, parent.width * (Math.min(100, root.osdValue) / 100.0))
                        height: parent.height
                        radius: 3
                        color: root.osdKind === "bright" ? root.colGold : (root.osdKind === "mute" ? root.colMuted : root.colSage)
                        Behavior on width { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
                    }
                }

                Text {
                    text: root.osdKind === "mute" ? "Mute" : (root.osdValue + "%")
                    color: root.colText
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 12
                    Layout.minimumWidth: 36
                    horizontalAlignment: Text.AlignRight
                }
            }
        }
    }
}
