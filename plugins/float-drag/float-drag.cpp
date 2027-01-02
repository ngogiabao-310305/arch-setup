#include <algorithm>
#include <linux/input-event-codes.h>
#include <stdexcept>
#include <vector>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/layout/LayoutManager.hpp>
#include <hyprland/src/managers/SessionLockManager.hpp>
#include <hyprland/src/managers/fullscreen/FullscreenController.hpp>
#include <hyprland/src/protocols/InputCapture.hpp>

namespace {
CHyprSignalListener button, motion, floating, closed, locked, reload;
std::vector<PHLWINDOWREF> enabled;
struct Gesture {
    PHLWINDOWREF window;
    Vector2D origin;
    uint32_t button = 0, time = 0;
    bool dragging = false;
} gesture;

bool available(PHLWINDOW w) {
    return w && w->mapped() && !w->isHidden() && w->isFloating() && w->layoutTarget() &&
           Fullscreen::controller()->getFullscreenModes(w).internal == Fullscreen::FSMODE_NONE &&
           !g_pSessionLockManager->isSessionLocked() && !g_pSeatManager->m_seatGrab &&
           !g_pInputManager->isConstrained() && (!PROTO::inputCapture || !PROTO::inputCapture->isCaptured());
}

void cancel() {
    auto old = gesture;
    gesture = {};
    auto w = old.window.lock();
    if (old.dragging && w && g_layoutManager && g_layoutManager->dragController()->target() == w->layoutTarget())
        g_layoutManager->endDragTarget();
}

void forget(PHLWINDOW w) {
    if (gesture.window.lock() == w)
        cancel();
    std::erase_if(enabled, [&](auto& ref) { return !ref.lock() || ref.lock() == w; });
}

// Called after the explicit float shortcut. Automatically floating dialogs stay untouched.
int enable(lua_State*) {
    auto w = Desktop::focusState()->window();
    if (w && w->isFloating()) {
        forget(w);
        enabled.emplace_back(w);
    }
    return 0;
}

bool pointed(PHLWINDOW w) {
    return available(w) && w == Desktop::focusState()->window() &&
           w->backend().surface() && w->backend().surface() == g_pSeatManager->m_state.pointerFocus.lock() &&
           w->getWindowMainSurfaceBox().containsPoint(g_pInputManager->getMouseCoordsInternal());
}

void onButton(const IPointer::SButtonEvent& ev, Event::SCallbackInfo& info) {
    if (gesture.button && ev.button == gesture.button && ev.state == WL_POINTER_BUTTON_STATE_RELEASED) {
        info.cancelled = true;
        auto old = gesture;
        cancel();
        // Deliver a click only to the original surface, never to a popup or lock screen.
        if (!old.dragging && pointed(old.window.lock())) {
            g_pSeatManager->sendPointerButton(old.time, ev.button, WL_POINTER_BUTTON_STATE_PRESSED);
            g_pSeatManager->sendPointerFrame();
            g_pSeatManager->sendPointerButton(ev.timeMs, ev.button, WL_POINTER_BUTTON_STATE_RELEASED);
            g_pSeatManager->sendPointerFrame();
        }
        return;
    }
    if (info.cancelled || gesture.button || ev.state != WL_POINTER_BUTTON_STATE_PRESSED ||
        (ev.button != BTN_LEFT && ev.button != BTN_RIGHT) || enabled.empty())
        return;
    constexpr auto locks = unsigned(Input::HL_MODIFIER_CAPS) | unsigned(Input::HL_MODIFIER_MOD2);
    if (g_pInputManager->getClickMode() != CLICKMODE_DEFAULT || (unsigned(g_pInputManager->getModsFromAllKBs()) & ~locks) ||
        g_pInputManager->hasHeldButtons() || g_layoutManager->dragController()->target())
        return;
    auto w = Desktop::focusState()->window();
    if (!pointed(w) || !std::ranges::any_of(enabled, [&](auto& ref) { return ref.lock() == w; }))
        return;
    gesture = {w, g_pInputManager->getMouseCoordsInternal(), ev.button, ev.timeMs};
    info.cancelled = true;
}

void onMove(Vector2D pos, Event::SCallbackInfo& info) {
    if (!gesture.button || gesture.dragging || info.cancelled || (pos - gesture.origin).size() < 5)
        return;
    auto w = gesture.window.lock();
    if (!available(w) || g_layoutManager->dragController()->target()) {
        cancel();
        return;
    }
    gesture.dragging = true;
    g_layoutManager->beginDragTarget(w->layoutTarget(), gesture.button == BTN_LEFT ? MBIND_MOVE : MBIND_RESIZE);
}
}

APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }
APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    if (std::string(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash())
        throw std::runtime_error("Hyprland version mismatch");
    if (!HyprlandAPI::addLuaFunction(handle, "float_drag", "enable", enable))
        throw std::runtime_error("Could not register float_drag.enable");
    auto& e = Event::bus()->m_events;
    button = e.input.mouse.button.listen(onButton);
    motion = e.input.mouse.move.listen(onMove);
    floating = e.window.floating.listen(forget);
    closed = e.window.close.listen(forget);
    locked = g_pSessionLockManager->m_events.lock.listen(cancel);
    reload = e.config.preReload.listen(cancel);
    return {"float-drag", "Move or resize manually floated windows", "Local", "1"};
}
APICALL EXPORT void PLUGIN_EXIT() {
    button.reset();
    motion.reset();
    floating.reset();
    closed.reset();
    locked.reset();
    reload.reset();
    cancel();
    enabled.clear();
}
