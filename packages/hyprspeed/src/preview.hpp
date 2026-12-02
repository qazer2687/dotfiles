#pragma once

/*
 * The only contract between the stable plugin shell (main.cpp) and the
 * internals-dependent renderer (draw.cpp). main.cpp must not include any
 * hyprland header other than plugins/PluginAPI.hpp; anything that touches
 * hyprland internals lives in draw.cpp.
 */

#include <hyprland/src/desktop/DesktopTypes.hpp>

#include <cstdint>
#include <optional>
#include <vector>

namespace Speed {

    // One speed-dial cell, logical monitor coordinates.
    struct Cell {
        int    ws;
        double x, y, w, h;
    };

    struct MonitorPOD {
        double width = 0.0;  // logical
        double height = 0.0; // logical
    };

    // Internals entry points (implemented in draw.cpp). Monitor ids start at
    // 0, so "not found" must be std::optional, never 0.
    std::optional<uint64_t> monitorAtMouse();
    MonitorPOD              monitorInfo(uint64_t monitorId);
    void                    wakeMonitor(uint64_t monitorId);
    // renderContext is void* to keep Render:: types out of main.cpp; draw.cpp
    // casts it back. renderMonitor is the monitor the stage event fired for,
    // used to guard against drawing into the wrong context.
    void          draw(void* renderContext, PHLMONITOR renderMonitor, uint64_t monitorId, const std::vector<Cell>& cells);
}
