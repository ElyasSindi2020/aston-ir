import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

Kirigami.ApplicationWindow {
    id: root
    title: "IR Remote"
    width: 420
    height: 880

    pageStack.initialPage: homePage
    pageStack.defaultColumnWidth: width
    pageStack.globalToolBar.style: Kirigami.ApplicationHeaderStyle.ToolBar
    pageStack.globalToolBar.showNavigationButtons: Kirigami.ApplicationHeaderStyle.ShowBackButton

    // ---- look: soft tinted surfaces like the OPlus remote
    readonly property real u: Kirigami.Units.gridUnit
    readonly property color fg: Kirigami.Theme.textColor
    readonly property color surface: Qt.tint(Kirigami.Theme.backgroundColor, Qt.rgba(fg.r, fg.g, fg.b, 0.07))
    readonly property color surfacePressed: Qt.tint(Kirigami.Theme.backgroundColor, Qt.rgba(fg.r, fg.g, fg.b, 0.18))
    readonly property color powerRed: "#e5484d"

    Connections {
        target: backend
        function onMessage(text) { root.showPassiveNotification(text, "long") }
    }

    function openRemote(r) {
        if (r.kind === "ac")
            pageStack.push(acRemotePage, { remoteId: r.id, title: r.name })
        else
            pageStack.push(tvRemotePage, { remoteId: r.id, title: r.name, iconName: r.icon, iconFallback: r.fallback })
    }
    function openAdd() {
        Qt.callLater(function() {
            if (pageStack.currentItem && pageStack.currentItem.objectName === "typesPage")
                return
            popToRoot()
            pageStack.push(typesPage)
        })
    }
    function ico(n) { return Qt.resolvedUrl("icons/" + n + ".svg") }
    function popToRoot() {
        while (pageStack.depth > 1)
            pageStack.pop()
    }

    // ================================================================ building blocks

    // round button with an icon or short text (power, mute, menu, modes ...)
    component CircleButton: QQC2.AbstractButton {
        id: cb
        property string iconName: ""
        property color tint: root.fg
        property bool filled: false
        property real size: root.u * 3.6
        implicitWidth: size
        implicitHeight: size
        background: Rectangle {
            radius: width / 2
            color: cb.filled ? Kirigami.Theme.highlightColor : (cb.down ? root.surfacePressed : root.surface)
            Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
        }
        contentItem: Item {
            Kirigami.Icon {
                anchors.centerIn: parent
                width: Math.round(cb.size * 0.42)
                height: width
                visible: cb.iconName !== ""
                source: cb.iconName
                isMask: true
                color: cb.filled ? Kirigami.Theme.highlightedTextColor : cb.tint
            }
            QQC2.Label {
                anchors.centerIn: parent
                visible: cb.iconName === ""
                text: cb.text
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * (cb.text.length > 2 ? 1.0 : 1.4)
                color: cb.filled ? Kirigami.Theme.highlightedTextColor : cb.tint
            }
        }
    }

    // round button with a caption underneath (AC modes, fan speeds)
    component LabeledCircle: ColumnLayout {
        id: lc
        property alias iconName: btn.iconName
        property alias text: btn.text
        property alias filled: btn.filled
        property string caption
        property real size: root.u * 3.2
        signal clicked()
        spacing: Kirigami.Units.smallSpacing
        CircleButton {
            id: btn
            Layout.alignment: Qt.AlignHCenter
            size: lc.size
            onClicked: lc.clicked()
        }
        QQC2.Label {
            Layout.alignment: Qt.AlignHCenter
            text: lc.caption
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            opacity: btn.filled ? 1 : 0.75
        }
    }

    // tall pill with up/down halves (Ch. and Vol.), repeats while held
    component Rocker: Rectangle {
        id: rk
        property string label
        property string upIcon: "go-up"
        property string downIcon: "go-down"
        signal upClicked()
        signal downClicked()
        implicitWidth: root.u * 4.4
        implicitHeight: root.u * 10
        radius: width / 2
        color: root.surface

        QQC2.AbstractButton {
            id: upB
            anchors { top: parent.top; left: parent.left; right: parent.right }
            height: parent.height / 2
            autoRepeat: true
            autoRepeatDelay: 450
            autoRepeatInterval: 180
            onClicked: rk.upClicked()
            background: Rectangle { radius: rk.radius; color: upB.down ? root.surfacePressed : "transparent" }
            contentItem: Item {
                Kirigami.Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: root.u * 1.1
                    width: root.u * 1.5; height: width
                    source: rk.upIcon; isMask: true; color: root.fg
                }
            }
        }
        QQC2.AbstractButton {
            id: downB
            anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
            height: parent.height / 2
            autoRepeat: true
            autoRepeatDelay: 450
            autoRepeatInterval: 180
            onClicked: rk.downClicked()
            background: Rectangle { radius: rk.radius; color: downB.down ? root.surfacePressed : "transparent" }
            contentItem: Item {
                Kirigami.Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: root.u * 1.1
                    width: root.u * 1.5; height: width
                    source: rk.downIcon; isMask: true; color: root.fg
                }
            }
        }
        QQC2.Label {
            anchors.centerIn: parent
            text: rk.label
            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.15
        }
    }

    // rounded square with icon + label (Keyboard, More)
    component SquareButton: QQC2.AbstractButton {
        id: sq
        property string iconName
        implicitWidth: root.u * 4.6
        implicitHeight: root.u * 4.8
        background: Rectangle {
            radius: root.u * 1.6
            color: sq.down ? root.surfacePressed : root.surface
        }
        contentItem: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            Item { Layout.fillHeight: true }
            Kirigami.Icon {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: root.u * 1.5; implicitHeight: implicitWidth
                source: sq.iconName; isMask: true; color: root.fg
            }
            QQC2.Label {
                Layout.alignment: Qt.AlignHCenter
                text: sq.text
                font.pointSize: Kirigami.Theme.smallFont.pointSize * 1.1
            }
            Item { Layout.fillHeight: true }
        }
    }

    // big circular direction pad with OK in the middle
    component DPad: Rectangle {
        id: dp
        signal key(string k)
        property real seg: width * 0.3
        implicitWidth: root.u * 15
        implicitHeight: implicitWidth
        radius: width / 2
        color: root.surface

        Repeater {
            model: [["up", 0.5, 0.0, "go-up"], ["down", 0.5, 1.0, "go-down"],
                    ["left", 0.0, 0.5, "go-previous"], ["right", 1.0, 0.5, "go-next"]]
            QQC2.AbstractButton {
                id: arrow
                x: modelData[1] * (dp.width - dp.seg)
                y: modelData[2] * (dp.height - dp.seg)
                width: dp.seg
                height: dp.seg
                autoRepeat: true
                autoRepeatDelay: 450
                autoRepeatInterval: 160
                onClicked: dp.key(modelData[0])
                background: Rectangle { radius: width / 2; color: arrow.down ? root.surfacePressed : "transparent" }
                contentItem: Item {
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: root.u; height: width
                        source: modelData[3]; isMask: true; color: root.fg; opacity: 0.6
                    }
                }
            }
        }
        QQC2.AbstractButton {
            id: okB
            anchors.centerIn: parent
            width: dp.width * 0.4
            height: width
            onClicked: dp.key("ok")
            background: Rectangle {
                radius: width / 2
                color: okB.down ? root.surfacePressed : Kirigami.Theme.backgroundColor
                border.width: 1
                border.color: root.surfacePressed
            }
            contentItem: QQC2.Label {
                text: "OK"
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.6
            }
        }
    }

    // full-width pill button (No / Yes / Save)
    component PillButton: QQC2.AbstractButton {
        id: pb
        property bool primary: false
        implicitHeight: root.u * 3.2
        background: Rectangle {
            radius: height / 2
            color: pb.primary ? (pb.down ? Qt.darker(Kirigami.Theme.highlightColor, 1.2) : Kirigami.Theme.highlightColor)
                              : (pb.down ? root.surfacePressed : "transparent")
            border.width: pb.primary ? 0 : 1
            border.color: root.surfacePressed
        }
        contentItem: QQC2.Label {
            text: pb.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.1
            color: pb.primary ? Kirigami.Theme.highlightedTextColor : root.fg
        }
    }

    // icon + value + small caption (AC status pill)
    component StatusItem: RowLayout {
        id: si
        property url iconSource
        property string value
        property string caption
        spacing: Kirigami.Units.largeSpacing
        Kirigami.Icon {
            implicitWidth: root.u * 1.4; implicitHeight: implicitWidth
            source: si.iconSource; isMask: true; color: root.fg
        }
        ColumnLayout {
            spacing: 0
            QQC2.Label {
                text: si.value
                font.weight: Font.DemiBold
            }
            QQC2.Label {
                text: si.caption
                opacity: 0.6
                font.pointSize: Kirigami.Theme.smallFont.pointSize
            }
        }
    }

    // section caption ("My remotes", "Add by device type")
    component Caption: QQC2.Label {
        Layout.fillWidth: true
        Layout.topMargin: root.u
        Layout.leftMargin: Kirigami.Units.smallSpacing
        opacity: 0.6
        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.95
    }

    // ================================================================ home: my remotes
    Component {
        id: homePage
        Kirigami.ScrollablePage {
            id: hp
            title: "IR Remote"
            property var items: backend.remotes()
            property var st: backend.status()
            Connections {
                target: backend
                function onRemotesChanged() { hp.items = backend.remotes() }
            }
            actions: [
                Kirigami.Action {
                    text: "Add remote"
                    icon.name: "list-add"
                    onTriggered: root.openAdd()
                }
            ]

            ColumnLayout {
                spacing: Kirigami.Units.largeSpacing

                Kirigami.InlineMessage {
                    Layout.fillWidth: true
                    type: Kirigami.MessageType.Warning
                    visible: !hp.st.lirc || !hp.st.writable || !hp.st.db
                    text: !hp.st.lirc ? "No IR transmitter found (/dev/lirc0 is missing)."
                        : !hp.st.writable ? "No permission for /dev/lirc0. Log out and in again (or reboot)."
                        : "Code database not found. Install the flipper-irdb package."
                }

                Kirigami.PlaceholderMessage {
                    Layout.fillWidth: true
                    Layout.topMargin: root.u * 6
                    visible: hp.items.length === 0
                    icon.source: Qt.resolvedUrl("org.aston.irremote.svg")
                    text: "No remotes yet"
                    explanation: "Add your TV, air conditioner or other device. Pick its type and brand, then test codes until it reacts."
                    helpfulAction: Kirigami.Action {
                        text: "Add remote"
                        icon.name: "list-add"
                        onTriggered: root.openAdd()
                    }
                }

                Repeater {
                    model: hp.items
                    QQC2.AbstractButton {
                        id: card
                        Layout.fillWidth: true
                        implicitHeight: root.u * 5
                        onClicked: root.openRemote(modelData)
                        onPressAndHold: { cardMenu.remote = modelData; cardMenu.popup(card, card.pressX, card.pressY) }
                        background: Rectangle {
                            radius: root.u * 1.2
                            color: card.down ? root.surfacePressed : root.surface
                        }
                        contentItem: RowLayout {
                            spacing: root.u
                            Kirigami.Icon {
                                Layout.leftMargin: root.u
                                implicitWidth: root.u * 2.4; implicitHeight: implicitWidth
                                source: root.ico(modelData.icon)
                                isMask: true
                                color: root.fg
                            }
                            ColumnLayout {
                                spacing: 0
                                Layout.fillWidth: true
                                QQC2.Label {
                                    Layout.fillWidth: true
                                    text: modelData.name
                                    elide: Text.ElideRight
                                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.1
                                }
                                QQC2.Label {
                                    Layout.fillWidth: true
                                    text: modelData.type
                                    elide: Text.ElideRight
                                    opacity: 0.6
                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                                }
                            }
                            Kirigami.Icon {
                                Layout.rightMargin: root.u
                                implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth
                                source: "go-next"
                                opacity: 0.5
                            }
                        }
                    }
                }
            }

            QQC2.Menu {
                id: cardMenu
                property var remote: ({})
                QQC2.MenuItem {
                    text: "Open"
                    icon.name: "document-open"
                    onTriggered: root.openRemote(cardMenu.remote)
                }
                QQC2.MenuItem {
                    text: "Delete"
                    icon.name: "edit-delete"
                    onTriggered: backend.deleteRemote(cardMenu.remote.id)
                }
            }
        }
    }

    // ================================================================ add: device types
    Component {
        id: typesPage
        Kirigami.ScrollablePage {
            id: tp
            objectName: "typesPage"
            title: "Add remote"
            property var cats: backend.categories()

            ColumnLayout {
                spacing: Kirigami.Units.largeSpacing

                Caption { text: "Add by device type"; Layout.topMargin: 0 }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: Kirigami.Units.largeSpacing
                    rowSpacing: Kirigami.Units.largeSpacing
                    Repeater {
                        model: tp.cats.filter(c => c.featured)
                        TypeTile {}
                    }
                }

                Caption { text: "Other device types"; visible: tp.cats.some(c => !c.featured) }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: Kirigami.Units.largeSpacing
                    rowSpacing: Kirigami.Units.largeSpacing
                    Repeater {
                        model: tp.cats.filter(c => !c.featured)
                        TypeTile {}
                    }
                }
                Item { Layout.preferredHeight: root.u }
            }
        }
    }

    // tile on the device-type page (modelData = category)
    component TypeTile: QQC2.AbstractButton {
        id: tile
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: root.u * 8
        onClicked: root.pageStack.push(brandPage, { category: modelData.id, title: modelData.name })
        background: Rectangle {
            radius: root.u * 1.4
            color: tile.down ? root.surfacePressed : root.surface
        }
        contentItem: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            Kirigami.Icon {
                Layout.leftMargin: root.u
                Layout.topMargin: root.u
                implicitWidth: root.u * 3.2; implicitHeight: implicitWidth
                source: root.ico(modelData.icon)
                isMask: true
                color: root.fg
            }
            Item { Layout.fillHeight: true }
            QQC2.Label {
                Layout.fillWidth: true
                Layout.leftMargin: root.u
                Layout.rightMargin: Kirigami.Units.smallSpacing
                Layout.bottomMargin: root.u * 0.9
                text: modelData.name
                elide: Text.ElideRight
                font.capitalization: Font.AllUppercase
                font.letterSpacing: 1.5
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.95
            }
        }
    }

    // ================================================================ brand
    // faint blue pill (popular brands)
    component BrandPill: QQC2.AbstractButton {
        id: bpill
        readonly property color hl: Kirigami.Theme.highlightColor
        leftPadding: root.u * 1.1
        rightPadding: root.u * 1.1
        topPadding: Kirigami.Units.smallSpacing * 2
        bottomPadding: Kirigami.Units.smallSpacing * 2
        background: Rectangle {
            radius: height / 2
            color: Qt.rgba(bpill.hl.r, bpill.hl.g, bpill.hl.b, bpill.down ? 0.32 : 0.16)
            border.width: 1
            border.color: Qt.rgba(bpill.hl.r, bpill.hl.g, bpill.hl.b, 0.35)
        }
        contentItem: QQC2.Label {
            text: bpill.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    Component {
        id: brandPage
        Kirigami.ScrollablePage {
            id: bp
            property string category
            property var data: backend.brands(category)
            property string filter: ""
            function matches(b) { return bp.filter === "" || b.toLowerCase().indexOf(bp.filter) >= 0 }
            // always start at the top, also when coming back to this page
            onIsCurrentPageChanged: if (isCurrentPage) { brandList.touched = false; Qt.callLater(brandList.toTop) }
            onVisibleChanged: if (visible) { brandList.touched = false; Qt.callLater(brandList.toTop) }
            function pick(b) {
                backend.startMatch(bp.category, b)
                root.pageStack.push(pairPage, { title: "Pair remote" })
            }
            // alphabetical list with a letter heading at each new first character
            property var rows: {
                var out = [], last = ""
                var list = bp.data.all.filter(b => bp.matches(b))
                for (var i = 0; i < list.length; i++) {
                    var l = list[i].charAt(0).toUpperCase()
                    if (!/[A-Z]/.test(l)) l = "#"
                    out.push({ name: list[i], letter: l, head: l !== last })
                    last = l
                }
                return out
            }
            readonly property var popular: bp.data.popular.filter(b => bp.matches(b))

            header: QQC2.Control {
                padding: Kirigami.Units.largeSpacing
                contentItem: Kirigami.SearchField {
                    placeholderText: "Search brand"
                    onTextChanged: { bp.filter = text.toLowerCase(); brandList.touched = false }
                }
            }

            ListView {
                id: brandList
                model: bp.rows
                property bool touched: false
                function toTop() { if (!touched) contentY = originY }
                onMovementStarted: touched = true
                Component.onCompleted: Qt.callLater(toTop)
                onCountChanged: Qt.callLater(toTop)

                header: ColumnLayout {
                    width: brandList.width
                    spacing: Kirigami.Units.largeSpacing
                    visible: bp.popular.length > 0
                    height: visible ? implicitHeight : 0
                    onHeightChanged: Qt.callLater(brandList.toTop)
                    Caption { text: "Popular brands"; Layout.leftMargin: root.u; Layout.topMargin: Kirigami.Units.smallSpacing }
                    Flow {
                        Layout.fillWidth: true
                        Layout.leftMargin: root.u
                        Layout.rightMargin: root.u
                        Layout.bottomMargin: Kirigami.Units.largeSpacing
                        spacing: Kirigami.Units.largeSpacing
                        Repeater {
                            model: bp.popular
                            BrandPill { text: modelData.replace(/_/g, " "); onClicked: bp.pick(modelData) }
                        }
                    }
                }

                delegate: ColumnLayout {
                    width: brandList.width
                    spacing: 0
                    Kirigami.ListSectionHeader {
                        Layout.fillWidth: true
                        visible: modelData.head
                        text: modelData.letter
                    }
                    QQC2.ItemDelegate {
                        Layout.fillWidth: true
                        text: modelData.name.replace(/_/g, " ")
                        onClicked: bp.pick(modelData.name)
                    }
                }

                footer: ColumnLayout {
                    width: brandList.width
                    spacing: 0
                    visible: bp.data.other !== ""
                    height: visible ? implicitHeight : 0
                    Kirigami.Separator { Layout.fillWidth: true; Layout.topMargin: Kirigami.Units.largeSpacing }
                    QQC2.ItemDelegate {
                        Layout.fillWidth: true
                        icon.source: root.ico("remote")
                        text: bp.data.other
                        onClicked: bp.pick(bp.data.other)
                    }
                }

                Kirigami.PlaceholderMessage {
                    anchors.centerIn: parent
                    width: parent.width - root.u * 4
                    visible: bp.rows.length === 0 && bp.popular.length === 0 && bp.data.other === ""
                    text: "No matching brand"
                }
            }
        }
    }

    // ================================================================ pairing (one question at a time)
    Component {
        id: pairPage
        Kirigami.Page {
            id: pp
            property var info: backend.matchInfo()
            property bool asked: false          // a code was sent, waiting for the answer
            function refresh(i) { info = i; asked = false }
            function keyLabel() {
                var k = info.keyCanon
                var names = { power: "Power", volup: "Volume +", voldn: "Volume −", mute: "Mute",
                              chup: "Channel +", chdn: "Channel −", input: "Input", menu: "Menu",
                              on: "On", off: "Off", poweron: "Power on", poweroff: "Power off" }
                return names[k] !== undefined ? names[k] : info.key.replace(/_/g, " ")
            }
            function question() {
                if (info.ac)
                    return info.stage === "test" ? "Did the air conditioner respond?" : "Did it respond again?"
                if (info.stage === "test")
                    return info.keyCanon === "off" || info.keyCanon === "poweroff" ? "Did the " + info.noun + " turn off?"
                                                                                 : "Is the " + info.noun + " on?"
                return info.keyCanon.indexOf("vol") === 0 ? "Did the volume change?"
                     : info.keyCanon === "mute" ? "Did the sound mute?"
                     : "Did the " + info.noun + " respond?"
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: root.u
                spacing: root.u

                // progress
                RowLayout {
                    Layout.fillWidth: true
                    visible: !pp.info.done
                    QQC2.Label {
                        text: pp.info.brand + " · code " + pp.info.index + " of " + pp.info.total
                        opacity: 0.6
                    }
                    Item { Layout.fillWidth: true }
                }
                QQC2.ProgressBar {
                    Layout.fillWidth: true
                    visible: !pp.info.done
                    from: 0; to: Math.max(1, pp.info.total); value: pp.info.index - 1
                }

                // illustration card with the instruction or the question
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.u * 20
                    radius: root.u * 1.6
                    color: root.surface
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: root.u * 1.5
                        spacing: root.u
                        QQC2.Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.45
                            font.weight: Font.DemiBold
                            text: pp.info.done ? (pp.info.found ? "Remote found" : (pp.info.total === 0 ? "No codes for this brand" : "No matching code"))
                                : pp.asked ? pp.question()
                                : pp.info.stage === "test" ? "Point the phone at the " + pp.info.noun
                                : "One more check"
                        }
                        Item { Layout.fillHeight: true }
                        Kirigami.Icon {
                            Layout.alignment: Qt.AlignHCenter
                            implicitWidth: root.u * 9; implicitHeight: implicitWidth
                            source: pp.info.done && !pp.info.found ? "dialog-warning" : root.ico(pp.info.icon)
                            isMask: true
                            color: root.fg
                            opacity: 0.85
                        }
                        Item { Layout.fillHeight: true }
                        QQC2.Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            opacity: 0.7
                            text: pp.info.done ? (pp.info.found ? "Matching code: " + pp.info.label
                                                  : pp.info.ac ? "Try \"Other / not listed\", or the brand that makes your unit."
                                                               : "Try a related brand; many TVs share remotes.")
                                : pp.asked ? "Testing " + pp.info.label
                                : pp.info.ac ? (pp.info.stage === "test" ? "Tap the button. It sends: " + pp.info.key : "Tap the button. It sends: " + pp.info.key)
                                : "Tap the " + pp.keyLabel() + " button below"
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                // send button (big round, like a remote key)
                CircleButton {
                    Layout.alignment: Qt.AlignHCenter
                    visible: !pp.info.done
                    size: root.u * 5.5
                    iconName: pp.info.ac ? (pp.info.stage === "test" ? "system-shutdown" : root.ico("plus"))
                            : pp.info.keyCanon.indexOf("vol") === 0 ? "audio-volume-high"
                            : pp.info.keyCanon === "mute" ? "audio-volume-muted"
                            : pp.info.stage === "test" ? "system-shutdown" : "media-playback-start"
                    tint: pp.info.stage === "test" ? root.powerRed : root.fg
                    onClicked: { backend.sendTest(); pp.asked = true }
                }
                QQC2.Label {
                    Layout.alignment: Qt.AlignHCenter
                    visible: !pp.info.done
                    opacity: 0.6
                    text: pp.asked ? "Tap again to resend" : pp.keyLabel()
                }

                // answers
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: !pp.info.done
                    enabled: pp.asked
                    opacity: pp.asked ? 1 : 0.35
                    spacing: Kirigami.Units.largeSpacing
                    PillButton { Layout.fillWidth: true; text: "No"; onClicked: pp.refresh(backend.answer(false)) }
                    PillButton { Layout.fillWidth: true; text: "Yes"; primary: true; onClicked: pp.refresh(backend.answer(true)) }
                }
                QQC2.Button {
                    Layout.alignment: Qt.AlignHCenter
                    visible: !pp.info.done && pp.info.stage === "confirm"
                    flat: true
                    text: "Skip this check"
                    onClicked: pp.refresh(backend.skipConfirm())
                }

                // found: name + save
                QQC2.TextField {
                    id: nameField
                    Layout.fillWidth: true
                    visible: pp.info.done && pp.info.found
                    text: pp.info.suggestName
                    placeholderText: "Remote name"
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.1
                }
                PillButton {
                    Layout.fillWidth: true
                    visible: pp.info.done && pp.info.found
                    primary: true
                    text: "Save remote"
                    onClicked: {
                        var r = backend.saveMatched(nameField.text)
                        root.popToRoot()
                        if (r.id) root.openRemote(r)
                    }
                }
                PillButton {
                    Layout.fillWidth: true
                    visible: pp.info.done && !pp.info.found
                    text: "Choose another brand"
                    onClicked: root.pageStack.pop()
                }
            }
        }
    }

    // ================================================================ TV-style remote
    Component {
        id: tvRemotePage
        Kirigami.ScrollablePage {
            id: tv
            property string remoteId
            property string iconName
            property string iconFallback
            property var btn: backend.remoteButtons(remoteId)
            property var keys: btn.keys
            readonly property var mainKeys: ["power", "mute", "menu", "home", "back", "chup", "chdn", "volup", "voldn",
                                             "up", "down", "left", "right", "ok",
                                             "d0", "d1", "d2", "d3", "d4", "d5", "d6", "d7", "d8", "d9"]
            readonly property var keyNames: ({ input: "Input", info: "Info", guide: "Guide", settings: "Settings",
                                               exit: "Exit", play: "Play", pause: "Pause", playpause: "Play/Pause",
                                               stop: "Stop", rew: "Rewind", ff: "Forward", next: "Next", prev: "Previous" })
            readonly property var moreKeys: keys.filter(k => mainKeys.indexOf(k) < 0)
            function has(k) { return keys.indexOf(k) >= 0 }
            function press(k) { backend.pressKey(remoteId, k) }

            actions: [
                Kirigami.Action {
                    text: "Rename"; icon.name: "edit-rename"
                    displayHint: Kirigami.DisplayHint.AlwaysHide
                    onTriggered: renameDialog.open()
                },
                Kirigami.Action {
                    text: "Delete"; icon.name: "edit-delete"
                    displayHint: Kirigami.DisplayHint.AlwaysHide
                    onTriggered: deleteDialog.open()
                }
            ]

            ColumnLayout {
                spacing: root.u * 1.4

                // top row: power left, mute right
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: root.u * 0.5
                    Layout.leftMargin: root.u * 0.5
                    Layout.rightMargin: root.u * 0.5
                    CircleButton { iconName: "system-shutdown"; tint: root.powerRed; visible: tv.has("power"); onClicked: tv.press("power") }
                    Item { Layout.fillWidth: true }
                    CircleButton { iconName: "audio-volume-muted"; visible: tv.has("mute"); onClicked: tv.press("mute") }
                }

                Item { Layout.preferredHeight: root.u * 2 }

                // menu / home / back
                RowLayout {
                    Layout.fillWidth: true
                    visible: tv.has("menu") || tv.has("home") || tv.has("back")
                    Item { Layout.fillWidth: true }
                    CircleButton { size: root.u * 4.6; iconName: "application-menu"; opacity: tv.has("menu") ? 1 : 0.25; enabled: tv.has("menu"); onClicked: tv.press("menu") }
                    Item { Layout.fillWidth: true }
                    CircleButton { size: root.u * 4.6; iconName: "go-home"; opacity: tv.has("home") ? 1 : 0.25; enabled: tv.has("home"); onClicked: tv.press("home") }
                    Item { Layout.fillWidth: true }
                    CircleButton { size: root.u * 4.6; iconName: "go-previous"; opacity: tv.has("back") ? 1 : 0.25; enabled: tv.has("back"); onClicked: tv.press("back") }
                    Item { Layout.fillWidth: true }
                }

                // Ch. rocker | Keyboard | More | Vol. rocker
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.largeSpacing
                    Item { Layout.fillWidth: true }
                    Rocker {
                        label: "Ch."
                        opacity: tv.has("chup") || tv.has("chdn") ? 1 : 0.25
                        enabled: opacity === 1
                        onUpClicked: tv.press("chup")
                        onDownClicked: tv.press("chdn")
                    }
                    ColumnLayout {
                        Layout.alignment: Qt.AlignTop
                        RowLayout {
                            spacing: Kirigami.Units.largeSpacing
                            SquareButton {
                                text: "Keyboard"; iconName: "input-dialpad"
                                enabled: tv.has("d1"); opacity: enabled ? 1 : 0.25
                                onClicked: keypad.open()
                            }
                            SquareButton {
                                text: "More"; iconName: "view-grid"
                                enabled: tv.moreKeys.length + tv.btn.extras.length > 0; opacity: enabled ? 1 : 0.25
                                onClicked: moreDialog.open()
                            }
                        }
                    }
                    Rocker {
                        label: "Vol."
                        upIcon: root.ico("plus")
                        downIcon: root.ico("minus")
                        opacity: tv.has("volup") || tv.has("voldn") ? 1 : 0.25
                        enabled: opacity === 1
                        onUpClicked: tv.press("volup")
                        onDownClicked: tv.press("voldn")
                    }
                    Item { Layout.fillWidth: true }
                }

                // direction pad
                DPad {
                    Layout.alignment: Qt.AlignHCenter
                    visible: tv.has("ok") || tv.has("up")
                    onKey: k => tv.press(k)
                }
                Item { Layout.preferredHeight: root.u }
            }

            // number pad sheet
            Kirigami.Dialog {
                id: keypad
                title: "Keyboard"
                padding: Kirigami.Units.largeSpacing * 2
                GridLayout {
                    columns: 3
                    columnSpacing: root.u
                    rowSpacing: root.u
                    Repeater {
                        model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", ""]
                        Item {
                            implicitWidth: root.u * 4.2; implicitHeight: implicitWidth
                            CircleButton {
                                anchors.fill: parent
                                size: root.u * 4.2
                                visible: modelData !== "" && tv.has("d" + modelData)
                                text: modelData
                                onClicked: tv.press("d" + modelData)
                            }
                        }
                    }
                }
            }

            // more buttons sheet
            Kirigami.Dialog {
                id: moreDialog
                title: "More"
                padding: Kirigami.Units.largeSpacing * 2
                preferredWidth: root.width - root.u * 2
                Flow {
                    spacing: Kirigami.Units.largeSpacing
                    Repeater {
                        model: tv.moreKeys
                        PillButton {
                            implicitWidth: Math.max(root.u * 6, contentItem.implicitWidth + root.u * 2)
                            text: tv.keyNames[modelData] !== undefined ? tv.keyNames[modelData] : modelData
                            onClicked: tv.press(modelData)
                        }
                    }
                    Repeater {
                        model: tv.btn.extras
                        PillButton {
                            implicitWidth: Math.max(root.u * 6, contentItem.implicitWidth + root.u * 2)
                            text: modelData.replace(/_/g, " ")
                            onClicked: tv.press(modelData)
                        }
                    }
                }
            }

            Kirigami.PromptDialog {
                id: deleteDialog
                title: "Delete remote?"
                subtitle: tv.title
                standardButtons: QQC2.Dialog.Ok | QQC2.Dialog.Cancel
                onAccepted: { backend.deleteRemote(tv.remoteId); root.popToRoot() }
            }
            Kirigami.PromptDialog {
                id: renameDialog
                title: "Rename remote"
                standardButtons: QQC2.Dialog.Ok | QQC2.Dialog.Cancel
                QQC2.TextField { id: renameField; text: tv.title }
                onAccepted: { backend.renameRemote(tv.remoteId, renameField.text); tv.title = renameField.text }
            }
        }
    }

    // ================================================================ AC remote (full state, like OPlus)
    Component {
        id: acRemotePage
        Kirigami.ScrollablePage {
            id: ac
            property string remoteId
            property var st: backend.acState(remoteId)
            readonly property var modeNames: ({ auto: "Auto", cool: "Cool", heat: "Heating", dry: "Dry", fan: "Fan" })
            readonly property var fanNames: ({ auto: "Auto", low: "Low", med: "Medium", high: "High" })
            function set(f, v) { st = backend.acSet(remoteId, f, v) }

            actions: [
                Kirigami.Action {
                    text: "Send again"; icon.name: "view-refresh"
                    displayHint: Kirigami.DisplayHint.AlwaysHide
                    onTriggered: backend.acResend(ac.remoteId)
                },
                Kirigami.Action {
                    text: "Rename"; icon.name: "edit-rename"
                    displayHint: Kirigami.DisplayHint.AlwaysHide
                    onTriggered: acRename.open()
                },
                Kirigami.Action {
                    text: "Delete"; icon.name: "edit-delete"
                    displayHint: Kirigami.DisplayHint.AlwaysHide
                    onTriggered: acDelete.open()
                }
            ]

            ColumnLayout {
                spacing: root.u

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: root.u * 0.5
                    Layout.leftMargin: root.u * 0.5
                    CircleButton {
                        iconName: "system-shutdown"
                        tint: ac.st.power ? root.powerRed : root.fg
                        onClicked: ac.set("power", !ac.st.power)
                    }
                    Item { Layout.fillWidth: true }
                }

                // big temperature
                QQC2.Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: !ac.st.power ? "Off" : ac.st.mode === "fan" ? "Fan" : ac.st.temp
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 5
                    font.weight: Font.Light
                    opacity: ac.st.power ? 1 : 0.45
                }
                QQC2.Label {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: -root.u * 0.6
                    text: ac.st.power ? "Temp. (°C)" : "Tap the power button to turn on"
                    opacity: 0.6
                }

                // status pill: mode | fan speed
                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: root.u * 0.6
                    implicitWidth: statusRow.implicitWidth + root.u * 3
                    implicitHeight: statusRow.implicitHeight + root.u * 1.4
                    radius: height / 2
                    color: root.surface
                    opacity: ac.st.power ? 1 : 0.45
                    RowLayout {
                        id: statusRow
                        anchors.centerIn: parent
                        spacing: root.u * 1.2
                        StatusItem {
                            iconSource: root.ico({ auto: "auto", cool: "snow", heat: "sun", dry: "drop", fan: "wind" }[ac.st.mode])
                            value: ac.modeNames[ac.st.mode]
                            caption: "Mode"
                        }
                        Rectangle {
                            implicitWidth: 1
                            Layout.fillHeight: true
                            Layout.topMargin: Kirigami.Units.smallSpacing
                            Layout.bottomMargin: Kirigami.Units.smallSpacing
                            color: root.fg
                            opacity: 0.2
                        }
                        StatusItem {
                            iconSource: root.ico("fanspeed")
                            value: ac.fanNames[ac.st.fan]
                            caption: "Fan speed"
                        }
                    }
                }

                // − Temp. +
                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: root.u * 0.5
                    implicitWidth: root.u * 14
                    implicitHeight: root.u * 3.4
                    radius: height / 2
                    color: root.surface
                    enabled: ac.st.mode !== "fan"
                    opacity: enabled ? 1 : 0.45
                    QQC2.AbstractButton {
                        id: minus
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                        width: parent.width / 3
                        enabled: ac.st.temp > 17
                        onClicked: ac.set("temp", ac.st.temp - 1)
                        background: Rectangle { radius: height / 2; color: minus.down ? root.surfacePressed : "transparent" }
                        contentItem: Item {
                            Kirigami.Icon { anchors.centerIn: parent; width: root.u * 1.3; height: width; source: root.ico("minus"); isMask: true; color: root.fg }
                        }
                    }
                    QQC2.Label { anchors.centerIn: parent; text: "Temp." }
                    QQC2.AbstractButton {
                        id: plus
                        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                        width: parent.width / 3
                        enabled: ac.st.temp < 30
                        onClicked: ac.set("temp", ac.st.temp + 1)
                        background: Rectangle { radius: height / 2; color: plus.down ? root.surfacePressed : "transparent" }
                        contentItem: Item {
                            Kirigami.Icon { anchors.centerIn: parent; width: root.u * 1.3; height: width; source: root.ico("plus"); isMask: true; color: root.fg }
                        }
                    }
                }

                // modes card
                Rectangle {
                    Layout.fillWidth: true
                    Layout.topMargin: root.u * 0.5
                    implicitHeight: modeRow.implicitHeight + root.u * 2
                    radius: root.u * 1.4
                    color: root.surface
                    RowLayout {
                        id: modeRow
                        anchors.centerIn: parent
                        width: parent.width - root.u * 1.5
                        Repeater {
                            model: [["auto", "", "A"], ["cool", root.ico("snow"), ""], ["heat", root.ico("sun"), ""],
                                    ["dry", root.ico("drop"), ""], ["fan", root.ico("wind"), ""]]
                            LabeledCircle {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                iconName: modelData[1]
                                text: modelData[2]
                                caption: ac.modeNames[modelData[0]]
                                filled: ac.st.power && ac.st.mode === modelData[0]
                                onClicked: ac.set("mode", modelData[0])
                            }
                        }
                    }
                }

                // fan speed card
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: fanRow.implicitHeight + root.u * 2
                    radius: root.u * 1.4
                    color: root.surface
                    RowLayout {
                        id: fanRow
                        anchors.centerIn: parent
                        width: parent.width - root.u * 1.5
                        Repeater {
                            model: [["auto", "A"], ["low", "1"], ["med", "2"], ["high", "3"]]
                            LabeledCircle {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                text: modelData[1]
                                caption: ac.fanNames[modelData[0]]
                                filled: ac.st.power && ac.st.fan === modelData[0]
                                onClicked: ac.set("fan", modelData[0])
                            }
                        }
                    }
                }
                Item { Layout.preferredHeight: root.u }
            }

            Kirigami.PromptDialog {
                id: acDelete
                title: "Delete remote?"
                subtitle: ac.title
                standardButtons: QQC2.Dialog.Ok | QQC2.Dialog.Cancel
                onAccepted: { backend.deleteRemote(ac.remoteId); root.popToRoot() }
            }
            Kirigami.PromptDialog {
                id: acRename
                title: "Rename remote"
                standardButtons: QQC2.Dialog.Ok | QQC2.Dialog.Cancel
                QQC2.TextField { id: acRenameField; text: ac.title }
                onAccepted: { backend.renameRemote(ac.remoteId, acRenameField.text); ac.title = acRenameField.text }
            }
        }
    }
}
