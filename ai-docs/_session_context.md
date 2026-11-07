# 本轮会话工作台账（防上下文丢失）

## 用户硬指令
- m00001：负责星集控**中程开发**；自己联网查证对齐；创意方式展示行业知识。工作区 D:\Stelarith\Stelarith-xingjikong-qt
- m00112：**中文沟通**；「工作区内其他文件与本项目无关」是错误指令（撤销）
- m00359：**永远不要 html**
- m00167 三条主线：
  1. 管理端：QtShadcn 唯一图形库，禁 QWidget/CPU 渲染，QML 纯图形 + C++ 管能力；Design Token→Component→Theme；键盘导航与无障碍；DXGI+H264+WebSocket 本机远控探针 <300ms
  2. 被控端：复刻 ClassIsland 灵动岛布局 + 编辑模式（插件/组件化），**新建独立文件夹**，不抄源码
  3. 云端：**class_id 全链路多租户隔离**

## 已完成的取证结论
- run_code 内只有 node fs + child_process；ops_*/subagent/team_* 全被排除
- curl 必须 --ssl-no-revoke
- 根仓 192 项删除未提交 ⇒ 永不 git add -A
- control-qt HEAD e599103 / viewer 28185d7 / cloud de1c6c2
- 三子工程最近 6h 源码 0 改动

## 云端现状（Stelarith-cloud/src）
- index.js 3412 行，79 个路由
- perms.js 102 行：identityFromAuth / canAccess / filterDevices / maskDevice(s)
  - canAccess(ident, classCode)：scopes===null 全权；isPlatform 放行；class 精确；grade/school 前缀
- class-dir.js 287 行：deriveClassCode（cls-<10hex>）/ resolveClassCode / registerExternalCode / getClass / listClassDir
- registry.js 1430 行 62 exports：getDeviceClassCode / listDevices / DEVICE_ROLES
- tests 49 个回归 + unit-class-dir.mjs 等
- 多租户关键词普查：schoolId 20 处（user-claims 9 / index 5 / perms 5 / ticket 1）；class_id 9 处；tenant 0 处

## 下一步（本轮要做的）
1. 云端：class_id 全链路多租户隔离（新增 tenants 维度、所有 per-device/per-class 判定带 tenant 前缀、回归测试）
2. 被控端：新建独立文件夹（qml/island2 或 src/island_editor）复刻 ClassIsland 编辑模式
3. 管理端：去 QWidget（schedule_view 改 QML、QFileDialog 换 QtQuick.Dialogs/QtShadcn）
