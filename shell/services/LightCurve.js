.pragma library

// The curve from ambient light to the built-in screen's level, on the slider's scale. Its points sit at fixed
// light levels, spaced as the eye perceives light, by the logarithm; a level between two points is read off
// the straight line between them. The user's own changes move the points around the light they are made in.

// The light, in lux, at each point: darkness, a dark room, a dim room, an office, by a window, outdoors.
const lux = [0, 1, 30, 300, 3000, 10000];
const defaults = [0, 0, 0.35, 0.65, 1, 1];

/**
 * Returns a point's place on the curve's light axis, the logarithm of the light.
 * @param {real} value  lux
 * @returns {real}
 */
function position(value) {
    return Math.log10(1 + Math.max(0, value));
}

/**
 * Returns the segment of the curve a light falls on, and how far along it, 0..1; beyond the last point, the
 * last segment's end.
 * @param {real} value  lux
 * @returns {object}  { index, along }
 */
function segment(value) {
    const at = position(value);
    for (let i = 0; i < lux.length - 1; i++) {
        const start = position(lux[i]);
        const end = position(lux[i + 1]);
        if (at <= end)
            return {
                index: i,
                along: Math.max(0, (at - start) / (end - start))
            };
    }
    return {
        index: lux.length - 2,
        along: 1
    };
}

/**
 * Returns a curve read from the settings, or the default one when it is missing or not a curve: one level
 * per point, never falling, within a scale's length beyond either end.
 * @param {var} saved  the saved levels
 * @returns {array}
 */
function valid(saved) {
    if (!Array.isArray(saved) || saved.length !== lux.length)
        return defaults;
    for (let i = 0; i < saved.length; i++) {
        if (typeof saved[i] !== "number" || saved[i] < -1 || saved[i] > 2 || (i > 0 && saved[i] < saved[i - 1]))
            return defaults;
    }
    return saved;
}

/**
 * Returns the screen's level for a light.
 * @param {array} curve  levels at the points
 * @param {real} value  lux
 * @returns {real}  level, 0..1
 */
function levelAt(curve, value) {
    return Math.max(0, Math.min(1, lineAt(curve, value)));
}

/**
 * Returns the curve's line at a light, which may pass the ends of the scale.
 * @param {array} curve  levels at the points
 * @param {real} value  lux
 * @returns {real}
 */
function lineAt(curve, value) {
    const s = segment(value);
    return curve[s.index] + (curve[s.index + 1] - curve[s.index]) * s.along;
}

/**
 * Returns the curve moved so that a light gives the level the user chose in it. The two points around the
 * light move by the same amount, which keeps the line between them straight; points further out move only
 * as far as needed for the curve never to fall as the light grows.
 * @param {array} curve  levels at the points
 * @param {real} value  lux
 * @param {real} level  the level chosen, 0..1
 * @returns {array}
 */
function learned(curve, value, level) {
    const s = segment(value);
    const shift = level - lineAt(curve, value);
    // The points may pass the ends of the scale, as only the level read off the curve is kept within it: the
    // line between them then still gives the chosen level, and lights further away keep theirs. Beyond a
    // scale's length the difference no longer shows anywhere.
    const low = Math.max(-1, Math.min(2, curve[s.index] + shift));
    const high = Math.max(-1, Math.min(2, curve[s.index + 1] + shift));
    return curve.map((point, i) => {
        if (i === s.index)
            return low;
        if (i === s.index + 1)
            return high;
        return i < s.index ? Math.min(point, low) : Math.max(point, high);
    });
}
