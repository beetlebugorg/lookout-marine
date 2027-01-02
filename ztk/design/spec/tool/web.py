#!/usr/bin/env python3
"""Makes the pages of the design, which a browser can open from the folder:
    ZTK=ztk tool/web.py FOLDER            measures each screen on each device, and makes the pages
    ZTK=ztk tool/web.py FOLDER --pages    only the pages again, from what the last run measured
It needs Python with Pillow. FOLDER/index.html is the first page."""
import concurrent.futures as together, hashlib, html, json, os, pathlib, re, shutil, subprocess, sys
from PIL import Image

HERE = pathlib.Path(__file__).resolve().parent
SPEC, REPO = HERE.parent, HERE.parents[3]
FONTS = REPO / "docs/static/kit/fonts"
GUIDE = "https://beetlebug.org/lookout-marine/user-guide/getting-started/"
# The order, the address, and the name of each page. A file that is not here comes after them.
PAGES = {"boat-bar": ("bars", "The two bars"), "scale": ("scale", "Scale"), "charts": ("charts", "Charts")}
KINDS = {"action": "Button on a card", "head": "Top of the page", "item": "Row", "strip": "Row below a bar", "hang": "Rows below a bar",
         "tag": "Word on a bar", "mark": "Cross on the chart", "float": "Buttons over the chart", "frame": "Detail"}
T = html.escape


def stop(why):
    sys.exit(f"FAIL  {why}")


# The measures, taken by web.tcl on real controls of ztk

def run(file, out, size=""):
    ztk = os.environ.get("ZTK", "ztk")
    done = subprocess.run([ztk, "--headless", "--scale", "2", "--allow", "file,exec,channels,env", str(HERE / "web.tcl"), str(file), str(out), *([size] if size else [])],
                          cwd=SPEC, capture_output=True, text=True)
    lines = done.stdout.splitlines()
    if done.returncode or any(l.startswith("FAIL") for l in lines):
        stop(f"{file.name} {size}\n" + "\n".join([l for l in lines if not l.startswith("pass")][:20]) + done.stderr[-2000:])
    return sum(l.startswith("pass") for l in lines)


def measure(raw, screens):
    """Runs all of it, four at a time, and keeps how many rules passed."""
    raw.mkdir(parents=True, exist_ok=True)
    passed = {"look": run(SPEC / "look.spec", raw)}
    jobs = []
    for s in screens:
        run(s, raw)
        jobs += [(s, z["name"]) for z in load(raw / f"{s.stem}.json")["sizes"]]
    jobs += [(raw / f"{n}.spec", hand) for n in ("buttons", "rows", "over") for hand in ("mouse", "finger")]
    with together.ThreadPoolExecutor(4) as pool:
        for (file, size), n in zip(jobs, pool.map(lambda j: run(j[0], raw, j[1]), jobs)):
            passed[file.stem] = passed.get(file.stem, 0) + n
            print(f"pass  {file.stem}, {size}: {n}")
    (raw / "passed.json").write_text(json.dumps(passed))


def load(file):
    return json.loads(file.read_text(encoding="utf-8"))


# The pictures. The same picture is there once, because its name comes from what it shows.

def small(job):
    file, folder = job
    with Image.open(file) as im:
        im = Image.frombytes("RGBa", im.size, im.convert("RGBA").tobytes()).convert("RGBA")   # ztk writes the colors times the alpha
    name = hashlib.sha256(repr(im.size).encode() + im.tobytes()).hexdigest()[:16] + ".webp"
    if not (folder / name).exists():
        half = folder / f"{name}.{os.getpid()}"
        im.save(half, "WEBP", lossless=True, method=3)
        half.rename(folder / name)
    return str(file), name


def pictures(raw, out):
    out.mkdir(parents=True, exist_ok=True)
    with together.ProcessPoolExecutor(4) as pool:
        return {pathlib.Path(k).name: v for k, v in pool.map(small, [(f, out) for f in sorted((raw / "shots").glob("*.png"))], chunksize=8)}


# The pages

