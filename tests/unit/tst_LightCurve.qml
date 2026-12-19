import QtQuick
import QtTest
import "../../shell/services/LightCurve.js" as Curve

TestCase {
    name: "LightCurve"

    /** Checks that a curve never falls as the light grows. */
    function verifyRising(curve) {
        for (let i = 1; i < curve.length; i++)
            verify(curve[i] >= curve[i - 1], `point ${i} of ${JSON.stringify(curve)}`);
    }

    function test_levelAtEachPoint() {
        for (let i = 0; i < Curve.lux.length; i++)
            fuzzyCompare(Curve.levelAt(Curve.defaults, Curve.lux[i]), Curve.defaults[i], 0.00001);
    }

    function test_levelBetweenPoints() {
        // Halfway between 30 and 300 lux as the eye sees it, by the logarithm.
        const halfway = Math.sqrt(31 * 301) - 1;
        fuzzyCompare(Curve.levelAt(Curve.defaults, halfway), 0.5, 0.00001);
    }

    function test_levelBeyondTheEnds() {
        compare(Curve.levelAt(Curve.defaults, -5), 0);
        compare(Curve.levelAt(Curve.defaults, 100000), 1);
    }

    function test_levelStaysOnTheScale() {
        const curve = [-0.5, -0.5, 0.2, 0.6, 1.4, 1.4];
        compare(Curve.levelAt(curve, 0), 0);
        compare(Curve.levelAt(curve, 10000), 1);
    }

    function test_validKeepsACurve() {
        const saved = [-0.2, 0, 0.3, 0.3, 1, 1.5];
        compare(Curve.valid(saved), saved);
    }

    function test_invalidGivesTheDefault_data() {
        return [
            {
                tag: "missing",
                saved: undefined
            },
            {
                tag: "not a list",
                saved: "0,0,0,0,0,0"
            },
            {
                tag: "too short",
                saved: [0, 0.5, 1]
            },
            {
                tag: "not a number",
                saved: [0, 0, "0.3", 0.6, 1, 1]
            },
            {
                tag: "falling",
                saved: [0, 0.4, 0.3, 0.6, 1, 1]
            },
            {
                tag: "too low",
                saved: [-1.1, 0, 0.3, 0.6, 1, 1]
            },
            {
                tag: "too high",
                saved: [0, 0, 0.3, 0.6, 1, 2.1]
            }
        ];
    }

    function test_invalidGivesTheDefault(data) {
        compare(Curve.valid(data.saved), Curve.defaults);
    }

    function test_learnedGivesTheChosenLevel_data() {
        return [
            {
                tag: "brighter in a dim room",
                light: 30,
                level: 0.8
            },
            {
                tag: "darker in an office",
                light: 200,
                level: 0.1
            },
            {
                tag: "darkest outdoors",
                light: 20000,
                level: 0
            },
            {
                tag: "brightest in the dark",
                light: 0,
                level: 1
            }
        ];
    }

    function test_learnedGivesTheChosenLevel(data) {
        const curve = Curve.learned(Curve.defaults, data.light, data.level);
        fuzzyCompare(Curve.levelAt(curve, data.light), data.level, 0.00001);
        verifyRising(curve);
        compare(Curve.valid(curve), curve, "it can be saved and read again");
    }

    function test_learnedLeavesOtherLightsAlone() {
        const curve = Curve.learned(Curve.defaults, 100, 0.55);
        compare(Curve.levelAt(curve, 0), Curve.levelAt(Curve.defaults, 0));
        compare(Curve.levelAt(curve, 10000), Curve.levelAt(Curve.defaults, 10000));
    }
}
