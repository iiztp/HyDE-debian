// Ridgeline: log in with a finger or a password.
//
// SDDM hands PAM one password and only passes PAM's messages back, so an empty
// password is what asks for the reader (see setup_fprint.sh). The button always
// says which of the two Enter is about to do.

import QtQuick

Rectangle {
    id: root

    width: 1920
    height: 1200
    color: night

    readonly property color night: config.night || "#22152c"
    readonly property color dusk: config.dusk || "#3a2549"
    readonly property color orchid: config.orchid || "#cb99e5"
    readonly property color lilac: config.lilac || "#edccff"
    readonly property color ember: config.ember || "#f0626a"
    readonly property string face: regular.name
    // Shipped with the theme: SDDM runs as its own user, which cannot read the
    // fonts in a home folder.
    FontLoader {
        id: regular
        source: "fonts/IBMPlexSans-Regular.otf"
    }
    FontLoader {
        source: "fonts/IBMPlexSans-SemiBold.otf"
    }
    FontLoader {
        source: "fonts/IBMPlexSans-Bold.otf"
    }

    // Everything is drawn for a 1200 px high screen and scaled from there.
    readonly property real u: Math.min(height / 1200, width / 1700)

    property int userIndex: Math.max(0, userModel.lastIndex)
    property int sessionIndex: Math.max(0, sessionModel.lastIndex)
    property var user: users.count > userIndex ? users.itemAt(userIndex) : null
    readonly property bool canTouch: user !== null && String(config.fingerprintUsers || "").split(/[\s,]+/).includes(user.login)

    // idle: waiting for the user. checking: PAM has the password, or is
    // waking the reader. touch: the reader is listening. granted: logged in.
    property string phase: "idle"
    property bool touching: false
    property bool timedOut: false
    property int misses: 0
    // A password entered while the reader was listening. SDDM drops a login
    // that arrives during another one, so it waits for that one to end.
    property bool queued: false
    property string note
    property bool noteIsError: false

    function say(text, isError) {
        note = text;
        noteIsError = isError === true;
    }

    function submit() {
        if (phase === "granted" || user === null) {
            return;
        }
        if (phase !== "idle") {
            if (touching && password.text !== "") {
                queued = true;
                say("Your password goes in as soon as the reader stops");
            }
            return;
        }
        if (password.text === "" && !canTouch) {
            say("Type your password");
            return;
        }
        touching = password.text === "";
        timedOut = false;
        misses = 0;
        phase = "checking";
        say("");
        if (touching) {
            finger.wake();
        }
        watchdog.restart();
        sddm.login(user.login, password.text, sessionIndex);
    }

    // PAM asked for something, or told something.
    function heard(message) {
        if (/timed out/i.test(message)) {
            timedOut = true;
            finger.sleep();
            phase = "checking";
        } else if (/finger/i.test(message)) {
            phase = "touch";
            if (!touching) {
                touching = true;
                say("Wrong password. You can touch the reader instead", true);
            }
            relight.interval = misses > 0 ? 700 : 1;
            relight.restart();
        } else {
            say(message);
        }
        watchdog.restart();
    }

    function failed(message) {
        // One scan did not match. PAM asks again, or ends the login itself.
        if (/finger/i.test(message)) {
            misses += 1;
            phase = "checking";
            relight.stop();
            finger.fail();
            say("Not recognised. Lift your finger and touch again", true);
            watchdog.restart();
            return;
        }
        finish();
        if (!touching) {
            say("Wrong password. Try again", true);
            password.clear();
        } else if (misses > 0) {
            say("Fingerprint not recognised. Type your password, or press Enter to try again", true);
        } else if (timedOut) {
            say("The reader stopped waiting. Press Enter to start it again");
        } else {
            say("The reader did not start. Type your password", true);
        }
        if (queued) {
            queued = false;
            resend.start();
        }
    }

    function finish() {
        watchdog.stop();
        relight.stop();
        finger.sleep();
        phase = "idle";
        password.forceActiveFocus();
    }

    Connections {
        target: sddm

        // SDDM sends an error as a message directly followed by loginFailed,
        // and a request as a message alone. Waiting a moment tells them apart.
        function onInformationMessage(message) {
            if (mail.running) {
                root.heard(mail.message);
            }
            mail.message = message;
            mail.restart();
        }

        function onLoginFailed() {
            const message = mail.running ? mail.message : "";
            mail.stop();
            root.failed(message);
        }

        function onLoginSucceeded() {
            mail.stop();
            watchdog.stop();
            relight.stop();
            root.phase = "granted";
            root.say("");
            finger.accept();
        }
    }

    Timer {
        id: mail
        property string message
        interval: 60
        onTriggered: root.heard(message)
    }

    // Leaves a failed scan red long enough to be seen.
    Timer {
        id: relight
        onTriggered: finger.listen(10 - interval / 1000)
    }

    // The finished login needs a moment to exit before the next can start.
    Timer {
        id: resend
        interval: 500
        onTriggered: root.submit()
    }

    Timer {
        id: watchdog
        interval: 25000
        onTriggered: {
            root.finish();
            root.queued = false;
            root.say("No answer from the login service. Try again", true);
        }
    }

    Timer {
        id: clock
        property date now: new Date()
        interval: 1000
        running: true
        repeat: true
        onTriggered: now = new Date()
    }

    // Two digits of the clock, placed by the line they stand on.
    component Digits: Text {
        property real base
        y: base * root.u - baselineOffset
        font.family: root.face
        font.pixelSize: 330 * root.u
        font.weight: Font.Bold
        font.features: ({ "tnum": 1 })
        x: -10 * root.u
    }

    // A label that can be clicked, or reached with Tab and pressed.
    component Choice: Text {
        id: choice
        signal chosen

        color: hover.hovered || activeFocus ? root.lilac : root.orchid
        font.family: root.face
        font.pixelSize: 25 * root.u
        activeFocusOnTab: true
        Keys.onReturnPressed: chosen()
        Keys.onEnterPressed: chosen()
        Keys.onSpacePressed: chosen()

        HoverHandler {
            id: hover
            cursorShape: Qt.PointingHandCursor
        }
        TapHandler {
            onTapped: choice.chosen()
        }
        Rectangle {
            visible: choice.activeFocus
            anchors.top: parent.bottom
            anchors.topMargin: 3 * root.u
            width: parent.width
            height: 3 * root.u
            color: root.lilac
        }
    }

    // Runs off the corner of the screen: on this kind of laptop the reader is
    // in the power button, right below it.
    Print {
        id: finger

        x: root.width - width * 0.74
        y: root.height - height * 0.66
        width: 1500 * root.u
        height: 1500 * root.u
        visible: root.canTouch
        opacity: root.phase === "idle" && password.text !== "" ? 0.45 : 1
        unit: root.u
        off: root.dusk
        core: config.ridgeCore || "#ffccce"
        mid: config.ridgeMid || "#e599c7"
        edge: config.ridgeEdge || "#8d65a3"
        bad: root.ember
        good: root.lilac

        Behavior on opacity {
            NumberAnimation {
                duration: 200
            }
        }
    }

    Item {
        id: time

        x: login.x
        y: 92 * root.u

        Text {
            text: Qt.formatDateTime(clock.now, "dddd d MMMM")
            color: root.orchid
            font.family: root.face
            font.pixelSize: 34 * root.u
        }
        Digits {
            base: 306
            text: Qt.formatDateTime(clock.now, "HH")
            color: root.orchid
        }
        Digits {
            base: 574
            text: Qt.formatDateTime(clock.now, "mm")
            color: root.lilac
        }
    }

    Item {
        id: login

        visible: primaryScreen
        width: 760 * root.u
        height: 250 * root.u
        x: root.canTouch ? 130 * root.u : (root.width - width) / 2
        y: 770 * root.u
        opacity: root.phase === "granted" ? 0 : 1

        Behavior on opacity {
            NumberAnimation {
                duration: 300
            }
        }

        Row {
            id: names
            spacing: 36 * root.u

            Repeater {
                id: users
                model: userModel

                Choice {
                    required property int index
                    required property string name
                    required property string realName
                    readonly property string login: name
                    readonly property bool current: index === root.userIndex

                    text: realName || name
                    color: current ? root.lilac : root.orchid
                    opacity: current || activeFocus ? 1 : 0.6
                    font.pixelSize: 42 * root.u
                    font.weight: current ? Font.DemiBold : Font.Normal
                    activeFocusOnTab: users.count > 1
                    onChosen: {
                        if (root.phase === "idle") {
                            root.userIndex = index;
                            root.say("");
                            password.clear();
                            password.forceActiveFocus();
                        }
                    }
                }
            }
        }

        Rectangle {
            id: field

            readonly property bool aside: root.touching && root.phase !== "idle" && password.text === ""

            y: 78 * root.u
            width: parent.width
            height: 78 * root.u
            radius: 10 * root.u
            color: root.dusk
            opacity: aside ? 0 : 1

            Behavior on opacity {
                NumberAnimation {
                    duration: 160
                }
            }

            TextInput {
                id: password

                anchors.left: parent.left
                anchors.leftMargin: 26 * root.u
                anchors.right: go.left
                anchors.rightMargin: 20 * root.u
                anchors.verticalCenter: parent.verticalCenter
                focus: true
                activeFocusOnTab: true
                clip: true
                echoMode: TextInput.Password
                passwordCharacter: "●"
                color: root.lilac
                selectionColor: root.orchid
                selectedTextColor: root.night
                font.family: root.face
                font.pixelSize: 30 * root.u
                font.letterSpacing: text === "" ? 0 : 5 * root.u
                readOnly: root.phase === "granted" || (root.phase === "checking" && !root.touching)
                onAccepted: root.submit()
                onTextEdited: {
                    root.queued = false;
                    if (root.phase === "idle") {
                        root.say("");
                    }
                }
                Keys.onEscapePressed: clear()

                Text {
                    visible: password.text === ""
                    text: "Password"
                    color: root.orchid
                    font.family: root.face
                    font.pixelSize: 30 * root.u
                }
            }

            Rectangle {
                id: go

                readonly property bool busy: root.phase !== "idle"

                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.margins: 9 * root.u
                width: goText.implicitWidth + 52 * root.u
                radius: 6 * root.u
                color: goHover.hovered || activeFocus ? root.lilac : root.orchid
                opacity: busy ? 0.5 : 1
                activeFocusOnTab: true
                Keys.onReturnPressed: root.submit()
                Keys.onEnterPressed: root.submit()
                Keys.onSpacePressed: root.submit()

                Behavior on width {
                    NumberAnimation {
                        duration: 160
                        easing.type: Easing.OutCubic
                    }
                }

                Text {
                    id: goText
                    anchors.centerIn: parent
                    text: root.queued ? "Waiting" : go.busy && !root.touching ? "Checking" : password.text === "" && root.canTouch ? "Use fingerprint" : "Log in"
                    color: root.night
                    font.family: root.face
                    font.pixelSize: 27 * root.u
                    font.weight: Font.DemiBold
                }
                HoverHandler {
                    id: goHover
                    cursorShape: Qt.PointingHandCursor
                }
                TapHandler {
                    onTapped: root.submit()
                }
            }
        }

        Text {
            anchors.verticalCenter: field.verticalCenter
            opacity: 1 - field.opacity
            text: root.phase === "touch" ? "Touch the reader" : root.misses > 0 || root.timedOut ? "One moment" : "Starting the reader"
            color: root.lilac
            font.family: root.face
            font.pixelSize: 62 * root.u
            font.weight: Font.Bold
        }

        Text {
            anchors.top: field.bottom
            anchors.topMargin: 20 * root.u
            width: parent.width
            wrapMode: Text.WordWrap
            text: root.note || (keyboard && keyboard.capsLock ? "Caps Lock is on" : root.phase === "touch" ? "Or type your password" : "")
            color: root.noteIsError && root.note ? root.ember : root.orchid
            font.family: root.face
            font.pixelSize: 27 * root.u
        }
    }

    Row {
        x: login.x
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 64 * root.u
        spacing: 44 * root.u
        visible: primaryScreen
        opacity: login.opacity

        Choice {
            text: sessions.count > root.sessionIndex ? "Session: " + sessions.itemAt(root.sessionIndex).name : ""
            visible: sessions.count > 0
            onChosen: root.sessionIndex = (root.sessionIndex + 1) % sessions.count
        }
        Choice {
            visible: keyboard && keyboard.layouts.length > 1
            text: visible ? keyboard.layouts[keyboard.currentLayout].longName : ""
            onChosen: keyboard.currentLayout = (keyboard.currentLayout + 1) % keyboard.layouts.length
        }
        Choice {
            text: "Sleep"
            visible: sddm.canSuspend
            onChosen: sddm.suspend()
        }
        Choice {
            text: "Restart"
            visible: sddm.canReboot
            onChosen: sddm.reboot()
        }
        Choice {
            text: "Shut down"
            visible: sddm.canPowerOff
            onChosen: sddm.powerOff()
        }
    }

    Repeater {
        id: sessions
        model: sessionModel

        Item {
            required property string name
        }
    }

    Component.onCompleted: password.forceActiveFocus()
}
