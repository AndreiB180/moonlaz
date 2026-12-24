// Reads one file and ends up with its points or a problem. The page starts a worker for
// each file and stops it afterwards, which also frees the memory of the file.
import { load, outOfMemory, unreadable } from "./moonlaz.js";

const PORTION = 1 << 24;

async function bytesOf({ file, address }) {
  file ??= await fetch(address).then((response) => {
    if (!response.ok) throw new Error(response.statusText);
    return response.blob();
  });
  const bytes = new Uint8Array(file.size);
  for (let at = 0; at < file.size; at += PORTION) {
    const part = await file.slice(at, at + PORTION).arrayBuffer();
    bytes.set(new Uint8Array(part), at);
  }
  return bytes;
}

onmessage = async ({ data }) => {
  try {
    load(
      await bytesOf(data),
      data.limit,
      () => performance.now(),
      (progress) => postMessage({ progress }),
      (report, points) => postMessage({ report, points }, [points.buffer]),
      (problem) => postMessage({ problem }),
    );
  } catch (error) {
    postMessage({ problem: error instanceof RangeError ? outOfMemory() : unreadable() });
  }
};
