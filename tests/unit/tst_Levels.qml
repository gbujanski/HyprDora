import QtQuick
import QtTest
import "../../shell/services/Levels.js" as Levels

TestCase {
    name: "Levels"

    function test_stepped_data() {
        return [
            {
                tag: "up from a step",
                level: 0.5,
                delta: 0.05,
                expected: 0.55
            },
            {
                tag: "down from a step",
                level: 0.5,
                delta: -0.05,
                expected: 0.45
            },
            {
                tag: "up from just below a step",
                level: 0.59996,
                delta: 0.05,
                expected: 0.65
            },
            {
                tag: "down from just below a step",
                level: 0.59996,
                delta: -0.05,
                expected: 0.55
            },
            {
                tag: "up from just above a step",
                level: 0.60004,
                delta: 0.05,
                expected: 0.65
            },
            {
                tag: "down from just above a step",
                level: 0.60004,
                delta: -0.05,
                expected: 0.55
            },
            {
                tag: "up from between steps",
                level: 0.52,
                delta: 0.05,
                expected: 0.55
            },
            {
                tag: "down from between steps",
                level: 0.52,
                delta: -0.05,
                expected: 0.5
            },
            {
                tag: "up from nothing",
                level: 0,
                delta: 0.05,
                expected: 0.05
            }
        ];
    }

    function test_stepped(data) {
        fuzzyCompare(Levels.stepped(data.level, data.delta), data.expected, 0.00001);
    }
}