def made_from():
    def git(*a):
        return subprocess.run(["git", "-C", str(SPEC), *a], capture_output=True, text=True).stdout.strip()
    commit, _, day = git("log", "-1", "--format=%h %cd", "--date=format:%-d %B %Y").partition(" ")
    if not commit:
        return "a folder without a version"
    return f"version {commit} of {day}" + (", with changes since then" if git("status", "--porcelain", ".") else "")


def words(text):
    """A sentence of a .spec file, with its full stop."""
    return T(text if text[-1:] in ".?!:…" else text + ".")


def table(head, rows, kind=""):
    cells = lambda tag, row: "".join(f"<{tag}>{c}</{tag}>" for c in row)
    return f'<div class="scroll"><table class="{kind}"><thead><tr>{cells("th", head)}</tr></thead><tbody>' + "".join(f"<tr>{cells('td', r)}</tr>" for r in rows) + "</tbody></table></div>"


def picture(shot, name, scheme, cls="mini"):
    """A picture with the chart behind it, as the browser puts it together."""
    w, h = shot["w"], shot["h"]
    return (f'<span class="{cls} {scheme}" style="--w:{w};--h:{h}"><img class="map" src="img/map-{scheme}.webp" alt=""><img class="shot" src="img/{shot["f"][scheme == "night"]}" width="{w}" height="{h}" alt="{T(name)}">'
            + (f'<svg viewBox="0 0 {w} {h}" aria-hidden="true">{shot["o"][scheme == "night"]}</svg>' if shot["o"][0] else "") + "</span>")


class Site:
    def __init__(self, out, nav):
        self.out, self.nav, self.version = out, nav, made_from()

    def page(self, slug, title, lead, body, state="", script=""):
        nav = "".join(f'<a href="{s}.html"{" aria-current=\"page\"" if s == slug else ""}>{T(t)}</a>' for s, t in self.nav)
        box = ("" if slug == "check" else f'''<div class="warn"><b>This is a plan, not the app of today</b>
<p>It shows how we want {"this screen" if state else "the app"} to look. Your Lookout can look different, and some of it is not built yet. To learn how to use Lookout, read the <a href="{GUIDE}">user guide</a>.</p></div>''')
        (self.out / f"{slug}.html").write_text(f'''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{T(title)} - {"Lookout Marine" if slug == "index" else "Design of the app"}</title>
<link rel="stylesheet" href="pages.css">
<script>try {{ const t = localStorage.getItem("theme"); if (t) document.documentElement.dataset.theme = t }} catch {{}}</script>
</head>
<body>
<a class="skip-link" href="#main">Skip to the page</a>
<header class="wrap"><nav class="parts" aria-label="Design of the app">{nav}</nav></header>
<main class="wrap" id="main">
<h1>{T(title)}</h1>
<p class="lead">{lead}</p>
{box}
{f'<p class="state">{state}</p>' if state else ""}
{body}
</main>
<footer class="wrap"><p>Made from {T(self.version)}. The chart in the pictures is the NOAA chart US5MD1MC. It is not for navigation. The boat, the ships, and all numbers are made up.</p><button id="theme" type="button" hidden>Light or dark</button></footer>
<script src="pages.js"></script>
{script}
</body>
</html>
''', encoding="utf-8")


def plain_over(text):
    """The device over a picture. Its round corners take the color of the page, and not white."""
    return text.replace("fill='#fff' fill-rule", "class='edge' fill-rule").replace("px I;", "px Inter;")


def screen_data(raw, stem, img, look):
    """What screen.js needs. Day and night have the same parts, so they are there once."""
    d = load(raw / f"{stem}.json")
    shots = {}
    for z in d["sizes"]:
        for m in load(raw / f"{stem}-{z['name']}.json"):
            key = f"{z['name']}/{m['moment']}" + ("/all" if m["tall"] else "")
            s = {"w": m["w"], "h": m["h"], "b": m["boxes"], "t": m["texts"]}
            old = shots.setdefault(key, {**s, "o": ["", ""], "f": ["", ""]})
            if any(old[k] != s[k] for k in s):
                stop(f"{stem}: {key} has other parts at night than by day, and the pages show them once")
            night = m["scheme"] == "night"
            old["o"][night], old["f"][night] = plain_over(m["over"]), img[pathlib.Path(m["file"]).name]
    return {"name": d["name"], "sizes": [{k: z[k] for k in ("name", "title", "w", "h", "hand")} for z in d["sizes"]], "moments": d["moments"],
            "styles": {n: f"{size} / {weight}" for n, size, weight, line, _ in look["text"]}, "kinds": KINDS, "shots": shots}, d


