import QtQuick
import QtTest
import "../../shell/services/DisplayGeometry.js" as Geometry

TestCase {
    name: "DisplayGeometry"

    /** A Full HD monitor at 0, 0, with the given values changed. */
    function monitor(name, changes) {
        return Object.assign({
            name: name,
            x: 0,
            y: 0,
            width: 1920,
            height: 1080,
            scale: 1,
            enabled: true,
            mirrorOf: ""
        }, changes);
    }

    /** Each monitor's name and position, to compare a whole layout at once. */
    function positions(list) {
        return list.map(m => `${m.name} ${m.x},${m.y}`).join("; ");
    }

    function test_logicalSizeRoundsUp() {
        const scaled = monitor("A", {
            width: 2560,
            height: 1600,
            scale: 1.5
        });
        compare(Geometry.logicalWidth(scaled), 1707);
        compare(Geometry.logicalHeight(scaled), 1067);
    }

    function test_hasOverlap_data() {
        return [
            {
                tag: "side by side",
                second: {
                    x: 1920
                },
                expected: false
            },
            {
                tag: "one pixel over",
                second: {
                    x: 1919
                },
                expected: true
            },
            {
                tag: "one above the other",
                second: {
                    y: 1080
                },
                expected: false
            },
            {
                tag: "over a disabled one",
                second: {
                    enabled: false
                },
                expected: false
            },
            {
                tag: "over a mirror",
                second: {
                    mirrorOf: "A"
                },
                expected: false
            }
        ];
    }

    function test_hasOverlap(data) {
        compare(Geometry.hasOverlap([monitor("A"), monitor("B", data.second)]), data.expected);
    }

    function test_scaledMonitorTakesLessRoom() {
        const scaled = monitor("A", {
            width: 3840,
            height: 2160,
            scale: 2
        });
        verify(!Geometry.hasOverlap([scaled, monitor("B", {
                x: 1920
            })]));
    }

    function test_overlappingBecomeARow() {
        const list = [monitor("B", {
                x: 1000,
                y: 50
            }), monitor("A", {
                width: 2560,
                height: 1440
            }), monitor("off", {
                x: 7,
                y: 7,
                enabled: false
            })];
        compare(positions(Geometry.layoutWithoutOverlap(list)), "B 2560,0; A 0,0; off 7,7");
    }

    function test_validLayoutIsOnlyMovedToZero() {
        const list = [monitor("A", {
                x: -1920,
                y: 200
            }), monitor("B", {
                y: 100
            })];
        compare(positions(Geometry.layoutWithoutOverlap(list)), "A 0,100; B 1920,0");
        compare(list[0].x, -1920, "the list given is left as it was");
    }

    function test_nothingActiveStaysAsItIs() {
        const list = [monitor("A", {
                x: 5,
                enabled: false
            })];
        compare(positions(Geometry.layoutWithoutOverlap(list)), "A 5,0");
    }

    function test_snapPosition_data() {
        return [
            {
                tag: "to the right edge, tops level",
                x: 1900,
                y: 20,
                expected: [1920, 0]
            },
            {
                tag: "to the right edge, middles level",
                x: 1900,
                y: 190,
                expected: [1920, 180]
            },
            {
                tag: "to the left edge, bottoms level",
                x: -1300,
                y: 350,
                expected: [-1280, 360]
            },
            {
                tag: "below, in the middle",
                x: 330,
                y: 1000,
                expected: [320, 1080]
            }
        ];
    }

    function test_snapPosition(data) {
        const moving = monitor("B", {
            width: 1280,
            height: 720
        });
        compare(Geometry.snapPosition(moving, [monitor("A")], data.x, data.y), data.expected);
    }

    function test_snapPositionSkipsTakenSpots() {
        const others = [monitor("A"), monitor("C", {
                x: 1920
            })];
        compare(Geometry.snapPosition(monitor("B"), others, 1920, 0), [1920, -1080]);
    }

    function test_snapPositionWithNoOthers() {
        compare(Geometry.snapPosition(monitor("B"), [], 10, 10), null);
    }
}
