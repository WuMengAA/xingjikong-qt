// 星集控 · 广播站 v3 包入口脚本。
// 网络、排期、远控与回执都由宿主内置 broadcast.station 模块负责；
// 这里只提供退化占位 UI（宿主命中 broadcast.station 时不会展示这张卡）。
function onStart() {
  return {
    type: "card",
    title: "星集控 · 广播站",
    children: [
      { type: "text", text: "宿主内置广播站页面加载中。若看到此页而非广播站界面，说明当前被控端缺少 broadcast.station 宿主模块。" }
    ]
  };
}