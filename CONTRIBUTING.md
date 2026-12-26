# Contributing

- Discuss larger changes in an issue first.
- C++ in `engine/` and Dart follow the Google style: `clang-format` with
  `engine/.clang-format`, and `dart format` with `flutter analyze`. C++ files end
  in `.cpp` and `.h`, the one exception from the Google style.
- Python in `tools/` follows the
  [Google style](https://google.github.io/styleguide/pyguide.html): format it with
  `yapf --style=google`, and check it with `pylint` and Google's
  [pylintrc](https://google.github.io/styleguide/pylintrc).
- `fldigi/` has the same formatting with its own `.clang-format`: only the order
  of its includes stays, because its headers depend on it. Its names stay too, so
  that changes of fldigi can be taken over. Changes there go inside
  `#ifdef FLDIGI_HEADLESS`. Run `clang-format` until nothing changes.
- Add a test, and run [all tests](docs/building.md#tests) before a pull request.
- Only add code whose licence allows distribution under the GPL, version 3 or
  later. Keep its notices, and add it to [docs/licensing.md](docs/licensing.md)
  and to `app/lib/licenses.dart`.
- Contributions are licensed under the GPL, version 3 or later.
