# 14. The location, and a time zone that follows it

**Context.** Geoclue gives a location only while an agent of the user's, one its configuration names, answers for it. Without one of HyprDora's, Geoclue's demo agent did it, started from its autostart entry: always on, asking in a notification only programs with a desktop entry. An automatic time zone needs the location, a zone for a place, and a way to set the zone without a password each time.

**Decision.**

- The portal backend is the user's Geoclue agent. Geoclue's configuration names it beside the other desktops' agents, for their own sessions, and leaves out the demo agent, whose autostart is masked too. One switch under App permissions turns the location on or off for every application; it starts off, since finding the place sends nearby Wi-Fi networks to BeaconDB. Flatpak applications are asked through the location portal; other programs get it without a question, as a program running as the user names itself to Geoclue and a question about it would protect nothing.
- The automatic time zone, under Date and time, starts off; turning it on turns the location on too, and says what goes where. It hears of a move of more than 15 km at a city's accuracy. A coarse location (over 10 km, from the internet address) behind a VPN is left alone, as it is the server's.
- Open-Meteo, already the weather's service, gives the zone for the place, rounded to about a kilometre, from the zones' borders.
- A polkit rule lets an administrator at the computer change the time zone, and only the zone, without a password.

**Consequences.** Applications have no location until it is turned on. A program running as the user can set a wrong time zone; the journal, file times and one-time codes keep UTC, so the harm is a wrong clock until the zone is set again. Without the network or an answer the zone waits and is asked for again, as the location does.

**Rejected.**

- The nearest place in tzdata's `zone1970.tab`, offline: wrong by an hour near borders, such as Gdańsk in Kaliningrad's zone and Badajoz in Lisbon's.
- A city database with the country found by reverse geocoding: a new package and another service sent the place.
- Asking for the password at each change: the automatic time zone would be of no use.
- A question for each program that asks Geoclue directly: it cannot tell programs apart.