VIEWER = '''<noscript><p class="warn">The pictures need JavaScript. The tables below do not.</p></noscript>
<section id="viewer" hidden aria-label="The pictures, with their measures">
<form class="choose" id="choose">
<label class="field">Device<select name="device"></select></label>
<div class="field moment"><label for="moment">Moment</label><span><button type="button" id="before" aria-label="Previous moment">←</button><select name="moment" id="moment"></select><button type="button" id="after" aria-label="Next moment">→</button></span></div>
<fieldset><legend>Light</legend><span class="chips"><label class="chip"><input type="radio" name="light" value="day"><span>Day</span></label><label class="chip"><input type="radio" name="light" value="night"><span>Dusk and Night</span></label></span></fieldset>
<fieldset><legend>Size</legend><span class="chips"><label class="chip"><input type="radio" name="zoom" value="fit"><span>Fit</span></label><label class="chip"><input type="radio" name="zoom" value="real"><span>Real</span></label></span></fieldset>
<label class="check" id="whole" hidden><input type="checkbox" name="whole"> Show the whole page, also the part that you would scroll to</label>
<button type="button" id="copy">Copy a link to this view</button>
</form>
<p id="said" class="said" role="status"></p>
<div class="view"><div class="stage" id="stage"></div>
<div class="side"><div id="part" aria-live="polite"></div>
<h2 class="small">All parts</h2><div class="scroll list"><table><thead><tr><th>Part</th><th>From left</th><th>From top</th><th>Width</th><th>Height</th></tr></thead><tbody id="parts"></tbody></table></div></div></div>
<h2 id="in-moments">This device in each moment</h2><ul class="minis" id="each-moment"></ul>
<h2 id="on-devices">This moment on each device</h2><ul class="minis" id="each-device"></ul>
</section>'''


