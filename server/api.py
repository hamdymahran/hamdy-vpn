"""Hamdy VPN - main API (accounts, server list, connect, TV QR pairing)."""
import hashlib
import json
import os
import secrets
import sqlite3
import string
import time
import urllib.error
import urllib.request

from fastapi import Depends, FastAPI, Header, HTTPException
from pydantic import BaseModel, Field

DB = os.environ.get("HMVPN_DB", "/opt/hmvpn/data.db")
ALLOW_REGISTER = os.environ.get("ALLOW_REGISTER", "1") == "1"
PAIR_TTL = 300  # seconds a TV QR code stays valid

app = FastAPI(title="Hamdy VPN API")


def db():
    c = sqlite3.connect(DB)
    c.row_factory = sqlite3.Row
    return c


def init_db():
    with db() as c:
        c.executescript(
            """
            create table if not exists users(
              id integer primary key, username text unique not null,
              pw text not null, active integer default 1, created real);
            create table if not exists tokens(
              token text primary key, user_id integer not null,
              device text, created real);
            create table if not exists servers(
              id integer primary key, name text not null, country text,
              agent_url text not null, secret text not null,
              active integer default 1, sort integer default 0);
            create table if not exists pairs(
              code text primary key, created real, token text);
            """
        )


init_db()


# ---------- helpers ----------
def hash_pw(pw, salt=None):
    salt = salt or secrets.token_hex(16)
    h = hashlib.pbkdf2_hmac("sha256", pw.encode(), salt.encode(), 200_000).hex()
    return f"{salt}${h}"


def verify_pw(pw, stored):
    salt, _ = stored.split("$", 1)
    return secrets.compare_digest(hash_pw(pw, salt), stored)


def new_token(c, user_id, device):
    t = secrets.token_urlsafe(32)
    c.execute("insert into tokens values(?,?,?,?)", (t, user_id, device, time.time()))
    return t


def current_user(authorization: str = Header("")):
    token = authorization.removeprefix("Bearer ").strip()
    with db() as c:
        row = c.execute(
            "select u.* from tokens t join users u on u.id=t.user_id "
            "where t.token=? and u.active=1",
            (token,),
        ).fetchone()
    if not row:
        raise HTTPException(401, "يجب تسجيل الدخول")
    return row


def agent_call(server, method, path, body=None):
    req = urllib.request.Request(
        server["agent_url"].rstrip("/") + path,
        method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Content-Type": "application/json", "X-Node-Secret": server["secret"]},
    )
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            return json.loads(r.read())
    except (urllib.error.URLError, TimeoutError):
        raise HTTPException(502, "السيرفر غير متاح حالياً، جرّب سيرفر آخر")


# ---------- auth ----------
class Creds(BaseModel):
    username: str = Field(min_length=3, max_length=40)
    password: str = Field(min_length=6, max_length=100)
    device: str = "phone"


@app.post("/auth/register")
def register(body: Creds):
    if not ALLOW_REGISTER:
        raise HTTPException(403, "التسجيل مغلق")
    username = body.username.strip().lower()
    with db() as c:
        try:
            cur = c.execute(
                "insert into users(username,pw,created) values(?,?,?)",
                (username, hash_pw(body.password), time.time()),
            )
        except sqlite3.IntegrityError:
            raise HTTPException(409, "اسم المستخدم مستخدم من قبل")
        return {"token": new_token(c, cur.lastrowid, body.device), "username": username}


@app.post("/auth/login")
def login(body: Creds):
    username = body.username.strip().lower()
    with db() as c:
        u = c.execute("select * from users where username=? and active=1", (username,)).fetchone()
        if not u or not verify_pw(body.password, u["pw"]):
            time.sleep(1)
            raise HTTPException(401, "اسم المستخدم أو كلمة المرور غير صحيحة")
        return {"token": new_token(c, u["id"], body.device), "username": username}


@app.post("/auth/logout")
def logout(authorization: str = Header("")):
    token = authorization.removeprefix("Bearer ").strip()
    with db() as c:
        c.execute("delete from tokens where token=?", (token,))
    return {"ok": True}


@app.get("/me")
def me(user=Depends(current_user)):
    return {"username": user["username"]}


# ---------- servers & connect ----------
@app.get("/servers")
def servers(user=Depends(current_user)):
    with db() as c:
        rows = c.execute(
            "select id,name,country from servers where active=1 order by sort,id"
        ).fetchall()
    return [dict(r) for r in rows]


class ConnectIn(BaseModel):
    server_id: int
    device_id: str = Field(min_length=6, max_length=64)


@app.post("/connect")
def connect(body: ConnectIn, user=Depends(current_user)):
    with db() as c:
        s = c.execute(
            "select * from servers where id=? and active=1", (body.server_id,)
        ).fetchone()
    if not s:
        raise HTTPException(404, "السيرفر غير موجود")
    key = f"u{user['id']}-{body.device_id}"
    return agent_call(s, "POST", "/peers", {"key": key})


# ---------- TV pairing by QR ----------
def make_code():
    alphabet = string.ascii_uppercase + string.digits
    return "".join(secrets.choice(alphabet) for _ in range(8))


@app.post("/tv/pair/start")
def pair_start():
    with db() as c:
        c.execute("delete from pairs where created<?", (time.time() - PAIR_TTL,))
        code = make_code()
        c.execute("insert into pairs values(?,?,null)", (code, time.time()))
    return {"code": code, "qr": f"hmvpn:pair:{code}", "expires_in": PAIR_TTL}


@app.get("/tv/pair/{code}")
def pair_status(code: str):
    with db() as c:
        p = c.execute("select * from pairs where code=?", (code,)).fetchone()
        if not p or p["created"] < time.time() - PAIR_TTL:
            raise HTTPException(410, "انتهت صلاحية الرمز")
        if not p["token"]:
            return {"status": "pending"}
        c.execute("delete from pairs where code=?", (code,))
        u = c.execute(
            "select u.username from tokens t join users u on u.id=t.user_id where t.token=?",
            (p["token"],),
        ).fetchone()
    return {"status": "approved", "token": p["token"], "username": u["username"]}


@app.post("/tv/pair/{code}/approve")
def pair_approve(code: str, user=Depends(current_user)):
    with db() as c:
        p = c.execute("select * from pairs where code=?", (code,)).fetchone()
        if not p or p["created"] < time.time() - PAIR_TTL:
            raise HTTPException(410, "انتهت صلاحية الرمز، حدّث الشاشة على التلفزيون")
        if p["token"]:
            raise HTTPException(409, "تم استخدام الرمز")
        tv_token = new_token(c, user["id"], "tv")
        c.execute("update pairs set token=? where code=?", (tv_token, code))
    return {"ok": True}


@app.get("/health")
def health():
    return {"ok": True}
