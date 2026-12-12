// hermes-bridge — OpenCode <-> Hermes session binding + symmetric session wall.
//
// Session isolation (both directions, refused at the transport layer):
//   * FORWARD: a session with prior build/plan history may not chat with
//     Hermes — the code context would be dumped into the Hermes transcript
//     and indexed into OpenViking memory. Detected via a "touched" flag set
//     on the first non-chat primary request, plus a prior-message count as a
//     safety net for sessions predating the flag.
//   * REVERSE: a session with a Hermes binding may not run build/plan — the
//     chat transcript would leak into coding context.
//   * Within the chat agent: only primary chat turns may reach the hermes
//     provider; auxiliary requests (title/compaction/generate) are refused so
//     they cannot create or pollute Hermes sessions. Revisit after testing:
//     if chat sessions need compaction through Hermes, allow kind
//     "compaction" with the session binding attached.
//
// Binding: for primary chat turns, ensure a Hermes session exists (created
// via POST /api/sessions with the OpenCode session title), attach
// X-Hermes-Session-Id so every turn accumulates in that one Hermes session —
// it then shows up in the Hermes webui and feeds OpenViking memory through
// Hermes's normal pipeline. Keep the Hermes-side title in sync: on each
// Hermes request, and immediately on OpenCode's session.renamed event (so
// single-turn sessions get their real title too).
//
// No dependencies: plain ESM, runs inside the OpenCode server (bun/node).