def make(out, raw, screens):
    site = out
    (site / "data").mkdir(parents=True, exist_ok=True); (site / "fonts").mkdir(exist_ok=True)
    img = pictures(raw, site / "img")
    for f in (HERE / "web").iterdir():
        shutil.copy(f, site / f.name)
    for f in ("Inter-Regular.ttf", "Inter-Bold.ttf", "LICENSE-Inter.txt"):
        shutil.copy(FONTS / f, site / "fonts" / f)
    for m in ("day", "night"):
        shutil.copy(SPEC / f"pictures/map-{m}.webp", site / f"img/map-{m}.webp")
    look, passed = load(raw / "look.json"), load(raw / "passed.json")
    order = sorted(screens, key=lambda s: (list(PAGES).index(s.stem) if s.stem in PAGES else len(PAGES), s.stem))
    name = lambda s: PAGES.get(s.stem) or (s.stem, load(raw / f"{s.stem}.json")["name"])
    pages = Site(site, [("index", "Design of the app"), ("look", "Colors and text"), *map(name, order), ("check", "How it is checked")])
    cards = []
    for s in order:
        slug, title = name(s)
        data, d = screen_data(raw, s.stem, img, look)
        if not d["state"]:
            stop(f'{s.name}: write a line "state" below "screen", such as state "Planned. Not in Lookout yet."')
        (site / f"data/{slug}.js").write_text("window.SCREEN = " + json.dumps(data, ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/") + "\n", encoding="utf-8")
        first, _, rest = d["state"].partition(". ")
        state = f"<b>{T(first.rstrip('.'))}.</b> {T(rest)}".rstrip()
        tables = "".join(f"<h3>{T(t['title'])}</h3>" + table(map(T, t["rows"][0]), [[T(row[0]), *map(words, row[1:])] for row in t["rows"][1:]], "words") for t in d["tables"])
        pages.page(slug, title, words(d["for"]), VIEWER + (f"<h2>In words</h2>{tables}" if tables else ""), state, f'<script src="data/{slug}.js"></script><script src="screen.js"></script>')
        # The picture of the card: a phone if there is one, as it opens
        size = next((z["name"] for z in d["sizes"] if z["name"] == "desktop"), d["sizes"][0]["name"])
        moment = next((m["name"] for m in d["moments"] if m["name"] == "open"), d["moments"][0]["name"])
        cards.append(f'<li><a href="{slug}.html">{picture(data["shots"][f"{size}/{moment}"], "", "day")}<span class="in"><b>{T(title)}</b><span>{state}</span>'
                     f'<small>{len(d["sizes"])} devices, {len(d["moments"])} moments</small></span></a></li>')
    pages.page("index", "Design of the app", "Here you see how each screen of Lookout should look: on a phone, a tablet, and a computer, by day and by night. Choose a screen to see its parts and their measures. Most of this is a plan, and each page says what is already built.",
               f'<p class="after">If you write a plugin, begin with <a href="look.html">Colors and text</a>. Your window then fits the rest of the app.</p><h2>Screens</h2><ul class="cards">{"".join(cards)}</ul>')
    pages.page("look", "Colors and text", "Each screen takes its colors, its text sizes, and its spaces from here, by name. All lengths are in points, so they are the same on each device.", look_page(raw, look, img))
    pages.page("check", "How it is checked", "The pictures show real buttons and rows. A program places and measures them, and it stops if one of the rules below is broken.", check_page(look, passed, [(s, *name(s)) for s in order]))
    return passed


def look_page(raw, look, img):
    color = {c[0]: c for c in look["colors"]}
    swatch = lambda value: f'<span class="swatch"><i style="background:{value}"></i><code>{value}</code></span>'
    same = all(c[2] == c[3] for c in look["colors"])
    light = ["Day", "Dusk and Night"] if same else ["Day", "Dusk", "Night"]
    pick = lambda c, at: [c[at], *c[at + 1 + same:at + 3]]
    body = "<h2>Colors</h2>" + table(["Name", *light, "For"], [[f"<b>{T(c[0])}</b>", *map(swatch, pick(c, 1)), words(c[4])] for c in look["colors"]], "colors")
    pair = lambda a, b, at: f'<span class="pair" style="color:{color[a][at]};background:{color[b][at]}">{{}}</span>'
    at = [1, 3] if same else [1, 2, 3]
    body += "<h2>Contrast</h2><p>The bigger the number, the easier it is to read. Words need at least 4.5, and the edge of a part needs at least 3.</p>"
    body += table(["Color", "On", "At least", *light, "Why"], [[T(a), T(b), T(least), *(pair(a, b, i).format(T(n[i - 1])) for i in at), words(why)] for a, b, least, *n, why in look["contrast"]])
    body += "<h2>Text</h2><p>The font is Inter.</p>" + table(["Name", "Size", "Weight", "Line", "Sample", "For"], [[f"<b>{T(n)}</b>", size, weight, line, f'<span style="font-size:{size}px;line-height:{line}px;font-weight:{weight}">Harbor 1:25,000</span>', words(why)] for n, size, weight, line, why in look["text"]])
    body += "<h2>Sizes and spaces</h2><p>A finger needs more room than a mouse.</p>" + table(["Name", "Mouse", "Finger", "For"], [[f"<b>{T(n)}</b>", a, b, words(why)] for n, a, b, why in look["sizes"]], "sizes")
    body += "<h2>Controls</h2><dl class=\"facts\">" + "".join(f"<dt>{T(n.capitalize())}</dt><dd>{words(why)}</dd>" for n, why in look["controls"]) + "</dl>"
    for stem, title, text in (("buttons", "Buttons", "From the top: at rest, with the pointer on it, pressed, selected with the keyboard, chosen, an alarm, and off."), ("rows", "Rows", "What a row on a card can have at its right end."), ("over", "Over the chart", "A window that opens from a button, a pop-up, and a message.")):
        body += f'<h3 class="group">{title}</h3><p>{text}</p><div class="shots {stem}">'
        for hand in ("mouse", "finger"):
            # A picture that is longer than its window is there in full
            for m in {m["scheme"]: m for m in sorted(load(raw / f"{stem}-{hand}.json"), key=lambda m: m["tall"])}.values():
                night = m["scheme"] == "night"
                shot = {"w": m["w"], "h": m["h"], "f": [img[pathlib.Path(m["file"]).name]] * 2, "o": ["", ""]}
                label = f'{"Dusk and Night" if night else "Day"}, for a {hand}'
                body += f'<figure>{picture(shot, title + ", " + label, m["scheme"], "mini" if stem == "over" else "mini bare")}<figcaption>{label}</figcaption></figure>'
        body += "</div>"
    head = [h if h != "Why" else "The reason" for h in look["differ"][0]] if look["differ"] and look["differ"][0][0] in ("Ember", "") else ["What", "Ember", "Lookout", "The reason"]
    body += "<h2>Lookout and Ember</h2><p>Lookout is made with ztk, and Ember is the look that ztk brings. This table shows where Lookout differs.</p>" + table(head, [[f"<b>{T(r[0])}</b>", *map(T, r[1:])] for r in look["differ"]], "words")
    return body


def check_page(look, passed, screens):
    rules = [("Contrast", "Each pair of colors on the page Colors and text has its contrast, by day, at dusk, and at night."),
             ("Same as the file", "Each button and row has the place and the size that the design file gives."),
             ("On one line", "The words of one row are on one line, or on one of the two lines of a bar with two. No word is cut, except a long name of a chart, which ends with three dots."),
             ("Clear of the edge", "No button, number, or word of a bar is under the notch, under the clock, or in a round corner."),
             ("Nothing covers", "Nothing is outside the window, no part covers the one beside it, and no text runs into a button."),
             ("Easy to press", "For a finger, each button is at least 44 wide and 44 high."),
             ("Nothing jumps", "A button with a fixed width is at the same place in each moment, within 4 points.")]
    marks = [("red", "Red", "The width and the height of the part."), ("green", "Green", "The free space from the part to the next one, or to the edge around it."),
             ("violet", "Violet", "The line that the letters stand on, with the size and the weight of the text: 16 / 600 is 16 points high, and 600 is semibold.")]
    rows = [[f'<a href="{slug}.html">{T(title)}</a>', str(passed[s.stem])] for s, slug, title in screens]
    rows += [['<a href="look.html">Colors and text</a>', str(sum(passed[k] for k in ("look", "buttons", "rows", "over")))], ["<b>Together</b>", f"<b>{sum(passed.values())}</b>"]]
    return ("<h2>How to read the measures</h2><p>Press a part of a picture, or its name in the list beside it. All lengths are in points, and not in the pixels of the screen.</p><dl class=\"facts\">"
            + "".join(f'<dt><i class="key {c}"></i>{n}</dt><dd>{t}</dd>' for c, n, t in marks)
            + "</dl><h2>The rules</h2><dl class=\"facts\">" + "".join(f"<dt>{a}</dt><dd>{b}</dd>" for a, b in rules)
            + "</dl><h2>What was checked</h2><p>Each device was checked in each moment, by day and at night. All of it passed, or these pages would not be there.</p>" + table(["Page", "Checks that passed"], rows, "numbers")
            + "<h2>What was not checked</h2><p>No real phone or tablet was used. The notch, the clock, and the round corners are drawn from the measures of the devices. Nobody has tried these screens on a boat.</p>")


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if a != "--pages"]
    if len(args) != 1:
        sys.exit(__doc__)
    out = pathlib.Path(args[0]).resolve()
    raw = out / "measured"
    screens = [f for f in sorted(SPEC.glob("*.spec")) if f.stem != "look"]
    if "--pages" not in sys.argv:
        measure(raw, screens)
    passed = make(out, raw, screens)
    print(f"pass  {sum(passed.values())} checks. Open {out / 'index.html'}")
