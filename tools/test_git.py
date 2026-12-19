"""Git in a throwaway repository, for the tests of the scripts in tools/ that import it."""

import os
import subprocess


def apart():
    """Takes git's own variables out of the environment, for every program started after it.

    A git hook gets them, and they point any git command at the author's repository, whatever folder it is given.
    """
    for name in [name for name in os.environ if name.startswith("GIT_")]:
        del os.environ[name]


def git(folder, *args):
    """Runs git in a folder, after apart(), and returns what it prints."""
    command = ["git", "-C", folder, "-c", "user.name=t", "-c", "user.email=t", "-c", "commit.gpgsign=false", *args]
    return subprocess.run(command, capture_output=True, text=True, check=True).stdout
