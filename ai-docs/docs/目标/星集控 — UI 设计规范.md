# 星集控 — UI 设计规范

> 项目：星集控（学校电脑集控系统）
> 范围：管理端（Qt/QML）、Web 端（Svelte）、官网
> 技术栈：Qt 6 QML + Tailwind CSS
> 状态：设计规范 v0.1

本文档定义星集控的**统一视觉语言**，所有端共享同一套设计 token，保证跨端一致性。


## 一、设计原则

| 原则 | 含义 | 反例 |
|---|---|---|
| **状态优先** | 一眼看出哪台在线、哪台异常 | 花哨装饰掩盖状态 |
| **克制用色** | 主色只在关键动作出现 | 到处是蓝色按钮 |
| **层级靠空间** | 用留白和背景色区分层级 | 重阴影 + 粗边框 |
| **反馈即时** | 任何操作 100ms 内有响应 | 点了没反应 |
| **深浅一致** | 深浅模式视觉重量相当 | 深色模式更"重" |


## 二、色彩系统

### 2.1 主色

星集控的品牌色是**星蓝**，取自"星"的意象，用于关键动作和强调。

| 名称 | 色值 | 用途 |
|---|---|---|
| star-50 | `#EFF6FF` | 浅色背景高亮 |
| star-100 | `#DBEAFE` | 选中态背景 |
| star-400 | `#60A5FA` | 深色模式主色 |
| **star-500** | **`#3B82F6`** | **主色（浅色模式）** |
| star-600 | `#2563EB` | hover / 按下 |
| star-900 | `#1E3A8A` | 深色强调 |

### 2.2 语义色

| 语义 | 色值 | 用途 |
|---|---|---|
| success | `#22C55E` | 在线、成功 |
| warning | `#F59E0B` | 告警、执行中 |
| error | `#EF4444` | 故障、失败 |
| info | `#3B82F6` | 提示（同主色） |

### 2.3 中性色

**浅色模式**：

| 名称 | 色值 | 用途 |
|---|---|---|
| bg-base | `#F8FAFC` | 页面底色 |
| bg-card | `#FFFFFF` | 卡片背景 |
| bg-hover | `#F1F5F9` | hover 背景 |
| border | `#E2E8F0` | 分割线、边框 |
| text-primary | `#0F172A` | 主文字 |
| text-secondary | `#64748B` | 次要文字 |
| text-disabled | `#94A3B8` | 禁用文字 |

**深色模式**：

| 名称 | 色值 | 用途 |
|---|---|---|
| bg-base | `#0A0E1A` | 页面底色（星野黑） |
| bg-card | `#111827` | 卡片背景 |
| bg-hover | `#1F2937` | hover 背景 |
| border | `#1F2937` | 分割线 |
| text-primary | `#F1F5F9` | 主文字 |
| text-secondary | `#94A3B8` | 次要文字 |
| text-disabled | `#475569` | 禁用文字 |

### 2.4 状态色映射

| 设备状态 | 颜色 | 动效 |
|---|---|---|
| online | success `#22C55E` | 呼吸脉冲 |
| offline | text-disabled | 无 |
| alert | warning `#F59E0B` | 闪烁 |
| error | error `#EF4444` | 闪烁 |
| executing | star-500 | 旋转 |


## 三、字体

### 3.1 字体族

| 用途 | 字体 |
|---|---|
| 中文 | Microsoft YaHei UI / PingFang SC |
| 英文/数字 | Inter |
| 等宽 | JetBrains Mono |

**字体栈**：`Inter, "Microsoft YaHei UI", system-ui, sans-serif`

### 3.2 字号阶梯

| 名称 | 字号 | 行高 | 字重 | 用途 |
|---|---|---|---|---|
| display | 48px | 1.0 | 700 | 官网主标题 |
| hero | 40px | 1.1 | 700 | 页面大标题 |
| h1 | 28px | 1.2 | 600 | 区块标题 |
| h2 | 22px | 1.3 | 600 | 卡片组标题 |
| h3 | 18px | 1.4 | 600 | 卡片标题 |
| body | 14px | 1.6 | 400 | 正文 |
| small | 13px | 1.5 | 400 | 次要信息 |
| tiny | 12px | 1.4 | 400 | 标签、时间 |
| mono | 13px | 1.5 | 400 | 代码、IP |


## 四、间距与布局

### 4.1 间距（8 的倍数）

