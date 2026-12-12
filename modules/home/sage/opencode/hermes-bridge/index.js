// hermes-bridge — OpenCode <-> Hermes session binding.
//
// Scoped to the "hermes" provider:
//   * Only sessions running the "chat" agent may reach Hermes. Any request
//     from another agent (build/plan/...) is refused — the isolation wall.
//   * Auxiliary requests (title/compaction/generate) are refused for now so
//     they cannot create or pollute Hermes sessions. Revisit after testing:
//     if chat sessions need compaction through Hermes, allow kind
//     "compaction" with the session binding attached.
//   * For primary chat turns: ensure a Hermes session exists (created via
//     POST /api/sessions with the OpenCode session title), attach
//     X-Hermes-Session-Id so every turn accumulates in that one Hermes
//     session — it then shows up in the Hermes webui and feeds OpenViking
//     memory through Hermes's normal pipeline.
//   * Keep the Hermes-side title in sync with the OpenCode title.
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

        const rec = await ensureSession(event.sessionID)
        event.request.headers.set("X-Hermes-Session-Id", rec.hermesSessionID)

        if (session.title && session.title !== rec.title) {
          void syncTitle(event.sessionID, rec, session.title)
        }
      },
      { providerID: "hermes" },
    )

    console.log(`[hermes-bridge] loaded (baseUrl=${baseUrl})`)
  },
}
