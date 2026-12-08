"""Hamdy VPN - node agent.
Runs on every VPN server. Adds/removes WireGuard peers on request from the main API.
Protected by NODE_SECRET; the firewall only lets the main server reach it.
"""
import json
import os
import subprocess
import threading

from fastapi import FastAPI, Header, HTTPException
from pydantic import BaseModel

WG_IF = os.environ.get("WG_IF", "wg0")
STATE = os.environ.get("HMVPN_PEERS", "/opt/hmvpn/peers.json")
SECRET = os.environ.get("NODE_SECRET", "")
ENDPOINT = os.environ.get("PUBLIC_ENDPOINT", "")  # e.g. 1.2.3.4:51820
DNS = os.environ.get("VPN_DNS", "1.1.1.1, 8.8.8.8")
SERVER_PUB_FILE = os.environ.get("SERVER_PUB_FILE", "/etc/wireguard/server_public.key")

app = FastAPI(title="Hamdy VPN node agent")
lock = threading.Lock()


def wg(*args, inp=None):
    r = subprocess.run(["wg", *args], input=inp, capture_output=True, text=True)
    if r.returncode != 0:
        raise HTTPException(500, f"wg error: {r.stderr.strip()}")
    return r.stdout.strip()


def load():
    try:
        with open(STATE) as f:
            return json.load(f)
    except FileNotFoundError:
        return {}


def save(state):
    tmp = STATE + ".tmp"
    with open(tmp, "w") as f:
        json.dump(state, f)
    os.replace(tmp, STATE)


def server_pub():
    with open(SERVER_PUB_FILE) as f:
        return f.read().strip()


def next_ip(state):
    used = {p["ip"] for p in state.values()}
    for i in range(2, 65534):
        if i % 256 in (0, 255):
            continue
        ip = f"10.8.{i // 256}.{i % 256}"
        if ip not in used:
            return ip
    raise HTTPException(503, "server full")


def client_config(p):
    return (
        "[Interface]\n"
        f"PrivateKey = {p['priv']}\n"
        f"Address = {p['ip']}/32\n"
        f"DNS = {DNS}\n\n"
        "[Peer]\n"
        f"PublicKey = {server_pub()}\n"
        f"Endpoint = {ENDPOINT}\n"
        "AllowedIPs = 0.0.0.0/0\n"
        "PersistentKeepalive = 25\n"
    )


def check(secret):
    if not SECRET or secret != SECRET:
        raise HTTPException(401, "bad secret")


@app.on_event("startup")
def restore_peers():
    """Re-add all known peers (WireGuard forgets them after a restart)."""
    for p in load().values():
        try:
            wg("set", WG_IF, "peer", p["pub"], "allowed-ips", p["ip"] + "/32")
        except HTTPException:
            pass


class PeerIn(BaseModel):
    key: str  # unique per user+device


@app.post("/peers")
def add_peer(body: PeerIn, x_node_secret: str = Header("")):
    check(x_node_secret)
    with lock:
        state = load()
        p = state.get(body.key)
        if not p:
            priv = wg("genkey")
            pub = wg("pubkey", inp=priv)
            p = {"priv": priv, "pub": pub, "ip": next_ip(state)}
            state[body.key] = p
            save(state)
        wg("set", WG_IF, "peer", p["pub"], "allowed-ips", p["ip"] + "/32")
    return {"config": client_config(p), "endpoint": ENDPOINT}


@app.delete("/peers/{key}")
def remove_peer(key: str, x_node_secret: str = Header("")):
    check(x_node_secret)
    with lock:
        state = load()
        p = state.pop(key, None)
        if p:
            wg("set", WG_IF, "peer", p["pub"], "remove")
            save(state)
    return {"ok": True}


@app.get("/health")
def health(x_node_secret: str = Header("")):
    check(x_node_secret)
    return {"ok": True, "peers": len(load())}
