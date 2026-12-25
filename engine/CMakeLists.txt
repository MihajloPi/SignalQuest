# fldigi modems without the FLTK user interface.
#
#   cmake -S engine -B build && cmake --build build -j && ctest --test-dir build -j
cmake_minimum_required(VERSION 3.18)
project(fldigi_core C CXX)

if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

include(FetchContent)
set(CMAKE_POLICY_VERSION_MINIMUM 3.5)	# libsamplerate 0.2.2 asks for 3.1
set(LIBSAMPLERATE_EXAMPLES OFF CACHE BOOL "" FORCE)
set(LIBSAMPLERATE_INSTALL OFF CACHE BOOL "" FORCE)
set(BUILD_TESTING OFF CACHE BOOL "" FORCE)
FetchContent_Declare(samplerate
  URL https://github.com/libsndfile/libsamplerate/archive/refs/tags/0.2.2.tar.gz
  URL_HASH SHA256=16e881487f184250deb4fcb60432d7556ab12cb58caea71ef23960aec6c0405a
  DOWNLOAD_EXTRACT_TIMESTAMP OFF)
FetchContent_MakeAvailable(samplerate)

# libjpeg-turbo does not allow add_subdirectory()
include(ExternalProject)
set(JPEG_DIR ${CMAKE_CURRENT_BINARY_DIR}/jpeg)
set(JPEG_LIBRARY ${JPEG_DIR}/lib/libturbojpeg.a)
set(JPEG_OPTIONS)
foreach(option CMAKE_TOOLCHAIN_FILE CMAKE_MAKE_PROGRAM CMAKE_C_COMPILER
        ANDROID_ABI ANDROID_PLATFORM ANDROID_NDK)
  if(DEFINED ${option} AND NOT (ANDROID AND option STREQUAL CMAKE_C_COMPILER))
    list(APPEND JPEG_OPTIONS -D${option}=${${option}})
  endif()
endforeach()
ExternalProject_Add(jpeg
  URL https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/3.2.2/libjpeg-turbo-3.2.2.tar.gz
  URL_HASH SHA256=6d47c2b56790451c118a7a5d6a905c7a0f0ca51ba7adeaf5321f576d95ed385a
  DOWNLOAD_EXTRACT_TIMESTAMP OFF
  CMAKE_ARGS ${JPEG_OPTIONS} -DCMAKE_BUILD_TYPE=Release
    -DCMAKE_INSTALL_PREFIX=${JPEG_DIR} -DCMAKE_INSTALL_LIBDIR=lib
    -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DENABLE_SHARED=OFF
    -DWITH_TOOLS=OFF -DWITH_TESTS=OFF
  BUILD_BYPRODUCTS ${JPEG_LIBRARY})
add_library(photo STATIC photo.cpp)
add_dependencies(photo jpeg)
target_compile_features(photo PUBLIC cxx_std_14)
target_include_directories(photo PUBLIC ${CMAKE_CURRENT_SOURCE_DIR} ${JPEG_DIR}/include)
target_compile_options(photo PRIVATE -O2)
target_link_libraries(photo PUBLIC ${JPEG_LIBRARY})

