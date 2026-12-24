# Viewer

The page at <https://andreib180.github.io/moonlaz/>. It opens LAS and LAZ files in the
browser. A worker decompresses them with this library, so that the page stays usable, and
WebGL draws the points. The page has no server that could receive files. If a file has
more than 1000000 points, or 400000 on phones and tablets, only so many are drawn. The
numbers next to the picture are always those of all points.

    moon update
    python viewer/build.py
    python -m http.server --directory _build/viewer

puts the page together and serves it at <http://localhost:8000>. `viewer/check.py` uses it
in a browser without a window, compares its numbers with those of `examples/info` and
looks for the points in the picture. The workflow `viewer.yml` runs this for each change and
publishes the page from the main branch.

| Directory | Contents |
| --- | --- |
| `cloud` | reads a file; extent, classes, thinning, colors |
| `camera` | from where the points are seen; what the mouse and fingers do |
| `text` | everything the page says, in English and Chinese |
| `app` | the functions for JavaScript |
| `web` | the page itself: events, the worker, the calls of WebGL |
| `data` | the points that the page shows at the start |

The first four are MoonBit. All but `app` can be compiled and tested with every backend.

## Why js and not wasm-gc

Compiled to wasm-gc, the library needs only half the time to decompress a file. But
JavaScript cannot look into the arrays of such a module, so that the file and the points
have to be copied byte by byte. These are milliseconds for the file with 1711112 points
that the tests use, on an Apple M6, the best of five runs:

| | js | wasm-gc |
| --- | --- | --- |
| Chromium 131, decompression | 773 | 318 |
| Chromium 131, until the points can be drawn | 833 | 484 |
| WebKit 26.4, decompression | 559 | 302 |
| WebKit 26.4, until the points can be drawn | 592 | 518 |

With js, nothing is copied, because `Bytes` is a `Uint8Array`. The page uses js for two
other reasons:

- It opens files of up to 2 GB, as the library does. With wasm-gc, V8 allows no array of
  more than 1 GB.
- If there is not enough memory for a file, the page says so. With wasm-gc, Chromium
  gives up the whole page.
