cmake_minimum_required(VERSION 3.20)
project(StelarithGuard CXX)

# 星集控 · 引导看门狗（独立于主程序的最小升级执行体）
#
# 存在理由（2026-12-02 · 用户点单「长远一点」）：
#   主程序的 OTA 逻辑本身就是被升级的那部分代码 —— 一台卡在 0.6.80 的机器，
#   它的 OTA 模块也是 0.6.80 的。主程序崩了/坏了，谁也救不了它。
#   这个 exe 只做一件事：拿官方清单比对、下载、校验、替换、拉起。
#   它自身极少变更（无 Qt、无业务），一次部署，长期兜底。
#
# 依赖刻意压到最低：WinHTTP + BCrypt + version —— 全是系统自带，不加第三方库。
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_executable(stelarith-guard src/main.cpp)

if(MSVC)
    # 源码里有中文注释与中文日志；不开 /utf-8 会被按 GBK 读成乱码。
    target_compile_options(stelarith-guard PRIVATE /utf-8 /W3)
    target_link_libraries(stelarith-guard PRIVATE winhttp bcrypt version)
else()
    message(FATAL_ERROR "Stelarith Guard 只面向 Windows（WinHTTP/BCrypt 是系统组件）")
endif()

# 产物统一落 dist/，与主程序安装包同一交付习惯
set_target_properties(stelarith-guard PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_SOURCE_DIR}/dist"
    OUTPUT_NAME "stelarith-guard")
