# SignalQuest

- Google style for C++ and Dart; C++ files end in `.cpp` and `.h`
- `docs/building.md` tells how to build and test

## DSP rules

- Use VOLK (3.1 or newer) for array math: multiply, dot product, magnitude,
  frequency shift, conversion between integers and floats
- Check `volk.h` for the exact name and signature of a kernel; never guess
- Allocate DSP buffers with `volk_malloc` and `volk_free`
- Use PFFFT for new FFTs, not FFTW
- Write NEON by hand only if VOLK has no suitable kernel, or a benchmark on a phone
  shows that it is slow
- Test every DSP block against a simple scalar version
- github.com/AlexandreRouma/dsp (LGPLv3) may be used as a reference. It has known
  bugs: test anything taken from it and keep its licence notice
- Do not copy code from the SDR++ repository
- Measure speed on a phone and update `docs/performance.md`
