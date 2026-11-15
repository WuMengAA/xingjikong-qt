# 星集控 · 超级云端桌面控制台
#
# 为什么这是一个**独立**的 CMake 工程，不并进 viewer-qt：
#   · 它的生命周期不同：这个控制台随"一体化运行包"发货，和云端同版本；viewer 有自己的发版节奏。
#   · 它的依赖极轻：只要 Qt6 Core/Gui/Qml/Quick 四个模块，没有网络层、没有 FFmpeg、没有 VNC。
#     并进去就会被那些依赖的构建选项牵连（一次 configure 五分钟，改一行 QML 要等全量）。
#   · 它可以被单独拷走（arc/ 那套 QML 本来就是"整目录拷出去就能跑"的设计）。
#
# Qt 6.12 / MSVC2022 x64。构建：
#   cmake -S . -B build -G Ninja -DCMAKE_PREFIX_PATH=D:/QTqwq/6.12.0/msvc2022_64
#   cmake --build build
cmake_minimum_required(VERSION 3.21)
project(stelarith-console LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Qml Quick)

qt_add_executable(stelarith-console
    src/main.cpp
    src/ConsoleBackend.h
    src/ConsoleBackend.cpp
)

# QML 走资源：不给用户一个能被误删的 qml 目录，也避免"程序能找到 qml 但找不到 arc"
qt_add_resources(stelarith-console "qml"
    PREFIX "/"
    BASE "qml"
    FILES
        qml/Main.qml
        qml/Shell.qml
        qml/pages/OverviewPage.qml
        qml/pages/SetupPage.qml
        qml/pages/SetupNotes.qml
        qml/pages/EnrollPage.qml
        qml/pages/DoctorPage.qml
        qml/pages/LogsPage.qml
        qml/pages/NetworkPage.qml
        qml/pages/RelayCard.qml
        qml/pages/TokensPage.qml
        qml/pages/BackupPage.qml
        qml/pages/ArcConsoleView.qml
        qml/pages/ArcData.js
)

# arc/ 是整目录第三方移植包（140 文件），用 GLOB 收进来：
# 逐个列文件名会在上游升级时漏文件，而漏一个的表现是"某个页面白屏"。
file(GLOB_RECURSE ARC_QML RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}"
     "${CMAKE_CURRENT_SOURCE_DIR}/qml/arc/*.qml"
     "${CMAKE_CURRENT_SOURCE_DIR}/qml/arc/*.js")
list(LENGTH ARC_QML ARC_COUNT)
if(ARC_COUNT LESS 100)
    message(FATAL_ERROR "arc/ 只收到 ${ARC_COUNT} 个文件，明显不全（应 >130）")
endif()
message(STATUS "arc/ 收入 ${ARC_COUNT} 个文件")
foreach(f ${ARC_QML})
    # f 形如 qml/arc/Xxx.qml；BASE "qml" 会把它 alias 成 arc/Xxx.qml
    string(REGEX REPLACE "^qml/" "" _alias "${f}")
    set_source_files_properties("${f}" PROPERTIES QT_RESOURCE_ALIAS "${_alias}")
endforeach()
qt_add_resources(stelarith-console "arc"
    PREFIX "/"
    BASE "qml"
    FILES ${ARC_QML}
)

target_link_libraries(stelarith-console PRIVATE Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick)

if(WIN32)
    if(NOT STE_CONSOLE_PROBE)
        set_target_properties(stelarith-console PROPERTIES WIN32_EXECUTABLE ON)
    endif()
endif()
