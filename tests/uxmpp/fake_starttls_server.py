#!/usr/bin/env python3
"""Minimal fake XMPP server for TLS verification tests (tls_verify_test.sh).

Accepts ONE client on 127.0.0.1:<port>, offers STARTTLS, answers <proceed/>,
then does the TLS handshake with the given certificate. It never
authenticates anyone: after a successful handshake it answers the client's
<auth/> with <failure/>. Prints what happened, so the test can tell
"client refused our certificate" from "client accepted it".

Usage: fake_starttls_server.py PORT CERT KEY
"""
import socket
import ssl
import sys

STREAM = ("<?xml version='1.0'?><stream:stream from='fake' id='t1' version='1.0' "
          "xmlns='jabber:client' xmlns:stream='http://etherx.jabber.org/streams'>")
FEATURES_TLS = ("<stream:features><starttls xmlns='urn:ietf:params:xml:ns:xmpp-tls'>"
                "<required/></starttls></stream:features>")
FEATURES_SASL = ("<stream:features><mechanisms xmlns='urn:ietf:params:xml:ns:xmpp-sasl'>"
                 "<mechanism>PLAIN</mechanism></mechanisms></stream:features>")


def read_until(conn, marker: bytes, limit: int = 65536) -> bytes:
    data = b""
    while marker not in data:
        chunk = conn.recv(4096)
        if not chunk:
            break
        data += chunk
        if len(data) > limit:
            break
    return data


def main() -> int:
    port, cert, key = int(sys.argv[1]), sys.argv[2], sys.argv[3]
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    ctx.load_cert_chain(cert, key)

    def on_sni(_sock, name, _ctx):
        print(f"FAKE: client sent SNI {name!r}", flush=True)
    ctx.sni_callback = on_sni

    with socket.create_server(("127.0.0.1", port)) as srv:
        srv.settimeout(30)
        print(f"FAKE: listening on 127.0.0.1:{port}", flush=True)
        conn, _ = srv.accept()
        conn.settimeout(15)
        with conn:
            read_until(conn, b">", 4096)               # client stream header
            conn.sendall((STREAM + FEATURES_TLS).encode())
            read_until(conn, b"starttls")
            conn.sendall(b"<proceed xmlns='urn:ietf:params:xml:ns:xmpp-tls'/>")
            try:
                tls = ctx.wrap_socket(conn, server_side=True)
            except (ssl.SSLError, OSError) as e:
                print(f"FAKE: handshake refused by client: {e}", flush=True)
                return 0
            print(f"FAKE: handshake ACCEPTED by client ({tls.version()})", flush=True)
            try:
                read_until(tls, b">", 4096)
                tls.sendall((STREAM + FEATURES_SASL).encode())
                read_until(tls, b"</auth>")
                tls.sendall(b"<failure xmlns='urn:ietf:params:xml:ns:xmpp-sasl'>"
                            b"<not-authorized/></failure></stream:stream>")
            except (ssl.SSLError, OSError) as e:
                print(f"FAKE: client closed after handshake: {e}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
