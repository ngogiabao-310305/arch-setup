#include <algorithm>
#include <vector>
#include <chrono>
#include <cmath>
#include <stdexcept>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/config/ConfigValue.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/state/ViewState.hpp>
#include <hyprland/src/desktop/state/ViewHitTester.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/desktop/view/window/WindowPresentation.hpp>
#include <hyprland/src/managers/SessionLockManager.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/managers/fullscreen/FullscreenController.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/protocols/InputCapture.hpp>
#include <hyprland/src/render/Renderer.hpp>

namespace {
using namespace std::chrono_literals;
using Clock = std::chrono::steady_clock;
using namespace Fullscreen;
using Geo = Desktop::View::IGeometric;

CHyprSignalListener wheel, lock, closeWin, workspace, moved, reload, monitor, floating;
SP<CEventLoopTimer> timer;
struct Preview {
    PHLWINDOWREF window;
    PHLWORKSPACEREF workspace;
    CBox tile, full, last;
    double x = 0, velocity = 0;
};
struct Gesture {
    Preview current;
    std::vector<Preview> returning;
    Vector2D pointer;
    bool live = false, fromMax = false, settling = false, inGap = false;
    double target = 0, rate = 0;
    int direction = 0;
    Clock::time_point tick, input;
} g;

bool allowed() {
    return g_pSessionLockManager && !g_pSessionLockManager->isSessionLocked() &&
           (!PROTO::inputCapture || !PROTO::inputCapture->isCaptured());
}
bool chord() {
    if (!g_pInputManager)
        return false;
    const auto m = static_cast<unsigned>(g_pInputManager->getModsFromAllKBs());
    constexpr auto locks =
        static_cast<unsigned>(Input::HL_MODIFIER_CAPS) | static_cast<unsigned>(Input::HL_MODIFIER_MOD2);
    return (m & ~locks) ==
           (static_cast<unsigned>(Input::HL_MODIFIER_CTRL) | static_cast<unsigned>(Input::HL_MODIFIER_SHIFT));
}
PHLWINDOW underPointer() {
    const auto surface = g_pSeatManager->m_state.pointerFocus.lock();
    if (!surface)
        return {};
    const auto pos = g_pInputManager->getMouseCoordsInternal();
    for (auto &w : Desktop::windowState()->windows())
        if (w && w->mapped() && !w->isHidden() && w->backend().surface() == surface &&
            w->getWindowMainSurfaceBox().containsPoint(pos))
            return w;
    // Some applications render their content on a child surface. Refuse
    // overlays, popups and other surfaces outside the pointed window.
    Desktop::CViewHitTester hit(*Desktop::viewState());
    auto w = hit.windowAt(pos, Desktop::View::ALLOW_FLOATING);
    if (!w || !w->mapped() || w->isHidden() || !w->getWindowMainSurfaceBox().containsPoint(pos))
        return {};
    Vector2D local;
    if (hit.windowSurfaceAt(pos, w, local) != surface)
        return {};
    return w;
}
CBox goal(PHLWINDOW w) { return w->geometricBox(Geo::GEOMETRIC_GOAL); }
CBox maximum(PHLWINDOW w, PHLMONITOR mon) {
    auto box = mon->m_reservedArea.apply(CBox{mon->m_position, mon->m_size});
    static auto gaps = CConfigValue<Config::IComplexConfigValue>("general:gaps_out");
    const auto *gap = static_cast<const Config::CCssGapData *>(gaps.ptr());
    if (gap) {
        box.x += gap->m_left;
        box.y += gap->m_top;
        box.width -= gap->m_left + gap->m_right;
        box.height -= gap->m_top + gap->m_bottom;
    }
    return box.expand(-w->presentation().borderSize()).round();
}
void render(Preview &p, PHLWINDOW w, CBox box) {
    box.round();
    if (box == p.last && goal(w) == box && w->getWindowMainSurfaceBox() == box)
        return;
    p.last = box;
    g_pHyprRenderer->damageWindow(w);
    w->positionAnimation()->setValueAndWarp(box.pos());
    w->sizeAnimation()->setValueAndWarp(box.size());
    w->sendWindowSize();
    w->presentation().updateDecorations();
    g_pHyprRenderer->damageWindow(w);
}
bool ownsWindow(const Preview &p, PHLWINDOW w) {
    return w && w->mapped() && !w->isHidden() && w->m_workspace && w->m_workspace == p.workspace.lock() &&
           w->backend().valid() && controller()->getFullscreenModes(w).internal == FSMODE_NONE &&
           // A decoration update or a finished layout animation can reassert the
           // original tile during a preview. A different layout owns its new box.
           (goal(w) == p.last || goal(w) == p.tile);
}

void restore(Preview &p) {
    auto w = p.window.lock();
    if (ownsWindow(p, w))
        render(p, w, p.tile);
}
void reset() {
    timer->updateTimeout(std::nullopt);
    auto returning = std::move(g.returning);
    g = Gesture{};
    for (auto &p : returning)
        restore(p);
}
void finish(bool maximize) {
    if (!g.live)
        return;
    auto w = g.current.window.lock();
    if (!ownsWindow(g.current, w)) {
        reset();
        return;
    }
    render(g.current, w, maximize ? g.current.full : g.current.tile);
    reset();
    if (maximize) {
        if (w->m_workspace->visible())
            Desktop::focusState()->fullWindowFocus(w, Desktop::FOCUS_REASON_CLICK);
        controller()->setFullscreenMode(w, FSMODE_MAXIMIZED, FSMODE_MAXIMIZED);
    }
}
void cancel() {
    if (g.live)
        finish(g.fromMax);
}

bool eligible(PHLWINDOW w) {
    return w && w->mapped() && w->m_workspace && !w->onSpecialWorkspace() && w->backend().valid() &&
           !w->backend().traits().overrideRedirect && !w->backend().traits().modal && !w->isHidden();
}
void foreground(PHLWINDOW w) {
    Desktop::focusState()->fullWindowFocus(w, Desktop::FOCUS_REASON_CLICK);
    Desktop::windowState()->raise(w);
}
bool start(PHLWINDOW w, bool up) {
    if (!eligible(w))
        return false;
    auto mon = w->m_monitor.lock();
    if (!mon || mon->m_activeWorkspace != w->m_workspace || mon->m_activeSpecialWorkspace)
        return false;
    auto modes = controller()->getFullscreenModes(w);
    if (modes.internal == FSMODE_FULLSCREEN || modes.client == FSMODE_FULLSCREEN)
        return false;
    const bool big = modes.internal == FSMODE_MAXIMIZED;
    if (up == big || (!big && controller()->hasFullscreen(w->m_workspace)))
        return false;
    const CBox full = big ? goal(w) : maximum(w, mon);
    if (full.width <= 0 || full.height <= 0)
        return false;
    foreground(w);
    if (big)
        controller()->setFullscreenMode(w, FSMODE_NONE, FSMODE_NONE);
    if (controller()->getFullscreenModes(w).internal != FSMODE_NONE)
        return false;
    w->finishAnimation();
    auto tile = goal(w);
    g.current = {w, w->m_workspace, tile, full, tile, big ? 1. : 0., 0.};
    g.fromMax = big;
    g.live = true;
    g.target = g.current.x;
    g.tick = Clock::now();
    g.pointer = g_pInputManager->getMouseCoordsInternal();
    if (big)
        render(g.current, w, full);
    return true;
}

auto returningFor(PHLWINDOW w) {
    return std::find_if(g.returning.begin(), g.returning.end(), [&](const Preview &p) { return p.window.lock() == w; });
}
// Resolve against pre-gesture boxes even after a preview covers its neighbours.
// Moving edges alone must not count as moving the pointer to another window.
PHLWINDOW originalAt(Vector2D pos, PHLWINDOW current) {
    auto surface = g_pSeatManager->m_state.pointerFocus.lock();
    if (surface) {
        auto wl = Desktop::View::CWLSurface::fromResource(surface);
        auto view = wl ? wl->view() : nullptr;
        if (view && view->type() != Desktop::View::VIEW_TYPE_WINDOW &&
            view->type() != Desktop::View::VIEW_TYPE_SUBSURFACE)
            return {};
    }
    auto mon = current->m_monitor.lock();
    if (!mon || mon->m_activeSpecialWorkspace || mon->m_activeWorkspace != current->m_workspace)
        return {};
    if (current->isFloating() && g.current.tile.containsPoint(pos))
        return current;
    PHLWINDOW tiled;
    for (auto &w : Desktop::windowState()->windows()) {
        if (!w || w->m_workspace != current->m_workspace || !eligible(w) || w->m_monitor.lock() != mon)
            continue;
        auto returning = returningFor(w);
        auto box = w == current ? g.current.tile : (returning != g.returning.end() ? returning->tile : goal(w));
        if (!box.containsPoint(pos))
            continue;
        if (w->isFloating()) {
            if (w->backend().surface() == surface)
                return w;
            continue;
        }
        if (w == current)
            return current;
        tiled = w;
    }
    return tiled;
}
void followPointer() {
    auto current = g.current.window.lock();
    if (!current || g.settling)
        return;
    const auto pos = g_pInputManager->getMouseCoordsInternal();
    if (pos == g.pointer)
        return;
    g.pointer = pos;
    auto w = originalAt(pos, current);
    g.inGap = !w;
    if (!w || w == current)
        return;
    auto mode = controller()->getFullscreenModes(w);
    if (mode.internal != FSMODE_NONE || mode.client == FSMODE_FULLSCREEN)
        return;
    auto mon = w->m_monitor.lock();
    if (!mon)
        return;
    Preview next;
    auto it = returningFor(w);
    if (it != g.returning.end()) {
        if (!ownsWindow(*it, w))
            return;
        next = *it;
        g.returning.erase(it);
    } else {
        auto tile = goal(w);
        next = {w, w->m_workspace, tile, maximum(w, mon), tile};
    }
    // Preserve each window's current progress for quick back-and-forth motion.
    // The wheel's requested zoom belongs to the gesture, not the old window.
    g.returning.push_back(g.current);
    g.current = next;
    g.fromMax = false;
    foreground(w);
}
// Match the workspace wheel's pace and critically damped response.
double travel(double steps) {
    auto now = Clock::now();
    double dt = std::chrono::duration<double>(now - g.input).count();
    int dir = steps > 0 ? 1 : -1;
    if (dir != g.direction || dt > .24)
        g.rate = 0;
    else
        g.rate = std::lerp(g.rate, std::min(48., std::abs(steps) / std::max(.004, dt)), .68);
    g.input = now;
    g.direction = dir;
    return steps * std::lerp(.145, .235, std::clamp((g.rate - 4.) / 12., 0., 1.));
}
// Critically damped response. Limit speed and sample time to avoid jumps
// after a missed frame; never overshoot a tile or the monitor's work area.
bool animate(Preview &p, double target, double dt) {
    auto w = p.window.lock();
    if (!ownsWindow(p, w))
        return true;
    const double remaining = target - p.x;
    if (remaining * p.velocity < 0)
        p.velocity = 0;
    constexpr double rate = 33., limit = 5.6;
    const auto decay = std::exp(-rate * dt), slope = p.velocity - rate * remaining;
    const auto movement = remaining * (1. - decay) + slope * dt * decay;
    p.velocity = std::clamp((p.velocity - rate * slope * dt) * decay, -limit, limit);
    const auto step = std::min(std::abs(movement), dt * limit);
    if (std::abs(remaining) < .001 || step >= std::abs(remaining)) {
        p.x = target;
        p.velocity = 0;
    } else
        p.x += std::copysign(step, remaining);
    auto pos = p.tile.pos() + (p.full.pos() - p.tile.pos()) * p.x;
    auto size = p.tile.size() + (p.full.size() - p.tile.size()) * p.x;
    render(p, w, CBox{pos, size});
    return p.x == target;
}
void tick() {
    if (!g.live)
        return;
    auto w = g.current.window.lock();
    if (!ownsWindow(g.current, w)) {
        reset();
        return;
    }
    if (!allowed() || !w->m_workspace->visible()) {
        cancel();
        return;
    }
    auto now = Clock::now();
    auto dt = std::clamp(std::chrono::duration<double>(now - g.tick).count(), .001, .024);
    g.tick = now;
    if (!g.settling) {
        followPointer();
        if (!chord()) {
            g.settling = true;
            g.target = (!g.inGap && g.target >= .5) ? 1. : 0.;
        }
    }
    // Keep an edge of the other tiles visible until the user lets go.
    double target = g.settling ? g.target : std::min(g.target, .92);
    std::erase_if(g.returning, [&](Preview &p) { return animate(p, 0., dt); });
    bool done = animate(g.current, target, dt);
    if (done && g.returning.empty() && g.settling) {
        finish(target == 1.);
        return;
    }
    timer->updateTimeout(done && g.returning.empty() ? 12ms : 8ms);
}
void axis(const IPointer::SAxisEvent &ev, Event::SCallbackInfo &info) {
    if (info.cancelled || !allowed() || !chord() || ev.source != WL_POINTER_AXIS_SOURCE_WHEEL ||
        ev.axis != WL_POINTER_AXIS_VERTICAL_SCROLL)
        return;
    const double steps = ev.deltaDiscrete ? -ev.deltaDiscrete / 120. : -ev.delta / 15.;
    if (!std::isfinite(steps) || !steps)
        return;
    if (g.live && !ownsWindow(g.current, g.current.window.lock()))
        reset();
    if (g.live && g.settling)
        finish(g.target == 1.);
    if (!g.live) {
        auto w = underPointer();
        if (!w)
            return;
        // At an endpoint, consume additional detents so browser zoom cannot leak through.
        info.cancelled = true;
        if (!start(w, steps > 0))
            return;
    }
    info.cancelled = true;
    followPointer();
    if (g.target == g.current.x && g.returning.empty())
        g.tick = Clock::now();
    g.target = std::clamp(g.target + travel(steps), 0., 1.);
    timer->updateTimeout(1ms);
}
} // namespace
APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }
APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE) {
    if (std::string(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash())
        throw std::runtime_error("Hyprland version mismatch");
    timer = makeShared<CEventLoopTimer>(std::nullopt, [](auto, void *) { tick(); }, nullptr);
    g_pEventLoopManager->addTimer(timer);
    auto &e = Event::bus()->m_events;
    wheel = e.input.mouse.axis.listen(axis);
    closeWin = e.window.close.listen([](PHLWINDOW w) {
        if (g.live && w == g.current.window.lock())
            reset();
    });
    lock = g_pSessionLockManager->m_events.lock.listen(cancel);
    workspace = e.workspace.active.listen(cancel);
    moved = e.window.moveToWorkspace.listen([](PHLWINDOW w, PHLWORKSPACE) {
        if (g.live && w == g.current.window.lock())
            reset();
    });
    floating = e.window.floating.listen([](PHLWINDOW w) {
        if (g.live && w == g.current.window.lock())
            reset();
    });
    reload = e.config.preReload.listen(cancel);
    monitor = e.monitor.preRemoved.listen(cancel);
    return {"window-wheel-zoom", "Ctrl+Shift+wheel zoom follows the pointer", "Local", "2"};
}
APICALL EXPORT void PLUGIN_EXIT() {
    wheel.reset();
    closeWin.reset();
    lock.reset();
    workspace.reset();
    moved.reset();
    floating.reset();
    reload.reset();
    monitor.reset();
    if (timer) {
        cancel();
        g_pEventLoopManager->removeTimer(timer);
        timer.reset();
    }
}
