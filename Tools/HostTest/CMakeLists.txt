# Host (macOS/Linux) build of the vendored ORB-SLAM3 + the app's SlamSession layer.
#
# This is a developer tool: it lets you compile the exact C++ that ships in the iOS app and run it
# on public datasets (TUM RGB-D) without a phone. See Tools/HostTest/README.md.

cmake_minimum_required(VERSION 3.16)
project(ORB3HostTest CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

set(REPO_ROOT ${CMAKE_CURRENT_SOURCE_DIR}/../..)
set(ORB ${REPO_ROOT}/ThirdParty/ORB_SLAM3)

find_package(OpenCV 4 REQUIRED COMPONENTS core imgproc features2d calib3d imgcodecs)
if(NOT EIGEN3_INCLUDE_DIR)
  find_package(Eigen3 3.3 QUIET NO_MODULE)
  if(TARGET Eigen3::Eigen)
    get_target_property(EIGEN3_INCLUDE_DIR Eigen3::Eigen INTERFACE_INCLUDE_DIRECTORIES)
  else()
    set(EIGEN3_INCLUDE_DIR ${REPO_ROOT}/Vendor/eigen)
  endif()
endif()
message(STATUS "Eigen: ${EIGEN3_INCLUDE_DIR}")

file(GLOB ORB_SOURCES
  ${ORB}/src/*.cc ${ORB}/src/*.cpp ${ORB}/src/CameraModels/*.cpp
  ${ORB}/Thirdparty/DBoW2/DBoW2/*.cpp ${ORB}/Thirdparty/DBoW2/DUtils/*.cpp
  ${ORB}/Thirdparty/g2o/g2o/core/*.cpp ${ORB}/Thirdparty/g2o/g2o/solvers/*.cpp
  ${ORB}/Thirdparty/g2o/g2o/stuff/*.cpp ${ORB}/Thirdparty/g2o/g2o/types/*.cpp)

add_library(orbslam3 STATIC ${ORB_SOURCES} ${REPO_ROOT}/iOS/ORB3iOS/SLAM/Core/SlamSession.cpp)
target_include_directories(orbslam3 PUBLIC
  ${ORB} ${ORB}/include ${ORB}/include/CameraModels ${ORB}/Thirdparty ${ORB}/Thirdparty/Sophus
  ${REPO_ROOT}/iOS/ORB3iOS/SLAM/Core ${EIGEN3_INCLUDE_DIR} ${OpenCV_INCLUDE_DIRS})
target_compile_definitions(orbslam3 PUBLIC $<$<CONFIG:Release>:NDEBUG>)
target_compile_options(orbslam3 PRIVATE -w)
target_link_libraries(orbslam3 PUBLIC ${OpenCV_LIBS})

option(ORB3_ASAN "Build with AddressSanitizer" OFF)
if(ORB3_ASAN)
  target_compile_options(orbslam3 PUBLIC -fsanitize=address -fno-omit-frame-pointer)
  target_link_options(orbslam3 PUBLIC -fsanitize=address)
endif()

add_executable(orb3_tum tum_runner.cpp)
target_link_libraries(orb3_tum orbslam3)

add_executable(orb3_vocab vocab_tool.cpp)
target_link_libraries(orb3_vocab orbslam3)

# The app's Objective-C++ bridge, exercised with real CVPixelBuffers (macOS only).
if(APPLE)
  enable_language(OBJCXX)
  add_executable(orb3_bridge_test bridge_test.mm ${REPO_ROOT}/iOS/ORB3iOS/SLAM/ORBSlamBridge.mm)
  target_include_directories(orb3_bridge_test PRIVATE ${REPO_ROOT}/iOS/ORB3iOS/SLAM)
  target_compile_options(orb3_bridge_test PRIVATE -fobjc-arc)
  target_link_libraries(orb3_bridge_test orbslam3 "-framework Foundation" "-framework CoreVideo")
endif()