| 名称 | 值 | 用途 |
|---|---|---|
| space-1 | 4px | 图标与文字 |
| space-2 | 8px | 紧凑间距 |
| space-3 | 12px | 卡片内边距 |
| space-4 | 16px | 标准间距 |
| space-5 | 24px | 区块内间距 |
| space-6 | 32px | 区块间间距 |
| space-8 | 64px | 大区块间距 |

### 4.2 圆角

| 名称 | 值 | 用途 |
|---|---|---|
| radius-sm | 6px | 按钮、输入框 |
| radius-md | 10px | 卡片 |
| radius-lg | 16px | 弹窗、大卡片 |
| radius-full | 9999px | 状态点、头像 |

### 4.3 阴影

| 名称 | 值 | 用途 |
|---|---|---|
| shadow-sm | `0 1px 2px rgba(15,23,42,0.05)` | 卡片默认 |
| shadow-md | `0 4px 12px rgba(15,23,42,0.08)` | 卡片 hover、弹窗 |
| shadow-lg | `0 12px 24px rgba(15,23,42,0.12)` | 模态框 |

**原则**：浅色模式用阴影，深色模式用边框（深色下阴影不明显）。


## 五、设计 Token（跨端统一）

### 5.1 QML（Theme.qml）

```qml
pragma Singleton
import QtQuick

QtObject {
    property bool dark: false

    // 主色
    readonly property color primary:       dark ? "#60A5FA" : "#3B82F6"
    readonly property color primaryHover:  dark ? "#3B82F6" : "#2563EB"
    readonly property color primaryLight:  dark ? "#1E3A8A" : "#DBEAFE"

    // 语义色
    readonly property color success:       "#22C55E"
    readonly property color warning:       "#F59E0B"
    readonly property color error:         "#EF4444"

    // 背景
    readonly property color bgBase:        dark ? "#0A0E1A" : "#F8FAFC"
    readonly property color bgCard:        dark ? "#111827" : "#FFFFFF"
    readonly property color bgHover:       dark ? "#1F2937" : "#F1F5F9"
    readonly property color border:        dark ? "#1F2937" : "#E2E8F0"

    // 文字
    readonly property color textPrimary:   dark ? "#F1F5F9" : "#0F172A"
    readonly property color textSecondary: dark ? "#94A3B8" : "#64748B"
    readonly property color textDisabled:  dark ? "#475569" : "#94A3B8"

    // 间距
    readonly property int space1: 4
    readonly property int space2: 8
    readonly property int space3: 12
    readonly property int space4: 16
    readonly property int space5: 24
    readonly property int space6: 32

    // 圆角
    readonly property int radiusSm: 6
    readonly property int radiusMd: 10
    readonly property int radiusLg: 16

    // 动效
    readonly property int durFast: 120
    readonly property int durBase: 200
    readonly property int durSlow: 300
}
```

### 5.2 Tailwind（tailwind.config.js）

```js
export default {
  darkMode: 'class',
  theme: {
    extend: {
      colors: {
        star: {
          50: '#EFF6FF', 100: '#DBEAFE', 400: '#60A5FA',
          500: '#3B82F6', 600: '#2563EB', 900: '#1E3A8A'
        },
        success: '#22C55E',
        warning: '#F59E0B',
        error: '#EF4444',
        void: { 900: '#0A0E1A', 800: '#111827', 700: '#1F2937' }
      },
      borderRadius: { sm: '6px', DEFAULT: '10px', lg: '16px' },
      fontFamily: {
        sans: ['Inter', 'Microsoft YaHei UI', 'system-ui'],
        mono: ['JetBrains Mono', 'monospace']
      }
    }
  }
};
```


## 六、组件规范

### 6.1 按钮

| 类型 | 背景 | 文字 | 用途 |
|---|---|---|---|
| Primary | star-500 | 白 | 主要动作 |
| Secondary | bg-card + border | text-primary | 次要动作 |
| Ghost | 透明 | text-secondary | 弱动作 |
| Danger | error | 白 | 破坏性操作 |

**尺寸**：
- 小：高 28px，字号 13px
- 中：高 36px，字号 14px
- 大：高 44px，字号 15px

**状态**：默认 / hover / 按下 / 禁用 / 加载中

### 6.2 卡片

```
┌─────────────────────────┐
│ 班级名              ●    │  ← 标题 + 状态点
│                         │
│ [缩略图 / 内容区]        │  ← 16:9
│                         │
│ [快捷操作按钮]           │  ← hover 显示
└─────────────────────────┘
```

