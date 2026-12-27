"""Development only. How much a picture grows when it's converted the way Encore does it."""
import json, os, subprocess, sys, time
tool = sys.argv[1]
for code in ["DhXkmilv2MU", "DhUFHRIBttP", "DhTF1cXBg-z", "DhQj9plu5-B", "DhbkAWBhE8C", "DhaoCObsXR2"]:
    run = subprocess.run([tool, "--ignore-config", "-q", "-f", "bv*[vcodec^=vp0]+ba", "-S", "res:1080", "--merge-output-format", "mp4", "-o", "in.%(ext)s", "--force-overwrites", "--print", "after_move:%(width)sx%(height)s %(duration)s", f"https://www.instagram.com/reel/{code}/"], capture_output=True, text=True)
    if not os.path.exists("in.mp4"):
        print(code, "nothing", run.stderr[-200:]); continue
    facts = json.loads(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=size,bit_rate,duration", "-of", "json", "in.mp4"], capture_output=True, text=True).stdout)["format"]
    kbps = float(facts["bit_rate"]) / 1000
    line = [code, run.stdout.strip(), f"{float(facts['duration']):.0f} s", f"{kbps:.0f} kbit/s"]
    for crf, times in [(20, 3), (21, 2.5), (22, 2.5)]:
        most = int(max(2500, kbps * times)); start = time.time()
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", "in.mp4", "-map", "0:V:0", "-map", "0:a?", "-c:v", "libx264", "-preset", "veryfast", "-crf", str(crf), "-pix_fmt", "yuv420p", "-maxrate", f"{most}k", "-bufsize", f"{most * 2}k", "-c:a", "copy", "out.mp4"], check=True)
        took = time.time() - start
        score = subprocess.run(["ffmpeg", "-v", "info", "-i", "out.mp4", "-i", "in.mp4", "-lavfi", "[0:v][1:v]ssim", "-f", "null", "-"], capture_output=True, text=True).stderr
        score = score.rsplit("All:", 1)[-1].split(" ")[0] if "All:" in score else "?"
        line.append(f"crf {crf} x{times}: {os.path.getsize('out.mp4') / float(facts['size']):.2f} times, ssim {score}, {took:.0f} s")
    print(" | ".join(line), flush=True)
    os.remove("in.mp4"); time.sleep(3)
