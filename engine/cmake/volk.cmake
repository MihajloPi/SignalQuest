# Copyright (C) 2026 MihajloPi and SignalQuest contributors
# SPDX-License-Identifier: GPL-3.0-or-later

# Builds VOLK as a shared library, target "volk".
#
# VOLK writes parts of its source with Python and the Mako templates. Mako is
# downloaded for that, so only python3 must be installed.
FetchContent_Declare(mako
  URL https://files.pythonhosted.org/packages/5a/09/e07c4b5579a79f4b16f8d4f29f6c54514ac787c4ad506b8c4f28a0e6b0bf/mako-1.4.3.tar.gz
  URL_HASH SHA256=cd6537fe88d5fec315c55c2f8529bc4ce7a9a352ad7db3eeaa6a66e2dd4ec37a
  DOWNLOAD_EXTRACT_TIMESTAMP OFF
  SOURCE_SUBDIR none)
FetchContent_Declare(markupsafe
  URL https://files.pythonhosted.org/packages/38/9b/e422a865e1d5d57d0e509b4e0bf1c1a70a7f6382c29a5aa428df994c8bc8/markupsafe-3.0.4.tar.gz
  URL_HASH SHA256=2e9ad7dd851bf45fab9f75cbff4cb493fee9979e8d8c7c9c3ee119022518edd6
  DOWNLOAD_EXTRACT_TIMESTAMP OFF
  SOURCE_SUBDIR none)
FetchContent_MakeAvailable(mako markupsafe)

# VOLK's own test programs use fmt. They are not built, so an empty stand-in
# saves a download.
set(FMT_DIR ${CMAKE_CURRENT_BINARY_DIR}/no_fmt)
file(WRITE ${FMT_DIR}/fmtConfig.cmake
  "if(NOT TARGET fmt::fmt)\n  add_library(fmt::fmt INTERFACE IMPORTED)\nendif()\n")

set(VOLK_DIR ${CMAKE_CURRENT_BINARY_DIR}/volk)
set(VOLK_LIBRARY ${VOLK_DIR}/build/lib/libvolk.so)
set(VOLK_ENV ${CMAKE_COMMAND} -E env
  "PYTHONPATH=${mako_SOURCE_DIR}:${markupsafe_SOURCE_DIR}/src")
set(VOLK_OPTIONS)
foreach(option CMAKE_TOOLCHAIN_FILE CMAKE_MAKE_PROGRAM ANDROID_ABI
        ANDROID_PLATFORM ANDROID_NDK)
  if(DEFINED ${option})
    list(APPEND VOLK_OPTIONS -D${option}=${${option}})
  endif()
endforeach()
if(ANDROID)
  list(APPEND VOLK_OPTIONS
    -DCMAKE_SHARED_LINKER_FLAGS=-Wl,-z,max-page-size=16384)
endif()
ExternalProject_Add(volk_build
  PREFIX ${VOLK_DIR}
  BINARY_DIR ${VOLK_DIR}/build
  URL https://github.com/gnuradio/volk/releases/download/v3.3.0/volk-3.3.0.tar.xz
  URL_HASH SHA256=10e9c26c8d9362f5cb14a58752116f4268dc107505a1d7f50efe4ba06d90982b
  DOWNLOAD_EXTRACT_TIMESTAMP OFF
  CONFIGURE_COMMAND ${VOLK_ENV} ${CMAKE_COMMAND} -G ${CMAKE_GENERATOR}
    -S <SOURCE_DIR> -B <BINARY_DIR> ${VOLK_OPTIONS} -DCMAKE_BUILD_TYPE=Release
    -Dfmt_DIR=${FMT_DIR} -DENABLE_ORC=OFF -DENABLE_TESTING=OFF
    -DENABLE_MODTOOL=OFF
  BUILD_COMMAND ${VOLK_ENV} ${CMAKE_COMMAND} --build <BINARY_DIR> --target volk
  INSTALL_COMMAND ""
  BUILD_BYPRODUCTS ${VOLK_LIBRARY})
ExternalProject_Get_Property(volk_build SOURCE_DIR)
file(MAKE_DIRECTORY ${SOURCE_DIR}/include ${VOLK_DIR}/build/include)
add_library(volk SHARED IMPORTED GLOBAL)
set_target_properties(volk PROPERTIES
  IMPORTED_LOCATION ${VOLK_LIBRARY}
  INTERFACE_INCLUDE_DIRECTORIES
    "${SOURCE_DIR}/include;${VOLK_DIR}/build/include")
add_dependencies(volk volk_build)
