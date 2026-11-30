-- =============================================================================
-- IbashoOS (Komorebi) — Hyprland 0.57+ Native Lua Configuration
-- Unified Wabi-Sabi "Flow" Aesthetic (Everforest / Warm Cedar / Mist)
-- =============================================================================

-- Monitor: auto-detect preferred resolution & refresh rate
hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = 1,
})

-- Core programs
local terminal    = "foot"
local fileManager = "dolphin"
local browser     = "firefox"
local menu        = "ibasho-menu launcher"

-- Base Wayland, Qt6/Dolphin, GTK & Electron environment
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("XDG_SESSION_DESKTOP", "Hyprland")
hl.env("XDG_MENU_PREFIX", "arch-")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
hl.env("GDK_BACKEND", "wayland,x11,*")
hl.env("SDL_VIDEODRIVER", "wayland,x11")
hl.env("MOZ_ENABLE_WAYLAND", "1")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")

-- Autostart seamless IbashoOS desktop shell & services
hl.on("hyprland.start", function()
    hl.exec_cmd("sh -c 'dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE HYPRLAND_INSTANCE_SIGNATURE QT_QPA_PLATFORM QT_QPA_PLATFORMTHEME QT_QUICK_BACKEND 2>/dev/null || true; systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE HYPRLAND_INSTANCE_SIGNATURE QT_QPA_PLATFORM QT_QPA_PLATFORMTHEME QT_QUICK_BACKEND 2>/dev/null || true; systemctl --user daemon-reload && systemctl --user restart ibasho-shell.service || ibasho-shell-run'")
    hl.exec_cmd("/usr/lib/polkit-kde-authentication-agent-1")
    hl.exec_cmd("mako")
    hl.exec_cmd("ibasho-wallpaper --restore")
    hl.exec_cmd("hypridle")
    hl.exec_cmd("wl-paste --type text --watch cliphist store")
    hl.exec_cmd("wl-paste --type image --watch cliphist store")
    hl.exec_cmd("nm-applet --indicator")
end)

-- =============================================================================
-- Look & Feel (Unified Wabi-Sabi Flow — blends effortlessly with wallpapers)
-- =============================================================================
hl.config({
    general = {
        gaps_in          = 6,
        gaps_out         = 12,
        border_size      = 1,
        resize_on_border = true,
        allow_tearing    = false,
        layout           = "dwindle",

        col = {
            active_border   = { colors = { "rgba(a7c080bb)", "rgba(dbbc7fbb)" }, angle = 45 },
            inactive_border = "rgba(2a332e88)",
        },
    },

    decoration = {
        rounding         = 10,
        rounding_power   = 2,
        active_opacity   = 1.0,
        inactive_opacity = 0.96,

        shadow = {
            enabled      = false,
            range        = 12,
            render_power = 3,
            color        = 0x88101412,
        },

        blur = {
            enabled  = false,
            size     = 5,
            passes   = 2,
            vibrancy = 0.14,
        },
    },

    animations = {
        enabled = true,
    },

    dwindle = {
        preserve_split = true,
    },

    misc = {
        force_default_wallpaper = 0,
        disable_hyprland_logo   = true,
        key_press_enables_dpms  = true,
        mouse_move_enables_dpms = true,
    },

    layers = {
        allow_new_top_layers_over_existing_fullscreen = true,
    },

    input = {
        kb_layout          = "us,ru",
        kb_options         = "grp:alt_shift_toggle",
        follow_mouse       = 1,
        sensitivity        = 0,
        numlock_by_default = true,

        touchpad = {
            natural_scroll       = false,
            disable_while_typing = true,
            tap_to_click         = true,
            scroll_factor        = 0.85,
        },
    },

    gestures = {
        workspace_swipe_distance           = 380,
        workspace_swipe_cancel_ratio       = 0.45,
        workspace_swipe_min_speed_to_force = 35,
    },
})

-- Intentional 3-finger horizontal workspace swipe for laptops
hl.gesture({
    fingers   = 3,
    direction = "horizontal",
    action    = "workspace",
})

-- Silky, natural curves (bare metal; VM profile overrides for snappy speed)
hl.curve("komorebi", { type = "bezier", points = { {0.22, 1.0}, {0.36, 1.0} } })
hl.curve("softOut",  { type = "bezier", points = { {0.16, 1.0}, {0.30, 1.0} } })

