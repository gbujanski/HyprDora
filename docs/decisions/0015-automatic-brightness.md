# 15. Automatic brightness from the light sensor

**Context.** The Dell Latitude 7340 has an ambient light sensor that nothing read. A single read from sysfs takes about 165 ms and nothing reports a change there; the sensor's change events go to root alone. The shell has no D-Bus (decision 10).

**Decision.**

- `iio-sensor-proxy` reads the sensor, a dependency of the package. Its `monitor-sensor --light` is a stream in `EventSources`: it claims the sensor for as long as it runs, which is while the level follows the light, and the service releases the claim when it ends.
- On by default where there is a sensor that measures in lux; a switch in the display settings, shown only there. The screen slider's icon becomes the sun with an A, struck through while it is off, and a click on it turns it on or off; the font has no struck-through one, so the line is drawn over it.
- The level follows a curve of six points over the light, spaced by its logarithm, on the slider's scale (decision 8): 1 lux gives 0%, 30 lux 35%, 300 lux 65%, 3000 lux 100%. The user's change with the slider or the keys moves the two points around the light it is made in, so that light gives the chosen level; the rest of the curve keeps its levels, moved only as far as it needs to keep rising. The points are saved, and a button forgets them.
- A light within 10% of the one followed, or within 1 lux, changes nothing; a light beyond it moves the level once it has lasted 2 s, over 1 s upwards and 3 s downwards. Changes made this way show no indicator.
- While the user is away the level stays, even when the screen was too dark to be dimmed; the light is still read, and the screen comes back at the level it had, or at the one for the light if that changed meanwhile.
- The built-in screen only; the keyboard's light and external monitors stay as they are.

**Rejected.**

- Reading sysfs every few seconds: a new package less, but the sensor would wake for 165 ms each time to find mostly nothing new, and changes would arrive late.
- Relaying the proxy through the portal backend: a claim tied to the portal, which outlives the shell, would have to be released by hand.
- One offset for the whole curve: it cannot hold a darker screen at night with the daytime level unchanged.
- A change of brightness turning the automatic level off: the user would have to turn it back on each time.
