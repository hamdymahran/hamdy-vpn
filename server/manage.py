"""Admin tool for the main server.  Usage:  hmvpn <command> ...

  hmvpn add-server --name "مصر" --country EG --url http://NODE_IP:8443 --secret SECRET
  hmvpn list-servers
  hmvpn disable-server ID   /  hmvpn enable-server ID  /  hmvpn remove-server ID
  hmvpn list-users
  hmvpn add-user USERNAME PASSWORD
  hmvpn disable-user USERNAME  /  hmvpn enable-user USERNAME
"""
import argparse
import sys
import time

import api


def main():
    p = argparse.ArgumentParser(prog="hmvpn")
    sub = p.add_subparsers(dest="cmd", required=True)
    a = sub.add_parser("add-server")
    a.add_argument("--name", required=True)
    a.add_argument("--country", default="")
    a.add_argument("--url", required=True)
    a.add_argument("--secret", required=True)
    a.add_argument("--sort", type=int, default=0)
    sub.add_parser("list-servers")
    for n in ("disable-server", "enable-server", "remove-server"):
        sub.add_parser(n).add_argument("id", type=int)
    sub.add_parser("list-users")
    u = sub.add_parser("add-user")
    u.add_argument("username")
    u.add_argument("password")
    for n in ("disable-user", "enable-user"):
        sub.add_parser(n).add_argument("username")
    args = p.parse_args()

    with api.db() as c:
        if args.cmd == "add-server":
            c.execute(
                "insert into servers(name,country,agent_url,secret,sort) values(?,?,?,?,?)",
                (args.name, args.country.upper(), args.url, args.secret, args.sort),
            )
            print("تمت إضافة السيرفر:", args.name)
        elif args.cmd == "list-servers":
            for r in c.execute("select id,name,country,agent_url,active from servers"):
                print(f"{r['id']:>3}  {r['name']:<15} {r['country']:<3} {r['agent_url']}  {'فعال' if r['active'] else 'موقوف'}")
        elif args.cmd in ("disable-server", "enable-server"):
            c.execute("update servers set active=? where id=?", (int(args.cmd == "enable-server"), args.id))
            print("تم")
        elif args.cmd == "remove-server":
            c.execute("delete from servers where id=?", (args.id,))
            print("تم الحذف")
        elif args.cmd == "list-users":
            for r in c.execute("select id,username,active from users order by id"):
                print(f"{r['id']:>4}  {r['username']:<20} {'فعال' if r['active'] else 'موقوف'}")
        elif args.cmd == "add-user":
            c.execute(
                "insert into users(username,pw,created) values(?,?,?)",
                (args.username.lower(), api.hash_pw(args.password), time.time()),
            )
            print("تمت إضافة المستخدم")
        elif args.cmd in ("disable-user", "enable-user"):
            on = int(args.cmd == "enable-user")
            c.execute("update users set active=? where username=?", (on, args.username.lower()))
            if not on:
                c.execute(
                    "delete from tokens where user_id=(select id from users where username=?)",
                    (args.username.lower(),),
                )
            print("تم")


if __name__ == "__main__":
    sys.exit(main())
