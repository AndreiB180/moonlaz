"""Opens the page in a browser without a window, uses it, and checks what it shows. Run it
at the top of the repository, after viewer/build.py:

    pip install playwright==1.66.1 pillow==13.0.0
    playwright install --only-shell chromium
    python viewer/check.py [address]

Without an address, the page in _build/viewer is checked. Two pictures of it are left in
_build. The variable CHROMIUM can name another program to use than Playwright's.
"""

import base64
import functools
import http.server
import io
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import threading

from PIL import Image
from playwright.sync_api import expect, sync_playwright

SAMPLE = pathlib.Path("viewer/data/grand-teton-river.laz")
BACKGROUND = (0x20, 0x23, 0x26)
COMPUTER = dict(viewport={"width": 1280, "height": 800}, locale="en-US")
PHONE = dict(viewport={"width": 390, "height": 844}, device_scale_factor=3, is_mobile=True,
             has_touch=True, locale="zh-CN")


def printed():
    """What examples/info prints about the sample: number of points, format, extent and
    classes."""
    text = subprocess.run(["moon", "run", "--release", "examples/info", SAMPLE],
                          check=True, capture_output=True, text=True).stdout
    return (
        *map(int, re.search(r"(\d+) points of format (\d+)", text).groups()),
        {axis: (float(low), float(high))
         for axis, low, high in re.findall(r"^(\w) from (\S+) to (\S+)$", text, re.M)},
        {int(code): int(count)
         for code, count in re.findall(r"^class (\d+) .*: (\d+)$", text, re.M)},
    )


def shown(page):
    """The same from the page."""
    def table(name):
        return page.locator(f"#{name} tr").evaluate_all(
            "rows => rows.map(row => [...row.cells].map(cell => cell.textContent))")

    def number(text):
        return float(text.replace(",", ""))

    points, form, _ = table("facts")
    return (
        number(points[1]), number(form[1]),
        {axis.lower(): (number(low), number(high)) for axis, low, high in table("extent")[1:]},
        {number(code): number(count) for _, code, count in table("classes")[1:]},
    )


def colors(page):
    """The colors on the canvas but for the background, and how many pixels have them."""
    # what has been changed is drawn with the next frame
    page.evaluate("new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)))")
    image = Image.open(io.BytesIO(page.locator("#picture").screenshot())).convert("RGB")
    found = {color: count for count, color in image.getcolors(image.width * image.height)}
    del found[BACKGROUND]
    return found


def check_changes(page, name, action):
    before = colors(page)
    action()
    after = colors(page)
    assert after and after != before, f"{name}: the picture stays the same"


def check_sample(page, expected):
    page.locator("#sample").click()
    page.locator("#panel").wait_for()
    assert shown(page) == expected, f"{shown(page)} instead of {expected}"
    # a scale with many colors for the height
    height = colors(page)
    assert len(height) > 100 and sum(height.values()) > 1000, "no points in the picture"
    # for the classes, the colors of the list
    page.locator("#modes input").nth(1).check()
    classes = colors(page)
    listed = page.locator(".swatch").evaluate_all(
        "all => all.map(one => getComputedStyle(one).backgroundColor.match(/\\d+/g).map(Number))")
    assert len(listed) == len(expected[-1])
    for color in map(tuple, listed):
        assert classes.get(color, 0) > 100 > height.get(color, 0), f"no points in {color}"
    check_changes(page, "intensity", page.locator("#modes input").nth(2).check)
    page.locator("#modes input").nth(0).check()
    assert colors(page) == height, "not the same picture again"


def drop(page, name, data):
    """Drops a file onto the page."""
    page.evaluate(
        """([name, text]) => {
            const bytes = Uint8Array.from(atob(text), (byte) => byte.charCodeAt(0));
            const dataTransfer = new DataTransfer();
            dataTransfer.items.add(new File([bytes], name));
            document.body.dispatchEvent(new DragEvent("drop", { dataTransfer, bubbles: true }));
        }""",
        [name, base64.b64encode(data).decode()],
    )


