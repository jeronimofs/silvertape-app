cmake_minimum_required(VERSION 3.22)
project(silvertape_llm LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Pinned llama.cpp source directory (initialized via scripts/setup-llama.sh)
set(LLAMA_CPP_DIR "${CMAKE_CURRENT_SOURCE_DIR}/llama.cpp" CACHE PATH "Path to llama.cpp")

if(APPLE)
  set(GGML_METAL ON CACHE BOOL "" FORCE)
elseif(ANDROID)
  # Baseline Arm64 CPU; optional Vulkan enabled when targeting API 24+ devices
  set(GGML_VULKAN OFF CACHE BOOL "" FORCE)
elseif(WIN32 OR UNIX)
  set(GGML_VULKAN ON CACHE BOOL "" FORCE)
endif()

set(LLAMA_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_SERVER OFF CACHE BOOL "" FORCE)

add_subdirectory("${LLAMA_CPP_DIR}" llama_cpp_build EXCLUDE_FROM_ALL)

add_library(silvertape_llm SHARED silvertape_llm.cpp)
target_include_directories(silvertape_llm PRIVATE "${LLAMA_CPP_DIR}/include")
target_link_libraries(silvertape_llm PRIVATE llama)

if(ANDROID)
  # Google Play 16 KB page-size alignment requirement (§4)
  target_link_options(silvertape_llm PRIVATE "-Wl,-z,max-page-size=16384")
endif()
