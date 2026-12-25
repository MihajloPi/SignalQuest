// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Makes new objects start as zeros.
//
// Several modems read members that their constructors leave unset. What they
// did then depended on what the memory held before: once in a while CW decoded
// nothing and SSTV pictures were grey. This affects only the program or library
// it is linked into.
#include <cstdlib>
#include <new>

void *operator new(std::size_t size) {
  void *p = std::calloc(1, size ? size : 1);
  if (!p) throw std::bad_alloc();
  return p;
}

void *operator new[](std::size_t size) { return operator new(size); }

void *operator new(std::size_t size, const std::nothrow_t &) noexcept {
  return std::calloc(1, size ? size : 1);
}

void *operator new[](std::size_t size, const std::nothrow_t &tag) noexcept {
  return operator new(size, tag);
}

void operator delete(void *p) noexcept { std::free(p); }
void operator delete[](void *p) noexcept { std::free(p); }
void operator delete(void *p, std::size_t) noexcept { std::free(p); }
void operator delete[](void *p, std::size_t) noexcept { std::free(p); }
void operator delete(void *p, const std::nothrow_t &) noexcept { std::free(p); }
void operator delete[](void *p, const std::nothrow_t &) noexcept {
  std::free(p);
}
