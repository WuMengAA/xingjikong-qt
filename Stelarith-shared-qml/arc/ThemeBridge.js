.pragma library

// Arc 颜色键 → 项目 Theme 令牌（Theme.color.*）。返回 "" 表示未映射，调用方回落到 Arc 原表。
function map(C, key) {
    if (!C) return "";
    switch (key) {
    case "Background":     return C.background;
    case "Surface":        return C.surface;
    case "SurfaceVariant": return C.surfaceVariant;
    case "Foreground":     return C.textPrimary;
    case "TextPrimary":    return C.textPrimary;
    case "TextSecondary":  return C.textSecondary;
    case "TextTertiary":   return C.textSecondary;
    case "Border":         return C.line;
    case "Divider":        return C.line;
    case "Danger":         return C.destructive;
    case "Error":          return C.destructive;
    case "Success":        return C.success;
    case "Warning":        return C.warning;
    case "Accent":         return C.primary;
    case "Primary":        return C.primary;
    default:               return "";
    }
}
