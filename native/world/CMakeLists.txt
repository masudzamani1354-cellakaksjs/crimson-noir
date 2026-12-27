# Desktop build of the WORLD style-blend library (cn_world.dll on Windows, libcn_world.so on Linux).
# Android uses build.sh with the NDK. WORLD sources come from the pinned commit in PIN (fetched by
# build.sh / the desktop workflow into CN_WORLD_SRC).
#   cmake -S native/world -B build-world -DCN_WORLD_SRC=<World checkout> -DCMAKE_BUILD_TYPE=Release
#   cmake --build build-world --config Release
cmake_minimum_required(VERSION 3.15)
project(cn_world CXX)
set(CMAKE_CXX_STANDARD 11)
if(NOT CN_WORLD_SRC)
  set(CN_WORLD_SRC "${CMAKE_CURRENT_SOURCE_DIR}/.work/World")
endif()
add_library(cn_world SHARED
  ${CN_WORLD_SRC}/src/cheaptrick.cpp ${CN_WORLD_SRC}/src/common.cpp ${CN_WORLD_SRC}/src/d4c.cpp
  ${CN_WORLD_SRC}/src/dio.cpp ${CN_WORLD_SRC}/src/fft.cpp ${CN_WORLD_SRC}/src/harvest.cpp
  ${CN_WORLD_SRC}/src/matlabfunctions.cpp ${CN_WORLD_SRC}/src/stonemask.cpp ${CN_WORLD_SRC}/src/synthesis.cpp
  ${CMAKE_CURRENT_SOURCE_DIR}/cn_world_morph.cpp)
target_include_directories(cn_world PRIVATE ${CN_WORLD_SRC}/src)
set_target_properties(cn_world PROPERTIES CXX_VISIBILITY_PRESET hidden)
if(MSVC)
  target_compile_options(cn_world PRIVATE /O2 /D_USE_MATH_DEFINES)
  set_property(TARGET cn_world PROPERTY MSVC_RUNTIME_LIBRARY "MultiThreaded")   # static CRT: no VC++ redist needed
else()
  target_compile_options(cn_world PRIVATE -O2 -fPIC)
  target_link_options(cn_world PRIVATE -static-libstdc++ -static-libgcc -Wl,--gc-sections)
endif()
