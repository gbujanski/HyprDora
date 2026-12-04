# 13. Nautilus as the file manager

**Context.** Thunar was the file manager until November 2026. Memory measured on 2026-12-03 raised the question again: what stayed after the file manager's window had closed.

**Decision.** Nautilus stays. It looks like the other GNOME applications and takes the shell's accent, it ends with its last window, and "Set as Background" reaches the shell through the portal backend. What stays after it are gvfs's daemons, which every GTK application uses anyway, for the trash, mounting and the file chooser. The discovery of Windows computers (`wsdd`), which stayed listening until logout, is off; shares are reached at `smb://address`.

**Rejected.**

- Thunar: less memory while its window is open, the same gvfs daemons after it closes, and a GTK 3 look apart from the other applications.
- A Qt file manager: KDE's libraries or a look apart from the other applications, and a Qt theme to keep.
- A file manager in the shell: thumbnails, dragging to other applications, the trash, archives and phones to build, and memory taken all the time rather than while a window is open.
