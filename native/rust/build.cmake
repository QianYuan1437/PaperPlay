# The same Rust binary is used by the app and the AOT comparison harness.
find_program(PAPERPLAY_CARGO cargo HINTS "$ENV{USERPROFILE}/.rustup/toolchains/stable-x86_64-pc-windows-msvc/bin")
get_filename_component(CARGO_BIN "${PAPERPLAY_CARGO}" DIRECTORY)
if(NOT PAPERPLAY_CARGO)
  message(FATAL_ERROR "Install Rust with Cargo to build PaperPlay")
endif()
set(RUST_DIR "${CMAKE_CURRENT_LIST_DIR}")
set(RUST_OUT "${CMAKE_BINARY_DIR}/paperplay_rust")
set(RUST_LIB "${RUST_OUT}/release/${CMAKE_SHARED_LIBRARY_PREFIX}paperplay_core${CMAKE_SHARED_LIBRARY_SUFFIX}")
add_custom_command(
  OUTPUT "${RUST_LIB}"
  COMMAND "${CMAKE_COMMAND}" -E env "RUSTC=${CARGO_BIN}/rustc${CMAKE_EXECUTABLE_SUFFIX}" "${PAPERPLAY_CARGO}" build --manifest-path "${RUST_DIR}/Cargo.toml"
          --release --locked --target-dir "${RUST_OUT}"
  DEPENDS "${RUST_DIR}/Cargo.toml" "${RUST_DIR}/Cargo.lock" "${RUST_DIR}/src/lib.rs" "${RUST_DIR}/src/media.rs"
  VERBATIM)
add_custom_target(paperplay_core DEPENDS "${RUST_LIB}")
add_dependencies(media_kit_video_plugin paperplay_core)
if(WIN32)
  target_link_libraries(media_kit_video_plugin PRIVATE "${RUST_LIB}.lib")
else()
  add_library(rust_backend SHARED IMPORTED)
  set_target_properties(rust_backend PROPERTIES IMPORTED_LOCATION "${RUST_LIB}" IMPORTED_NO_SONAME TRUE)
  target_link_libraries(media_kit_video_plugin PRIVATE rust_backend)
  set_target_properties(media_kit_video_plugin PROPERTIES INSTALL_RPATH "$ORIGIN")
endif()
list(APPEND PLUGIN_BUNDLED_LIBRARIES "${RUST_LIB}")
