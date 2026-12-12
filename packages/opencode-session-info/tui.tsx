// opencode-session-info — sidebar section with cumulative session token
// totals and message counts.
//
// Token totals come from Session.Info.tokens: the cumulative counter on the
// session record, which survives compaction (unlike context-window usage,
// which resets when a session compacts). Cache reads are excluded — they are
// the same context re-read on every turn, not new tokens.
//
// TUI-only plugin (registered via cli.json), so it also works against remote
// servers, e.g. jet running `opencode --server` against sage.

import { Plugin } from "@opencode/plugin/tui"
import { Show, createEffect, createMemo, createSignal, onCleanup, onMount } from "solid-js"

// Events that change the session's token totals or message list. Streaming
// deltas (session.text.delta, session.step.streamed, ...) are deliberately
// excluded: they would re-render the sidebar on every token.
const REFRESH_EVENTS = [
  "session.usage.updated",
  "session.usage.recorded",
  "session.step.started",
  "session.step.ended",
  "session.execution.started",
  "session.execution.succeeded",
  "session.execution.failed",
  "session.execution.interrupted",
  "session.inbox.delivered",
  "session.compaction.ended",
]

export default Plugin.define({
  id: "session-info",
  setup(context) {
    // Full number with comma grouping: 1923741 -> "1,923,741"
    const fmtNumber = (n: number): string => String(n).replace(/\B(?=(\d{3})+(?!\d))/g, ",")

    function SessionSection(props: { sessionID: string }) {
      const [tick, setTick] = createSignal(0)

      // Re-read the session/message caches and bump the tick so the memos
      // below recompute. The tick makes correctness independent of whether
      // the data caches are themselves reactive.
      const refresh = () => {
        const sessionID = props.sessionID
        if (!sessionID) return
        setTick((t) => t + 1)
        void Promise.all([
          context.data.session.sync(sessionID),
          context.data.session.message.sync(sessionID),
        ])
          .catch(() => {})
          .then(() => setTick((t) => t + 1))
      }

      // Run on mount and whenever the sidebar switches to another session.
      createEffect(() => {
        props.sessionID
        refresh()
      })

      onMount(() => {
        const stops = REFRESH_EVENTS.map((type) =>
          context.data.on(type, (event) => {
            const data = (event as { data?: { sessionID?: string } }).data
            // Events without a sessionID are treated as relevant; the
            // filtered list above only fires on session-level changes.
            if (!data?.sessionID || data.sessionID === props.sessionID) refresh()
          }),
        )
        onCleanup(() => {
          for (const stop of stops) stop()
        })
      })

      const stats = createMemo(() => {
        tick()
        const sessionID = props.sessionID
        const session = sessionID ? context.data.session.get(sessionID) : undefined
        const tokens = session?.tokens
        const messages = sessionID ? (context.data.session.message.list(sessionID) ?? []) : []
        let sent = 0
        let replies = 0
        for (const message of messages) {
          if (message.type === "user") sent++
          else if (message.type === "assistant") replies++
        }
        return {
          total: tokens ? tokens.input + tokens.output + tokens.reasoning : undefined,
          sent,
          replies,
        }
      })

      const muted = () => context.theme.text.muted ?? context.theme.text.base

      return (
        <Show when={props.sessionID && stats().total !== undefined}>
          <box flexDirection="column">
            <text fg={context.theme.text.base}>Sessions</text>
            <text fg={muted()}>{fmtNumber(stats().total!)} tokens</text>
            <text> </text>
            <text fg={context.theme.text.base}>Messages</text>
            <text fg={muted()}>{fmtNumber(stats().sent)} sent</text>
            <text fg={muted()}>{fmtNumber(stats().replies)} replies</text>
          </box>
        </Show>
      )
    }

    return context.ui.slot({
      prepend: "sidebar.content",
      render: (input) => <SessionSection sessionID={input.sessionID} />,
    })
  },
})