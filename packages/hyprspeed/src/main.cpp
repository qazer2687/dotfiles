#include "preview.hpp"

#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>

#include <cstdint>
#include <optional>
#include <vector>

/*
 * hyprspeed — hold SUPER_L for a 3x3 speed-dial workspace preview.
 *
 * This file is the stable shell: plugin lifecycle, dispatchers, Lua bindings,
 * event subscriptions and grid arithmetic only. Everything that touches
 * hyprland internals lives in draw.cpp, the single file expected to need
 * fixes when hyprland churns.
 */

namespace {
    HANDLE              pHandle = nullptr;
    CHyprSignalListener renderHook;
    CHyprSignalListener workspaceHook;
    std::optional<uint64_t> ownerID;
    bool                active = false;

    // Fixed 3x3 grid, workspace id -> cell, logical monitor coordinates.
    // Separator gaps are 2px everywhere: 1px taken from each neighbour on
    // inner boundaries, 2px at the screen edge. Workspaces outside 1..9 are
    // not shown.
    std::vector<Speed::Cell> computeGrid(double width, double height) {
        const double thirdW = width / 3.0;
        const double thirdH = height / 3.0;
        const double colX[3][2] = {
            {2.0, thirdW - 1.0},
            {thirdW + 1.0, 2.0 * thirdW - 1.0},
            {2.0 * thirdW + 1.0, width - 2.0},
        };
        const double rowY[3][2] = {
            {2.0, thirdH - 1.0},
            {thirdH + 1.0, 2.0 * thirdH - 1.0},
            {2.0 * thirdH + 1.0, height - 2.0},
        };

        std::vector<Speed::Cell> cells;
        cells.reserve(9);
        for (int i = 0; i < 9; i++) {
            const int col = i % 3;
            const int row = i / 3;
            cells.push_back({i + 1, colX[col][0], rowY[row][0], colX[col][1] - colX[col][0], rowY[row][1] - rowY[row][0]});
        }
        return cells;
    }

    void speedOpen() {
        const auto monitor = Speed::monitorAtMouse();
        if (!monitor)
            return;

        ownerID = monitor;
        active = true;
        Speed::wakeMonitor(*ownerID);
    }

    void speedClose() {
        if (!active)
            return;

        active = false;
        if (ownerID)
            Speed::wakeMonitor(*ownerID);
    }

    SDispatchResult openDispatch(std::string) {
        speedOpen();
        return {};
    }

    SDispatchResult closeDispatch(std::string) {
        speedClose();
        return {};
    }

    int openLua(lua_State*) {
        speedOpen();
        return 0;
    }

    int closeLua(lua_State*) {
        speedClose();
        return 0;
    }

    void onRender(const Event::SRenderStageEvent& event) {
        if (!active || !ownerID || event.stage != eRenderStage::RENDER_LAST_MOMENT || !event.context)
            return;

        const Speed::MonitorPOD dims = Speed::monitorInfo(*ownerID);
        if (dims.width <= 0.0 || dims.height <= 0.0)
            return;

        Speed::draw(&event.context->get(), event.monitor, *ownerID, computeGrid(dims.width, dims.height));
    }
}

APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    pHandle = handle;

    HyprlandAPI::addDispatcherV2(pHandle, "hyprspeed:open", openDispatch);
    HyprlandAPI::addDispatcherV2(pHandle, "hyprspeed:close", closeDispatch);
    HyprlandAPI::addLuaFunction(pHandle, "speed", "open", openLua);
    HyprlandAPI::addLuaFunction(pHandle, "speed", "close", closeLua);

    renderHook = Event::bus()->m_events.render.stage.listen([](const Event::SRenderStageEvent& event) {
        onRender(event);
    });

    // Safety close: chords like SUPER+<num> swallow the SUPER_L release, so a
    // workspace change always ends the preview (speed-dial semantics: picking
    // a workspace is the commit action).
    workspaceHook = Event::bus()->m_events.workspace.active.listen([](PHLWORKSPACE) {
        speedClose();
    });

    return {"hyprspeed", "3x3 speed-dial workspace preview", "local", "0.2"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    renderHook.reset();
    workspaceHook.reset();
    active = false;
    pHandle = nullptr;
}