hl.animation({ leaf = "global",     enabled = true, speed = 5,   bezier = "komorebi" })
hl.animation({ leaf = "border",     enabled = true, speed = 4,   bezier = "komorebi" })
hl.animation({ leaf = "windows",    enabled = true, speed = 3.2, bezier = "komorebi", style = "popin 92%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 2.2, bezier = "softOut",  style = "popin 92%" })
hl.animation({ leaf = "fade",       enabled = true, speed = 2.5, bezier = "softOut" })
hl.animation({ leaf = "layers",     enabled = true, speed = 2.5, bezier = "komorebi", style = "fade" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 2.4, bezier = "komorebi", style = "slide" })

-- =============================================================================
-- Hardware Profile Override (auto-generated from ibasho-hw: vm-safe / cozy-lite / cozy-full)
-- =============================================================================
pcall(require, "ibasho_hw")

-- =============================================================================
-- Keybindings (Super = Windows key)
-- =============================================================================
local mainMod = "SUPER"

-- Core apps
hl.bind(mainMod .. " + Return", hl.dsp.exec_cmd(terminal))
hl.bind(mainMod .. " + D",      hl.dsp.exec_cmd(menu))
hl.bind(mainMod .. " + Space",  hl.dsp.exec_cmd(menu))
hl.bind(mainMod .. " + E",      hl.dsp.exec_cmd(fileManager))
hl.bind(mainMod .. " + B",      hl.dsp.exec_cmd(browser))
hl.bind(mainMod .. " + W",      hl.dsp.exec_cmd("ibasho-wallpaper"))
hl.bind(mainMod .. " + N",      hl.dsp.exec_cmd("ibasho-menu control"))
hl.bind(mainMod .. " + Escape", hl.dsp.exec_cmd("ibasho-menu power"))
hl.bind(mainMod .. " + L",      hl.dsp.exec_cmd("hyprlock"))
hl.bind(mainMod .. " + C",      hl.dsp.exec_cmd("cliphist list | fuzzel --dmenu -p 'Clipboard: ' | cliphist decode | wl-copy"))

-- Window management
hl.bind(mainMod .. " + Q",         hl.dsp.window.close())
hl.bind(mainMod .. " + V",         hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + F",         hl.dsp.window.fullscreen())
hl.bind(mainMod .. " + J",         hl.dsp.layout("togglesplit"))
hl.bind(mainMod .. " + SHIFT + R", hl.dsp.exec_cmd("sh -c 'hyprctl reload && systemctl --user restart ibasho-shell.service && notify-send \"居場所  IbashoOS\" \"Hyprland & QuickShell reloaded\"'"))
hl.bind(mainMod .. " + SHIFT + M", hl.dsp.exit())

-- Screenshots (region -> clipboard + ~/Pictures/Screenshots)
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.exec_cmd("sh -c 'mkdir -p ~/Pictures/Screenshots && f=~/Pictures/Screenshots/$(date +%Y-%m-%d_%H-%M-%S).png && grim -g \"$(slurp)\" \"$f\" && wl-copy < \"$f\" && notify-send \"居場所  IbashoOS\" \"Screenshot saved & copied\"'"))
hl.bind("Print",                   hl.dsp.exec_cmd("sh -c 'mkdir -p ~/Pictures/Screenshots && f=~/Pictures/Screenshots/$(date +%Y-%m-%d_%H-%M-%S).png && grim \"$f\" && wl-copy < \"$f\" && notify-send \"居場所  IbashoOS\" \"Fullscreen screenshot saved\"'"))

-- Focus navigation
hl.bind(mainMod .. " + left",  hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + up",    hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + down",  hl.dsp.focus({ direction = "down" }))

-- Workspaces 1..9 (and 0 -> 10)
for i = 1, 10 do
    local key = i % 10
    hl.bind(mainMod .. " + " .. key,         hl.dsp.focus({ workspace = i }))
    hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end

hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))

-- Mouse move & resize
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- PipeWire audio, laptop brightness & media controls (with QuickShell bottom OSD)
hl.bind("XF86AudioRaiseVolume",  hl.dsp.exec_cmd("ibasho-osd vol-up"),      { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume",  hl.dsp.exec_cmd("ibasho-osd vol-down"),    { locked = true, repeating = true })
hl.bind("XF86AudioMute",         hl.dsp.exec_cmd("ibasho-osd vol-mute"),    { locked = true, repeating = true })
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("ibasho-osd bright-up"),   { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("ibasho-osd bright-down"), { locked = true, repeating = true })
hl.bind("XF86AudioPlay",         hl.dsp.exec_cmd("playerctl play-pause"),   { locked = true })
hl.bind("XF86AudioNext",         hl.dsp.exec_cmd("playerctl next"),         { locked = true })
hl.bind("XF86AudioPrev",         hl.dsp.exec_cmd("playerctl previous"),     { locked = true })

-- =============================================================================
-- Window Rules
-- =============================================================================
hl.window_rule({
    name           = "suppress-maximize-events",
    match          = { class = ".*" },
    suppress_event = "maximize",
})

hl.window_rule({
    name  = "ibasho-floating-tools",
    match = { class = "^(pavucontrol|blueman-manager|nm-connection-editor|nwg-look|qt6ct)$" },
    float = true,
})
