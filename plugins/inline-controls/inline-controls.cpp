#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/desktop/view/window/WindowBackend.hpp>
#include <hyprland/src/managers/fullscreen/FullscreenController.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/protocols/core/Compositor.hpp>
#include <hyprland/src/protocols/XDGShell.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/render/decorations/IHyprWindowDecoration.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <linux/input-event-codes.h>
#include <cairo/cairo.h>
#include <map>
#include <hyprland/src/managers/SessionLockManager.hpp>
#include <hyprland/src/protocols/InputCapture.hpp>
#include <hyprland/src/managers/SeatManager.hpp>
#include <cmath>
#include <algorithm>

namespace {
HANDLE plugin;
struct Watch {
    CHyprSignalListener resize, geometry;
    UP<SEventLoopDoLaterLock> pending, action;
    WP<IHyprWindowDecoration> bar;
};
std::map<void *, Watch> watches;
CHyprSignalListener opened, closed, fullscreen, floated, moved;

bool clipped(PHLWINDOW w) {
    if (!w || !w->mapped() || !w->backend().valid() || w->backend().traits().overrideRedirect ||
        w->onSpecialWorkspace())
        return false;
    if (Fullscreen::controller()->getFullscreenModes(w).internal == Fullscreen::FSMODE_FULLSCREEN)
        return false;
    const auto width = w->size(Desktop::View::IGeometric::GEOMETRIC_GOAL).x;
    const auto content = w->backend().geometry().box.width;
    const auto min = w->minSize().value_or(Vector2D{}).x;
    // Some clients honor the assigned width even below their minimum.
    // Only add controls when the actual title bar extends beyond its tile.
    return width > 0 && content > width + 1 && (min > width || content > w->backend().reportedSize().x + 1);
}

void click(PHLWINDOW w, int n) {
    const auto it = watches.find(w.get());
    if (it == watches.end())
        return;
    it->second.action = g_pEventLoopManager->doLaterLock([weak = PHLWINDOWREF(w), n] {
        const auto win = weak.lock();
        if (!win || !win->mapped() || !win->m_workspace || win->isHidden() || !clipped(win))
            return;
        if (n == 0) {
            // Use the same minimize handler and Dock restore path as native buttons.
            win->backend().m_events.stateRequest.emit(Desktop::View::SBackendStateRequest{.minimized = true});
        } else if (n == 1) {
            Desktop::focusState()->fullWindowFocus(win, Desktop::FOCUS_REASON_CLICK);
            const auto mode = Fullscreen::controller()->getFullscreenModes(win).internal == Fullscreen::FSMODE_MAXIMIZED
                                  ? Fullscreen::FSMODE_NONE
                                  : Fullscreen::FSMODE_MAXIMIZED;
            Fullscreen::controller()->setFullscreenMode(win, mode, mode);
        } else if (n == 2)
            win->sendClose();
    });
}

// No reserved height. The decoration stays inside the top-right corner.
// Hit testing uses the pointer's actual client, never the keyboard focus.
constexpr double WIDTH = 88;
constexpr double H = 28;
CHyprSignalListener motion, button;
PHLWINDOWREF hoverWindow, pressedWindow, reveal;
int hover = -1, pressed = -1;
uint32_t grabbed = 0;
CBox area(PHLWINDOW w) {
    auto b = w->getWindowMainSurfaceBox();
    const double width = std::min(WIDTH, std::max(0., b.width - 4.));
    double y = w->metadata().appID() == "com.mitchellh.ghostty" ? 9. : 6.;
    return {b.x + b.width - width - 2, b.y + y, width, H};
}
struct Target {
    PHLWINDOW w;
    int n = -1;
};
Target target() {
    if (!g_pSeatManager || !g_pSessionLockManager || g_pSessionLockManager->isSessionLocked() ||
        (PROTO::inputCapture && PROTO::inputCapture->isCaptured()))
        return {};
    const auto ptr = g_pSeatManager->m_state.pointerFocus.lock();
    if (!ptr)
        return {};
    const auto pos = g_pInputManager->getMouseCoordsInternal();
    for (auto &w : Desktop::windowState()->windows()) {
        auto it = watches.find(w.get());
        if (it == watches.end() || !it->second.bar.lock() || !w->mapped() || w->isHidden() ||
            w->backend().surface() != ptr || !clipped(w))
            continue;
        auto b = area(w);
        if (b.width < 12 || !b.containsPoint(pos))
            return {};
        return {w, std::clamp(int(3 * (pos.x - b.x) / b.width), 0, 2)};
    }
    return {};
}
void repaint(PHLWINDOW w) {
    if (w && w->mapped() && g_pHyprRenderer)
        g_pHyprRenderer->damageBox(area(w));
}
void move() {
    auto t = target();
    auto old = hoverWindow.lock();
    auto hidden = reveal.lock();
    if (hidden && hidden != t.w) {
        reveal.reset();
        repaint(hidden);
    }
    if (t.w == old && t.n == hover)
        return;
    hoverWindow = t.w;
    hover = t.n;
    repaint(old);
    repaint(t.w);
}
void handleButton(const IPointer::SButtonEvent &e, Event::SCallbackInfo &info) {
    if (e.button != BTN_LEFT && e.button != BTN_RIGHT)
        return;
    const auto t = target();
    if (e.state == WL_POINTER_BUTTON_STATE_PRESSED) {
        if (info.cancelled || grabbed || !t.w || t.w == reveal.lock() ||
            (static_cast<unsigned>(g_pInputManager->getModsFromAllKBs()) & 0x4d))
            return;
        grabbed = e.button;
        pressedWindow = t.w;
        pressed = t.n;
        info.cancelled = true;
    } else if (grabbed == e.button) {
        grabbed = 0;
        auto w = pressedWindow.lock();
        pressedWindow.reset();
        if (!info.cancelled && t.w && t.w == w && t.n == pressed) {
            if (e.button == BTN_RIGHT) {
                reveal = w;
                repaint(w);
            } else
                click(w, t.n);
        }
        pressed = -1;
        info.cancelled = true;
    }
}
class Controls final : public IHyprWindowDecoration {
    SP<Render::ITexture> tex;
    int lastWidth = 0, lastHeight = 0, lastHover = -1;
    bool firefox = false, ghostty = false;
    void paint(int width, int height, int hovered) {
        auto surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width, height);
        auto cr = cairo_create(surface);
        cairo_scale(cr, width / WIDTH, height / H);
        auto color = [&](unsigned c) {
            cairo_set_source_rgb(cr, ((c >> 16) & 255) / 255., ((c >> 8) & 255) / 255., (c & 255) / 255.);
        };
        color(firefox ? 0xaadeff : ghostty ? 0x24242b : 0xdff2fd);
        constexpr double r = 11;
        cairo_arc(cr, r, r, r, M_PI, 1.5 * M_PI);
        cairo_arc(cr, WIDTH - r, r, r, 1.5 * M_PI, 2 * M_PI);
        cairo_arc(cr, WIDTH - r, H - r, r, 0, .5 * M_PI);
        cairo_arc(cr, r, H - r, r, .5 * M_PI, M_PI);
        cairo_close_path(cr);
        cairo_fill(cr);
        cairo_set_line_width(cr, 1.32);
        cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
        cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND);
        for (int i = 0; i < 3; i++) {
            cairo_save(cr);
            cairo_translate(cr, WIDTH * (i + .5) / 3, H / 2);
            if (i == hovered) {
                color(i == 2 ? 0xd04752 : ghostty ? 0x51525d : 0x9dc9ef);
                cairo_arc(cr, 0, 0, 9, 0, 2 * M_PI);
                cairo_fill(cr);
            }
            color(ghostty || (i == 2 && i == hovered) ? 0xe9edf7 : 0x263440);
            if (i == 0) {
                cairo_move_to(cr, -5, -2.5);
                cairo_line_to(cr, 0, 2.5);
                cairo_line_to(cr, 5, -2.5);
            }
            if (i == 1) {
                cairo_move_to(cr, 0, -5.3);
                cairo_line_to(cr, 5.3, 0);
                cairo_line_to(cr, 0, 5.3);
                cairo_line_to(cr, -5.3, 0);
                cairo_close_path(cr);
            }
            if (i == 2) {
                cairo_move_to(cr, -4, -4);
                cairo_line_to(cr, 4, 4);
                cairo_move_to(cr, -4, 4);
                cairo_line_to(cr, 4, -4);
            }
            cairo_stroke(cr);
            cairo_restore(cr);
        }
        cairo_destroy(cr);
        cairo_surface_flush(surface);
        tex = g_pHyprRenderer->createTexture(surface);
        cairo_surface_destroy(surface);
    }

  public:
    explicit Controls(PHLWINDOW w) : IHyprWindowDecoration(w) {
        firefox = w->metadata().appID() == "org.mozilla.firefox";
        ghostty = w->metadata().appID() == "com.mitchellh.ghostty";
    }
    SDecorationPositioningInfo getPositioningInfo() override { return {}; }
    void onPositioningReply(const SDecorationPositioningReply &) override {}
    eDecorationType getDecorationType() override { return DECORATION_CUSTOM; }
    eDecorationLayer getDecorationLayer() override { return DECORATION_LAYER_OVER; }
    uint64_t getDecorationFlags() override { return DECORATION_NON_SOLID; }
    std::string getDisplayName() override { return "Inline window controls"; }
    void updateWindow(PHLWINDOW) override {}
    void damageEntire() override { repaint(owningWindow()); }
    void draw(Render::CRenderContext &ctx, PHLMONITOR mon, float const &a,
              const Render::SWindowRenderPresentation &pres) override {
        const auto w = owningWindow();
        if (!w || !mon || a <= 0 || w == reveal.lock() || !w->mapped())
            return;
        auto box = area(w);
        if (box.width < 12)
            return;
        int h = hoverWindow.lock() == w ? hover : -1;
        box.translate(pres.workspaceOffset + pres.floatingOffset - mon->m_position).scale(mon->m_scale).round();
        int width = box.width, height = box.height;
        if (width <= 0 || height <= 0 || width > 2048 || height > 512)
            return;
        if (!tex || lastWidth != width || lastHeight != height || lastHover != h) {
            paint(width, height, h);
            lastWidth = width;
            lastHeight = height;
            lastHover = h;
        }
        if (tex)
            (ctx.m_currentPass ? *ctx.m_currentPass : ctx.m_pass)
                .add(makeUnique<CTexPassElement>(CTexPassElement::SRenderData{.tex = tex, .box = box, .a = a}));
    }
};
void schedule(PHLWINDOW win) {
    if (!win)
        return;
    const auto it = watches.find(win.get());
    if (it == watches.end())
        return;
    it->second.pending = g_pEventLoopManager->doLaterLock([weak = PHLWINDOWREF(win)] {
        auto w = weak.lock();
        if (!w || !w->mapped())
            return;
        auto it = watches.find(w.get());
        if (it == watches.end())
            return;
        auto &ref = it->second.bar;
        auto bar = ref.lock();
        const bool show = clipped(w);
        if (show && !bar) {
            auto deco = makeShared<Controls>(w);
            ref = deco;
            HyprlandAPI::addWindowDecoration(plugin, w, deco);
        } else if (!show && bar) {
            ref.reset();
            HyprlandAPI::removeWindowDecoration(plugin, bar.get());
            repaint(w);
        }
    });
}
void watch(PHLWINDOW w) {
    if (!w || !w->mapped())
        return;
    auto refresh = [weak = PHLWINDOWREF(w)] { schedule(weak.lock()); };
    auto &entry = watches[w.get()];
    entry.resize = w->m_events.resize.listen(refresh);
    entry.geometry = w->backend().m_events.geometryChanged.listen(refresh);
    schedule(w);
}
} // namespace
APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }
APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE h) {
    if (std::string(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash())
        throw std::runtime_error("Hyprland version mismatch");
    plugin = h;
    auto &events = Event::bus()->m_events.window;
    opened = events.openLate.listen(watch);
    closed = events.close.listen([](PHLWINDOW w) { watches.erase(w.get()); });
    fullscreen = events.fullscreen.listen(schedule);
    moved = events.moveToWorkspace.listen([](PHLWINDOW w, PHLWORKSPACE) { schedule(w); });
    floated = events.floating.listen(schedule);
    auto &mouse = Event::bus()->m_events.input.mouse;
    motion = mouse.move.listen([](Vector2D, Event::SCallbackInfo &) { move(); });
    button = mouse.button.listen(handleButton);
    for (auto &w : Desktop::windowState()->windows())
        watch(w);
    return {"inline-controls", "Controls for clipped window headers", "Local", "1"};
}
APICALL EXPORT void PLUGIN_EXIT() {
    motion.reset();
    button.reset();
    opened.reset();
    closed.reset();
    fullscreen.reset();
    floated.reset();
    moved.reset();
    watches.clear();
}