set(SRC ${CMAKE_CURRENT_SOURCE_DIR}/../fldigi/src)
file(GLOB TINICONV ${SRC}/libtiniconv/*.c)
set(CORE
  filters/filters.cxx filters/fftfilt.cxx filters/viterbi.cxx
  psk/psk.cxx psk/pskcoeff.cxx psk/pskeval.cxx psk/pskvaricode.cxx psk/viewpsk.cxx
  rtty/rtty.cxx rtty/view_rtty.cxx rtty/fsk.cxx
  cw/cw.cxx cw/morse.cxx cw/view_cw.cxx
  mfsk/mfsk.cxx mfsk/interleave.cxx mfsk/mfskvaricode.cxx
  olivia/olivia.cxx contestia/contestia.cxx
  dominoex/dominoex.cxx dominoex/dominovar.cxx
  thor/thor.cxx thor/thorvaricode.cxx throb/throb.cxx
  mt63/mt63.cxx mt63/mt63base.cxx mt63/dsp.cxx
  scamp/scamp.cxx scamp/scamp_protocol.cxx scamp/view_scamp.cxx
  feld/feld.cxx feld/feldfonts.cxx
  fsq/fsq.cxx ifkp/ifkp.cxx navtex/navtex.cxx wefax/wefax.cxx
  wwv/wwv.cxx wwv/analysis.cxx fmt/fmt.cxx ssb/ssb.cxx trx/nullmodem.cxx
  logbook/qso_db.cxx misc/coordinate.cxx misc/locator.cxx
  rsid/rsid.cxx trx/modem.cxx globals/globals.cxx
  misc/misc.cxx misc/ascii.cxx misc/strutil.cxx misc/re.cxx misc/threads.cxx
  misc/timeops.cxx misc/util.cxx misc/charsetdistiller.cxx misc/outputencoder.cxx)
list(TRANSFORM CORE PREPEND ${SRC}/)

add_library(fldigi_core STATIC ${CORE} ${TINICONV}
  engine.cpp picture_modems.cpp waterfall.cpp wefax_pic.cpp platform_stubs.cpp
  kgstv/image_codec.cpp kgstv/modem.cpp kgstv/protocol.cpp
  sstv/sstv_codec.cpp third_party/mmsstv/fir.cpp third_party/mmsstv/sstv.cpp)
if(NOT FLDIGI_PLAIN_MEMORY) # ON to look for unset variables with Valgrind
  target_sources(fldigi_core INTERFACE ${CMAKE_CURRENT_SOURCE_DIR}/zeroed_memory.cpp)
endif()
target_compile_features(fldigi_core PUBLIC cxx_std_14)
target_compile_definitions(fldigi_core PUBLIC FLDIGI_HEADLESS NDEBUG PKGDATADIR="")
# headless/include must come first: it shadows a few desktop headers
target_include_directories(fldigi_core PUBLIC include ${SRC}/include ${SRC}/libtiniconv ${SRC}
  ${CMAKE_CURRENT_SOURCE_DIR})
# -O2 even in debug builds: unoptimised, some modems miss real time
target_compile_options(fldigi_core PRIVATE -w -O2)
find_package(Threads REQUIRED)
target_link_libraries(fldigi_core PUBLIC samplerate Threads::Threads)
if(ANDROID)
  target_link_libraries(fldigi_core PUBLIC log)
endif()

add_executable(loopback tests/loopback.cpp)
target_link_libraries(loopback fldigi_core)

add_executable(cw_speed tests/cw_speed.cpp)
target_link_libraries(cw_speed fldigi_core)

add_executable(sstv_test tests/sstv_test.cpp)
target_link_libraries(sstv_test fldigi_core)

add_executable(kgstv_test tests/kgstv_test.cpp)
target_link_libraries(kgstv_test fldigi_core)

add_executable(radiogram_test tests/radiogram_test.cpp)
target_link_libraries(radiogram_test fldigi_core)

add_executable(switch_send tests/switch_send.cpp)
target_link_libraries(switch_send fldigi_core)

add_executable(photo_test tests/photo_test.cpp)
target_link_libraries(photo_test photo)

enable_testing()
add_test(NAME photo COMMAND photo_test)
add_test(NAME radiogram COMMAND radiogram_test)
add_test(NAME switch_send COMMAND ${CMAKE_CURRENT_SOURCE_DIR}/tests/switch_send.sh $<TARGET_FILE:switch_send> $<TARGET_FILE:loopback>)
add_test(NAME cw_speed COMMAND ${CMAKE_CURRENT_SOURCE_DIR}/tests/cw_speed.sh $<TARGET_FILE:cw_speed>)
add_test(NAME modes COMMAND ${CMAKE_CURRENT_SOURCE_DIR}/tests/run_all.sh $<TARGET_FILE:loopback>)

if(ANDROID)
  add_library(fldigi_mobile SHARED mobile_api.cpp android_audio.cpp)
  target_link_libraries(fldigi_mobile fldigi_core photo aaudio)
  target_link_options(fldigi_mobile PRIVATE -Wl,-z,max-page-size=16384)
endif()
