#!/usr/bin/env python3
"""Builds the made-up demo playlist used for App Store screenshots.

Usage: make_demo.py OUT_DIR BASE_URL
Writes OUT_DIR/demo.m3u, OUT_DIR/guide.xml (programmes around the current time), copies the artwork,
and expects the test videos in OUT_DIR/media (downloaded by the workflow). Everything is invented:
no real channels, films or logos appear in the screenshots.
"""
import datetime, json, os, random, shutil, sys

out, base = sys.argv[1], sys.argv[2].rstrip("/")
here = os.path.dirname(os.path.abspath(__file__))
cat = json.load(open(os.path.join(here, "catalogue.json")))
os.makedirs(out, exist_ok=True)
shutil.copytree(os.path.join(here, "art"), os.path.join(out, "art"), dirs_exist_ok=True)

LIVE = ["https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8",
        "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_ts/master.m3u8"]

lines = ["#EXTM3U"]
for i, (name, _ab, _c, group) in enumerate(cat["channels"]):
    lines.append(f'#EXTINF:-1 tvg-id="ch{i+1}" tvg-logo="{base}/art/channel-{i+1}.png" group-title="{group}",{name}')
    lines.append(LIVE[i % 2])
for i, (title, year, _c1, _c2) in enumerate(cat["movies"]):
    lines.append(f'#EXTINF:-1 tvg-logo="{base}/art/movie-{i+1}.png" group-title="Movies",{title} ({year})')
    lines.append(f"{base}/movie/movie-{i % 2 + 1}.mp4?v={i}")
episodes = [["Pilot", "The Relay", "Dead Air", "Static"], ["Arrivals", "Low Tide", "Lanterns"]]
for s, (title, _c1, _c2) in enumerate(cat["series"]):
    for e, ep in enumerate(episodes[s]):
        lines.append(f'#EXTINF:-1 tvg-logo="{base}/art/series-{s+1}.png" group-title="Series",{title} S01E{e+1:02d} {ep}')
        lines.append(f"{base}/series/episode-{e % 2 + 1}.mp4?s={s}&e={e}")
open(os.path.join(out, "demo.m3u"), "w").write("\n".join(lines) + "\n")

shows = {
    "News": ["Morning Briefing", "World Today", "Business Hour", "The Debate", "Evening News", "Late Edition"],
    "Sports": ["Matchday Live", "Goals of the Week", "Training Ground", "Race Weekend", "Sports Desk", "Classic Finals"],
    "Entertainment": ["Saturday Night Laughs", "The Big Quiz", "Feature Film", "Stand-Up Stage", "Behind the Scenes"],
    "Kids": ["Robo Pals", "Ocean Explorers", "Draw With Me", "Space Cadets", "Story Time"],
    "Documentaries": ["Planet Deep", "Wild Coasts", "How It's Built", "Ancient Skies", "Night Hunters"],
    "Music": ["Retro Countdown", "Live Sessions", "80s Anthems", "Chart Rewind", "Unplugged"],
    "Lifestyle": ["Kitchen Masters", "Weekend Bakes", "Garden Rescue", "Street Food Tour", "Home Makeover"],
}
random.seed(3)
now = datetime.datetime.now(datetime.timezone.utc).replace(second=0, microsecond=0)
start0 = now.replace(minute=0) - datetime.timedelta(hours=6)
fmt = lambda t: t.strftime("%Y%m%d%H%M%S +0000")
x = ['<?xml version="1.0" encoding="UTF-8"?>', "<tv>"]
for i, (name, _ab, _c, group) in enumerate(cat["channels"]):
    x.append(f'<channel id="ch{i+1}"><display-name>{name}</display-name></channel>')
for i, (name, _ab, _c, group) in enumerate(cat["channels"]):
    t = start0 + datetime.timedelta(minutes=15 * (i % 3))
    titles = shows[group]
    k = i
    while t < now + datetime.timedelta(hours=18):
        d = datetime.timedelta(minutes=random.choice([30, 45, 60, 60, 90]))
        title = titles[k % len(titles)]
        x.append(f'<programme start="{fmt(t)}" stop="{fmt(t + d)}" channel="ch{i+1}"><title>{title}</title>'
                 f"<desc>A brand-new episode of {title}, only on {name}.</desc></programme>")
        t += d
        k += 1
x.append("</tv>")
open(os.path.join(out, "guide.xml"), "w").write("\n".join(x) + "\n")
print("demo ready:", base + "/demo.m3u")
