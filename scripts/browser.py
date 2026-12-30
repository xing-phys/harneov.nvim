"""Relay Harneov web links from a private Unix socket to an SSH session."""

import fcntl
import os
from pathlib import Path
import re
import select
import socket
import sys

DIRECTORY = Path.home() / ".cache" / "harneov"
SOCKET = str(DIRECTORY / "browser.sock")
LIMIT = 16384


def send():
    with socket.socket(socket.AF_UNIX) as client:
        client.settimeout(3)
        client.connect(SOCKET)
        client.sendall(sys.stdin.buffer.read())
        client.shutdown(socket.SHUT_WR)
        if client.recv(1) != b"+":
            sys.exit("Bridge rejected the link or disconnected.")


def relay(client):
    client.settimeout(1)
    with client.makefile("rb") as stream:
        url = stream.read(LIMIT + 1)
    if len(url) > LIMIT or not re.fullmatch(rb"https?://[^\s\x00-\x1f\x7f]+", url):
        return
    sys.stdout.buffer.write(url + b"\n")
    sys.stdout.buffer.flush()
    client.sendall(b"+")


def serve():
    os.umask(0o077)
    DIRECTORY.mkdir(mode=0o700, parents=True, exist_ok=True)
    info = DIRECTORY.lstat()
    if info.st_uid != os.getuid() or info.st_mode & 0o077 or DIRECTORY.is_symlink():
        sys.exit(f"Expected a private directory owned by you: {DIRECTORY}")
    with (DIRECTORY / "browser.lock").open("a") as lock, socket.socket(socket.AF_UNIX) as server:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            sys.exit("A Harneov browser bridge is already running.")
        # A killed SSH session can leave a stale socket behind.
        if Path(SOCKET).is_socket():
            os.unlink(SOCKET)
        server.bind(SOCKET)
        try:
            server.listen()
            print("Harneov browser bridge ready. Press Ctrl-C to stop.", file=sys.stderr)
            while True:
                ready, _, _ = select.select([server, sys.stdin], [], [])
                if sys.stdin in ready and not os.read(0, 4096):
                    return  # SSH disconnected
                if server in ready:
                    with server.accept()[0] as client:
                        try:
                            relay(client)
                        except (ConnectionError, socket.timeout):
                            pass
        finally:
            os.unlink(SOCKET)


if __name__ == "__main__":
    try:
        if sys.argv[1:] == ["send"]:
            send()
        else:
            serve()
    except OSError as error:
        sys.exit(str(error))
