cmake_minimum_required(VERSION 3.24)
project(admin VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# qtshadcn 组件内部 import QtQuick.Controls.Basic / QtQuick.Effects / QtQuick.Layouts，
# 因此 QuickControls2 必带；WebSockets 供 /ws/admin 桥；Network 供 /health 在线态拉取。
find_package(Qt6 REQUIRED COMPONENTS Core Gui Quick Qml QuickControls2 Svg Network WebSockets)
qt_standard_project_setup(REQUIRES 6.5)
qt_policy(SET QTP0004 NEW)   # qt_add_qml_module 自动为 QML 子目录生成 qmldir

# ── 唯一设计语言（用户 m07138 裁决：md3 废弃必删，qtshadcn 唯一）──────────
# 真源在根仓 third_party/，与 Stelarith-admin/ 平级；源目录不在当前源树内，
# add_subdirectory 必须显式给 binary dir，否则 CMake 报 "not a subdirectory"。
add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/../third_party/qtshadcn"
                 "${CMAKE_BINARY_DIR}/third_party/qtshadcn")

# qmllint / Qt Creator 的模块搜索路径：含 QtShadcn/ 模块目录的父路径
set(QML_IMPORT_PATH "${CMAKE_BINARY_DIR}/third_party/qtshadcn/src" CACHE STRING "" FORCE)

qt_add_executable(admin
    src/main.cpp
    src/AdminBridge.h
    src/AdminBridge.cpp
    src/DeviceModel.h
    src/DeviceModel.cpp
    src/EventLogModel.h
    src/EventLogModel.cpp
)

qt_add_qml_module(admin
    URI Admin
    VERSION 1.0
    QML_FILES
        qml/AdminMain.qml
        qml/components/NavItem.qml
        qml/components/SectionCard.qml
        qml/components/StatCard.qml
        qml/components/ActionGrid.qml
        qml/pages/OverviewPage.qml
        qml/pages/ControlPage.qml
        qml/pages/NotifyPage.qml
        qml/pages/MediaPage.qml
        qml/pages/PlanPage.qml
        qml/pages/SettingsPage.qml
)

target_include_directories(admin PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
target_link_libraries(admin PRIVATE
    QtShadcn
    Qt6::Core
    Qt6::Gui
    Qt6::Quick
    Qt6::Qml
    Qt6::QuickControls2
    Qt6::Network
    Qt6::WebSockets
)

# 与 qtshadcn examples 同款：exe 输出到 build/bin/，避免模块输出目录同名冲突
set_target_properties(admin PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin"
)
