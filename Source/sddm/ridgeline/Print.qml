// The fingerprint. It is lit while the reader listens. After typing, its ridges
// fill up from the core until the reader is back.

import QtQuick
import QtQuick.Shapes

Item {
    id: finger

    property real unit: 1
    property color off
    property color core
    property color mid
    property color edge
    property color bad
    property color good

    readonly property int ridges: 17
    property real lit: 0
    property string tone: "scan"

    function listen() {
        tone = "scan";
        fill.stop();
        rise.restart();
    }

    // Lights the core only: the reader has been asked for but is not ready.
    function wake() {
        tone = "scan";
        fill.stop();
        rise.stop();
        lit = Math.max(lit, 3);
    }

    // Goes dark, then fills up over the given time.
    function refill(ms) {
        tone = "scan";
        rise.stop();
        fill.duration = ms;
        fill.restart();
    }

    function fail() {
        fill.stop();
        rise.stop();
        tone = "bad";
        lit = ridges;
    }

    function accept() {
        fill.stop();
        rise.stop();
        tone = "good";
        lit = ridges;
    }

    function sleep() {
        fill.stop();
        rise.stop();
        lit = 0;
    }

    function ridgeColor(k) {
        if (k >= lit) {
            return off;
        }
        if (tone === "bad") {
            return bad;
        }
        if (tone === "good") {
            return good;
        }
        const t = k / (ridges - 1);
        return t < 0.5 ? mix(core, mid, t * 2) : mix(mid, edge, t * 2 - 1);
    }

    function mix(a, b, t) {
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1);
    }

    // One ridge as a list of polylines. Every ridge is an arch around the
    // core, and all of them go through the same warp, which is what makes
    // neighbours flow together the way skin does.
    function ridge(k) {
        const gap = 47;
        const r = 14 + k * gap;
        const points = [];
        const leftLeg = k < 3 ? 90 + k * 95 : 1400;
        const rightLeg = k < 3 ? 210 - k * 60 : 1400;
        const step = 14;
        for (let y = leftLeg; y > 0; y -= step) {
            points.push([-r, y]);
        }
        const turns = Math.max(10, Math.ceil(Math.PI * r / step));
        for (let i = 0; i <= turns; i++) {
            const a = Math.PI * i / turns;
            points.push([-r * Math.cos(a), -r * 1.16 * Math.sin(a)]);
        }
        for (let y = step; y < rightLeg; y += step) {
            points.push([r, y]);
        }

        // Ridge endings: short breaks at places that look random but are not.
        const breaks = [];
        if (k > 1) {
            const n = 1 + (k * 7) % 3;
            for (let i = 0; i < n; i++) {
                breaks.push(0.16 + 0.68 * (((k * 0.381966 + i * 0.436) * 1.7) % 1));
            }
        }

        const lines = [];
        let line = [];
        for (let i = 0; i < points.length; i++) {
            const at = i / points.length;
            const half = 30 / (points.length * step);
            if (breaks.some(b => Math.abs(at - b) < half)) {
                if (line.length > 1) {
                    lines.push(line);
                }
                line = [];
                continue;
            }
            line.push(warp(points[i][0], points[i][1]));
        }
        if (line.length > 1) {
            lines.push(line);
        }
        return lines;
    }

    function warp(x, y) {
        const d = Math.sqrt(x * x + y * y);
        const wx = x + y * 0.22 + 26 * Math.sin(y / 150 + 0.6) + 14 * Math.sin((x + y) / 210);
        const wy = y + 22 * Math.sin(x / 170 + 1.1) + d * 0.05 * Math.sin(x / 260);
        return Qt.point(width / 2 + wx * unit, height / 2 + wy * unit);
    }

    NumberAnimation {
        id: rise
        target: finger
        property: "lit"
        to: finger.ridges
        duration: 450
        easing.type: Easing.OutCubic
    }
    NumberAnimation {
        id: fill
        target: finger
        property: "lit"
        from: 0
        to: finger.ridges
    }
    Repeater {
        model: finger.ridges

        Shape {
            required property int index
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeColor: finger.ridgeColor(index)
                strokeWidth: 21 * finger.unit
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin

                Behavior on strokeColor {
                    ColorAnimation {
                        duration: 260
                    }
                }

                PathMultiline {
                    paths: finger.ridge(index)
                }
            }
        }
    }
}
