"""Development only. What the whole files hold, and what yt-dlp says when a post can't be had."""
import json, subprocess, sys, time

tool = sys.argv[1]


def ask(address, *more):
    start = time.time()
    run = subprocess.run([tool, "--ignore-config", "-J", "--flat-playlist", "--no-playlist", "--ignore-no-formats-error", *more, "--", address], capture_output=True, text=True)
    print("=====", address, *more, "exit", run.returncode, f"{time.time() - start:.1f} s")
    for line in run.stderr.splitlines():
        print("  !", line[:600])
    text = run.stdout.strip()
    return json.loads(text) if text and text != "null" else None


def look(name, address):
    start = time.time()
    run = subprocess.run(["ffprobe", "-v", "error", "-user_agent", "Mozilla/5.0", "-show_entries",
                          "format=duration,size,bit_rate,format_name:stream=codec_type,codec_name,codec_tag_string,profile,width,height,avg_frame_rate,bit_rate,channels,sample_rate,color_transfer,duration",
                          "-of", "json", address], capture_output=True, text=True)
    print("  ", name, f"{time.time() - start:.2f} s", json.dumps(json.loads(run.stdout or "{}")), run.stderr[:200])


for code in ["CDUMkliABpa", "Cop84x6u7CP", "DcTzcmqMn6B", "Chunk8-jurw", "aye83DjauH"]:
    answer = ask(f"https://www.instagram.com/reel/{code}/")
    if not answer:
        continue
    formats = answer.get("formats") or []
    for f in formats:
        print("     ", f["format_id"], f.get("vcodec"), f.get("acodec"), f.get("width"), f.get("height"), f.get("fps"), f.get("tbr"), f.get("dynamic_range"))
    whole = [f for f in formats if f.get("vcodec") is None]
    print("   whole files:", len(whole), "different:", len({f["url"] for f in whole}), "paths:", len({f["url"].split("?")[0] for f in whole}))
    if whole:
        look("whole", whole[0]["url"])
        look("last whole", whole[-1]["url"])
    sound = [f for f in formats if f.get("vcodec") == "none"]
    if sound:
        look("sound", sound[-1]["url"])
    pictures = [f for f in formats if (f.get("vcodec") or "none") != "none"]
    if pictures:
        look("picture", pictures[-1]["url"])
    time.sleep(3)

for address, more in [("https://www.instagram.com/reel/AAAAAAAAAAA/", []), ("https://www.instagram.com/p/9o6LshA7zy/", []), ("https://www.instagram.com/p/-Cmh1cukG2/", []),
                      ("https://www.instagram.com/nasa/", []), ("https://www.instagram.com/stories/nasa/3570766765028588805/", []), ("https://www.instagram.com/reels/audio/271328201351336/", []),
                      ("https://www.instagram.com/p/BQ0eAlwhDrw/?img_index=2", ["--playlist-items", "2"]), ("https://www.instagram.com/p/CBqLyO0lwk3Cu2_3hCSoGMTKUXy1a8xYAAAAAAA/", [])]:
    answer = ask(address, *more)
    if answer:
        print("   ", answer.get("_type"), answer.get("id"), answer.get("title"), "formats", len(answer.get("formats") or []),
              "entries", [(e.get("id"), e.get("playlist_index"), len(e.get("formats") or []), e.get("webpage_url")) for e in answer.get("entries") or [] if e])
    time.sleep(3)