export default {
  id: "hermes-bridge",

  async setup(ctx) {
    const opts = ctx.options ?? {}
    const baseUrl = (opts.baseUrl ?? "https://hermes-api.qazer.org").replace(/\/$/, "")
    const apiKeyFile = opts.apiKeyFile ?? "/run/secrets/opencode-hermes-api-key"

    const fs = await import("node:fs/promises")
    let cachedKey = null
    const readKey = async () => {
      if (cachedKey) return cachedKey
      cachedKey = (await fs.readFile(apiKeyFile, "utf8")).trim()
      return cachedKey
    }

    const hermesFetch = async (path, init = {}) => {
      const key = await readKey()
      const res = await fetch(baseUrl + path, {
        ...init,
        headers: {
          Authorization: `Bearer ${key}`,
          "Content-Type": "application/json",
          ...(init.headers ?? {}),
        },
      })
      if (!res.ok) {
        const body = await res.text().catch(() => "")
        throw new Error(`hermes-bridge: ${init.method ?? "GET"} ${path} failed: ${res.status} ${body.slice(0, 300)}`)
      }
      return res.json()
    }

    // Hermes requires globally unique session titles. Create with a title,
    // and on collision retry with a random suffix.
    const createHermesSession = async (title) => {
      const attempt = async (t) => {
        const res = await fetch(baseUrl + "/api/sessions", {
          method: "POST",
          headers: { Authorization: `Bearer ${await readKey()}`, "Content-Type": "application/json" },
          body: JSON.stringify({ title: t }),
        })
        return { res, body: await res.text() }
      }
      let { res, body } = await attempt(title)
      if (!res.ok && body.includes("invalid_title")) {
        const suffixed = `${title} (${Date.now().toString(36)})`
        ;({ res, body } = await attempt(suffixed))
      }
      if (!res.ok) {
        throw new Error(`hermes-bridge: POST /api/sessions failed: ${res.status} ${body.slice(0, 300)}`)
      }
      return JSON.parse(body)
    }

    const storageKey = (sessionID) => `hermes-map/${sessionID}`
    const touchedKey = (sessionID) => `touched/${sessionID}`

    // Dedupe concurrent ensureSession calls (plugin registrations can run
    // more than once per request; we must never create two Hermes sessions
    // for one OpenCode session).
    const inFlight = new Map()

    // Create (once) the Hermes session bound to this OpenCode session.
    const ensureSession = (sessionID) => {
      if (!inFlight.has(sessionID)) {
        inFlight.set(
          sessionID,
          (async () => {
            const stored = await ctx.storage.get(storageKey(sessionID))
            if (stored?.hermesSessionID) return stored

            const session = await ctx.session.get({ sessionID })
            const title = session?.title || "OpenCode chat"
            const created = await createHermesSession(title)
            // Response shape: { object: "hermes.session", session: { id, ... } }
            const hermesSessionID =
              created?.session?.id ?? created?.id ?? created?.session_id ?? created?.sessionID
            if (!hermesSessionID) {
              throw new Error(
                `hermes-bridge: POST /api/sessions returned no id: ${JSON.stringify(created).slice(0, 200)}`,
              )
            }
            const rec = { hermesSessionID, title }
            await ctx.storage.set(storageKey(sessionID), rec)
            console.log(`[hermes-bridge] session ${sessionID} -> hermes ${hermesSessionID} ("${title}")`)
            return rec
          })().finally(() => inFlight.delete(sessionID)),
        )
      }
      return inFlight.get(sessionID)
    }

    // Fire-and-forget title sync; failures must never break a chat turn.
    const syncTitle = async (sessionID, rec, title) => {
      try {
        await hermesFetch(`/api/sessions/${encodeURIComponent(rec.hermesSessionID)}`, {
          method: "PATCH",
          body: JSON.stringify({ title }),
        })
        rec.title = title
        await ctx.storage.set(storageKey(sessionID), rec)
      } catch (err) {
        console.warn(`[hermes-bridge] title sync failed: ${err.message}`)
      }
    }

    // Wall 1 (hermes provider): chat agent only, clean session only, then bind.
    await ctx.session.hook(
      "http.request",
      async (event) => {
        if (event.kind !== "primary") {
          throw new Error(
            `hermes-bridge: refused ${event.kind} request to hermes provider (only primary chat turns are allowed)`,
          )
        }

        const session = await ctx.session.get({ sessionID: event.sessionID })
        if (session?.agent !== "chat") {
          throw new Error(
            `hermes-bridge: hermes provider is reserved for the chat agent (session agent: ${session?.agent ?? "unknown"})`,
          )
        }

        // Forward wall: sessions with prior build/plan history must not chat —
        // their context would land in the Hermes transcript and OpenViking
        // memory. Refuse before any Hermes session is created.
        const touched = await ctx.storage.get(touchedKey(event.sessionID))
        if (touched) {
          throw new Error(
            `hermes-bridge: session has prior ${touched.agent} history — start a new session for chat`,
          )
        }
        // Safety net for sessions predating the touched flag: a pristine
        // session has at most the in-flight user message in context.
        const prior = await ctx.session.context({ sessionID: event.sessionID })
        if (prior.length > 1) {
          throw new Error(
            `hermes-bridge: session has prior history (${prior.length} messages) — start a new session for chat`,
          )
        }

        const rec = await ensureSession(event.sessionID)
        event.request.headers.set("X-Hermes-Session-Id", rec.hermesSessionID)

        if (session.title && session.title !== rec.title) {
          void syncTitle(event.sessionID, rec, session.title)
        }
      },
      { providerID: "hermes" },
    )

    // Wall 2 (all providers): reverse wall + touched-flag marking.
    await ctx.session.hook("http.request", async (event) => {
      if (event.kind !== "primary") return

      const session = await ctx.session.get({ sessionID: event.sessionID })
      const rec = await ctx.storage.get(storageKey(event.sessionID))

      if (rec?.hermesSessionID) {
        // Reverse wall: a session that has chatted with Hermes may not run
        // another agent — the chat transcript would leak into coding context.
        if (session?.agent !== "chat") {
          throw new Error(
            `hermes-bridge: session has chat history — start a new session for ${session?.agent ?? "non-chat"} use`,
          )
        }
        return
      }

      // Mark non-chat primary turns so the forward wall can refuse them later.
      if (session?.agent && session.agent !== "chat") {
        await ctx.storage.set(touchedKey(event.sessionID), {
          agent: session.agent,
          at: Date.now(),
        })
      }
    })

    // Event-driven title sync: OpenCode finalizes the session title after the
    // first turn, which is often after the last Hermes request of a
    // single-turn session. Listen for renames and push them to the bound
    // Hermes session immediately.
    const eventController = new AbortController()
    void (async () => {
      try {
        for await (const event of ctx.event.subscribe({
          types: ["session.renamed"],
          signal: eventController.signal,
        })) {
          const sessionID = event?.data?.sessionID
          const title = event?.data?.title
          if (!sessionID || !title) continue
          const rec = await ctx.storage.get(storageKey(sessionID))
          if (!rec?.hermesSessionID || rec.title === title) continue
          void syncTitle(sessionID, rec, title)
        }
      } catch (err) {
        console.warn(`[hermes-bridge] event stream ended: ${err?.message ?? err}`)
      }
    })()

    console.log(`[hermes-bridge] loaded (baseUrl=${baseUrl})`)
    return () => eventController.abort()
  },
}