- 圆角 radius-md
- 内边距 space-3
- 边框 1px border（深色）/ 阴影 shadow-sm（浅色）
- 选中：边框变 primary，2px
- hover：背景 bg-hover，过渡 150ms

### 6.3 状态点

```
●  online   绿 + 呼吸脉冲
●  offline  灰
●  alert    黄 + 闪烁
●  error    红 + 闪烁
```

- 直径 10px
- 呼吸动画：外圈 scale 1 → 2.2，opacity 0.6 → 0
- 周期 1.6s

### 6.4 输入框

- 高 36px，圆角 radius-sm
- 背景 bg-hover，聚焦时边框变 primary
- 占位符 text-disabled
- 聚焦过渡 120ms

### 6.5 弹窗

- 遮罩 `rgba(0,0,0,0.4)`
- 圆角 radius-lg
- 最大宽度 480px
- 标题 h3 + 内容 body + 底部按钮右对齐
- 入场动画：scale 0.95 → 1，opacity 0 → 1，200ms

### 6.6 Toast

- 底部居中，距底 32px
- 圆角 radius-md
- 背景按语义色
- 3 秒自动消失
- 入场：上移 + 淡入，200ms

### 6.7 表格

- 表头：bg-hover，text-secondary，字号 13px
- 行高 48px
- 分割线 1px border
- hover 行背景 bg-hover
- 选中行背景 star-50 / star-900


## 七、布局规范

### 7.1 管理端（Qt 桌面）

```
┌─────────────────────────────────────────────────┐
│ TopBar (56px)  搜索 | 筛选 | 视图 | 批量 | 🔔   │
├─────────────────────────────────────────────────┤
│                                                 │
│  内容区（Grid / List / Detail）                  │
│  padding: 24px                                  │
│                                                 │
└─────────────────────────────────────────────────┘
```

**网格视图**：
- 卡片最小宽 240px，16:9
- 间距 16px
- 自适应列数：`floor((width - 24*2 + 16) / (240 + 16))`

**列表视图**：
- 行高 48px
- 列：勾选 / 班级 / 状态 / IP / 心跳 / 操作

**详情视图**：
- 左 60% 实时画面
- 右 40% 信息 + 操作
- 底部日志

### 7.2 Web 展板

```
┌─────────────────────────────────────────────────┐
│ 标题 + 在线数统计                                 │
├─────────────────────────────────────────────────┤
│  ┌────┐ ┌────┐ ┌────┐ ┌────┐ ┌────┐            │
│  │    │ │    │ │    │ │    │ │    │            │
│  └────┘ └────┘ └────┘ └────┘ └────┘            │
│  ┌────┐ ┌────┐ ┌────┐ ┌────┐ ┌────┐            │
│  └────┘ └────┘ └────┘ └────┘ └────┘            │
└─────────────────────────────────────────────────┘
```

- 全屏无滚动
- 网格自适应：大屏 5 列，中屏 4 列，小屏 3 列
- 深色锁定
- 告警卡片闪烁

### 7.3 Web 后台

```
┌────────┬────────────────────────────────────────┐
│        │  页面标题                  [主操作]     │
│ 侧边栏  ├────────────────────────────────────────┤
│ 224px  │                                        │
│        │  内容区（表格 / 表单）                  │
│        │  padding: 24px                         │
│        │                                        │
└────────┴────────────────────────────────────────┘
```

### 7.4 官网

- 单页长滚动
- 区块间距 128px
- 最大内容宽度 1152px
- Hero 全屏高度
- 深色星野背景


## 八、动效规范

| 场景 | 动效 | 时长 | 缓动 |
|---|---|---|---|
| hover | 背景色变化 | 120ms | ease-out |
| 按下 | 缩放 0.98 | 100ms | ease-out |
| 弹窗入场 | scale + opacity | 200ms | OutCubic |
| 页面切换 | 位移 + opacity | 200ms | OutCubic |
| Toast | 上移 + 淡入 | 200ms | OutCubic |
| 状态点呼吸 | scale + opacity | 1600ms | 循环 |
| 列表项出现 | scale + opacity | 200ms | OutBack |
| 主题切换 | 颜色过渡 | 300ms | ease |

**原则**：
- 只动画 GPU 友好属性：`opacity`、`transform`、`color`
- 不用动画 `width` / `height`
- 动效不超过 300ms（除循环动画）
- 提供"减少动效"选项（跟随系统）


## 九、深浅模式

### 9.1 切换策略

