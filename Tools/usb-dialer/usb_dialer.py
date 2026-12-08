#!/usr/bin/env python3
"""Fixture dialer: plays the desktop agent's side of the iPhone USB relay without a cable.

The stock agent (IosUsbBridge.cs) reaches the phone through usbmuxd and keeps a pool of pipes into the phone's
127.0.0.1:8765. On a Mac, a Simulator shares the Mac's loopback, so this script can dial the app's relay directly:

  for each of --pipes workers, forever:
    connect to --phone (default 127.0.0.1:8765)
    read  "PhoneBox-USB 1 <nonce>\\n"
    write "AUTH <hex HMAC-SHA256(token, nonce)>\\n"
    wait for "GO\\n", then connect to --agent (the agent's Wi-Fi HTTPS listener) and copy bytes both ways
    when the pipe ends, wait --retry seconds and dial again

TLS runs end to end between the app and the agent; this script only moves ciphertext, like the agent's bridge.
Stopping it (Ctrl-C or SIGTERM) closes every pipe at once: to the app that is the cable being unplugged.

  python3 Tools/usb-dialer/usb_dialer.py --agent 192.168.1.20:28766 --token-file token.txt

The token is the agent's Wi-Fi key (a fixture key for the fake agent). It is read from a file so it never shows in
the process list, and it is never printed.
"""

import argparse
import hashlib
import hmac
import signal
import socket
import sys
import threading
import time

PREFIX = "PhoneBox-USB 1 "


def log(message):
    sys.stdout.write(time.strftime("%H:%M:%S ") + message + "\n")
    sys.stdout.flush()


def read_line(sock, limit):
    """One newline-terminated control line, a byte at a time so no TLS byte after it is consumed."""
    data = bytearray()
    while len(data) < limit:
        byte = sock.recv(1)
        if not byte:
            return None
        if byte == b"\n":
            return data.decode("utf-8", "replace").rstrip("\r")
        data += byte
    return None


def parse_challenge(line):
    if line is None or not line.startswith(PREFIX):
        return None
    nonce = line[len(PREFIX):].strip()
    if len(nonce) != 64 or any(c not in "0123456789abcdefABCDEF" for c in nonce):
        return None
    return nonce.lower()


def auth(token, nonce):
    return hmac.new(token.encode("utf-8"), nonce.encode("ascii"), hashlib.sha256).hexdigest()


class Dialer:
    def __init__(self, args, token):
        self.args = args
        self.token = token
        self.stopping = threading.Event()
        self.lock = threading.Lock()
        self.sockets = set()
        self.stats = {"authenticated": 0, "relayed": 0, "refused": 0, "up": 0, "down": 0, "open": 0}

    def track(self, sock):
        with self.lock:
            self.sockets.add(sock)

    def untrack(self, sock):
        with self.lock:
            self.sockets.discard(sock)
        try:
            sock.close()
        except OSError:
            pass

    def count(self, key, amount=1):
        with self.lock:
            self.stats[key] += amount

    def stop(self, *_):
        if self.stopping.is_set():
            return
        self.stopping.set()
        with self.lock:
            sockets = list(self.sockets)
        for sock in sockets:
            try:
                sock.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            try:
                sock.close()
            except OSError:
                pass

    def worker(self, index):
        time.sleep(index * 0.15)  # staggered like the agent's pool
        while not self.stopping.is_set():
            try:
                self.pipe(index)
            except OSError as error:
                if self.args.verbose and not self.stopping.is_set():
                    log("pipe %d: %s" % (index, error))
            self.stopping.wait(self.args.retry)

    def pipe(self, index):
        host, port = self.args.phone
        phone = socket.create_connection((host, port), timeout=10)
        self.track(phone)
        try:
            challenge = read_line(phone, 256)
            nonce = parse_challenge(challenge)
            if nonce is None:
                self.count("refused")
                if self.args.verbose:
                    log("pipe %d: no valid challenge" % index)
                return
            phone.sendall(("AUTH %s\n" % auth(self.token, nonce)).encode("ascii"))
            phone.settimeout(None)  # an authenticated pipe waits for GO as long as the app keeps it
            self.count("authenticated")
            log("pipe %d: authenticated, idle" % index)
            go = read_line(phone, 16)
            if go != "GO":
                log("pipe %d: closed by the app before GO" % index)
                return
            agent = socket.create_connection(self.args.agent, timeout=5)
            agent.settimeout(None)
            self.track(agent)
            self.count("relayed")
            self.count("open")
            log("pipe %d: GO -> relaying to %s:%d" % ((index,) + tuple(self.args.agent)))
            try:
                self.relay(index, phone, agent)
            finally:
                self.count("open", -1)
                self.untrack(agent)
        finally:
            self.untrack(phone)

    def relay(self, index, phone, agent):
        totals = {"up": 0, "down": 0}

        def copy(source, target, key):
            try:
                while True:
                    data = source.recv(65536)
                    if not data:
                        break
                    target.sendall(data)
                    totals[key] += len(data)
                    self.count(key, len(data))
            except OSError:
                pass
            for sock in (source, target):
                try:
                    sock.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass

        down = threading.Thread(target=copy, args=(agent, phone, "down"), daemon=True)
        down.start()
        copy(phone, agent, "up")
        down.join()
        log("pipe %d: closed after %d bytes up, %d down" % (index, totals["up"], totals["down"]))

    def report(self):
        while not self.stopping.wait(self.args.report):
            with self.lock:
                s = dict(self.stats)
            log("summary: %(authenticated)d authenticated, %(relayed)d relayed (%(open)d open), "
                "%(up)d bytes up, %(down)d bytes down" % s)


def endpoint(text):
    host, _, port = text.rpartition(":")
    return host or "127.0.0.1", int(port)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--phone", type=endpoint, default=("127.0.0.1", 8765), help="the app's relay (default 127.0.0.1:8765)")
    parser.add_argument("--agent", type=endpoint, required=True, help="the agent's Wi-Fi HTTPS listener, host:port")
    parser.add_argument("--token-file", required=True, help="file holding the agent's Wi-Fi key")
    parser.add_argument("--pipes", type=int, default=12, help="pipes kept ready (the agent keeps 12)")
    parser.add_argument("--retry", type=float, default=4, help="seconds before a pipe dials again (the agent waits 4)")
    parser.add_argument("--report", type=float, default=10, help="seconds between summaries (0 = off)")
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args()
    with open(args.token_file) as f:
        token = f.read().strip()
    if not token:
        parser.error("the token file is empty")

    dialer = Dialer(args, token)
    signal.signal(signal.SIGTERM, dialer.stop)
    signal.signal(signal.SIGINT, dialer.stop)
    log("dialing %s:%d with %d pipes, relaying to %s:%d" % (args.phone + (args.pipes,) + args.agent))
    threads = [threading.Thread(target=dialer.worker, args=(i,), daemon=True) for i in range(args.pipes)]
    if args.report > 0:
        threads.append(threading.Thread(target=dialer.report, daemon=True))
    for thread in threads:
        thread.start()
    while not dialer.stopping.is_set():
        dialer.stopping.wait(0.5)
    log("stopped: every pipe closed")


if __name__ == "__main__":
    main()
