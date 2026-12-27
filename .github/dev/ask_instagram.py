"""Development only. Asks yt-dlp about public posts and prints what comes back, without the long addresses."""
import json, subprocess, sys, time, urllib.parse

tool = sys.argv[1]
posts = ["https://www.instagram.com/reel/Chunk8-jurw/", "https://instagram.com/p/aye83DjauH/", "https://www.instagram.com/p/BQ0eAlwhDrw/",
         "https://www.instagram.com/tv/BkfuX9UB-eK/", "https://www.instagram.com/reel/CDUMkliABpa/", "https://www.instagram.com/reels/Cop84x6u7CP/"]


def host(address):
    parts = urllib.parse.urlparse(address or "")
    return f"{parts.netloc} {parts.path[-18:]}"


def tell(info, indent="  "):
    print(indent, {k: (v if len(str(v)) < 160 else str(v)[:160] + "…") for k, v in info.items()
                   if k in ("id", "title", "description", "channel", "uploader", "uploader_id", "duration", "webpage_url", "original_url", "extractor_key", "_type",
                            "playlist_index", "timestamp", "like_count", "comment_count", "view_count", "width", "height", "ext", "live_status", "availability")})
    print(indent, "keys", sorted(info))
    print(indent, "thumbnail", host(info.get("thumbnail")), "of", len(info.get("thumbnails") or []))
    for f in info.get("formats") or []:
        print(indent, "   ", {k: f.get(k) for k in ("format_id", "ext", "protocol", "vcodec", "acodec", "width", "height", "fps", "tbr", "vbr", "abr", "filesize", "filesize_approx",
                                                       "format_note", "dynamic_range", "container", "video_ext", "audio_ext")}, host(f.get("url")))


for post in posts:
    start = time.time()
    run = subprocess.run([tool, "--ignore-config", "-J", "--flat-playlist", "--no-playlist", "--ignore-no-formats-error", "--", post], capture_output=True, text=True)
    print("=====", post, "exit", run.returncode, f"{time.time() - start:.1f} s")
    for line in run.stderr.splitlines():
        print("  !", line[:400])
    if not run.stdout.strip() or run.stdout.strip() == "null":
        continue
    answer = json.loads(run.stdout)
    tell(answer)
    for entry in answer.get("entries") or []:
        print("   -- entry")
        tell(entry, "     ")
    time.sleep(4)