| 端 | 默认 | 可切换 |
|---|---|---|
| 管理端 | 跟随系统 | 是 |
| 展板 | 强制深色 | 否 |
| 后台 | 跟随系统 | 是 |
| 官网 | 强制深色 | 否 |
| 手机端 | 跟随系统 | 是 |

### 9.2 深色模式原则

- **不用纯黑**：底色 `#0A0E1A`，比纯黑柔和
- **降低饱和度**：主色从 `#3B82F6` 提到 `#60A5FA`
- **阴影换边框**：深色下阴影不可见，用 1px 边框区分层级
- **图片降亮**：快照加 10% 黑色遮罩，避免刺眼
- **对比度**：文字与背景 ≥ 4.5:1

### 9.3 切换实现

**QML**：
```qml
// Theme.qml 中 dark 属性变化，所有绑定自动更新
Behavior on bgBase { ColorAnimation { duration: 300 } }
```

**Web**：
```js
document.documentElement.classList.toggle('dark', isDark);
```
```css
/* 全局过渡 */
* { transition: background-color 300ms, color 300ms, border-color 300ms; }
```


## 十、图标

### 10.1 风格

- 线性图标，2px 描边
- 圆角端点
- 24×24 网格
- 不用填充图标（除状态点）

### 10.2 图标清单

| 功能 | 图标 |
|---|---|
| 锁屏 |  / lock |
| 关机 |  / power |
| 重启 | / rotate |
| 消息 |  / message |
| 文件 |  / folder |
| 进程 | / settings |
| 搜索 |  / search |
| 筛选 |  / filter |
| 告警 |  / bell |
| 设置 |  / settings |
| 返回 |  / arrow-left |
| 关闭 |  /  |

**实现**：
- Qt 端用website同款丝滑连贯svg图标
- Web 端用website同款丝滑连贯svg图标


## 十一、可访问性

| 维度 | 标准 | 实现 |
|---|---|---|
| 对比度 | 文字 ≥ 4.5:1 | 检查所有文字色 |
| 色盲 | 颜色 + 形状双重编码 | 状态点带图标/文字 |
| 键盘 | 所有操作可纯键盘 | Tab 焦点可见 |
| 焦点 | 焦点环 2px primary | 不能 `outline: none` |
| 字号 | 支持系统缩放 | 布局自适应 |
| 动效 | 支持减少动效 | 跟随 `prefers-reduced-motion` |


## 十二、响应式断点

### 12.1 Web 端

| 断点 | 宽度 | 布局 |
|---|---|---|
| sm | < 640px | 单列，移动端 |
| md | 640-1024px | 2 列 |
| lg | 1024-1440px | 3-4 列 |
| xl | > 1440px | 4-5 列 |

### 12.2 管理端

Qt 桌面端不严格响应式，但窗口缩放时：
- 网格列数自适应
- 详情视图左右比例可调
- 最小窗口 1024×768


## 十三、设计交付物

| 交付物 | 格式 | 用途 |
|---|---|---|
| 设计 token | QML + JS | 开发直接引用 |
| 组件库 | QML 组件 + Svelte 组件 | 复用 |
| 图标集 | SVG | 跨端 |
| 页面稿 | Figma / 手绘 | 参考 |
| 本规范 | Markdown | 团队对齐 |


## 十四、关键决策汇总

| 决策点 | 方案 |
|---|---|
| 主色 | 星蓝 #3B82F6 |
| 深色底 | #0A0E1A（星野黑） |
| 字体 | Inter + Microsoft YaHei UI |
| 间距 | 8 的倍数 |
| 圆角 | 6 / 10 / 16 |
| 阴影 | 浅色用阴影，深色用边框 |
| 动效 | 120-300ms，GPU 友好属性 |
| 状态编码 | 颜色 + 动效双重 |
| 展板 | 强制深色 |
| 图标 | 线性 2px 描边 |
| 可访问性 | 对比度 4.5:1 + 键盘可用 |


**一句话总结**：星集控的 UI 设计以"星蓝 + 星野黑"为视觉核心，所有端共享同一套设计 token（色彩/间距/圆角/动效）。管理端用 QML 实现，Web 端用 Tailwind，官网用深色星野风格。状态用颜色 + 动效双重编码，深浅模式视觉重量一致，动效克制且 GPU 友好。最关键的一条：**设计 token 必须跨端统一，QML 的 Theme.qml 和 Tailwind 的 config 是同一套值的两种写法**。