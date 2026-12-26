cmake_minimum_required(VERSION 3.21)
project(EndfieldRhythm VERSION 1.2.7 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
set(CMAKE_AUTOUIC ON)
if(MSVC)
    add_compile_options(/utf-8)
endif()

# ElaWidgetTools 内层 CMake 依赖父项目作用域的这些变量
set(QT_VERSION_MAJOR 6)
find_package(Qt6 6.12 REQUIRED COMPONENTS Core Gui Widgets WidgetsPrivate Multimedia Svg WebSockets Network)

set(ELAWIDGETTOOLS_BUILD_EXAMPLE OFF CACHE BOOL "" FORCE)
set(ELAWIDGETTOOLS_BUILD_TEST OFF CACHE BOOL "" FORCE)
add_subdirectory(${CMAKE_CURRENT_SOURCE_DIR}/../third_party/ElaWidgetTools-Plus/ElaWidgetTools ${CMAKE_BINARY_DIR}/_ela)

set(GAME_SOURCES
    src/main.cpp
    src/ChartData.cpp
    src/ChartData.h
    src/AppSettings.h
    src/GameStage.cpp
    src/GameStagePaint.cpp
    src/GameStage.h
    src/HitSfx.cpp
    src/HitSfx.h
    src/HomePage.cpp
    src/HomePage.h
    src/ResultPage.cpp
    src/ResultPage.h
    src/PluginLink.cpp
    src/PluginLink.h
    src/GameData.h
    src/UiStyle.h
    src/SongCatalog.cpp
    src/SongCatalog.h
    src/Leaderboard.cpp
    src/Leaderboard.h
    src/SyncService.cpp
    src/SyncService.h
    src/LibraryPage.cpp
    src/LibraryPage.h
    src/LeaderboardPage.cpp
    src/LeaderboardPage.h
    src/SettingsPage.cpp
    src/SettingsPage.h
    src/SyncPage.cpp
    src/SyncPage.h
    src/ChartEditor.cpp
    src/ChartEditor.h
    src/MainWindow.cpp
    src/MainWindow.h
    ../Stelarith-control-qt/src/plugin/StelarithPluginSDK.h
)

add_executable(EndfieldRhythm WIN32 ${GAME_SOURCES})
target_include_directories(EndfieldRhythm PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/src
    ${CMAKE_CURRENT_SOURCE_DIR}/../Stelarith-control-qt/src/plugin
)
target_link_libraries(EndfieldRhythm PRIVATE
    Qt6::Core Qt6::Gui Qt6::Widgets Qt6::WidgetsPrivate
    Qt6::Multimedia Qt6::Svg Qt6::WebSockets Qt6::Network
    Ela::WidgetTools
)

add_custom_command(TARGET EndfieldRhythm POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different $<TARGET_FILE:ElaWidgetTools> $<TARGET_FILE_DIR:EndfieldRhythm>
    COMMAND ${CMAKE_COMMAND} -E copy_directory ${CMAKE_CURRENT_SOURCE_DIR}/assets $<TARGET_FILE_DIR:EndfieldRhythm>/assets
    COMMAND ${CMAKE_COMMAND} -E copy_directory ${CMAKE_CURRENT_SOURCE_DIR}/data $<TARGET_FILE_DIR:EndfieldRhythm>/data
    COMMAND ${CMAKE_COMMAND} -E copy_if_different ${CMAKE_CURRENT_SOURCE_DIR}/manifest.json $<TARGET_FILE_DIR:EndfieldRhythm>/manifest.json
    COMMENT "Staging EndfieldRhythm runtime files"
)