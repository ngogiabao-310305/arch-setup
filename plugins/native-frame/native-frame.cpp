#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/desktop/view/window/WindowBackend.hpp>
#include <map>
#include <hyprland/src/protocols/XDGShell.hpp>
#include <hyprland/src/protocols/core/Compositor.hpp>
#include <hyprland/src/managers/fullscreen/FullscreenController.hpp>

namespace {
std::map<void*, CHyprSignalListener> requests;
CHyprSignalListener opened, closed;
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

void watch(PHLWINDOW window) {
    const auto& app = window->metadata().appID();
    if (app != "brave-browser" && app != "Chatgpt") return;

    const auto address = window.get();
    requests[address] = window->backend().m_events.stateRequest.listen(
        [weak = PHLWINDOWREF(window)](Desktop::View::SBackendStateRequest request) {
            auto current = weak.lock();
            if (!current || !request.minimized.value_or(false) || !current->m_workspace)
                return;
            if (current->m_workspace->addressableName().starts_with("special:"))
                return;
            const auto selector = std::format("address:0x{:x}", reinterpret_cast<uintptr_t>(current.get()));
            HyprlandAPI::invokeHyprctlCommand("eval", "hl.dispatch(hl.dsp.window.move({window='" + selector + "',workspace='special',follow=false}))");
        });
}
}

APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }
APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    if (std::string(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash())
        throw std::runtime_error("Hyprland version mismatch");
    opened = Event::bus()->m_events.window.openLate.listen([](PHLWINDOW w) { watch(w); });
    closed = Event::bus()->m_events.window.close.listen([](PHLWINDOW w) { requests.erase(w.get()); });
    for (auto& w : Desktop::windowState()->windows()) { watch(w); restoreNativeFrame(w); }
    return {"window-minimize", "Hide the window requesting minimization", "Local", "1"};
}
APICALL EXPORT void PLUGIN_EXIT() { opened.reset(); closed.reset(); requests.clear(); }
