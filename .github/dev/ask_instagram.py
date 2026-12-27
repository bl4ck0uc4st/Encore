"""Development only. Finds newer public reels of a few institutions, to see which kinds of files Instagram hands out these days."""
import json, re, subprocess, sys, time
from curl_cffi import requests

tool = sys.argv[1]
session = requests.Session(impersonate="chrome")
codes = []
for name in ["nasa", "natgeo", "instagram", "creators", "bbcearth", "metmuseum"]:
    for address, headers in [(f"https://www.instagram.com/{name}/embed/", {}), (f"https://www.instagram.com/api/v1/users/web_profile_info/?username={name}", {"X-IG-App-ID": "936619743392459", "Referer": f"https://www.instagram.com/{name}/"})]:
        try:
            answer = session.get(address, headers=headers, timeout=20)
        except Exception as problem:
            print(name, address[:60], problem)
            continue
        found = []
        for code in re.findall(r'(?:/(?:p|reel)/|shortcode\\*"\s*:\s*\\*")([A-Za-z0-9_-]{10,12})', answer.text):
            if code not in found:
                found.append(code)
        print(name, address.split("/")[-2][:20], answer.status_code, len(answer.text), found[:12])
        codes += [(name, code) for code in found[:12] if (name, code) not in codes]
        time.sleep(2)

seen = 0
for name, code in codes[:26]:
    run = subprocess.run([tool, "--ignore-config", "-J", "--flat-playlist", "--no-playlist", "--ignore-no-formats-error", "--", f"https://www.instagram.com/p/{code}/"], capture_output=True, text=True)
    text = run.stdout.strip()
    if not text or text == "null":
        print("=====", name, code, "nothing:", (run.stderr.splitlines() or ["?"])[-1][:140])
        time.sleep(2)
        continue
    answer = json.loads(text)
    entries = answer.get("entries") or [answer]
    kinds = [len(e.get("formats") or []) for e in entries]
    print("=====", name, code, answer.get("_type"), "formats per item", kinds, "taken", time.strftime("%Y-%m-%d", time.gmtime(answer.get("timestamp") or 0)), repr((answer.get("description") or "")[:110]))
    for e in [e for e in entries if e.get("formats")][:1]:
        for f in e["formats"]:
            print("     ", f["format_id"], f.get("vcodec"), f.get("acodec"), f.get("width"), f.get("height"), f.get("fps"), f.get("tbr"), f.get("dynamic_range"))
        whole = [f for f in e["formats"] if f.get("vcodec") is None]
        for f in whole[:1] + [f for f in e["formats"] if f.get("vcodec") == "none"][-1:]:
            look = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration,size:stream=codec_name,profile,width,height,avg_frame_rate,bit_rate,color_transfer", "-of", "json", f["url"]], capture_output=True, text=True)
            print("      ", f["format_id"], json.dumps(json.loads(look.stdout or "{}").get("streams")), json.loads(look.stdout or "{}").get("format"), look.stderr[:100])
        seen += 1
    if seen >= 9:
        break
    time.sleep(3)
