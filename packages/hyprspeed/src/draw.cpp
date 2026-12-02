#include "preview.hpp"

#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/render/pass/RectPassElement.hpp>
#include <hyprland/src/render/pass/SurfacePassElement.hpp>
#include <hyprland/src/render/pass/TexPassElement.hpp>
#include <hyprland/src/render/pass/RendererHintsPassElement.hpp>
#include <hyprland/src/render/types.hpp>
#include <hyprland/src/helpers/Color.hpp>
#include <hyprland/src/state/WorkspaceState.hpp>
#include <hyprland/src/state/MonitorState.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/desktop/view/GlobalViewMethods.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/helpers/time/Time.hpp>
#include <hyprutils/memory/SharedPtr.hpp>
#include <hyprutils/utils/ScopeGuard.hpp>
#include <algorithm>
#include <any>
#include <chrono>
#include <cmath>
#include <fstream>
#include <string>
#include <vector>

/*
 * hyprspeed renderer — the single file expected to need fixes on hyprland
 * updates. It is the only place that includes hyprland internals. Everything
 * here mirrors proven plugin call patterns; when hyprland churns, expect the
 * diff to be confined to this file.
 */

namespace {
    constexpr double LABEL_FONT_SIZE   = 100.0;
    constexpr double SEPARATOR_WIDTH   = 2.0;
    constexpr float  OVERLAY_ALPHA     = 1.0F;

    // 0.57 approach: map each surface's last committed texture directly into
    // the thumbnail box with a CTexPassElement (device coordinates). The older
    // CSurfacePassElement + renderModif trick goes through the window render
    // presentation path and does not draw reliably for off-screen surfaces.
    void renderWindowStub(Render::CRenderContext& ctx, PHLWINDOW pWindow, PHLMONITOR pMonitor, CBox rectOverride, CBox clipBox, double factor) {
        if (!pWindow || !pMonitor || !pWindow->mapped() || !pWindow->wlSurface() || !pWindow->wlSurface()->resource())
            return;

        pWindow->wlSurface()->resource()->breadthfirst(
            [&rectOverride, &clipBox, &ctx, factor](SP<CWLSurfaceResource> surface, const Vector2D& offset, void*) {
                if (!surface || !surface->m_current.texture)
                    return;
                if (surface->m_current.size.x < 1 || surface->m_current.size.y < 1)
                    return;
                const CBox box = {
                    rectOverride.x + offset.x * factor,
                    rectOverride.y + offset.y * factor,
                    surface->m_current.size.x * factor,
                    surface->m_current.size.y * factor,
                };
                Render::IHyprRenderer::addPassElement(ctx, makeUnique<CTexPassElement>(CTexPassElement::SRenderData{
                    .tex     = surface->m_current.texture,
                    .box     = box,
                    .a       = OVERLAY_ALPHA,
                    .clipBox = clipBox,
                }));
            },
            nullptr);
    }

    void renderLayerStub(Render::CRenderContext& ctx, PHLLS pLayer, PHLMONITOR pMonitor, CBox rectOverride, CBox clipBox, double factor) {
        if (!pLayer || !pMonitor || !pLayer->mapped() || !pLayer->m_layerSurface || !pLayer->wlSurface() || !pLayer->wlSurface()->resource())
            return;

        pLayer->wlSurface()->resource()->breadthfirst(
            [&rectOverride, &clipBox, &ctx, factor](SP<CWLSurfaceResource> surface, const Vector2D& offset, void*) {
                if (!surface || !surface->m_current.texture)
                    return;
                if (surface->m_current.size.x < 1 || surface->m_current.size.y < 1)
                    return;
                const CBox box = {
                    rectOverride.x + offset.x * factor,
                    rectOverride.y + offset.y * factor,
                    surface->m_current.size.x * factor,
                    surface->m_current.size.y * factor,
                };
                Render::IHyprRenderer::addPassElement(ctx, makeUnique<CTexPassElement>(CTexPassElement::SRenderData{
                    .tex     = surface->m_current.texture,
                    .box     = box,
                    .a       = OVERLAY_ALPHA,
                    .clipBox = clipBox,
                }));
            },
            nullptr);
    }

