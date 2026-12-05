.pragma library

// ArcPresets 应用：stylePreset 先、cornerPreset 后（真源码「后加的 preset 赢」）。
function applyPreset(presets, stylePreset, cornerPreset, side, flatKey, base) {
    var sets = [presets[stylePreset], presets[cornerPreset]];
    var txt;
    for (var i = 0; i < sets.length; i++) {
        var s = sets[i];
        if (s && s[side] && s[side][flatKey] !== undefined) txt = s[side][flatKey];
    }
    if (txt === undefined) return base;
    return coerce(txt, base);
}

// 基线里值恒为字符串；按基值形态还原成 QML 需要的类型（ArcTokenValueParser 的等价物）。
function coerce(txt, base) {
    if (Array.isArray(base)) {
        var p = String(txt).split(",");
        var a = [];
        for (var i = 0; i < p.length; i++) a.push(parseFloat(p[i]) || 0);
        if (a.length === 1) return [a[0], a[0], a[0], a[0]];
        while (a.length < 4) a.push(a[a.length - 1]);
        return a;
    }
    if (typeof base === "number") {
        if (txt === "Normal") return 400;   // Pixel: WeightMedium = Normal
        var n = parseFloat(txt);
        return isNaN(n) ? base : n;
    }
    var s = String(txt);
    // TryParseColor 兼容 #RRGGBB / #AARRGGBB；统一补成 8 位，
    // 否则 fade() 会把 6 位当成 "AARRGGBB" 砍掉两位通道。
    if (s.charAt(0) === "#" && s.length === 7) return "#FF" + s.substring(1);
    if (s.charAt(0) === "#" && s.length === 4)
        return "#FF" + s.charAt(1)+s.charAt(1)+s.charAt(2)+s.charAt(2)+s.charAt(3)+s.charAt(3);
    return txt;
}
