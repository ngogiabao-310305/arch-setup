#include <algorithm>
#include <chrono>
#include <cmath>
#include <stdexcept>
#include <string>
#include <linux/input-event-codes.h>

#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/config/ConfigValue.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/managers/SessionLockManager.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/managers/input/UnifiedWorkspaceSwipeGesture.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/protocols/InputCapture.hpp>

namespace {
using namespace std::chrono_literals;
using Clock = std::chrono::steady_clock;

constexpr double FINE_TRAVEL = 0.145;
constexpr double FAST_TRAVEL = 0.235;
constexpr double DAMPING_RATE = 38.0;
constexpr double MAX_TRAVEL_PER_SECOND = 5.6;
constexpr double REST_DISTANCE = 0.0015;
constexpr double MAX_PREVIEW = 0.998;

CHyprSignalListener axisListener, trackpadListener, lockListener, keyListener, buttonListener;
SP<CEventLoopTimer> timer;
uint64_t session = 0;
PHLMONITORREF swipeMonitor;
double position = 0;
double target = 0;
double velocity = 0;
int previewDirection = 0;
Clock::time_point lastTick;
Clock::time_point lastWheelInput;
double wheelRate = 0;
int wheelDirection = 0;
constexpr unsigned SUPER_KEYS = 0b0011;
constexpr unsigned CONTROL_KEYS = 0b1100;
unsigned launcherKeys = 0;
bool launcherBlocked = false;

bool ownsSwipe() {
    return session && g_pUnifiedWorkspaceSwipe && g_pUnifiedWorkspaceSwipe->sessionID() == session;
}

bool canSwipe() {
    return g_pSessionLockManager && !g_pSessionLockManager->isSessionLocked() &&
           (!PROTO::inputCapture || !PROTO::inputCapture->isCaptured());
}

void resetLauncher() {
    launcherKeys = 0;
    launcherBlocked = false;
}

bool fullLauncherChord() {
    return (launcherKeys & SUPER_KEYS) && (launcherKeys & CONTROL_KEYS);
}

void onLauncherKey(const IKeyboard::SKeyEvent& event, Event::SCallbackInfo& info) {
    if (info.cancelled || !canSwipe()) {
        resetLauncher();
        return;
    }

    unsigned bit = 0;
    switch (event.keycode) {
        case KEY_LEFTMETA: bit = 1; break;
        case KEY_RIGHTMETA: bit = 2; break;
        case KEY_LEFTCTRL: bit = 4; break;
        case KEY_RIGHTCTRL: bit = 8; break;
    }
    const bool pressed = event.state == WL_KEYBOARD_KEY_STATE_PRESSED;
    if (!bit) {
        if (pressed && launcherKeys)
            launcherBlocked = true;
        return;
    }

    if (pressed) {
        launcherKeys |= bit;
        constexpr unsigned modifiers = static_cast<unsigned>(Input::HL_MODIFIER_META) |
                                       static_cast<unsigned>(Input::HL_MODIFIER_CTRL);
        if (static_cast<unsigned>(g_pInputManager->getModsFromAllKBs()) & ~modifiers)
            launcherBlocked = true;
        return;
    }

    const bool wasComplete = fullLauncherChord();
    launcherKeys &= ~bit;
    if (wasComplete && !fullLauncherChord() && !launcherBlocked) {
        launcherBlocked = true;
        HyprlandAPI::invokeHyprctlCommand("eval", R"(hl.exec_cmd("dms ipc call spotlight toggle"))");
    }
    if (!launcherKeys)
        resetLauncher();
}

bool superOnly() {
    return g_pInputManager && g_pInputManager->getModsFromAllKBs() == Input::HL_MODIFIER_META;
}

bool superHeld() {
    if (!g_pInputManager)
        return false;
    const auto mods = static_cast<unsigned>(g_pInputManager->getModsFromAllKBs());
    return mods & static_cast<unsigned>(Input::HL_MODIFIER_META);
}

bool startSwipe(const PHLMONITOR& monitor) {
    if (!monitor || !g_pUnifiedWorkspaceSwipe || !g_pUnifiedWorkspaceSwipe->begin(monitor))
        return false;
    session = g_pUnifiedWorkspaceSwipe->sessionID();
    swipeMonitor = monitor;
    lastTick = Clock::now();
    return true;
}

void stopSwipe(bool settle) {
    const bool owns = ownsSwipe();
    session = 0;
    swipeMonitor.reset();
    position = target = velocity = 0;
    previewDirection = 0;
    timer->updateTimeout(std::nullopt);
    if (!owns)
        return;
    if (settle)
        g_pUnifiedWorkspaceSwipe->end();
    else
        g_pUnifiedWorkspaceSwipe->cancel();
}

void continueSwipe(const PHLMONITOR& monitor, double remainder, double carriedVelocity = 0) {
    if (std::abs(remainder) > REST_DISTANCE && startSwipe(monitor)) {
        target = remainder;
        velocity = carriedVelocity;
        timer->updateTimeout(1ms);
    }
}

double wheelTravel(double steps) {
    const auto now = Clock::now();
    const int direction = steps > 0 ? 1 : -1;
    const double elapsed = std::chrono::duration<double>(now - lastWheelInput).count();
    if (direction != wheelDirection || elapsed > 0.24)
        wheelRate = 0;
    else {
        const double rate = std::abs(steps) / std::max(elapsed, 0.004);
        wheelRate = std::lerp(wheelRate, std::min(rate, 48.0), 0.68);
    }
    lastWheelInput = now;
    wheelDirection = direction;
    const double pace = std::clamp((wheelRate - 4.0) / 12.0, 0.0, 1.0);
    return steps * std::lerp(FINE_TRAVEL, FAST_TRAVEL, pace);
}

void tick() {
    if (!ownsSwipe() || !canSwipe()) {
        stopSwipe(false);
        return;
    }

    static auto distance = CConfigValue<Config::INTEGER>("gestures:workspace_swipe_distance");
    static auto cancelRatio = CConfigValue<Config::FLOAT>("gestures:workspace_swipe_cancel_ratio");
    const auto now = Clock::now();
    const double seconds = std::clamp(std::chrono::duration<double>(now - lastTick).count(), 0.001, 0.020);
    lastTick = now;
    const bool reverse = target * previewDirection < 0;
    const bool fullStep = !reverse && std::abs(target) >= 1.0 - REST_DISTANCE;
    const double goal = reverse ? 0 : std::clamp(target, -MAX_PREVIEW, MAX_PREVIEW);
    const double remaining = goal - position;
    const double responseDistance = fullStep ? target - position : remaining;
    if (velocity * remaining < 0)
        velocity = 0;

    // A critically damped response blends detents without overshooting the preview.
    const double damping = std::exp(-DAMPING_RATE * seconds);
    const double slope = velocity - DAMPING_RATE * responseDistance;
    const double movement = responseDistance * (1.0 - damping) + slope * seconds * damping;
    const double travelLimit = MAX_TRAVEL_PER_SECOND * seconds;
    const double direction = std::copysign(1.0, remaining);
    const double step = std::clamp(movement * direction, 0.0, travelLimit);
    const double next = std::abs(remaining) < REST_DISTANCE || step >= std::abs(remaining)
                            ? goal : position + step * direction;
    velocity = next == goal && !fullStep
                   ? 0 : std::clamp((velocity - DAMPING_RATE * slope * seconds) * damping,
                                    -MAX_TRAVEL_PER_SECOND, MAX_TRAVEL_PER_SECOND);

    if (next != position) {
        position = next;
        if (!previewDirection)
            previewDirection = position > 0 ? 1 : -1;
        g_pUnifiedWorkspaceSwipe->update(position * std::max<int64_t>(1, *distance));
        if (!ownsSwipe()) {
            stopSwipe(false);
            return;
        }
    }

    const bool reached = position == goal;
    // Let the native release animation take over as soon as it will choose
    // the same workspace as the final wheel position.
    const bool sameDestination = (std::abs(position) >= *cancelRatio) == (std::abs(goal) >= *cancelRatio);
    if (reached && reverse) {
        // Release the native direction lock after returning to the starting position.
        const auto monitor = swipeMonitor.lock();
        const double remainder = target;
        stopSwipe(false);
        continueSwipe(monitor, remainder);
    } else if (reached && fullStep) {
        // Consume one complete workspace of travel and carry the rest forward.
        const auto monitor = swipeMonitor.lock();
        const auto origin = monitor ? monitor->m_activeWorkspace : nullptr;
        const double remainder = target - std::copysign(1.0, target);
        const double carriedVelocity = velocity;
        stopSwipe(true);
        if (monitor && monitor->m_activeWorkspace != origin)
            continueSwipe(monitor, remainder, carriedVelocity);
    } else if (!fullStep && !superHeld() && (reached || (!reverse && sameDestination))) {
        stopSwipe(true);
    } else {
        // While Super is down, keep the preview where it is without redrawing.
        timer->updateTimeout(reached ? 24ms : 8ms);
    }
}

void onAxis(const IPointer::SAxisEvent& event, Event::SCallbackInfo& info) {
    if (launcherKeys && (event.delta != 0 || event.deltaDiscrete != 0))
        launcherBlocked = true;
    if (info.cancelled || !canSwipe() || !superOnly() ||
        event.source != WL_POINTER_AXIS_SOURCE_WHEEL || event.axis != WL_POINTER_AXIS_VERTICAL_SCROLL)
        return;

    const double steps = event.deltaDiscrete ? event.deltaDiscrete / 120.0 : event.delta / 15.0;
    if (!std::isfinite(steps) || steps == 0)
        return;

    if (!ownsSwipe()) {
        stopSwipe(false);
        if (!startSwipe(Desktop::focusState()->monitor())) {
            info.cancelled = g_pUnifiedWorkspaceSwipe && g_pUnifiedWorkspaceSwipe->isGestureInProgress();
            return;
        }
    }

    const bool wasAtRest = std::abs(position - target) < REST_DISTANCE;
    info.cancelled = true;
    target += wheelTravel(steps);
    if (wasAtRest) {
        lastTick = Clock::now();
        timer->updateTimeout(1ms);
    }
}
}

APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE) {
    if (std::string(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash())
        throw std::runtime_error("Workspace wheel requires matching Hyprland headers");

    timer = makeShared<CEventLoopTimer>(std::nullopt, [](auto, void*) { tick(); }, nullptr);
    g_pEventLoopManager->addTimer(timer);
    axisListener = Event::bus()->m_events.input.mouse.axis.listen(onAxis);
    trackpadListener = Event::bus()->m_events.gesture.swipe.begin.listen(
        [](const IPointer::SSwipeBeginEvent&, Event::SCallbackInfo& info) {
            if (!info.cancelled && ownsSwipe())
                stopSwipe(false);
        });
    lockListener = g_pSessionLockManager->m_events.lock.listen([] {
        stopSwipe(false);
        resetLauncher();
    });
    keyListener = Event::bus()->m_events.input.keyboard.key.listen(onLauncherKey);
    buttonListener = Event::bus()->m_events.input.mouse.button.listen(
        [](const IPointer::SButtonEvent& event, Event::SCallbackInfo&) {
            if (launcherKeys && event.state == WL_POINTER_BUTTON_STATE_PRESSED)
                launcherBlocked = true;
        });

    return {"workspace-wheel", "Interactive workspace swipe with Super and the mouse wheel", "Local", "1.5"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    keyListener.reset();
    buttonListener.reset();
    resetLauncher();
    axisListener.reset();
    trackpadListener.reset();
    lockListener.reset();
    if (timer) {
        stopSwipe(false);
        g_pEventLoopManager->removeTimer(timer);
        timer.reset();
    }
}