    void renderBand(Render::CRenderContext& ctx, CBox box, const CHyprColor& color, CBox clipBox) {
        Render::IHyprRenderer::addPassElement(ctx, makeUnique<CRectPassElement>(CRectPassElement::SRectData{
            .box     = box,
            .color   = color,
            .clipBox = clipBox,
        }));
    }

    void renderWorkspaceLabel(Render::CRenderContext& ctx, int id, const CBox& content, double scale, CBox clipBox) {
        const auto tex = g_pHyprRenderer->renderText(std::to_string(id), CHyprColor(1.F, 1.F, 1.F, 1.F),
                                                     static_cast<int>(std::lround(LABEL_FONT_SIZE * scale)));
        if (!tex || tex->m_size.x < 1 || tex->m_size.y < 1)
            return;

        const Vector2D pos = {
            content.x + (content.w - tex->m_size.x) / 2.0,
            content.y + (content.h - tex->m_size.y) / 2.0,
        };
        Render::IHyprRenderer::addPassElement(ctx, makeUnique<CTexPassElement>(CTexPassElement::SRenderData{
            .tex     = tex,
            .box     = {pos, tex->m_size},
            .a       = OVERLAY_ALPHA,
            .clipBox = clipBox,
        }));
    }

    void renderWindows(Render::CRenderContext& ctx, PHLWORKSPACE workspace, PHLMONITOR monitor, CBox content, double offsetX, double offsetY, double factor) {
        for (const auto& window : Desktop::windowState()->windows()) {
            if (!window || window->m_workspace != workspace || !window->mapped() || (window->m_state & Desktop::View::WINDOW_STATE_PINNED) || !window->wlSurface() || !window->wlSurface()->resource())
                continue;

            const auto position = window->position(Desktop::View::IGeometric::GEOMETRIC_CURRENT);
            const auto size = window->size(Desktop::View::IGeometric::GEOMETRIC_CURRENT);
            const double x = content.x + offsetX + (position.x - monitor->m_position.x) * factor;
            const double y = content.y + offsetY + (position.y - monitor->m_position.y) * factor;
            const double width = size.x * factor;
            const double height = size.y * factor;
            if (!(width > 0 && height > 0))
                continue;
            renderWindowStub(ctx, window, monitor, {x, y, width, height}, content, factor);
        }
    }
}

namespace Speed {
    std::optional<uint64_t> monitorAtMouse() {
        const auto monitor = State::monitorState()->query().vec(g_pInputManager->getMouseCoordsInternal()).run();
        if (!monitor)
            return std::nullopt;
        return static_cast<uint64_t>(monitor->m_id);
    }

    MonitorPOD monitorInfo(uint64_t monitorId) {
        MonitorPOD pod;
        const auto monitor = State::monitorState()->query().id(monitorId).run();
        if (!monitor)
            return pod;
        pod.width = monitor->m_size.x;
        pod.height = monitor->m_size.y;
        return pod;
    }

    void wakeMonitor(uint64_t monitorId) {
        const auto monitor = State::monitorState()->query().id(monitorId).run();
        if (!monitor)
            return;
        g_pHyprRenderer->damageMonitor(monitor);
        monitor->scheduleFrame();
    }

