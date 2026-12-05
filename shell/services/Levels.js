.pragma library

// Brightness level arithmetic shared by the built-in screen, the keyboard light and external monitors.

/**
 * Returns the level one step from the current one, aligned to multiples of the step so keys give even
 * values. A level read from hardware can land just off a step (59.996% instead of 60%), so nearby values
 * snap to the closest step.
 * @param {real} level  current level, 0..1
 * @param {real} delta  signed step size
 * @returns {real}
 */
function stepped(level, delta) {
    const size = Math.abs(delta);
    const steps = level / size;
    const near = Math.abs(steps - Math.round(steps)) < 0.1;
    const base = near ? Math.round(steps) : (delta > 0 ? Math.floor(steps) : Math.ceil(steps));
    return (base + (delta > 0 ? 1 : -1)) * size;
}
