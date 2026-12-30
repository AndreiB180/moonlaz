# Changelog

## 0.1.1 (2026-12-30)

- A Chinese README and this changelog.
- A second workflow checks the library with the newest MoonBit release. The first one
  keeps its fixed version, so that its results can be repeated.
- A viewer for LAS and LAZ files that runs in the browser, at
  <https://andreib180.github.io/moonlaz/>. It is a module of its own and not part of the
  package.

## 0.1.0 (2026-12-24)

The first release.

- Compresses and decompresses points of formats 0 to 10, in both versions of each.
- `LazReader` goes to any point and can leave out fields in formats 6 to 10. `LazWriter`
  takes points in portions and writes chunks of fixed or variable size.
- The package `las` converts whole files between LAS and LAZ.
- Examples: `info`, `convert`, and `ground`, which connects the library to
  `wrMamba/moonlas`.
- The compressed bytes are those of laz-rs 0.14.0 on the native, wasm, wasm-gc and js
  backends.
