#!/usr/bin/env python3
"""Opens Encore's page in Safari on a simulated iPhone, sends a link from it and watches what it says.

    python3 scripts/iphone.py <safaridriver's address> <page> <link> <folder for pictures> <device id>

Ends well when the page says the link was saved. Used by scripts/tryout.sh.
"""
import base64
import json
import sys
import time
import urllib.error
import urllib.request

driver, page, link, folder, device = sys.argv[1:6]


def call(method, path, body=None):
    data = None if body is None else json.dumps(body).encode()
    request = urllib.request.Request(driver + path, method=method, data=data, headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=300) as answer:
            return json.load(answer)["value"]
    except urllib.error.HTTPError as error:
        sys.exit(f"{method} {path} failed: {error.read().decode()[:500]}")


wanted = {"browserName": "Safari", "platformName": "iOS", "safari:useSimulator": True, "safari:deviceUDID": device}
session = call("POST", "/session", {"capabilities": {"alwaysMatch": wanted}})
here = "/session/" + session["sessionId"]


def run(script, *values):
    return call("POST", here + "/execute/sync", {"script": script, "args": list(values)})


def picture(name):
    with open(f"{folder}/{name}.png", "wb") as file:
        file.write(base64.b64decode(call("GET", here + "/screenshot")))


def words():
    return run("return ['title', 'say', 'list'].map(id => document.getElementById(id).innerText.replace(/\\s+/g, ' ')).join(' | ')")


saved = False
try:
    about = session["capabilities"]
    print(about.get("safari:deviceName"), "with iOS", about.get("safari:platformVersion"), flush=True)
    call("POST", here + "/url", {"url": page})
    time.sleep(3)
    picture("iphone")
    # The simulator's keyboard is moody, so the link goes in the way pasting would put it there.
    run("const field = document.getElementById('link'); field.focus(); field.value = arguments[0]; field.dispatchEvent(new Event('input', { bubbles: true }));", link)
    time.sleep(1)
    picture("iphone-link")
    run("document.getElementById('send').click()")
    before = ""
    for second in range(120):
        now = words()
        if now != before:
            print(f"after {second} s: {now}", flush=True)
            before = now
        if "Saved" in now or "Try again" in now:
            saved = "Saved" in now
            break
        time.sleep(1)
    time.sleep(1)
    picture("iphone-saved")
finally:
    call("DELETE", here)
sys.exit(0 if saved else "The page never said that it was saved.")
