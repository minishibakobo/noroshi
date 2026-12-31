# The page of web/ in WebKit, which is what Safari is made of, with a camera and a microphone that
# WebKit itself imitates:  /usr/bin/python3.12 test/webkit.py DIR [PICTURES]
# DIR is build/web. Needs WebKitGTK 4.1 with its GObject introspection, and a display such as xvfb-run
# gives. It sees whether a page still draws while it works, which Chromium does not tell of Safari. It is
# not Safari on a phone: its camera and its sound are other ones.
import http.server
import json
import os
import sys
import threading

import gi
gi.require_version("Gtk", "3.0")
gi.require_version("WebKit2", "4.1")
from gi.repository import GLib, Gtk, WebKit2

DIR = os.path.abspath(sys.argv[1])
PICTURES = sys.argv[2] if len(sys.argv) > 2 else None
BEGIN = """
const wait = (ms) => new Promise((done) => setTimeout(done, ms));
const text = (id) => document.getElementById(id).textContent;
const to = (mode, tab) => { document.querySelector(`nav [data-mode=${mode}]`).click(); document.querySelector(`nav [data-tab=${tab}]`).click(); };
for (let i = 0; i < 100 && !document.body.classList.contains("ready"); i++) await wait(100);
let drawn = 0;
const count = () => { drawn++; requestAnimationFrame(count); };
count();
"""
END = "return JSON.stringify(out);"
PAGES = [
    ("QR codes:", "reads a code inside the page", """
to("codes", "send");
document.getElementById("code-inside").click();
document.getElementById("send").click();
await wait(1500);
const out = { arrived: text("code-arrived"), problem: text("problem") };
""", lambda out: out["arrived"] == "1" and out["problem"] == ""),
    ("QR codes:", "takes each of three lines once, while they are shown again and again", """
to("codes", "send");
document.getElementById("code-inside").click();
document.getElementById("lines").click();
document.getElementById("text").value = "a\\nb\\na";
document.getElementById("speed").value = "8";
document.getElementById("send").click();
await wait(4000);
const out = { arrived: text("code-arrived"), seen: Number(text("seen")), missing: text("missing"), problem: text("problem") };
""", lambda out: out["arrived"] == "3" and out["seen"] > 9 and out["missing"] == "" and out["problem"] == ""),
    ("QR codes:", "draws, and looks at pictures of the camera, while the camera is on", """
to("codes", "receive");
document.getElementById("look").click();
await wait(1500);
drawn = 0;
const before = Number(text("seen"));
await wait(3000);
const out = { drawn, seen: Number(text("seen")) - before, camera: text("camera"), problem: text("problem"),
  hidden: document.getElementById("view").hidden };
""", lambda out: out["drawn"] > 30 and 20 < out["seen"] < 200 and out["problem"] == "" and not out["hidden"]),
    ("sound:", "draws, and hears, while the microphone is on", """
document.getElementById("quiet").click();
to("sound", "receive");
document.getElementById("listen").click();
await wait(1500);
drawn = 0;
await wait(3000);
const out = { drawn, speed: text("busy"), microphone: text("microphone"), problem: text("problem"), strengths: text("mark-told") };
""", lambda out: out["drawn"] > 30 and out["speed"] != "" and out["problem"] == ""),
]


class Quiet(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args):
        super().__init__(*args, directory=DIR)

    def log_message(self, *args):
        pass


server = http.server.ThreadingHTTPServer(("localhost", 0), Quiet)
threading.Thread(target=server.serve_forever, daemon=True).start()


def run(script):
    """What +script+ returns in the page, or None if it does not come back within 30 seconds."""
    window = Gtk.OffscreenWindow() if os.environ.get("OFFSCREEN") else Gtk.Window()
    window.set_default_size(390, 1000)
    view = WebKit2.WebView()
    settings = view.get_settings()
    settings.set_property("enable-media-stream", True)
    settings.set_property("enable-mock-capture-devices", True)
    settings.set_property("media-playback-requires-user-gesture", False)
    result = []

    def allow(_, request):
        request.allow()
        return True

    def finish(_, task):
        try:
            result.append(json.loads(view.call_async_javascript_function_finish(task).to_string()))
        except GLib.Error as error:
            result.append({"error": str(error)})
        if not PICTURES:
            return Gtk.main_quit()
        view.get_snapshot(WebKit2.SnapshotRegion.VISIBLE, WebKit2.SnapshotOptions.NONE, None, picture)

    def picture(_, task):
        view.get_snapshot_finish(task).write_to_png(f"{PICTURES}/webkit-{len(done)}.png")
        Gtk.main_quit()

    def loaded(_, event):
        if event == WebKit2.LoadEvent.FINISHED:
            view.call_async_javascript_function(BEGIN + script + END, -1, None, None, None, None, finish)

    view.connect("permission-request", allow)
    view.connect("load-changed", loaded)
    window.add(view)
    window.show_all()
    view.load_uri(f"http://localhost:{server.server_port}/index.html")
    timer = GLib.timeout_add_seconds(30, Gtk.main_quit)
    Gtk.main()
    if result:
        GLib.source_remove(timer)
    window.destroy()
    return result[0] if result else None


done = []
print(f"WebKit {WebKit2.get_major_version()}.{WebKit2.get_minor_version()}.{WebKit2.get_micro_version()}")
for page, name, script, right in PAGES:
    out = run(script)
    fine = out is not None and "error" not in out and right(out)
    done.append(fine)
    print(f"{'ok' if fine else 'FAILED'}  {page} {name}\n    {json.dumps(out, ensure_ascii=False) if out else 'the page does not come back'}", flush=True)
# without the clean end of WebKit, which waits for its processes
sys.stdout.flush()
os._exit(0 if all(done) else 1)
