// The page: takes files, passes on what the pointer does, and shows what comes back. All
// the rest is MoonBit, compiled to moonlaz.js.
import * as moonlaz from "./moonlaz.js";
import { Picture } from "./picture.js";

const SAMPLE = "grand-teton-river.laz";
// if a file has more points, only so many are drawn
const LIMIT = matchMedia("(pointer: coarse)").matches ? 400000 : 1000000;

const element = (id) => document.getElementById(id);
const stage = element("stage");
const canvas = element("picture");
const picture = new Picture(canvas);

let language = navigator.language;
let worker; // reads the file
let view; // the open file
let mode; // how it is colored
let notice = {}; // what is said instead: progress, a problem or nothing special

function read(name, source, size = 0) {
  worker?.terminate();
  view = undefined;
  element("name").textContent = name;
  const problem = moonlaz.tooBig(size) ?? (picture.gl ? undefined : moonlaz.noGraphics());
  if (problem) return say({ problem });
  say({ progress: 0 });
  worker = new Worker("worker.js", { type: "module" });
  worker.onerror = () => finish({ problem: moonlaz.unreadable() });
  worker.onmessage = ({ data }) => (data.progress === undefined ? finish(data) : say(data));
  worker.postMessage({ ...source, limit: LIMIT });
}

function finish({ problem, report, points }) {
  worker.terminate();
  if (problem) return say({ problem });
  element("panel").hidden = false; // it takes some space from the picture
  view = moonlaz.open(report, points, stage.clientWidth, stage.clientHeight);
  picture.setPoints(points);
  paint(JSON.parse(moonlaz.describe(view, language)).modes[0].mode);
  say({});
}

function say(what) {
  notice = what;
  render();
}

function paint(chosen) {
  mode = chosen;
  picture.setColors(moonlaz.colors(view, mode));
}

// Everything on the page but the picture.
function render() {
  const words = JSON.parse(moonlaz.words(language));
  document.documentElement.lang = words.tag;
  document.title = words.title;
  for (const place of document.querySelectorAll("[data-word]"))
    place.textContent = words[place.dataset.word];

  const { problem, progress } = notice;
  element("notice").hidden = Boolean(view);
  element("panel").hidden = canvas.hidden = !view;
  const [text, bar] = element("notice").children;
  text.textContent = problem
    ? moonlaz.message(problem, language)
    : progress === undefined ? words.prompt : words.reading;
  bar.hidden = progress === undefined;
  bar.value = progress ?? 0;
  if (!view) return;

  const { facts, extent, classes, modes } = JSON.parse(moonlaz.describe(view, language));
  fill("facts", facts);
  fill("extent", [["", words.lowest, words.highest], ...extent]);
  fill("classes", [
    [words.classes, "", words.points],
    ...classes.map(({ code, name, count, color }) => [[name, color], code, count]),
  ]);
  element("modes").replaceChildren(
    ...modes.map((choice) => {
      const label = document.createElement("label");
      const input = document.createElement("input");
      Object.assign(input, { type: "radio", name: "mode", checked: choice.mode === mode });
      input.onchange = () => {
        paint(choice.mode);
        render();
      };
      label.append(input, choice.name);
      return label;
    }),
  );
  const scale = JSON.parse(moonlaz.legend(view, mode) ?? "null");
  element("scale").className = scale ? "" : "unused";
  if (scale) {
    element("low").textContent = scale.low;
    element("high").textContent = scale.high;
    element("ramp").style.background = `linear-gradient(to right, ${scale.colors})`;
  }
  draw();
}

// A cell is a text, or a text with a color in front of it.
function fill(id, rows) {
  element(id).replaceChildren(
    ...rows.map((cells) => {
      const row = document.createElement("tr");
      for (const cell of cells) {
        const [text, color] = [cell].flat();
        const place = row.insertCell();
        if (color) {
          const swatch = document.createElement("span");
          swatch.className = "swatch";
          swatch.style.background = color;
          place.append(swatch);
        }
        place.append(text);
      }
      return row;
    }),
  );
}

// Draws at most once per frame, however often the pointer moves.
let waiting = false;
function draw() {
  if (waiting) return;
  waiting = true;
  requestAnimationFrame(() => {
    waiting = false;
    drawNow();
  });
}

function drawNow() {
  if (view) picture.draw(moonlaz.matrix(view), moonlaz.pointSize(view), density);
}

const density = Math.min(devicePixelRatio, 2); // pixels of the screen per pixel of the page
new ResizeObserver(() => {
  canvas.width = Math.round(stage.clientWidth * density);
  canvas.height = Math.round(stage.clientHeight * density);
  if (!view) return;
  moonlaz.resize(view, stage.clientWidth, stage.clientHeight);
  drawNow(); // the canvas is empty now, and would be seen like that
}).observe(stage);

canvas.onpointerdown = (event) => {
  if (!view) return;
  canvas.setPointerCapture(event.pointerId);
  const shifts = event.button !== 0 || event.shiftKey || event.ctrlKey;
  moonlaz.press(view, event.pointerId, event.offsetX, event.offsetY, shifts);
};
canvas.onpointermove = (event) => {
  if (view && moonlaz.move(view, event.pointerId, event.offsetX, event.offsetY)) draw();
};
canvas.onpointerup = canvas.onpointercancel = (event) => {
  if (view) moonlaz.release(view, event.pointerId);
};
canvas.oncontextmenu = (event) => event.preventDefault();
canvas.addEventListener("wheel", (event) => {
  event.preventDefault();
  if (!view) return;
  // lines and pages instead of pixels, and two fingers on a touchpad
  const unit = [1, 16, 400][event.deltaMode] * (event.ctrlKey ? 6 : 1);
  moonlaz.scroll(view, event.offsetX, event.offsetY, event.deltaY * unit);
  draw();
}, { passive: false });

const readFile = (file) => file && read(file.name, { file }, file.size);
element("open").onclick = () => element("file").click();
element("file").onchange = ({ target }) => {
  readFile(target.files[0]);
  target.value = ""; // so that the same file can be chosen again
};
element("sample").onclick = () => read(SAMPLE, { address: SAMPLE });
element("language").onclick = () => {
  language = JSON.parse(moonlaz.words(language)).other_tag;
  render();
};
addEventListener("dragover", (event) => {
  event.preventDefault();
  stage.classList.add("target");
});
addEventListener("dragleave", ({ relatedTarget }) => {
  if (!relatedTarget) stage.classList.remove("target");
});
addEventListener("drop", (event) => {
  event.preventDefault();
  stage.classList.remove("target");
  readFile(event.dataTransfer.files[0]);
});

// something to see from the start
read(SAMPLE, { address: SAMPLE });
