---
name: blood
description: Write, test and ship Blood code, or work on the Blood compiler. Use when a task touches `.blood` files, a `package.blood` or `workspace.blood`, a Blood store directory, `@derive`, the compiler under `compiler/`, or a Blood diagnostic that needs decoding.
---

# Blood

Store-backed `.blood` language (`--db DIR`/`$BLOOD_DB`). Auto-syncs disk edits on default branch unless `--read-only-store`.

- **Before coding:** run `blood pkg search <kw>` (offline) and `blood map --sig 'std.*<kw>*'` (plus [Already Exists](#already-exists)) before writing any reusable helper, even small ones. `pkg info` reads `package.lock`/workspace (+ cached manifests); preview with `blood pkg add <name> --dry-run`.
- **No upfront dump:** do NOT `cat`/read whole `references/*.md` or `blood guide <topic>` upfront; grep one section when stuck.
- **Inner loop:** edit, `blood test` (reached code; may skip untested `main()`).
- **Finish:** `blood check` + `blood lint`; `blood build` for binaries.
- **Compiler/repo:** `AGENTS.md`, `docs/{compiler-workflow,style,invariants}.md`.

> **Pre-alpha:** no back-compat pre-1.0. Backends: [Crypto and TLS](#crypto-and-tls).

The `v0.0.29` snapshot matches the syntax below.

## Write this

| Write | Not |
|---|---|
| `pub` exported items/fields; `priv` hidden | bare new items |
| `@derive(Copy)`/`linear struct` | `copy struct` |
| `let i: u64 = 0`; `i += 1` | `let mut` |
| `loop (i: u64 = 0) { ... continue(i + 1) }` | `recur(..)` |
| `provide { std.mem.Arena } { .. }` | `region { .. }` |
| `s.len()`, `v.len()`, `m.len()` | `s.len` |
| `get_view`/`get_cloned` (`get` fails, `[i]` traps) | `v.get(i)?` |
| `dbg(expr)` (stderr; banned in external deps) | ad-hoc prints |
| `std.sys.Stdio.write_out(s)?` (in `Host`) | `std.os.print` (FFI) |
| `pub fn main() -> u8` (exit code) | `std.os.exit(1)` (FFI) |
| `std.os.args()[0]` (first arg) | `std.os.args()[1]` |
| `.Some(x)`, `.None`, `.Ok(x)`, `.Err(e)` | `Option.Some { value: x }` |
| `f()?`, `f() catch { E { .. } => v }`, `f() ?? v` | `match (try f())`, `catch { _ => () }` |
| `f(mut x)`, `f(move x)` (dot `mut` auto) | `f(x)` for `mut`/`move` |
| `fn f(x: T) -> U needs { S } fails { E }` | `needs`/`fails` before `-> U` |
| `if x is .Some(v)`, `let .Some(v) = x else { return }` | 2-arm `match` |
| `std.u64.MAX`, `fail .BadInput`, `Malformed { at: 0 }` | `u64::MAX`, `fail MyError.BadInput` |
| `'\n'`, `x + 1`, `[]`, `Vec.filled(n, 0)`, `Map.new()` | `10u8`, `[0; n]` for `Vec`, `Vec.new<T>()` |
| `x.to_u64()`, `"hi $name (${u.age + 1})"`, `s.push(t)` | `as`, `"$u.age"`, `+` on `str` |
| `for i in 0..n`, `1..=n`; guard `x if ...` | typed binder/range pat |
| `xs.filter { x => x.ok }`, `A -> B`, `ensures { r => r > 0 }` | `\|x\|`, `\|A\| -> B` |

Closures (`v0.0.17`+): `retry() { .. }` (0-arg); parens in `if`/`while`/`match`/`for` headers ([language.md](references/language.md#closures)). `@prelude`: `Vec`, `Box`, `Option`, `Map`, `Ordering`, `NotFound`. `match` on `str` (with `|`). Idioms: `std.mem.take`/`replace`, `Vec.replace`/`take`, `defer`/`errdefer`, `@ptr`, `std.bytes.validate_utf8`, `to_str()` owns, `r"..."`/`"""`, `@overflow(wrap)` (wrap only), `@budget(max_heap_allocs: 0)` on test wrappers, `.clear()` reuse. No trailing `;`.

**First-try rules:**
- `let` (no `let mut`); bare params borrow (`.clone()`/`move` to own; no `@derive(Clone)`).
- `str`: `s.push(t)` (not `.push_str`). `s[a..b]` has type `str` (borrows `s`; `.clone()` to own/store, `: view str` for view); `.to_owned()` is for `view str`/`view T`.
- `fails` calls need `?` (even in `try { f()? } catch { .. }`), `??`, `catch`, or `try f()`. No `.unwrap()` (`?`, `??`, `.unwrap_or`).
- Struct error: `fail E {}` (`fail NotFound {}`); enum error: `fail .V`.
- `catch` arms: qualify enum variants (unit `E.V`, not `E.V {}`; record `E.V { .. }`); no trailing `_ =>` when exhaustive.
- `test "..."` shares the `fn` namespace; keep test and `fn` names distinct.

## Everyday `std` signatures

<!-- BEGIN GENERATED: guide-std -->
```text
Blood std (exact sigs; params borrow unless mut/move; `blood map --sig 'std.*'`)
CLI: pub fn main() fails { std.sys.IoError, std.Malformed } { provide { std.sys.Host } { let a = std.os.args(); let s = if a.len() > 0 { std.sys.Fs.read_text(a[0])? } else { std.sys.Stdio.read_all_bytes(std.u64.MAX)?.to_str()? }; std.sys.Stdio.write_out(s)? } }
str/std.text ("$x" "${e}"; .clone()->str; s[a..b] traps utf8_boundary; view .to_owned()->str):
  .len()->u64 .byte(u64)->u8 .is_empty()->bool .starts_with(str)->bool .ends_with(str)->bool .contains(str)->bool
  .find(str)/.find_from(str,u64)->u64 fails { NotFound } mut .push(str)
  .trim()->str .split(str)->Vec<str> .lines()->Vec<str> .replace(str,str)->str
  std.text: join(Vec<str>,str)->str show<T:Show>(T)->str push_u64(mut s:str,u64) push_i64(mut s:str,i64)
  from_utf8(Vec<u8>)/from_utf8_slice([u8])->str fails { Malformed } (Malformed{at:u64})
  .chars()->std.text.Chars (Char: refined u32; let u:u32=c) .is_char_boundary(u64)->bool .floor_char_boundary(u64)->u64 std.text.decode_char(str,u64)->std.text.Decoded
std.bytes.Bytes (auto-borrows [u8]; std.bytes.of_str(str)->Vec<u8>):
  Bytes.new()->Bytes Bytes.with_capacity(u64)->Bytes .len()->u64 .is_empty()->bool .view_of()->[u8]
  mut: .push_byte(u8) .push_str(str) .push_bytes([u8]) .push_u64(u64) .push_i64(i64) (decimal text)
  mut: .push_u{16,24,32,64}_{le,be} (raw bytes) .clear() .slice_mut(u64,u64)->[u8]
  .to_str()->str fails { Malformed } | Bytes.into_vec(move b:Bytes)->Vec<u8>
std.Vec<T> (prelude; auto-borrows [T], [T].to_vec(); v[i] traps):
  [] Vec.new<T>()/Vec.with_capacity<T>(u64)/Vec.filled<T>(u64,move T)->Vec<T> .len()->u64 .is_empty()->bool .contains(T)->bool
  mut: .push(move x:T) .pop()->T fails { NotFound } .clear() .sort() .sort_by((T,T)->Ordering fails E) fails E
  .get(u64)->T fails { NotFound } .get_view(u64)->Option<view T> .get_cloned(u64)->Option<T>
  .slice(u64,u64)->Vec<T> .view_of()->[T] .items.slice_mut(u64,u64)->[T]
std.Map<K,V> & std.Set<T> (prelude; K/T: Eq+Hash; Map keeps insertion order until .remove; mut .shift_remove(K)->Option<V> keeps it):
  Map.new<K,V>()->Map<K,V> mut .insert(move k:K,move v:V) mut .remove(K)->Option<V> .len()->u64 .contains(K)->bool
  .get(K)->V fails { NotFound } .lookup(K)->Option<V> .get_view(K)->Option<view V> .keys_view()->[K] .for_each((K,V)->() fails E) fails E
  std.OrderedMap<K,V> (keeps order on .remove): std.OrderedMap.new<K,V>() mut .insert(move k:K,move v:V) mut .remove(K)->Option<V> .get/.get_cloned/.get_view .for_each
  Set.new<T>()->Set<T> mut .insert(move x:T)->bool mut .remove(T)->bool .contains(T)->bool .len()->u64 .items_view()->[T]
std.num: parse_u64(str)->u64/parse_i64(str)->i64 fails { Malformed, std.Overflow } | parse_f64(str)->f64 fails { Malformed }
  min/max(move a:T,move b:T)->T clamp(move x:T,move lo:T,move hi:T)->T | .to_u64/i64/f64/u8()
Option<T> & Result<T,E> (try { f()? } catch { E{..}=>.. }; try f()->Result<T,E> (1 err); let x:Option<T>=try f() (1+ errs)):
  .Some(v)/.None o??fb let .Some(v)=o else{..} .is_some()->bool .is_none()->bool
  move o: .unwrap_or(move fb:T)->T .map((move T)->U fails E)->Option<U> fails E
  Result: ? propagates .is_ok()->bool .is_err()->bool | move r: .ok()->Option<T> .err()->Option<E>
std.sys.Fs (needs { std.sys.Fs }; in Host; all fail { std.sys.IoError }):
  read_text(str)->str fails { std.sys.IoError, Malformed } read(str)->Vec<u8> write(str,Vec<u8>) std.sys.write_text(str,str)
  list(str)->Vec<std.sys.DirEntry> exists(str)->bool make_dir_all(str) open(str,std.sys.OpenHow)->std.os.Fd close(move fd:std.os.Fd)
std.sys.Stdio/Env/Process (in Host) | std.os (Libc NOT in Host):
  Stdio: eprintln(str) | fails { std.sys.IoError }: read_in(mut std.bytes.Bytes)->u64 (0=EOF) write_out([u8])
  Env: var(str)->Option<str> arg(u64)->Option<str>
  Process: run(std.sys.command(str))->std.sys.Output fails { std.sys.IoError, std.sys.Nonzero } | std.sys.spawn_io doesn't wait
  std.os: args()->Vec<str> needs { std.sys.Env }|print/eprint(str) needs { std.os.Libc } fails { std.os.Errno }|env(str)->str needs { std.sys.Env } fails { NotFound }
std.json (@derive(std.Json); field @std.Json(omit_empty)): encode<T:std.Json>(T)->str decode<T:std.Json>(str)->T fails { std.json.Bad }
  Cursor.new([u8])->Cursor | fails { std.json.Bad }: .field(str)->Cursor .as_u64()->u64
  format_pretty(str)/format_pretty_with(str,PrettyOptions)->str fails { std.json.Bad } encode_pretty_into<T:std.Json>(T,PrettyOptions,mut std.bytes.Bytes)
  push_str_with(mut std.bytes.Bytes,str,PutStrOptions) | @derive(std.JsonSchema): json_schema()->std.json.Value
std.path: join(str,str)->str parent(str)->str fails { NotFound } normalize(str)->str relative(base:str,p:str)->str OsPath.from_str(str)->OsPath | cli.RawOperand
std.Log (default Null; needs { std.Log }): trace/debug/info/warn/error(str,fields=[]) log(Level,str,str,fields,ctx) span(str)->Span .end(move s) with_span
std.Redacted<T>: .new(move T) .expose()->view T .into_inner(move r)->T .eq_bytes/.eq_str->bool | std.SecureMap<K,V>: .new()/.with_key(SipKey) .insert/.remove/.get/.get_cloned/.get_view/.contains
std.time: seconds/millis(i64)/nanos(u64)->Duration wall_ns()->i64 sleep(Duration) Timer.start()/.elapsed_ns()/.elapsed_ms() add/between utc/local parse_rfc3339(str)->Timestamp fails { Malformed } format_rfc3339(Timestamp)->str
std.tasks (PoolTasks, Tasks.Deterministic): scope/fork/all/race/with_timeout Task.join/join_ok/cancel scope_token() sleep(Duration) par_map for_n_bounded | std.sync.SingleFlight<K,V,E>: .new/.share/.release/.forget/.run_shared/.run_cloned
std.sim: SimHost (+ Sim{Tape,Clock,Net,Env}Store, SimDisk) | Env.{seed,replay,advance,partition,heal,disk_crash,set_var}
more: std.sort.sort_by_key|std.text.ascii_lower_str/eq_ignore_ascii_case|std.enc.{hex,base64}_{str,decode_vec}|std.mime.{from_path,sniff}|std.rand.seeded|std.url|std.compress.{gzip,deflate,zstd}|@derive(cli.Command)/cli.parse
tests: std.r#test.TempDir.with_prefix(str)->TempDir needs { std.sys.Env, std.sys.Fs } fails { std.sys.IoError } .close(move t) needs { std.sys.Fs } fails { std.sys.IoError }|provide { std.sys.MemFs }|UI: pkg/ui/app ui.app.run
```
<!-- END GENERATED: guide-std -->

## Already Exists

Do not hand-roll, even small helpers: add matches with `blood pkg add <name>` to inspect via `show`/`map` (if prompted, add printed `Grant`s first, then re-run with printed flags; `objc`/`jni`: workspace-only `Dep`). Nested pkgs/caps: [packages.md](references/packages.md).

- **Common:** retry/backoff/jitter/cron: `schedule` | LRU/TTL/single-flight: `cache` | dotenv+TOML: `config` | rate limit/GCRA: `ratelimit` | pool: `pool` | HTTP/router/OpenAPI/SSE/WS: `http` | SQL: `sql` (`sql.sqlite`/`sql.pg`), `bsqlite`, `pg` | logs/metrics/traces: `log` (`std.Log` sinks), `metrics`, `otel`
- **In `std`:** `std.Redacted`, `std.SecureMap`, `std.sync.SingleFlight`, `std.tasks`, `std.{tasks,sim}.SimClock`, `std.sys.Clock.{Test,Fixed}`
- Data: kv redis parquet arrow gguf git bitmap graph sketch trie | Formats: bibtex csv toml yaml xml md pdf svg mermaid binfmt proto cbor msgpack semver html epub | Archives: brotli lz4 xz zip tar snappy
- Net: tls grpc quic jsonrpc jwt mcp s3.sigv4 | Text: regex diff fuzzy syntax grammar tree_sitter ansi text.font | UI/media: ui tui terminal vt pty image audio flac ffv1 color gpu shader materials motion noise
- Math/crypto/time: math blas uint kmeans bls crypto kzg merkle secp256k1 time timeline decimal rational | OS/tools: blood_core abi objc jni walk watch verify lua

## Crypto and TLS

No default backend. `http`, `grpc`, `pg`, `redis`, `jwt` need `crypto.Crypto`/`tls.Tls` in `main`:
- **Real apps:** `crypto.awslc` + `tls.awslc` (`allow_ffi: true`, AWS-LC (audited) + Argon2, auto-downloaded/linked): `provide { crypto.awslc.Sys, crypto.awslc.Live, tls.awslc.Sys, tls.awslc.Live }`.
- **Tests only:** `crypto.Unaudited`/`tls.Unaudited` (pure Blood, unaudited; also `std.crypto`, BLAKE3, `bls`, `kzg`, `merkle`, `secp256k1`).
- **No TLS:** `tls.Disabled` rejects TLS.

## A project

Needs **Clang 16+** (non-Windows arm64: 18+ or Apple Clang 17+; `$BLOOD_CC`; older Linux arm64
CPUs: `BLOOD_CPU=generic`). Start: `blood new app && cd app && blood test` (official deps:
`Dep { name: "...", source: .Blood }`). Single-file `std` script: `blood run script.blood -- args`
(add `namespace`/`unloaded` in pkg root).

## Ownership

- **Zero-RC 24B buffers:** `buf<T>`/`Vec<T>`/`str` (<=23B inline); `Box<T>` 8B (4B on 32-bit); recursive enum cells uniquely owned (no RC/CoW).
- **Sharing:** `Shared<T>`, `Channel<T>`/`Sink<T>`, `std.sys.Waker` use atomic RC. `Shared<T>` `linear` (`release*`, `try_unwrap_mutex`); `x.share()` inside `fork { .. }`. Linear `Vec`: `Vec.new_linear<T>()`, `push_linear`/`pop_linear`, `drain_with`.
- **Modes:** bare borrows; `mut` exclusive; `move` owns. Views don't keep buffers alive; own `view T` via `.to_owned()` (`.clone()` keeps view), `[T]` via `.to_vec()`.

## Naming

No stutter (`csv.parse`), `Owner.Companion`, `Error`/`Options`/`Config`, `as_`/`to_`/`into_`/`from_*` -> `blood guide naming`.

## Pitfalls

- `Map`/`Set`/`OrderedMap` unseeded; use `std.SecureMap` for untrusted keys.
- `//`/`///` only (`/* */` refused); one stmt/line; empty block `{}`. `for x in mut xs` forbids aliasing `xs`.
- Stored closures (`fn(..)`) can't capture; `layer` can't capture `mut` borrow. `defer`: structured exits, not traps.
- `callee_facts` cascades (fix first fault); annotate untyped literals; `match` copies enum payloads (`std.crypto.Secret` for `volatile_zero`); `match move` on unboxed recursive enums deep-clones tails (`Box<T>` + `.take()` or index arena); generic `.clone()` via `get_view` -> `get_cloned(i)`; `blood test` exits `2` on 0 matches. [traps.md](references/traps.md).

## The CLI

`blood --help`/`--help-all`/`VERB -h`. `check`/`test` (no `--update`)/`build` never edit files. Non-test files run sibling `*_tests.blood` + 1-hop callers (widens if none match and none refused). Bare name picking `>500` tests, or widening by `>500`, needs `--all-reaching` (`BLOOD_TEST_ALL_REACHING=1`); outside `--list`, cache hits can lift it.

| Question | Command (`blood [--db DIR] [--store-branch NAME] ...`) |
|---|---|
| Start, learn, inspect | `new [PATH] [--name PKG] [--lib \| --workspace]` / `guide [topic\|list]` / `show [--sig \| --docs \| --callers \| --expanded] SYM...` |
| Bind checkout | `load DIR` |
| Check, lint, migrate | `check [PATH\|SYM...]` / `lint [--fix [--dry-run]] [--dead [--entry NAME]...] [NAME\|FILE...]` / `rewrite (--to VER [--from VER]\|--pass NAME\|RULES.blood) [--apply]` |
| Signatures, structure | `map [PATH\|GLOB...] [--sig] [--docs] [--all] [--deps] [--outline] [--kind fn\|type\|trait\|impl\|test]` |
| Tests | `test [TARGET...] [-k TEXT] [--all-reaching] [--list] [--dev \| --release] [--guard[=underflow]] [--seed N \| --seeds N\|START:COUNT \| --fuzz N\|Ns \| --replay TOKEN] [--trials N] [--shrink-probes N] [--engine vm\|native] [--trace] [--timeout SEC\|TEST=SEC]... [--show-output] [--update] [--slowest N]` |
| Build, measure | `build [ENTRY] [-o OUT] [--dev] [--emit exe\|dylib\|cdylib\|staticlib\|ir] [--target TRIPLE]` / `build --std-store DIR` / `run [--dev \| --release] [--symbols] [--target TRIPLE] [ENTRY \| FILE.blood] [-- ARGS...]` / `bench [-k SUBSTR] [--compare REF]` / `profile ENTRY [--alloc] [--heap-live] [--compare TAG\|PATH]` |
| Packages, cache, toolchains | `pkg add\|remove\|update\|lock\|fetch\|why\|info\|search` / `cache prune [--max-gb N] [--dry-run]` / `toolchain install <ver>\|list\|default <ver>\|use <ver>` / `update [--check] [--offline]` / `lsp` |

Global flags: `--db`, `--store-branch` (not `test`), `--json`, `--color`, `--no-color`, `--format=tty|compact|json`, `--frozen` (locked/offline), `--read-only-store`, `--self-profile[-json]`, `--self-profile-trace`, `--all-errors`.

## Install

**Installer** ([Releases](https://github.com/anomalyco/blood/releases)):
- **macOS 15+ arm64 / Linux x86-64-v3 & arm64 (glibc 2.27+):** inspect/run `https://raw.githubusercontent.com/anomalyco/blood/HEAD/tools/install/install.sh` (`sh install.sh`; `~/.blood`, SHA-256, atomic). `export PATH="$HOME/.blood/bin:$PATH" && blood --version`. Update: `blood update` (`--check`: 0 current, 1 available, 2 error); migrate: `blood rewrite --to X.Y.Z`.
- **Windows 10/11 x86-64-v3 (experimental `0.x`):** Clang 16+, `lld-link`, MSVC Build Tools, Windows SDK. Inspect/run `https://raw.githubusercontent.com/anomalyco/blood/HEAD/tools/install/install.ps1` (`powershell`/`pwsh -File install.ps1`; adds `$env:LOCALAPPDATA\Programs\Blood\bin` to `PATH`), reopen, `blood --version`; else `docs/windows-bootstrap.md`.

**Manual (`~/.local/blood`):** keep `blood` + `std-store` together:

```sh
(
  set -eu
  ver=0.0.29
  platform=$(uname -sm) || exit 1
  case "$platform" in
    "Darwin arm64") host=macos-arm64 ;;
    "Linux x86_64") host=linux-x86_64 ;;
    "Linux aarch64") host=linux-arm64 ;;
    *) echo "no prebuilt blood $ver for $platform" >&2; exit 1 ;;
  esac
  [ -n "$HOME" ] || exit 1
  dir="$HOME/.local/blood"
  if [ -e "$dir" ] || [ -L "$dir" ]; then echo "$dir already exists" >&2; exit 1; fi
  mkdir -p "$HOME/.local" || exit 1
  tmp=$(mktemp -d "$HOME/.local/blood.XXXXXX") || exit 1
  [ -n "$tmp" ] || exit 1
  cleanup() {
    rc=$?
    if [ ! -L "$tmp" ] && [ ! -L "$tmp/install" ] &&
       [ ! -L "$tmp/install/std-store" ] && [ -d "$tmp/install/std-store" ]; then
      find -P "$tmp/install/std-store" -type d -exec chmod u+w {} + || :
    fi
    rm -rf "$tmp" || :
    return "$rc"
  }
  trap cleanup EXIT
  archive="blood-$ver-$host.tar.gz"
  base="https://github.com/anomalyco/blood/releases/download/v$ver"
  curl -fsSL "$base/$archive" -o "$tmp/$archive" || exit 1
  curl -fsSL "$base/SHA256SUMS.txt" -o "$tmp/SHA256SUMS.txt" || exit 1
  (
    cd -- "$tmp" || exit 1
    grep "  $archive\$" SHA256SUMS.txt > archive.sha256 || exit 1
    if command -v sha256sum >/dev/null; then sha256sum -c archive.sha256 || exit 1
    else shasum -a 256 -c archive.sha256 || exit 1; fi
  ) || exit 1
  mkdir -m 0755 "$tmp/install" || exit 1
  tar -xzf "$tmp/$archive" -C "$tmp/install" || exit 1
  if [ ! -x "$tmp/install/blood" ] ||
     [ ! -s "$tmp/install/std-store/sysroot.k2" ]; then
    echo "expected blood and its standard library at the archive root" >&2
    exit 1
  fi
  mv "$tmp/install" "$dir" || exit 1
); [ $? -eq 0 ] && export PATH="$HOME/.local/blood:$PATH" && "$HOME/.local/blood/blood" --version
```

Intel macOS: cross-compile only.

## Where to read next

| Need | Read |
|---|---|
| Topic (offline) | `blood guide packages\|ffi\|effects\|bytes\|concurrency\|resilience\|http\|telemetry\|testing\|ui\|perf` |
| `std` fn | Above, `blood map --sig 'std.text.*'`/`'std.*gzip*'` |
| Definition | `blood show --docs std.sys.run_bytes std.time.parse_rfc3339` |
| Package | `blood pkg search [q]`, `references/packages.md`, `blood map --sig 'csv.*'` |
| Whole program | `examples/` |
| Rules, errors, traps | grep `references/{language,errors,traps}.md` (when stuck) |
| Style, naming | `blood guide style\|naming` |
| Upgrading | `blood guide upgrading` (`blood rewrite --to X.Y.Z [--apply]`) |