def check_files(page, expected):
    sample = SAMPLE.read_bytes()
    notice = page.locator("#notice p")
    for name, data, problem in [
        ("picture.png", b"\x89PNG\r\n", "This is not a LAS or LAZ file."),
        ("nothing.laz", b"", "This is not a LAS or LAZ file."),
        ("incomplete.laz", sample[:20000], "This file is damaged or incomplete."),
    ]:
        drop(page, name, data)
        expect(notice).to_have_text(problem)
        expect(page.locator("#panel")).to_be_hidden()
    with tempfile.TemporaryDirectory() as folder:
        large = pathlib.Path(folder, "large.laz")
        with large.open("wb") as file:
            file.truncate(2**31)  # needs no space on the disk
        page.set_input_files("#file", large)
        expect(notice).to_have_text("This file has 2.0 GB. Only files below 2 GB can be opened.")
    # after all this, the page still works
    drop(page, "local.laz", sample)
    expect(page.locator("#name")).to_have_text("local.laz")
    page.locator("#panel").wait_for()
    assert shown(page) == expected


def check_mouse(page):
    def drag(button):
        page.mouse.move(400, 400)
        page.mouse.down(button=button)
        page.mouse.move(500, 440, steps=4)
        page.mouse.up(button=button)

    check_changes(page, "turning", lambda: drag("left"))
    check_changes(page, "moving", lambda: drag("right"))
    check_changes(page, "wheel", lambda: page.mouse.wheel(0, -300))


def check_fingers(page):
    session = page.context.new_cdp_session(page)

    def touch(*steps):
        """Each step is a list with the positions of the fingers."""
        kinds = ["touchStart"] + ["touchMove"] * (len(steps) - 1) + ["touchEnd"]
        for kind, positions in zip(kinds, [*steps, []]):
            points = [{"id": id, "x": x, "y": y} for id, (x, y) in enumerate(positions)]
            session.send("Input.dispatchTouchEvent", {"type": kind, "touchPoints": points})

    check_changes(page, "one finger",
                  lambda: touch([(200, 450)], [(200, 400)], [(210, 300)], [(220, 200)]))
    assert page.evaluate("scrollY") == 0, "the page moves together with the points"
    check_changes(page, "two fingers",
                  lambda: touch([(150, 300), (250, 300)], [(120, 310), (280, 310)],
                                [(100, 320), (300, 320)]))
    assert page.evaluate("document.documentElement.scrollWidth") == 390, "too wide for a phone"


def check(browser, address, expected, device, picture):
    page = browser.new_context(**device).new_page()
    errors, requests = [], []
    page.on("console", lambda message: message.type == "error" and errors.append(message.text))
    page.on("pageerror", lambda error: errors.append(error))
    page.on("request", lambda request: requests.append(request))
    page.goto(address)
    # the sample is open from the start
    page.locator("#panel").wait_for()
    assert page.locator("#name").text_content() == SAMPLE.name and shown(page) == expected
    check_sample(page, expected)
    page.screenshot(path=picture)
    if device is PHONE:
        expect(page.locator("#sample")).to_have_text("打开示例")
        expect(page.locator("#classes")).to_contain_text("地面")
        check_fingers(page)
    else:
        check_mouse(page)
        page.locator("#language").click()
        expect(page.locator("#classes")).to_contain_text("地面")
        page.locator("#language").click()
        expect(page.locator("#classes")).to_contain_text("Ground")
        opened = len(requests)
        check_files(page, expected)
        # local files are read by the worker, which is loaded once more for each of them
        assert {request.url for request in requests[opened:]} <= {
            address + "worker.js", address + "moonlaz.js"}
    assert address + SAMPLE.name in {request.url for request in requests}
    assert all(request.url.startswith(address) and request.method == "GET"
               for request in requests), "something is sent or comes from somewhere else"
    assert not errors, errors


class Handler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *_):
        pass


expected = printed()
if len(sys.argv) > 1:
    address = sys.argv[1]
else:
    server = http.server.ThreadingHTTPServer(
        ("127.0.0.1", 0), functools.partial(Handler, directory="_build/viewer"))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    address = f"http://127.0.0.1:{server.server_port}/"
with sync_playwright() as playwright:
    browser = playwright.chromium.launch(
        executable_path=os.environ.get("CHROMIUM"),
        # draws on the processor, as there may be no graphics card
        args=["--use-angle=swiftshader", "--enable-unsafe-swiftshader"])
    print(f"{address} in Chromium {browser.version}")
    for name, device in ("computer", COMPUTER), ("phone", PHONE):
        check(browser, address, expected, device, f"_build/viewer-{name}.png")
        print(f"{name}: shows what examples/info prints, draws the points and moves them")
    print("files that cannot be opened are explained, nothing is sent anywhere")
