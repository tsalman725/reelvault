"""Tests for answering the app's search for a PC server."""

from __future__ import annotations

import socket

import pytest

from app.discovery import QUESTION, DiscoveryResponder


@pytest.fixture
def responder():
    responder = DiscoveryResponder(http_port=18765, port=0)
    responder.start()
    yield responder
    responder.stop()


def _ask(port: int, question: bytes) -> bytes:
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as client:
        client.settimeout(1)
        client.sendto(question, ("127.0.0.1", port))
        return client.recvfrom(64)[0]


def test_answers_with_the_http_port(responder: DiscoveryResponder) -> None:
    assert _ask(responder.port, QUESTION) == b"REELVAULT_SERVER_V1 18765"


def test_ignores_other_messages(responder: DiscoveryResponder) -> None:
    with pytest.raises(OSError):
        _ask(responder.port, b"hello")
    assert _ask(responder.port, QUESTION)


def test_a_busy_port_does_not_stop_the_server(responder: DiscoveryResponder) -> None:
    second = DiscoveryResponder(http_port=1, port=responder.port)
    second.start()
    second.stop()
    assert _ask(responder.port, QUESTION) == b"REELVAULT_SERVER_V1 18765"
