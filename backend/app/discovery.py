"""Lets the ReelVault app find this server on the home network (PC server only).

The app broadcasts a short question over UDP. This replies with the HTTP port,
and the app takes the IP address from the reply itself.
"""

from __future__ import annotations

import ipaddress
import logging
import socket
import threading

logger = logging.getLogger("uvicorn.error")

DISCOVERY_PORT = 18766
QUESTION = b"REELVAULT_DISCOVER_V1"


class DiscoveryResponder:
    def __init__(self, http_port: int, port: int = DISCOVERY_PORT) -> None:
        self._answer = f"REELVAULT_SERVER_V1 {http_port}".encode()
        self._port = port
        self._socket: socket.socket | None = None

    @property
    def port(self) -> int:
        return self._socket.getsockname()[1] if self._socket else self._port

    def start(self) -> None:
        """Start answering. Downloads must work without this, so failures only warn."""
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            sock.bind(("", self._port))
        except OSError as exc:
            sock.close()
            logger.warning("Automatic PC finding is unavailable: %s", exc)
            return
        # Wake up regularly so that stop() is noticed on every platform.
        sock.settimeout(1)
        self._socket = sock
        threading.Thread(target=self._serve, args=(sock,), daemon=True).start()

    def stop(self) -> None:
        sock, self._socket = self._socket, None
        if sock:
            sock.close()

    def _serve(self, sock: socket.socket) -> None:
        while self._socket is sock:
            try:
                data, address = sock.recvfrom(64)
                if data == QUESTION and ipaddress.ip_address(address[0]).is_private:
                    sock.sendto(self._answer, address)
            except OSError:
                # Timeouts, and Windows errors about phones that already left.
                continue
