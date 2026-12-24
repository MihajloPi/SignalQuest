# Contributing

- Discuss larger changes in an issue first.
- C++ in `engine/` and Dart follow the Google style: `clang-format` with
  `engine/.clang-format`, and `dart format` with `flutter analyze`. C++ files end
  in `.cpp` and `.h`.
- Do not restyle `fldigi/` or `engine/third_party/`. Changes in `fldigi/` go
  inside `#ifdef FLDIGI_HEADLESS`.
- Add a test, and run [all tests](docs/building.md#tests) before a pull request.
- Only add code whose licence allows distribution under the GPL, version 3 or
  later. Keep its notices, and add it to [docs/licensing.md](docs/licensing.md)
  and to `app/lib/licenses.dart`.
- Contributions are licensed under the GPL, version 3 or later.
