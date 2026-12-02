#!/usr/bin/env python3
"""Change the user's own password through passwd, as GNOME's settings do.

passwd goes through PAM's password stack, which checks the current password,
lets pam_pwquality judge the new one, and gives the keyring the new password
too (pam_gnome_keyring), so it still opens at login. AccountsService's
SetPassword would skip all three. passwd reads only from a terminal, hence the
pseudo-terminal.

The request is one line of JSON on stdin, so no password is in the arguments:
    {"current": "...", "new": "...", "language": "pl"}

The result is one line of JSON on stdout:
    {"result": "changed"}, {"result": "wrong"} (the current password),
    {"result": "rejected", "message": "..."} (pam_pwquality's reason), or
    {"result": "failed", "message": "..."}.

The answers go by the order of the prompts, never by their text, which PAM
translates: the current password, then the new one twice. Lines passwd prints
after the new password and before the next prompt are PAM's reason for refusing
it, already in the requested language. No password reaches output or logs.
"""

import json
import os
import pty
import re
import select
import subprocess
import sys
import termios
import time

PROGRAM = "/usr/bin/passwd"
# PAM waits about two seconds after a wrong password; passwd waiting longer is stuck.
TIMEOUT = 30
# Seconds of quiet after a colon that make it a prompt.
SETTLE = 0.2
# Seconds a prompt may take to turn echo off before a password is typed into it.
ECHO_WAIT = 2


def read_until_prompt(fd):
    """Read passwd's output up to its next prompt or its end.

    Args:
        fd: the pseudo-terminal's file descriptor.

    Returns:
        (lines, prompted): the complete lines printed, without empty ones, and
        whether a prompt, text after the last line break, was waiting for input.
    """
    data = b""
    while True:
        ready, _, _ = select.select([fd], [], [], TIMEOUT)
        if not ready:
            raise TimeoutError
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            # The other end closed: passwd has exited.
            chunk = b""
        if not chunk:
            return split_lines(data), False
        data += chunk
        text = data.decode(errors="replace").replace("\r", "")
        last = text.rsplit("\n", 1)[-1]
        # A prompt waits for input; a message that only paused after a colon goes on at once.
        if last.rstrip().endswith(":") and not select.select([fd], [], [], SETTLE)[0]:
            return split_lines(data[: len(data) - len(last.encode())]), True


def echo_off(fd):
    """Wait until the terminal stops echoing, as PAM sets it after printing a prompt.

    Args:
        fd: the pseudo-terminal's file descriptor.

    Returns:
        bool: whether echo went off within ECHO_WAIT; a password is never typed
        while it would be echoed back, or flushed by PAM turning echo off.
    """
    deadline = time.monotonic() + ECHO_WAIT
    while termios.tcgetattr(fd)[3] & termios.ECHO:
        if time.monotonic() > deadline:
            return False
        time.sleep(0.02)
    return True


def split_lines(data):
    """Return the non-empty lines of passwd's output.

    Args:
        data: bytes read from the pseudo-terminal.

    Returns:
        list of str.
    """
    text = data.decode(errors="replace").replace("\r", "")
    return [line.strip() for line in text.split("\n") if line.strip()]


def reason(lines):
    """Return PAM's message from passwd's lines, without passwd's own.

    Args:
        lines: lines passwd printed.

    Returns:
        str: the messages, one per line, such as pam_pwquality's
        "BAD PASSWORD: The password is shorter than 8 characters".
    """
    return "\n".join(line for line in lines if not line.startswith("passwd:"))


def change(current, new, language):
    """Run passwd and answer its prompts.

    Args:
        current: the current password.
        new: the new password.
        language: the shell's language, for PAM's messages.

    Returns:
        dict: the result, as the module's docstring describes.
    """
    env = {**os.environ, "LANGUAGE": language} if language else dict(os.environ)
    fd, terminal = pty.openpty()
    # Its own session, away from the shell's terminal and signals; it ends with the kill below or when
    # its next read on the closed pseudo-terminal fails.
    process = subprocess.Popen(
        [PROGRAM],
        stdin=terminal,
        stdout=terminal,
        stderr=terminal,
        env=env,
        start_new_session=True,
    )
    os.close(terminal)

    answers = [current, new, new]
    answered = 0
    result = None
    try:
        while True:
            lines, prompted = read_until_prompt(fd)
            if not prompted:
                break
            # Text between the new password and the next prompt is PAM refusing it, and asking again.
            if answered >= 2 and reason(lines):
                result = {"result": "rejected", "message": reason(lines)}
                break
            if answered == len(answers) or not echo_off(fd):
                result = {"result": "failed", "message": reason(lines)}
                break
            os.write(fd, answers[answered].encode() + b"\n")
            answered += 1
    except TimeoutError:
        result = {"result": "failed", "message": ""}

    if result is not None:
        process.kill()
    status = process.wait()
    os.close(fd)
    if result is not None:
        return result
    if status == 0:
        return {"result": "changed"}
    # The current password is checked before the new one is asked for. A wrong one leaves only passwd's
    # own lines; PAM explains other refusals there, such as a password changed too recently.
    if answered == 1 and not reason(lines):
        return {"result": "wrong"}
    # A refused new password, when PAM gives up rather than asking again.
    if answered >= 2 and reason(lines):
        return {"result": "rejected", "message": reason(lines)}
    return {"result": "failed", "message": reason(lines)}


def main():
    """Read the request from stdin, print the result and return an exit code."""
    try:
        request = json.loads(sys.stdin.readline())
        current, new = request["current"], request["new"]
        language = request.get("language", "")
    except (ValueError, KeyError, TypeError):
        print(json.dumps({"result": "failed", "message": ""}))
        return 2
    if (
        not isinstance(current, str)
        or not isinstance(new, str)
        # A control character would be read by the terminal, not passed on: CR ends the line, ^C
        # interrupts, ^U erases.
        or any(ord(c) < 32 or ord(c) == 127 for c in current + new)
    ):
        print(json.dumps({"result": "failed", "message": ""}))
        return 2
    # A language code only, as gettext reads it; anything else leaves PAM in the system's language.
    if not isinstance(language, str) or not re.fullmatch(r"[a-z]{2,3}", language):
        language = ""
    result = change(current, new, language)
    print(json.dumps(result), flush=True)
    return 0 if result["result"] == "changed" else 1


if __name__ == "__main__":
    sys.exit(main())
