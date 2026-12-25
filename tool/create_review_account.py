#!/usr/bin/env python3
"""Makes (or resets) the one account Apple's App Store reviewers sign in with.

Run from the app folder, with the Supabase CLI signed in:
    python3 tool/create_review_account.py

It is a plain participant, so database rules let it read only its own records
and what every participant sees. It goes on test_accounts, which keeps it out
of metrics, rosters and announcement emails. The password is new every run and
goes only into env.review.json (gitignored). Run it again if a reviewer
deletes the account, then put the new password in App Store Connect.
"""
import json
import os
import re
import secrets
import ssl
import subprocess
import urllib.error
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EMAIL = re.search(
    r"appReviewEmail = '([^']+)'",
    open(os.path.join(ROOT, "lib/backend/supabase/supabase_config.dart")).read(),
).group(1)
URL = json.load(open(os.path.join(ROOT, "env.json")))["SUPABASE_URL"].rstrip("/")
OUT = os.path.join(ROOT, "env.review.json")

# Python from python.org comes without certificates, so use the Mac's own.
MAC_CERTS = "/etc/ssl/cert.pem"
TLS = ssl.create_default_context(
    cafile=MAC_CERTS if os.path.exists(MAC_CERTS) else None
)


def service_key():
    ref = URL.split("//")[1].split(".")[0]
    out = subprocess.run(
        ["supabase", "projects", "api-keys", "--project-ref", ref, "-o", "json"],
        capture_output=True, text=True, check=True,
    ).stdout
    return next(k["api_key"] for k in json.loads(out) if k["name"] == "service_role")


def call(key, method, path, body=None, headers=None):
    req = urllib.request.Request(
        URL + path,
        method=method,
        data=None if body is None else json.dumps(body).encode(),
        headers={
            "apikey": key,
            "Authorization": f"Bearer {key}",
            "Content-Type": "application/json",
            **(headers or {}),
        },
    )
    with urllib.request.urlopen(req, context=TLS) as res:
        text = res.read().decode()
    return json.loads(text) if text else None


def find_user(key):
    page = 1
    while True:
        users = call(key, "GET", f"/auth/v1/admin/users?page={page}&per_page=200")["users"]
        for u in users:
            if (u.get("email") or "").lower() == EMAIL:
                return u["id"]
        if len(users) < 200:
            return None
        page += 1


def main():
    key = service_key()
    password = secrets.token_urlsafe(15)
    # First, so the account is never counted, even for a moment.
    call(key, "POST", "/rest/v1/test_accounts?on_conflict=email",
         {"email": EMAIL, "label": "App Store reviewer · participant"},
         {"Prefer": "resolution=merge-duplicates"})
    uid = find_user(key)
    if uid:
        call(key, "PUT", f"/auth/v1/admin/users/{uid}", {"password": password})
    else:
        call(key, "POST", "/auth/v1/admin/users", {
            "email": EMAIL,
            "password": password,
            "email_confirm": True,
            "user_metadata": {"full_name": "App Reviewer"},
        })
    with open(os.open(OUT, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
        json.dump({"email": EMAIL, "password": password}, f, indent=2)
    print(f"{'Reset' if uid else 'Made'} {EMAIL}. The password is in env.review.json.")


if __name__ == "__main__":
    try:
        main()
    except urllib.error.HTTPError as e:
        raise SystemExit(f"Supabase said {e.code}: {e.read().decode()[:300]}")
