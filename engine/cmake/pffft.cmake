# Copyright (C) 2026 MihajloPi and SignalQuest contributors
# SPDX-License-Identifier: GPL-3.0-or-later

# PFFFT without its benchmarks and other libraries.
FetchContent_Declare(pffft
  URL https://github.com/marton78/pffft/archive/refs/tags/v1.3.2.tar.gz
  URL_HASH SHA256=e7e95e930fcaaeeef3c70d23f4d280fcbdd3767c7a2fdb6a7c8ef27157d13ae9
  DOWNLOAD_EXTRACT_TIMESTAMP OFF
  SOURCE_SUBDIR only_download)
FetchContent_MakeAvailable(pffft)
add_library(pffft STATIC ${pffft_SOURCE_DIR}/src/pffft.c ${pffft_SOURCE_DIR}/src/pffft_common.c)
target_include_directories(pffft PUBLIC ${pffft_SOURCE_DIR}/include)
target_include_directories(pffft PRIVATE ${pffft_SOURCE_DIR}/include/pffft ${pffft_SOURCE_DIR}/src)
target_compile_options(pffft PRIVATE -O3)
