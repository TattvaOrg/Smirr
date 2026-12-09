.pragma library

// Pure-JS TOML parser & serializer for ~/.config/drizzle/config.toml
// Mirrors Drizzle's Config, BarConfig, and LowRamOptions schemas while mapping
// theme presets strictly to DewShell's GLSL ("glass") and "blur" modes.

function defaultLowRamOptions() {
    return {
        animations: false,
        tooltips: false,
        applets: false,
        high_res_icons: false,
        gpu_glass: false
    };
}

function defaultBar(id, name) {
    return {
        id: id || "bar-1",
        name: name || "Main Bar",
        enabled: true,
        filter: "all",                  // all | pinned-only | open-only | workspace-focused
        theme: "glass",                 // glass (Dew GLSL) | blur
        position: "bottom",             // bottom | top | left | right
        alignment: "center",            // center | start | end
        visibility: "always-show",      // always-show | auto-hide | smart-hide
        window_grouping: "badge",       // badge | separate
        badge_color: "#ef4444",
        icon_size: 48,
        magnification_enabled: true,
        magnification_scale: 1.55,
        magnification_radius: 88,
        bounce_enabled: true,
        drag_reorder_enabled: true,
        animation_speed: 1.0,
        bottom_margin: 4,
        icon_spacing: 10,
        liquid_glass_strength: 1.0,
        glass_icon_mode: "off",         // off | inverse
        applets: [],                    // ["app-launcher", "system-monitor", "clock"]
        pinned_apps: []
    };
}

function defaultConfig() {
    return {
        theme: "glass",
        position: "bottom",
        alignment: "center",
        visibility: "always-show",
        window_grouping: "badge",
        badge_color: "#ef4444",
        bar_filter: "all",
        icon_size: 48,
        magnification_enabled: true,
        magnification_scale: 1.55,
        magnification_radius: 88,
        bounce_enabled: true,
        drag_reorder_enabled: true,
        animation_speed: 1.0,
        bottom_margin: 4,
        icon_spacing: 10,
        liquid_glass_strength: 1.0,
        glass_icon_mode: "off",
        applets: [],
        pinned_apps: [],
        bars: [],
        low_ram_mode: false,
        low_ram_options: defaultLowRamOptions()
    };
}

function normalizeTheme(v) {
    var s = String(v || "").trim().toLowerCase();
    if (s === "blur" || s === "blure" || s === "frosted") return "blur";
    if (s === "transparent" || s === "transprent" || s === "clear-transparent") return "transparent";
    return "glass";
}

function themeToToml(v) {
    var t = normalizeTheme(v);
    if (t === "blur") return "blur";
    if (t === "transparent") return "transparent";
    return "liquid-glass";
}

function normalizeEnum(v, allowed, fallback) {
    var s = String(v || "").trim().toLowerCase();
    for (var i = 0; i < allowed.length; i++) {
        if (allowed[i] === s) return s;
    }
    return fallback;
}

function clampNum(v, lo, hi, fallback) {
    var n = Number(v);
    if (!isFinite(n)) return fallback;
    return Math.max(lo, Math.min(hi, n));
}

function cloneObj(o) {
    return JSON.parse(JSON.stringify(o));
}

function normalizeBar(raw, idx) {
    var d = defaultBar("bar-" + (idx + 1), "Bar " + (idx + 1));
    if (!raw || typeof raw !== "object") return d;
    d.id = String(raw.id || d.id);
    d.name = String(raw.name || d.name);
    d.enabled = raw.enabled !== undefined ? !!raw.enabled : true;
    d.filter = normalizeEnum(raw.filter, ["all", "pinned-only", "open-only", "workspace-focused"], "all");
    d.theme = normalizeTheme(raw.theme);
    d.position = normalizeEnum(raw.position, ["bottom", "top", "left", "right"], "bottom");
    d.alignment = normalizeEnum(raw.alignment, ["center", "start", "end"], "center");
    d.visibility = normalizeEnum(raw.visibility, ["always-show", "auto-hide", "smart-hide"], "always-show");
    d.window_grouping = normalizeEnum(raw.window_grouping, ["badge", "separate"], "badge");
    d.badge_color = /^#[0-9a-fA-F]{6}$/.test(String(raw.badge_color || "")) ? String(raw.badge_color).toLowerCase() : "#ef4444";
    d.icon_size = clampNum(raw.icon_size, 24, 128, 48);
    d.magnification_enabled = raw.magnification_enabled !== undefined ? !!raw.magnification_enabled : true;
    d.magnification_scale = clampNum(raw.magnification_scale, 1.0, 2.5, 1.55);
    d.magnification_radius = clampNum(raw.magnification_radius, 30, 220, 88);
    d.bounce_enabled = raw.bounce_enabled !== undefined ? !!raw.bounce_enabled : true;
    d.drag_reorder_enabled = raw.drag_reorder_enabled !== undefined ? !!raw.drag_reorder_enabled : true;
    d.animation_speed = clampNum(raw.animation_speed, 0.25, 3.0, 1.0);
    d.bottom_margin = clampNum(raw.bottom_margin, 0, 64, 4);
    d.icon_spacing = clampNum(raw.icon_spacing, 0, 32, 10);
    d.liquid_glass_strength = clampNum(raw.liquid_glass_strength, 0.0, 2.0, 1.0);
    d.glass_icon_mode = normalizeEnum(raw.glass_icon_mode, ["off", "inverse"], "off");
    d.applets = Array.isArray(raw.applets)
        ? raw.applets.filter(function(a) { return a === "app-launcher" || a === "system-monitor" || a === "clock"; })
        : [];
    d.pinned_apps = Array.isArray(raw.pinned_apps)
        ? raw.pinned_apps.map(function(p) { return String(p); })
        : [];
    return d;
}

