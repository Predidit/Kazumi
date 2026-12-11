cmake_minimum_required(VERSION 3.14)
project(updater LANGUAGES CXX)

# Runs from a temp copy, so link the CRT statically.
foreach(config DEBUG PROFILE RELEASE)
  string(REPLACE "/MD" "/MT" CMAKE_CXX_FLAGS_${config} "${CMAKE_CXX_FLAGS_${config}}")
endforeach()

set(UPDATER_NAME "kazumi_update")
add_executable(${UPDATER_NAME} WIN32
  "main.cpp"
  "updater.rc"
)
target_compile_features(${UPDATER_NAME} PRIVATE cxx_std_17)
target_compile_options(${UPDATER_NAME} PRIVATE /W4 /WX /utf-8)
target_compile_definitions(${UPDATER_NAME} PRIVATE
  UNICODE _UNICODE NOMINMAX WIN32_LEAN_AND_MEAN
  "FLUTTER_VERSION=\"${FLUTTER_VERSION}\""
  "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}"
  "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}"
  "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}"
  "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}"
)
target_link_libraries(${UPDATER_NAME} PRIVATE shell32 user32)
