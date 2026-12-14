#include <charconv>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/desktop/view/window/WindowBackend.hpp>
#include <map>
#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/protocols/XDGShell.hpp>
#include <hyprland/src/protocols/core/Compositor.hpp>
#include <hyprland/src/managers/fullscreen/FullscreenController.hpp>

namespace {
std::map<void*, CHyprSignalListener> requests;
CHyprSignalListener opened, closed, specialOpened, activated;
UP<SEventLoopDoLaterLock> pending;
void restoreNativeFrame(PHLWINDOW window) {
    if (window->metadata().appID() == "brave-browser") {
        auto surface = window->backend().surface();
        if (!surface) return;
        auto role = Hyprutils::Memory::dynamicPointerCast<CXDGSurfaceRole>(surface->m_role);
        if (!role) return;
        auto xdg = role->m_xdgSurface.lock();
        if (xdg && xdg->m_toplevel) xdg->m_toplevel->setMaximized(true);
    }
}


// Each hidden window gets its own workspace. Encode the return address so
// that a plugin reload cannot lose it. Never consume the user's scratchpad.
constexpr std::string_view PREFIX = "special:wm-min-";
std::string parkingName(PHLWINDOW w, const std::string& original) {
    auto name = std::format("{}{:x}-", PREFIX, reinterpret_cast<uintptr_t>(w.get()));
    for (unsigned char c : original)
        name += std::format("{:02x}", c);
    return name;
}

std::string returnAddress(PHLWINDOW w) {
    if (!w || !w->m_workspace) return {};
    const auto& name = w->m_workspace->addressableName();
    const auto prefix = parkingName(w, "");
    if (!name.starts_with(prefix) || (name.size() - prefix.size()) % 2) return {};
    std::string out;
    for (auto i = prefix.size(); i < name.size(); i += 2) {
        unsigned int b = 0;
        auto r = std::from_chars(name.data()+i, name.data()+i+2, b, 16);
        if (r.ec != std::errc{} || r.ptr != name.data()+i+2 || !b) return {};
        out += static_cast<char>(b);
    }
    return out;
}

void moveWindow(PHLWINDOW w, const std::string& dest, bool follow) {
    const auto selector = std::format("address:0x{:x}", reinterpret_cast<uintptr_t>(w.get()));
    std::string quoted;
    for (unsigned char c : dest)
        quoted += std::format("\\{:03}", c);
    HyprlandAPI::invokeHyprctlCommand("eval", "hl.dispatch(hl.dsp.window.move({window='" + selector +
        "',workspace='" + quoted + "',follow=" + (follow ? "true" : "false") + "}))");
}

void scheduleRestore(PHLWINDOW w) {
    if (!w || !w->m_workspace || !w->m_workspace->addressableName().starts_with(PREFIX)) return;
    // Let Hyprland finish opening the special workspace before moving out.
    pending = g_pEventLoopManager->doLaterLock([weak = PHLWINDOWREF(w)] {
        const auto win = weak.lock();
        if (!win || !win->mapped()) return;
        const auto mon = win->m_monitor.lock();
        if (!mon || !win->m_workspace || mon->m_activeSpecialWorkspace != win->m_workspace) return;
        const auto dest = returnAddress(win);
        if (!dest.empty()) moveWindow(win, dest, true);
    });
}

void watch(PHLWINDOW w) {
    requests[w.get()] = w->backend().m_events.stateRequest.listen(
        [weak = PHLWINDOWREF(w)](Desktop::View::SBackendStateRequest request) {
            const auto win = weak.lock();
            if (!win || !request.minimized.value_or(false) || !win->mapped() || !win->m_workspace) return;
            const auto original = win->m_workspace->addressableName();
            if (original.empty() || original.starts_with("special:")) return;
            moveWindow(win, parkingName(win, original), false);
        });
}
}

APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }
APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    if (std::string(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash())
        throw std::runtime_error("Hyprland version mismatch");
    opened = Event::bus()->m_events.window.openLate.listen([](PHLWINDOW w) { watch(w); });
    closed = Event::bus()->m_events.window.close.listen([](PHLWINDOW w) { requests.erase(w.get()); });
    activated = Event::bus()->m_events.window.active.listen([](PHLWINDOW w, Desktop::eFocusReason) { scheduleRestore(w); });
    specialOpened = Event::bus()->m_events.workspace.specialActive.listen([](PHLWORKSPACE ws, PHLMONITOR) {
        if (!ws || !ws->addressableName().starts_with(PREFIX)) return;
        for (auto& w : Desktop::windowState()->windows())
            if (w->m_workspace == ws && !returnAddress(w).empty()) { scheduleRestore(w); break; }
    });
    for (auto& w : Desktop::windowState()->windows()) { watch(w); restoreNativeFrame(w); scheduleRestore(w); }
    return {"window-minimize", "Minimize and restore individual windows", "Local", "2"};
}
APICALL EXPORT void PLUGIN_EXIT() { pending.reset(); specialOpened.reset(); activated.reset(); opened.reset(); closed.reset(); requests.clear(); }