function primaryAsBar(cfg) {
    var b = normalizeBar(cfg, 0);
    b.id = "bar-1";
    b.name = "Main Bar";
    b.enabled = true;
    b.filter = normalizeEnum(cfg.bar_filter, ["all", "pinned-only", "open-only", "workspace-focused"], "all");
    return b;
}

function effectiveBars(cfg) {
    var c = cfg || defaultConfig();
    if (Array.isArray(c.bars) && c.bars.length > 0) {
        return c.bars.map(function(b, i) { return normalizeBar(b, i); });
    }
    return [primaryAsBar(c)];
}

// Strip inline comments outside quotes
function stripComment(line) {
    var inStr = false;
    var quote = "";
    var esc = false;
    for (var i = 0; i < line.length; i++) {
        var ch = line.charAt(i);
        if (esc) { esc = false; continue; }
        if (inStr) {
            if (ch === "\\" && quote === "\"") { esc = true; continue; }
            if (ch === quote) inStr = false;
        } else {
            if (ch === "\"" || ch === "'") { inStr = true; quote = ch; }
            else if (ch === "#") return line.slice(0, i);
        }
    }
    return line;
}

function splitTopLevelArray(inner) {
    var items = [];
    var cur = "";
    var inStr = false;
    var quote = "";
    var esc = false;
    var depth = 0;
    for (var i = 0; i < inner.length; i++) {
        var ch = inner.charAt(i);
        if (esc) { cur += ch; esc = false; continue; }
        if (inStr) {
            cur += ch;
            if (ch === "\\" && quote === "\"") esc = true;
            else if (ch === quote) inStr = false;
        } else {
            if (ch === "\"" || ch === "'") { inStr = true; quote = ch; cur += ch; }
            else if (ch === "[") { depth++; cur += ch; }
            else if (ch === "]") { depth--; cur += ch; }
            else if (ch === "," && depth === 0) {
                if (cur.trim() !== "") items.push(cur.trim());
                cur = "";
            } else {
                cur += ch;
            }
        }
    }
    if (cur.trim() !== "") items.push(cur.trim());
    return items;
}

function parseValue(raw) {
    var s = raw.trim();
    if (s === "true") return true;
    if (s === "false") return false;
    if ((s.charAt(0) === "\"" && s.charAt(s.length - 1) === "\"") ||
        (s.charAt(0) === "'" && s.charAt(s.length - 1) === "'")) {
        var inner = s.slice(1, -1);
        if (s.charAt(0) === "\"") {
            inner = inner.replace(/\\"/g, "\"").replace(/\\\\/g, "\\").replace(/\\n/g, "\n").replace(/\\t/g, "\t");
        }
        return inner;
    }
    if (s.charAt(0) === "[" && s.charAt(s.length - 1) === "]") {
        var parts = splitTopLevelArray(s.slice(1, -1));
        return parts.map(parseValue);
    }
    if (/^[+-]?[0-9]+(\.[0-9]+)?$/.test(s)) {
        return Number(s);
    }
    return s;
}

