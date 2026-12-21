"""A sandbox (bwrap) for what the Python scripts in tools/ start and a coding agent may have written or set up: a unit
test, or git, which runs the programs its configuration names. These scripts run outside the agent's own sandbox.

Imported by them; tools/confine.sh is for those in bash.
"""

import functools
import pathlib
import socket
import subprocess

BWRAP = "/usr/bin/bwrap"
HOME = pathlib.Path.home()
# The system to read, nothing to write, an empty home folder, no network and no socket of the system or the session.
START = (
    BWRAP, "--unshare-all", "--die-with-parent", "--new-session", "--clearenv", "--setenv", "PATH", "/usr/bin",
    "--setenv", "HOME", HOME, "--setenv", "LANG", "C.UTF-8", "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc",
    "--tmpfs", "/tmp", "--tmpfs", "/run", "--tmpfs", HOME,  # noqa: S108
)


def reaches_system():
    """Whether the system bus answers here: not in a coding agent's sandbox, nor in the container of CI."""
    try:
        # An agent's sandbox may refuse the socket itself.
        with socket.socket(socket.AF_UNIX) as bus:
            bus.connect("/run/dbus/system_bus_socket")
    except OSError:
        return False
    return True


@functools.cache
def starts():
    """Whether bwrap can start here: not in another sandbox."""
    try:
        return subprocess.run([*START, "true"], capture_output=True, check=False).returncode == 0
    except FileNotFoundError:
        return False


def readable(repo):
    """The options for a repository to read, without the test machines, whose sockets a read-only folder leaves open."""
    options = ["--ro-bind", repo, repo]
    machines, git = pathlib.Path(repo) / "build/vm", pathlib.Path(repo) / ".git"
    if machines.is_dir():
        options += ["--tmpfs", machines]
    if git.is_file():
        # What the git hook checks, or another worktree: its .git names a folder in the repository's own.
        named = pathlib.Path(git.read_text().removeprefix("gitdir:").strip())
        folder = next((path for path in (named, *named.parents) if path.name == ".git"), named)
        options += ["--ro-bind", folder, folder]
    return options


def confined(*options):
    """What to put before a command to run it in the sandbox, with more options for bwrap.

    Nothing where another sandbox already confines it, as no second one starts there. Where bwrap is missing or broken
    and the system can be reached, the command fails with it.
    """
    return [*START, *options, "--"] if starts() or reaches_system() else []
