// Ridgeline: log in with a finger or a password.
//
// The reader listens by default. Typing stops it and brings up the password
// field; after three quiet seconds the reader takes over again.
//
// SDDM hands PAM one password, runs one login at a time and cannot cancel it.
// So an empty password is what asks for the reader, and the reader is stopped
// by writing to a file: ridgeline-stop.path sees that and stops fprintd, which
// ends the login (see setup_fprint.sh).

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

    // Only one screen talks to SDDM, the others would answer the same messages.
    readonly property bool active: primaryScreen

    // idle: no login is running. checking: PAM is busy, with the password or
    // with waking the reader. touch: the reader listens. granted: logged in.
    property string phase: "idle"
    // The running login is for the reader.
    property bool touching: false
    property bool stopping: false
    property int misses: 0
    // Times in a row that the reader ended before it listened.
    property int faults: 0
    // The reader is what the screen shows, also while it starts again.
    property bool reading: false
    // Nobody is there: the reader is off until something moves.
    property bool resting: false
    // The password goes in once the reader has stopped.
    property bool queued: false
    // When the last login ended. It needs a moment to exit: SDDM ignores a new
    // one until then.
    property real endedAt: 0
    property string note
    property bool noteIsError: false

    function say(text, isError) {
        note = text;
        noteIsError = isError === true;
    }

    function tooSoon() {
        return Date.now() - endedAt < 280;
    }

    function startReader() {
        if (!active || phase !== "idle" || user === null || !canTouch) {
            return;
        }
        // The daemon is not connected yet, or still busy.
        if (sddm.hostName === "" || tooSoon()) {
            again.restart();
            return;
        }
        quiet.stop();
        touching = true;
        stopping = false;
        resting = false;
        misses = 0;
        phase = "checking";
        if (!reading) {
            reading = true;
            finger.wake();
        }
        watchdog.watch(6);
        sddm.login(user.login, "", sessionIndex);
    }

    function stopReader() {
        if (!touching || phase === "idle" || phase === "granted") {
            return;
        }
        stopping = true;
        const request = new XMLHttpRequest();
        request.open("PUT", "file://" + config.stopFile);
        request.send(String(Date.now()));
        repeatStop.restart();
    }

    // The user is doing something else than touching the reader.
    function handsOn() {
        say("");
        resting = false;
        reading = false;
        rest.restart();
        if (canTouch) {
            stopReader();
            quiet.restart();
            finger.refill(quiet.interval + 700);
        }
    }

    function submit() {
        if (phase === "granted" || user === null) {
            return;
        }
        rest.restart();
        if (password.text === "") {
            if (canTouch) {
                faults = 0;
                say("");
                startReader();
            } else {
                say("Type your password");
            }
            return;
        }
        if (phase !== "idle") {
            if (touching) {
                queued = true;
                reading = false;
                stopReader();
            }
            return;
        }
        if (tooSoon()) {
            queued = true;
            resend.restart();
            return;
        }
        quiet.stop();
        again.stop();
        finger.sleep();
        reading = false;
        touching = false;
        phase = "checking";
        say("");
        watchdog.watch(25);
        sddm.login(user.login, password.text, sessionIndex);
    }

    // A message from PAM. They come in the system's language, so what they
    // mean is told from when they come, not from what they say.
    function heard(message) {
        if (!touching) {
            say(message);
            watchdog.watch(25);
        } else if (phase === "touch") {
            // The time is up, PAM ends the login next.
            phase = "checking";
            watchdog.watch(6);
        } else {
            phase = "touch";
            faults = 0;
            watchdog.watch(45);
            if (stopping) {
                stopReader();
                return;
            }
            if (misses === 0) {
                say("");
            }
            relight.interval = misses > 0 ? 700 : 1;
            relight.restart();
        }
    }

    function failed() {
        // One scan did not match. PAM asks again, or ends the login itself.
        if (touching && phase === "touch" && !stopping) {
            misses += 1;
            phase = "checking";
            relight.stop();
            finger.fail();
            say("Not recognised. Lift your finger and touch again", true);
            rest.restart();
            watchdog.watch(6);
            return;
        }
        const wasReader = touching;
        const wasStopped = stopping;
        finish();
        if (queued) {
            resend.restart();
        } else if (!wasReader) {
            say("Wrong password. Try again", true);
            password.clear();
            comeBack();
        } else if (wasStopped) {
            // Typing goes on, or it stopped a while ago already.
            if (!resting && !quiet.running) {
                again.restart();
            }
        } else if (misses > 0) {
            say("Fingerprint not recognised. Type your password", true);
            reading = false;
            comeBack();
        } else {
            faults += 1;
            if (faults < 4) {
                again.restart();
            } else {
                reading = false;
                finger.sleep();
                say("The reader does not answer. Type your password, or press Enter to try again", true);
            }
        }
    }

    // Another account or session: the running login is for the old one.
    function changed() {
        quiet.stop();
        finger.sleep();
        handsOn();
        password.forceActiveFocus();
    }

    function comeBack() {
        if (canTouch) {
            quiet.restart();
            finger.refill(quiet.interval + 700);
        }
    }

    function finish() {
        watchdog.stop();
        relight.stop();
        repeatStop.stop();
        endedAt = Date.now();
        phase = "idle";
        touching = false;
        stopping = false;
        password.forceActiveFocus();
    }

    onActiveChanged: startReader()

    Connections {
        target: sddm
        enabled: root.active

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
            mail.stop();
            root.failed();
        }

        function onLoginSucceeded() {
            mail.stop();
            root.finish();
            quiet.stop();
            again.stop();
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
        onTriggered: finger.listen()
    }

    // How long the keyboard stays quiet before the reader is back.
    Timer {
        id: quiet
        interval: 3000
        onTriggered: root.startReader()
    }

    Timer {
        id: again
        interval: 500
        onTriggered: root.startReader()
    }
    Timer {
        id: resend
        interval: 300
        onTriggered: {
            if (root.queued) {
                root.queued = false;
                root.submit();
            }
        }
    }

    // The reader may only just have been starting when it was told to stop.
    Timer {
        id: repeatStop
        interval: 800
        onTriggered: root.stopReader()
    }

    // Some sensors overheat when they are on for minutes.
    Timer {
        id: rest
        interval: 120000
        running: true
        onTriggered: {
            if (root.canTouch) {
                root.handsOn();
                quiet.stop();
                rest.stop();
                finger.sleep();
                root.resting = true;
            }
        }
    }
    HoverHandler {
        id: pointer
        property point seen
        // Also fires when something moves under a pointer that does not.
        onPointChanged: {
            const at = point.scenePosition;
            const moved = Math.abs(at.x - seen.x) + Math.abs(at.y - seen.y) > 8;
            if (moved) {
                seen = at;
                rest.restart();
                if (root.resting) {
                    root.startReader();
                }
            }
        }
    }

    Timer {
        id: watchdog

        function watch(seconds) {
            interval = seconds * 1000;
            restart();
        }

        onTriggered: {
            const lost = root.touching;
            root.finish();
            if (root.queued) {
                resend.restart();
            } else if (lost) {
                again.restart();
            } else {
                root.say("No answer from the login service. Try again", true);
            }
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
        opacity: root.reading || root.phase === "granted" ? 1 : 0.5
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
                        if (root.phase === "idle" || root.touching) {
                            password.clear();
                            root.userIndex = index;
                            root.changed();
                        }
                    }
                }
            }
        }

        Rectangle {
            id: field

            readonly property bool aside: root.reading && password.text === ""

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
                    root.handsOn();
                }
                Keys.onEscapePressed: {
                    if (text !== "") {
                        clear();
                        root.handsOn();
                    }
                }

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

                readonly property bool busy: root.queued || (root.phase !== "idle" && !root.touching)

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
                    text: go.busy ? "Checking" : password.text === "" && root.canTouch ? "Use fingerprint" : "Log in"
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
            text: "Touch the reader"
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
            text: root.note || (keyboard && keyboard.capsLock ? "Caps Lock is on" : root.resting ? "Move the pointer or press Enter to use the reader" : !root.reading ? "" : password.text === "" ? "Or type your password" : "Or touch the reader")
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
            onChosen: {
                root.sessionIndex = (root.sessionIndex + 1) % sessions.count;
                root.changed();
            }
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

    Component.onCompleted: {
        password.forceActiveFocus();
        startReader();
    }
}