function parseToml(text) {
    var rawCfg = defaultConfig();
    var lines = String(text || "").split(/\r?\n/);
    var section = "root";
    var curBar = null;

    var i = 0;
    while (i < lines.length) {
        var line = stripComment(lines[i]).trim();
        i++;
        if (line === "") continue;

        if (line.indexOf("[[") === 0 && line.lastIndexOf("]]") === line.length - 2) {
            var arrName = line.slice(2, -2).trim();
            if (arrName === "bars") {
                curBar = {};
                rawCfg.bars.push(curBar);
                section = "bars";
            } else {
                section = "other";
            }
            continue;
        }
        if (line.charAt(0) === "[" && line.charAt(line.length - 1) === "]") {
            var secName = line.slice(1, -1).trim();
            if (secName === "low_ram_options") section = "low_ram_options";
            else section = "other";
            continue;
        }

        var eq = line.indexOf("=");
        if (eq <= 0) continue;
        var key = line.slice(0, eq).trim().replace(/^["']|["']$/g, "");
        var valStr = line.slice(eq + 1).trim();

        // Handle multi-line arrays
        while (valStr.charAt(0) === "[" && valStr.charAt(valStr.length - 1) !== "]" && i < lines.length) {
            var nextLine = stripComment(lines[i]).trim();
            i++;
            if (nextLine !== "") valStr += " " + nextLine;
        }

        var val = parseValue(valStr);
        if (section === "root") {
            rawCfg[key] = val;
        } else if (section === "low_ram_options") {
            rawCfg.low_ram_options[key] = !!val;
        } else if (section === "bars" && curBar) {
            curBar[key] = val;
        }
    }

    var cfg = defaultConfig();
    cfg.theme = normalizeTheme(rawCfg.theme);
    cfg.position = normalizeEnum(rawCfg.position, ["bottom", "top", "left", "right"], "bottom");
    cfg.alignment = normalizeEnum(rawCfg.alignment, ["center", "start", "end"], "center");
    cfg.visibility = normalizeEnum(rawCfg.visibility, ["always-show", "auto-hide", "smart-hide"], "always-show");
    cfg.window_grouping = normalizeEnum(rawCfg.window_grouping, ["badge", "separate"], "badge");
    cfg.badge_color = /^#[0-9a-fA-F]{6}$/.test(String(rawCfg.badge_color || "")) ? String(rawCfg.badge_color).toLowerCase() : "#ef4444";
    cfg.bar_filter = normalizeEnum(rawCfg.bar_filter, ["all", "pinned-only", "open-only", "workspace-focused"], "all");
    cfg.icon_size = clampNum(rawCfg.icon_size, 24, 128, 48);
    cfg.magnification_enabled = rawCfg.magnification_enabled !== undefined ? !!rawCfg.magnification_enabled : true;
    cfg.magnification_scale = clampNum(rawCfg.magnification_scale, 1.0, 2.5, 1.55);
    cfg.magnification_radius = clampNum(rawCfg.magnification_radius, 30, 220, 88);
    cfg.bounce_enabled = rawCfg.bounce_enabled !== undefined ? !!rawCfg.bounce_enabled : true;
    cfg.drag_reorder_enabled = rawCfg.drag_reorder_enabled !== undefined ? !!rawCfg.drag_reorder_enabled : true;
    cfg.animation_speed = clampNum(rawCfg.animation_speed, 0.25, 3.0, 1.0);
    cfg.bottom_margin = clampNum(rawCfg.bottom_margin, 0, 64, 4);
    cfg.icon_spacing = clampNum(rawCfg.icon_spacing, 0, 32, 10);
    cfg.liquid_glass_strength = clampNum(rawCfg.liquid_glass_strength, 0.0, 2.0, 1.0);
    cfg.glass_icon_mode = normalizeEnum(rawCfg.glass_icon_mode, ["off", "inverse"], "off");
    cfg.applets = Array.isArray(rawCfg.applets)
        ? rawCfg.applets.filter(function(a) { return a === "app-launcher" || a === "system-monitor" || a === "clock"; })
        : [];
    cfg.pinned_apps = Array.isArray(rawCfg.pinned_apps)
        ? rawCfg.pinned_apps.map(function(p) { return String(p); })
        : [];
    cfg.low_ram_mode = !!rawCfg.low_ram_mode;
    cfg.low_ram_options = {
        animations: !!(rawCfg.low_ram_options && rawCfg.low_ram_options.animations),
        tooltips: !!(rawCfg.low_ram_options && rawCfg.low_ram_options.tooltips),
        applets: !!(rawCfg.low_ram_options && rawCfg.low_ram_options.applets),
        high_res_icons: !!(rawCfg.low_ram_options && rawCfg.low_ram_options.high_res_icons),
        gpu_glass: !!(rawCfg.low_ram_options && rawCfg.low_ram_options.gpu_glass)
    };
    cfg.bars = Array.isArray(rawCfg.bars)
        ? rawCfg.bars.map(function(b, idx) { return normalizeBar(b, idx); })
        : [];
    return cfg;
}

function tomlStr(s) {
    return "\"" + String(s).replace(/\\/g, "\\\\").replace(/"/g, "\\\"") + "\"";
}

function tomlStrArray(arr) {
    if (!Array.isArray(arr) || arr.length === 0) return "[]";
    return "[" + arr.map(tomlStr).join(", ") + "]";
}

function tomlNum(n) {
    var v = Number(n);
    if (!isFinite(v)) return "0";
    return (Math.round(v * 100) / 100).toString();
}

function serializeToml(cfg) {
    var c = cfg || defaultConfig();
    var lines = [];
    lines.push("# Drizzle Dock Configuration (managed by Dew Settings)");
    lines.push("theme = " + tomlStr(themeToToml(c.theme)));
    lines.push("position = " + tomlStr(c.position));
    lines.push("alignment = " + tomlStr(c.alignment));
    lines.push("visibility = " + tomlStr(c.visibility));
    lines.push("window_grouping = " + tomlStr(c.window_grouping));
    lines.push("badge_color = " + tomlStr(c.badge_color));
    lines.push("bar_filter = " + tomlStr(c.bar_filter));
    lines.push("icon_size = " + tomlNum(c.icon_size));
    lines.push("magnification_enabled = " + (c.magnification_enabled ? "true" : "false"));
    lines.push("magnification_scale = " + tomlNum(c.magnification_scale));
    lines.push("magnification_radius = " + tomlNum(c.magnification_radius));
    lines.push("bounce_enabled = " + (c.bounce_enabled ? "true" : "false"));
    lines.push("drag_reorder_enabled = " + (c.drag_reorder_enabled ? "true" : "false"));
    lines.push("animation_speed = " + tomlNum(c.animation_speed));
    lines.push("bottom_margin = " + tomlNum(c.bottom_margin));
    lines.push("icon_spacing = " + tomlNum(c.icon_spacing));
    lines.push("liquid_glass_strength = " + tomlNum(c.liquid_glass_strength));
    lines.push("glass_icon_mode = " + tomlStr(c.glass_icon_mode));
    lines.push("applets = " + tomlStrArray(c.applets));
    lines.push("pinned_apps = " + tomlStrArray(c.pinned_apps));
    lines.push("low_ram_mode = " + (c.low_ram_mode ? "true" : "false"));
    lines.push("");
    lines.push("[low_ram_options]");
    var lro = c.low_ram_options || defaultLowRamOptions();
    lines.push("animations = " + (lro.animations ? "true" : "false"));
    lines.push("tooltips = " + (lro.tooltips ? "true" : "false"));
    lines.push("applets = " + (lro.applets ? "true" : "false"));
    lines.push("high_res_icons = " + (lro.high_res_icons ? "true" : "false"));
    lines.push("gpu_glass = " + (lro.gpu_glass ? "true" : "false"));

    if (Array.isArray(c.bars) && c.bars.length > 0) {
        for (var i = 0; i < c.bars.length; i++) {
            var b = normalizeBar(c.bars[i], i);
            lines.push("");
            lines.push("[[bars]]");
            lines.push("id = " + tomlStr(b.id));
            lines.push("name = " + tomlStr(b.name));
            lines.push("enabled = " + (b.enabled ? "true" : "false"));
            lines.push("filter = " + tomlStr(b.filter));
            lines.push("theme = " + tomlStr(themeToToml(b.theme)));
            lines.push("position = " + tomlStr(b.position));
            lines.push("alignment = " + tomlStr(b.alignment));
            lines.push("visibility = " + tomlStr(b.visibility));
            lines.push("window_grouping = " + tomlStr(b.window_grouping));
            lines.push("badge_color = " + tomlStr(b.badge_color));
            lines.push("icon_size = " + tomlNum(b.icon_size));
            lines.push("magnification_enabled = " + (b.magnification_enabled ? "true" : "false"));
            lines.push("magnification_scale = " + tomlNum(b.magnification_scale));
            lines.push("magnification_radius = " + tomlNum(b.magnification_radius));
            lines.push("bounce_enabled = " + (b.bounce_enabled ? "true" : "false"));
            lines.push("drag_reorder_enabled = " + (b.drag_reorder_enabled ? "true" : "false"));
            lines.push("animation_speed = " + tomlNum(b.animation_speed));
            lines.push("bottom_margin = " + tomlNum(b.bottom_margin));
            lines.push("icon_spacing = " + tomlNum(b.icon_spacing));
            lines.push("liquid_glass_strength = " + tomlNum(b.liquid_glass_strength));
            lines.push("glass_icon_mode = " + tomlStr(b.glass_icon_mode));
            lines.push("applets = " + tomlStrArray(b.applets));
            lines.push("pinned_apps = " + tomlStrArray(b.pinned_apps));
        }
    }
    lines.push("");
    return lines.join("\n");
}