    void draw(void* renderContext, PHLMONITOR renderMonitor, uint64_t monitorId, const std::vector<Cell>& cells) {
        const auto monitor = State::monitorState()->query().id(monitorId).run();
        if (!monitor || monitor != renderMonitor)
            return;

        auto& ctx = *static_cast<Render::CRenderContext*>(renderContext);

        const double scale = monitor->m_scale;
        const double monitorWidth = monitor->m_size.x;
        const double monitorHeight = monitor->m_size.y;
        if (!(monitorWidth >= 3 * SEPARATOR_WIDTH) || !(monitorHeight >= 3 * SEPARATOR_WIDTH))
            return;

        const CBox monitorClip = {{0, 0}, monitor->m_transformedSize};
        ctx.m_data.clipBox = monitorClip;

        // Uniform content scale: every cell maps the full screen into its box,
        // scaled by whichever axis is tighter so nothing overflows a cell and
        // the 2px bands always clear the content.
        double minContentWidth = monitorWidth;
        double minContentHeight = monitorHeight;
        for (const auto& cell : cells) {
            minContentWidth = std::min(minContentWidth, cell.w);
            minContentHeight = std::min(minContentHeight, cell.h);
        }
        const double factor = std::min(minContentWidth / monitorWidth, minContentHeight / monitorHeight);

        // Map workspace number -> live workspace object on this monitor.
        // Workspaces outside 1..9 are not shown by design.
        PHLWORKSPACE wsByNum[10];
        for (const auto& workspace : State::workspaceState()->workspaces()) {
            if (!workspace || workspace->m_monitor != monitor)
                continue;
            const auto numberedID = workspace->numberedID();
            if (!numberedID)
                continue;
            const int num = *numberedID;
            if (num < 1 || num > 9)
                continue;
            wsByNum[num] = workspace.lock();
        }

        int activeWS = 0;
        if (monitor->m_activeWorkspace) {
            const auto activeNumberedID = monitor->m_activeWorkspace->numberedID();
            if (activeNumberedID)
                activeWS = *activeNumberedID;
        }

        // Clients on hidden workspaces stop painting because the compositor
        // neither ticks their frame callbacks nor unblocks their render
        // pipelines: fifo/fenced clients (Chromium, Electron, Mesa-backed
        // apps) flow-control themselves to a halt when no presentation
        // feedback arrives and their state-queue locks stay held. While the
        // preview is open, un-throttle every shown workspace exactly like the
        // compositor's own render-unfocused timer does: unlock the surface
        // state queue, send discarded presentation feedback, and tick frame
        // callbacks. The active workspace is skipped; the compositor already
        // ticks it. Throttled to ~30 Hz to keep CPU cost sane.
        const auto now = Time::steadyNow();
        static Time::steady_tp lastTick{};
        const bool tick = now - lastTick >= std::chrono::milliseconds(33);
        if (tick) {
            lastTick = now;
            // TEMP DIAG
            static Time::steady_tp lastDiag{};
            static int tickNo = 0;
            tickNo++;
            if (now - lastDiag >= std::chrono::milliseconds(900)) {
                lastDiag = now;
                std::ofstream diag("/tmp/opencode/hyprspeed-diag.log", std::ios::app);
                diag << "TICK#" << tickNo << "\n";
                for (int n = 1; n <= 9; n++) {
                    if (!wsByNum[n] || wsByNum[n] == monitor->m_activeWorkspace || wsByNum[n] == monitor->m_activeSpecialWorkspace)
                        continue;
                    const auto views = Desktop::View::getViewsForWorkspace(wsByNum[n]);
                    diag << " ws" << n << " views=" << views.size() << "\n";
                    for (const auto& view : views) {
                        if (!view)
                            continue;
                        diag << "  view type=" << (int) view->type() << " mapped=" << view->mapped() << " input=" << view->acceptsInput();
                        if (!view->wlSurface() || !view->wlSurface()->resource()) {
                            diag << " NO-RESOURCE\n";
                            continue;
                        }
                        int surfNo = 0;
                        view->wlSurface()->resource()->breadthfirst(
                            [&diag, &surfNo](SP<CWLSurfaceResource> s, const Vector2D&, void*) {
                                if (!s || surfNo >= 2)
                                    return;
                                diag << " | s" << surfNo << " cb=" << s->m_current.callbacks.size()
                                     << " pf=" << s->m_current.presentationFeedbacks.size()
                                     << " bw=" << s->m_current.barrierWait << " mappedSurf=" << s->m_mapped;
                                surfNo++;
                            },
                            nullptr);
                        diag << "\n";
                    }
                }
            }
            // END TEMP DIAG
            for (int n = 1; n <= 9; n++) {
                if (!wsByNum[n] || wsByNum[n] == monitor->m_activeWorkspace || wsByNum[n] == monitor->m_activeSpecialWorkspace)
                    continue;
                g_pHyprRenderer->sendFrameEventsToWorkspace(monitor, wsByNum[n], now);
                for (const auto& view : Desktop::View::getViewsForWorkspace(wsByNum[n])) {
                    if (!view || !view->mapped() || !view->wlSurface() || !view->wlSurface()->resource())
                        continue;
                    view->wlSurface()->resource()->breadthfirst(
                        [monitor](SP<CWLSurfaceResource> surface, const Vector2D&, void*) {
                            if (!surface)
                                return;
                            surface->m_stateQueue.unlockFirst(LOCK_REASON_FENCE | LOCK_REASON_FIFO | LOCK_REASON_TIMER);
                            surface->presentFeedback(Time::steadyNow(), monitor, false);
                        },
                        nullptr);
                }
            }
        }

        // Content, per cell: layer surfaces (once, all layers), then windows,
        // then the label. Content is clipped to the cell.
        for (const auto& cell : cells) {
            const CBox content = {cell.x * scale, cell.y * scale, cell.w * scale, cell.h * scale};
            const double offsetX = (content.w - monitorWidth * factor * scale) / 2.0;
            const double offsetY = (content.h - monitorHeight * factor * scale) / 2.0;

            for (int layer = 0; layer < 4; layer++) {
                for (const auto& surface : monitor->m_layerSurfaceLayers[layer]) {
                    if (!surface)
                        continue;
                    const auto layerSurface = surface.lock();
                    if (!layerSurface)
                        continue;
                    const auto position = layerSurface->position(Desktop::View::IGeometric::GEOMETRIC_CURRENT);
                    const auto size = layerSurface->size(Desktop::View::IGeometric::GEOMETRIC_CURRENT);
                    const CBox layerBox = {
                        content.x + offsetX + (position.x - monitor->m_position.x) * factor,
                        content.y + offsetY + (position.y - monitor->m_position.y) * factor,
                        size.x * factor,
                        size.y * factor,
                    };
                    renderLayerStub(ctx, layerSurface, monitor, layerBox, content, factor);
                }
            }

            if (wsByNum[cell.ws])
                renderWindows(ctx, wsByNum[cell.ws], monitor, content, offsetX, offsetY, factor);

            renderWorkspaceLabel(ctx, cell.ws, content, scale, monitorClip);
        }

        // Separators: continuous 2px bands so adjacent cells share one band
        // (never 4px) and the screen edge gets its own 2px band. A band is
        // defined by the grid line it is centered on; edge lines snap inward.
        // Black grid first, then the active workspace's four boundaries
        // overlaid white, extended through the junction bands so the frame
        // is continuous.
        const double thirdW = monitorWidth / 3.0;
        const double thirdH = monitorHeight / 3.0;
        const CHyprColor blackColor{0.F, 0.F, 0.F, OVERLAY_ALPHA};

        const auto bandV = [&](double center, double y0, double y1, const CHyprColor& color) {
            const double bx = std::clamp(center - 1.0, 0.0, monitorWidth - SEPARATOR_WIDTH);
            renderBand(ctx, {bx * scale, y0 * scale, SEPARATOR_WIDTH * scale, (y1 - y0) * scale}, color, monitorClip);
        };
        const auto bandH = [&](double center, double x0, double x1, const CHyprColor& color) {
            const double by = std::clamp(center - 1.0, 0.0, monitorHeight - SEPARATOR_WIDTH);
            renderBand(ctx, {x0 * scale, by * scale, (x1 - x0) * scale, SEPARATOR_WIDTH * scale}, color, monitorClip);
        };

        for (const double x : {0.0, thirdW, 2.0 * thirdW, monitorWidth})
            bandV(x, 0.0, monitorHeight, blackColor);
        for (const double y : {0.0, thirdH, 2.0 * thirdH, monitorHeight})
            bandH(y, 0.0, monitorWidth, blackColor);

        if (activeWS >= 1 && activeWS <= 9) {
            const CHyprColor whiteColor{1.F, 1.F, 1.F, OVERLAY_ALPHA};
            const double col = (activeWS - 1) % 3;
            const double row = (activeWS - 1) / 3;

            const double rowStart = row == 0 ? 0.0 : row * thirdH - 1.0;
            const double rowEnd = row == 2 ? monitorHeight : (row + 1) * thirdH + 1.0;
            const double colStart = col == 0 ? 0.0 : col * thirdW - 1.0;
            const double colEnd = col == 2 ? monitorWidth : (col + 1) * thirdW + 1.0;

            bandV(col * thirdW, rowStart, rowEnd, whiteColor);
            bandV((col + 1) * thirdW, rowStart, rowEnd, whiteColor);
            bandH(row * thirdH, colStart, colEnd, whiteColor);
            bandH((row + 1) * thirdH, colStart, colEnd, whiteColor);
        }

        ctx.m_data.clipBox = monitorClip;
        g_pHyprRenderer->damageMonitor(monitor);
    }
}
