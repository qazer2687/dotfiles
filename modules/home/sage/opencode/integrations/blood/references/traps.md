# Diagnostic examples, CLI refusals and runtime traps

A syntax error, a refused check, a trap or a CLI error: the message, what it means and the fix.
Every checker error code (`type_mismatch`, `unhandled_failure`, `service_wiring`, ...) is in
`references/errors.md`. A refused `check` or `load` can report a specific code: `unbound_name`, `unclosed_delimiter`, `old_syntax`, `unterminated_string` and
`duplicate_definition` name the cause, and `syntax_error` is left for a parse error no rule names.

Diagnostics can include a hint or the expression to write instead. A broken or unproved refined rule and an unhandled failure also name the places that
explain it (the rule, the parameter, the call), each with `file`, `line`, `col` and a label, and
a run that traps names the expression that stopped it and the values it had. `blood --json check`
and `blood --json load .` (plus pre-lint `lint` and `build` load/check diagnostics) emit
`ok: bool` and `diagnostics: Vec<str>` of sorted compact strings, with no separate `code`, `span`,
or `fix` fields. Query-engine host refusals (workspace discovery or manifest failures) return
`route: "query-v2"`, `ok: false`, `error: "workspace_refused"`, and `message` (exit 1, no
`diagnostics`). Earlier refusals exit 2 without `route`: outside a project under default store
selection (`--db` absent and `$BLOOD_DB` unset or empty; an existing `.blood/` is ignored),
store-opening verbs except `load` and standalone `--profdata` profiles emit
`{"ok":false,"error":"no_project","message":"..."}`. The same shape reports `no_store` (a
read-only command such as `--read-only-store` with no workspace store slot) and workspace-store errors
`cache_inside_checkout`, `invalid_slot`, `invalid_lock_name`, `not_a_dir`, `unusable_cache`, `cache_io`, and `symlinked_store` (pass the target path with `--db DIR`).
Past that, `blood --json build` without `ENTRY` reads the nearest `package.blood` and returns
`{"ok":false,"error":"..."}` if it is missing, unreadable, malformed, or lacks `entry:`;
`blood --json load` requires a directory. CLI parse errors and
retired-verb refusals (such as omitting `DIR` on `load`, `{"ok":false,"error":"missing_operand","message":"load requires DIR","verb":"load"}`)
also exit 2 with no `diagnostics`, using `{"ok":false,"error":"<code>","message":"..."}` plus
optional `"verb"` and `"flag"` fields (`error` is a snake_case code such as `missing_command`,
`unknown_command`, `retired_command`, `unknown_flag`, `missing_value`, `missing_operand`,
`extra_operand`, or `bad_operand`, distinct from the uncoded post-parse `{"ok":false,"error":"..."}`
usage-refusal shape above; `"flag"` appears on `unknown_flag` and `missing_value`). For lint findings,
`blood --json lint` emits `schema_version: 1`, `count`, `errors`, `warnings`, `advice`, and `findings`.

Common diagnostics and CLI refusals:

| Code | Blood says | Fix |
|---|---|---|
| `syntax_error` | Blood has no `/*` block comments; write each line as a `//` comment | write `//` lines, or a `///` doc above the definition |
| `syntax_error` | `` `region` is a keyword; use `r#region` to name it `` | `region`, `recur`, and `test` are reserved keywords; write `r#region`, `r#recur`, or `r#test` for identifiers and field names (declarations, literals, patterns) |
| `untyped_literal` | a bare literal with no type from its slot, suffix or use | write it (`let x: u64 = 5`, or `5u64`), or make an earlier use state it |
| `loop_arity_mismatch` | `continue(..)` passes a different number of state values than the loop holds | pass every state variable, in order |
| `unbound_name`, `dot_call` | `<name> is not bound; did you mean <near>?` | a near name is bound (typo, wrong case, an old name): use it; the hint lists up to three |
| `dot_call` | `` `.copy()` is retired: write `.clone()` ... `` | strict ownership forbids `.copy()`; use `.clone()`, `.to_owned()` (views), or drop it on `std.Copy` |
| (a CLI refusal, no code) | ``--read-only-store needs an accepted head; run `blood check` first`` | the selected store has no accepted snapshot; run `blood check` without `--read-only-store` first, or verify `--db` / `$BLOOD_DB` |
| `duplicate_definition` | one name declared twice in a scope | rename or delete one |
| `second_class_closure` | ``a parameter written `T -> R` can only be called, or passed on to another one ..`` | to store or return it, declare the parameter as `fn(T) -> R`: callers can then pass only functions and closures with no captures, `needs` or `fails` |
| `unsupported closure` (TTY frame/LSP: `unsupported:closure`) | ``unsupported closure: a closure or function can be stored or returned only as a `fn(T) -> R` ..`` | write that type if it captures nothing (`let f: fn(u64) -> u64 = { x => x + 1 }`); pass one that captures straight to a call whose parameter is `T -> R` |
| `syntax_error` | ``trailing brace closure cannot be written unparenthesized in a condition`` (or ``in a `for` header``, ``in a `match` header``) | parenthesize the callback or call in `if`, `while`, `for`, and `match` headers: `if f({ x => ... }) { ... }` or `if (f { x => ... }) { ... }`; for a zero-arg trailing brace closure write `retry() { ... }` or `retry { => ... }` so `{ ... }` is not parsed as a struct literal or block |
| `infinite_loop_without_type` | an `infinite loop without type` refusal | give the `loop` a `break` or a `return` path |
| `moved_read_param` | `[access] rejected ... at file.blood:<line>:<col>` with a real span | a read parameter cannot be stored, returned, or passed as an owned value: `move` the parameter or copy the value, and see `references/language.md` |
| `region_escape_return` | a `[T]` slice or `buf` view outlived its `provide { std.mem.Arena } { .. }` | build the value inside the block, or return an owned copy |

A file with a syntax error stops at the first refusal (one diagnostic per typo, with an unclosed
delimiter reported once at its opener). A checker refusal can still report multiple errors with
source locations and optional fixes. A binding whose
initializer failed keeps its declared type, and `[lower] unsupported construct: callee_facts` means a callee was refused: fix the root fault first, not its echoes. On `std.sys.Stat`,
`st.len` is a `u64` struct field (read it without parentheses), unlike `.len()` on `str`, `Vec`,
`Map`, and slices. Default-layer auto-wiring on `needs { ... }` applies only to a non-private, non-generic, parameterless top-level `main` (or `<ns>.main` with an ASCII-lowercase final namespace segment, never `Type.main` or `@export`/`@c_fn`) in a root package, whether or not the manifest's `entry` names it (without a manifest, the ceiling is all host capabilities except `Unsafe`). It covers only non-zero-op services (excluding zero-op non-foreign services such as `std.mem.Arena`) whose default layer is non-generic, stateless, parameterless, infallible, has no self type or `defer`/`errdefer` cleanups, and stays within the ceiling (never `Unsafe`). `test` blocks (and needs-free local-`ffi` `@export`/`@c_fn` roots) wire host layers directly with `provide { ... }`; non-`main` functions are not capability roots, so as helpers they must declare matching `needs { ... }` alongside any host-layer `provide { ... }`, and call them from an authorized `main` (non-`main`/non-root entries forbid `needs`; root `@export` `--emit dylib` roots allow only non-`@indirect` `extern service`s within `ffi`).

## Runtime traps

`blood test` (exit 1) shows a trap as `fail cases=1: blood trap: <code> in <fn> at <file>:<line>`
(or `(expr N)`; VM: `<code>`; TTY frame: `failed` note). Native binaries exit 101 on traps. Codes:

- `integer_overflow`: integer `+`, `-`, `*` and unary `-` are checked by default in dev and
  release builds. `@overflow(wrap)` wraps these operations and masks shift counts. Signed
  `MIN / -1` and `MIN % -1` still trap. Use `checked_add` or `wrapping_add` per operation.
- `division_by_zero` also applies under `@overflow(wrap)`; `shift_out_of_bounds` applies to
  checked shifts by the bit width or more (it checks `rhs < width`, not shifted-out non-zero bits).
- `bounds_check`: `v[i]` or `xs[i]` past the end. Use `v.get(i)?` for a failure instead.
- `utf8_boundary`: `s[a..b]` splits a UTF-8 scalar, or bad UTF-8 from C.
  Use `.chars()` or `.is_char_boundary(i)`.
- `requires_violation` / `ensures_violation`: a runtime `requires`/`ensures` contract on a free
  function did not hold; `requires_violation` (`RequiresViolation`) blames the caller and its call
  site, and `ensures_violation` (`EnsuresViolation`) blames the callee (reporting the blamed party,
  function name, and expression ID; `ensures` is skipped when the body exits via `fail`).
- `assertion_failed`: an `assert` was false. Production assertions trap without a test service;
  test diagnostics can include the operands.
- `empty_read`, `use_after_free`, `double_free`, `change_under_view`: ownership trap names in
  `compiler/bir/types.blood` (in the Blood compiler repo; a read of storage never written, a use after release, a second
  release, and a view used after a conflicting write or move). The checker rejects an escaping arena allocation before execution
  (`region_escape_return`).
- `step_budget_exceeded`, `heap_budget_exceeded` and `buffer_copy_budget_exceeded` enforce
  `max_steps`, `max_heap_allocs` and `max_buffer_copies` at runtime. Statically heap-clean
  same-unit leaves emit no heap-deadline frame, while calling an external or cross-unit helper
  can emit a TLS deadline save/restore frame and suppress automatic inline hints (see
  `docs/blood-defaults.md`). Put `@budget(max_heap_allocs: 0)` on a private test wrapper or outer
  loop, not on a hot inner-loop leaf that crosses units or copies/swaps an owner.
- `@c_fn("sym", signal_safe: true)`: traps in the body or C-ABI entry checks bypass
  `@__blood_trap_*` trap reporting, `longjmp` unwind, and the `--cdylib` firewall, lowering to
  `@llvm.trap()` and `unreachable` (`SIGTRAP`/`SIGILL` on POSIX targets; POSIX native executables
  still install a default crash-trace handler that can print a crash trace before re-raising
  unless disabled). Opening `provide` (arena or layer) or a task scope
  (`scope`/`fork`/`all`/`race`), or adding `@budget`, is rejected with `extern_signature`;
  shared Blood callees are not checked for async-signal safety.
- **No guaranteed tail-call elimination:** ordinary calls in tail position (including mutually
  recursive handlers) have no portable constant-stack guarantee and can overflow the stack on
  unbounded dispatch; use a stateful `loop` with `continue(...)` when bounded stack use is required.
- **`std.sys.Net.send` on a non-blocking socket** can send part of `bytes` and then fail
  `std.sys.IoError` (`IoKind.WouldBlock`) without saying how much went out. Use
  `send_from(fd, tx: std.bytes.Bytes, from: u64) -> u64`, which returns how many bytes went out
  (both `Net.Live` and `std.sim.SimNet` return `0` when `from == tx.len()` and fail
  `IoKind.Invalid` when `from > tx.len()`; `Net.Live` forwards the raw send count for
  `from < tx.len()` without mapping `0` to an error), and still fails `IoKind.WouldBlock` when
  the send buffer is full — advance `from` by the returned count and retry after readiness.
- **HashDoS on unseeded maps (`std.Map`, `std.Set`, `std.OrderedMap`):** `std.Map` uses a
  deterministic unseeded hash shared by `std.Set` and `std.OrderedMap`; adversarial keys can degrade
  lookups to O(n). Use `std.SecureMap<K, V>` (keyed SipHash-1-3; `std.SecureMap<T, ()>` for sets)
  for untrusted input (see `blood map --sig 'std.SecureMap*'` and `docs/blood-defaults.md`
  in the Blood compiler repo).

A native `main` may declare `fails { .. }`. On the LLVM backend an uncaught failure prints
`blood failure: <Type>` to stderr and exits 1.

## Silent-clone defaults & ownership traps

Several `std` collection methods carry a `std.Clone` bound under the shortest name and allocate or
clone on every call (the full pinned list lives in `tools/std-silent-clone-ratchet.tsv` in the Blood compiler repo). Prefer a
borrowing or moving method unless you actually need an owned copy:

| Clones or allocates | Prefer | Notes |
|---|---|---|
| `Vec.append_cloned(mut v, more)` | `Vec.append_move(mut v, move more)` / `Vec.append_copy(mut v, more)` | `append_cloned` clones each item (`Vec.append` is retired); `append_move` steals `more` in O(1) when `v` is empty (skip `with_capacity` on `v`), and `append_copy` bulk-copies `std.Copy` items |
| `Vec.slice(v, from, to)` | `v.view_of()[from..to]` / `v.slice_mut(from, to)` | `Vec.slice` allocates a new `Vec<T>`; `view_of()` returns `[T]`, which has no `.slice` method, so range-index it |
| `v.get(i)` | `v.get_view(i)` or `v[i]` | `get` clones and fails `NotFound`; `get_view` returns `Option<view T>`, and `v[i]` borrows (traps out of bounds) |
| `v.find(pred)` | `v.find_index(pred)` or `for x in v` | `find` clones the first match; index into `v` or iterate (loop binders borrow) |
| `v.filter(keep)` | `v.retain(keep)` or a `for` loop | `filter` clones every kept item into a new `Vec`; `retain` filters in place |
| `Map.get`, `get_str`, `lookup`, `lookup_str`, `lookup_bytes` | `m.get_view(k)`, `m.get_view_str(key)` | Return `Option<view V>`; `Map` has no `get_view_bytes` yet (`contains_bytes` checks membership without cloning) |
| `Map.keys`, `values`, `entries` | `m.keys_view()`, `m.values_view()`, `m.values_view_mut()`, `m.for_each`, `m.into_entries()` | Clone into a new `Vec`; `into_entries` consumes `move m` without cloning |
| `OrderedMap.get`, `at_index` (`key_at`, `value_at`, `keys`, `values`, `entries`) | `m.get_view(k)`, `m.key_view_at(i)`, `m.value_view_at(i)`, `m.for_each`, `m.into_entries()` | All of these defaults clone `K`, `V`, or both |
| `s.items()` | `s.items_view()` or `s.for_each` | `items` clones into a `Vec<T>`; `items_view` borrows `[T]` |

Other ownership and clone traps:

- **Distinguish `.get()` and `.append()` receivers:** `std.buf.get<T>(b, i) -> T` borrows and traps
  `bounds_check` (no clone, no failure); `std.Vec.get<T: std.Clone>(v, i) -> T fails { std.NotFound }`
  clones on a hit (prefer `v.get_view(i)` -> `Option<view T>`). `std.json.Value.get(v, key)` and
  `Value.at(v, i)` (`-> std.json.Value fails { NotFound }`, in `std/json/dom.blood`) also
  clone on a hit; prefer `Value.get_view(v, key)` / `Value.at_view(v, i)` (`-> Option<view Value>`, in `std/json/value.blood`). `http.ClientHeaders.get(h, name) -> Option<str>` returns
  the first ASCII case-insensitive name match, decoded as UTF-8 (`None` if absent or that first value is invalid UTF-8 — never skips to a later value; `get_bytes` returns
  raw octets). Non-`Vec` `.append` methods such as `http.ClientHeaders.append(mut h, name, value)
  fails { InvalidHeader }` are not `Vec.append_cloned` — do not rewrite them to `append_move`.
- **Worked JSON wrapper clone audit:** trace each `.get(...)` receiver before flagging a clone:
  matching `std.json.Value.Object { keys, values }` (`buf<str>`, `buf<Value>`) and comparing
  `keys.get(i) == key` (or indexing a slice) borrows with zero clone (`std.buf.get`), whereas
  `obj.get(key)?` on `obj: std.json.Value` — even hidden inside a thin wrapper `fn field(obj: Value, k: str) -> Value fails { NotFound }` —
  clones the whole matched subtree (use `obj.get_view(key)`, or read `values.get(i)` /
  `std.json.Cursor`).
- **Redundant `.clone()` on `to_str()`:** `b.to_str()?`, `std.bytes.to_str(d)?`, and
  `std.bytes.to_str(d) ?? ""` already return an owned `str`; avoid `b.to_str()?.clone()`,
  `std.bytes.to_str(d)?.clone()`, and `(std.bytes.to_str(d) ?? "").clone()`.
- **Borrowed keys:** `contains`, `contains_str`, `contains_bytes`, `remove`, and `shift_remove`
  already borrow their key argument; do not call `.clone()` on keys passed to them.
- **Temporary `.view_of()` bindings:** bind the owning `Vec` to a `let` local before borrowing its
  `.view_of()` slice or passing it across calls so the borrow stays tied to a live binding.
- **Keep `: view str` on string-slice `let` bindings:** write `let tail: view str = s[a..b]` (or
  `s[a..]`) rather than dropping the annotation to `let tail = s[a..b]`. `byte_slice_with`
  (`compiler/check/expr/coerce.blood`) emits a zero-alloc borrowed view slice only when the expected
  type is `view str`; without it, synthesis yields an owned `str` (via `str_slice_v2`, which can allocate on
  the heap for slices `> 23` bytes whenever ownership cannot prove it slices a borrowed/static source and is strictly view-only). Helpers already returning `view str` (such as `.trim_view()`)
  do not need the annotation.
- **Guarded trailing pop:** after reading `v[last_idx]`, prefer infallible `v.truncate(last_idx)`
  over `let _ = try v.pop()`.
- **In-place truncation and FIFO draining:** `std.bytes.Bytes.truncate(mut b, len)` keeps the first
  `len` bytes and retains capacity (no-op when `len >= b.len()`). To drain a `Vec` in FIFO order,
  call `v.reverse()` and `v.pop()` instead of O(n) `v.remove(0)` shifts (`remove_front_in_loop`).
- **`match move` on non-`Copy` `Result` / `Option`:** plain `match` borrows the scrutinee; use
  `match move` when consuming a `linear` payload or moving out of an `Option` where `is` /
  `let ... else` is rejected. Non-`Copy` `Result` and some owned-enum payloads can still behave as
  borrows under `match move` (reporting `view_escapes` if moved out). When you need both a `Copy`
  field and a moved struct, read the `Copy` field into a `let` first (such as `let n = item.count`
  before moving `item`).
- **Indexed slot recycling:** `move v[i]` is forbidden; prefer `std.Vec.replace(mut v, i, move x)`
  and `std.Vec.take(mut v, i)` over `push(empty)` + `swap_remove(i)` (O(1), zero-copy,
  `fails { std.NotFound }`). `Vec.take` already accepts `?Discard` defaults (such as `Option<T>`),
  while `Vec.replace` drops `x` on `NotFound` and requires `Discard` — for infallible in-bounds
  indices or `linear` (`?Discard`) elements, call `std.mem.replace(mut v[i], move x)` directly
  (traps `bounds_check` past the end).
- **Clone-elimination ladder:** beyond the table above, prefer (1) `std.mem.{replace, swap, take}`
  over `let x = v.clone(); v = []`, (2) `Vec.append_move` over `v.append_cloned(dead)`, (3)
  `Option<view V>` / `Map.get_view` / `Map.push_entry` (for `Map<K, Vec<T>>`) over `get_cloned`,
  and (4) push + `truncate(saved)` scope guards over `scope.clone()` in recursive traversals.
- **Slicing large `const` arrays:** eligible read-only slices (and index reads) of baked `const`
  fixed arrays with no interior mutability, module `const` trap, mutation, whole move/read, or
  lending slot/ownership annotation read directly from `.rodata` via a GEP with no `alloca` or
  stack copy (`staged_const_slot_use` in `compiler/codegen/module.blood`, `plan_staged_consts` in `compiler/llvm/body/places.blood`, and the
  `plan_staged_consts` and read-only/writable const-array slice tests in
  `compiler/llvm/llvm_const_index_tests.blood` in the Blood compiler repo,
  verified on 4 KiB arrays and nested slices). A stack copy is still kept for writable slices,
  unbaked arrays, or trap cases (and mutated, interior-mutable, moved, or lending slots).
- **`for x in vec` inside `defer { ... }`:** can trigger `aliased_loop_source` (`cannot mutate …
  while iterating over it`) when the enclosing scope mutates `vec` (e.g. `.push(...)`), because
  `check_loop_sources` tracks one `LoopSource` local (in `compiler/own/check/loops.blood` in the
  Blood compiler repo). Use an index loop `for i in 0u64..vec.len()` or drain with
  `while (try vec.pop()).ok() is .Some(x)` (`Vec.pop` returns `T fails { std.NotFound }`, not
  `Option<T>`).
- **No `// hand:` comment stamps:** do not stamp `// hand:` or `/// hand:` comments on unavoidable
  clones. Remove the clone where possible, or leave the code clean and log systemic language or
  `std` gaps as GitHub `pain` issues.

## Visibility, sweeps & scanner traps

- **Bare `fn` is public (`unwired_export`):** in binary packages, `blood lint` (and
  `blood-dev ci ratchet-diff --ratchet lint` in the Blood compiler repo) flags bare `fn` and `pub fn` helpers reached
  only by tests with `unwired_export`. Mark package-local test-only helpers `priv fn` — sibling
  test files in the same package and namespace call `priv fn` directly by short name.
- **Private associated methods from sibling files:** `priv fn Type.method(...)` is visible only in
  its own file — calling `Type.method(x)` (or `x.method()`) from a sibling file in the same
  namespace fails (e.g. `no trait impl providing ...`). Use a free `priv fn helper(...)` instead;
  sibling files in the same package and namespace resolve free `priv fn` directly by short name.
- **Huge single-function sequential blocks:** split dozens of independent sequential `{ ... }`
  blocks out of one giant `test` function into separate `test` functions to keep per-function
  compile, lint, and test work smaller and let tests run concurrently.
- **`assertless_test` helper naming:** `AssertlessTest` (`assertless_test`) flags a `test` body
  with no `assert`, `fail`, `?`, or call whose leaf or member name equals `assert`, `expect`,
  `check`, or `verify` or starts with `assert_`, `expect_`, `check_`, or `verify_` (so
  `checked_add`, `checksum`, and `expected` do not match). It also follows same-file helpers
  directly or transitively; use those `_` prefixes on cross-file helpers.
- **Recursive enum `match move` deep-clones tails:** `match move` on an implicitly recursive enum
  (such as `enum List { Empty, Node { value: u64, next: List } }`) deep-clones every extracted
  owning field, making repeated pops `O(N^2)`. Use explicit `Box<T>` (`Box.new` / `.take()`) or a
  `Vec` index arena when popping or moving large recursive tails.
- **Generic `.clone()` through `get_view`:** for `T: std.Clone + std.Storable`, cloning a field
  through a `get_view` borrow (such as `n.on[i].1.clone()` or `p.1.clone()`) can be refused with
  `view_escapes` / `moved_read_param`, and plain `T` (not `view T`) has no `.to_owned()`. Call `Vec.get_cloned(i)` and
  destructure the owned value (`.Some((_, v)) => .Some(v)`), or index directly after a bounds check
  (`nodes[id].on[i].1.clone()`).
- **Single-file scripts:** `blood run scripts/s.blood -- args` runs in an isolated `std`-only
  workspace (`std` needs `std-store`, no `pkg/` deps; `check`/`test` are not script mode). Inside a
  package root without `src:`, `blood check` also loads it, so an un-namespaced `pub fn main()`
  hits `duplicate_definition`; add a `namespace`, list it in `unloaded`, or give the folder its own
  `package.blood` (run `blood run pkg.scripts.s.main` if it needs package deps).
- **`blood pkg info` before `pkg add`:** `pkg info` only inspects packages already in
  `package.lock` or the workspace (`not found` does not mean absent from Blood). Discover with
  `blood pkg search <kw>` (offline) and preview with `blood pkg add <name> --dry-run`.
- **`str.clear()` taints `Pure` tests to `HostEffectful`:** `std.text.clear` calls `std.rt.str_clear`,
  demoting reachable tests to uncacheable `HostEffectful`. In pure code, start a fresh `let s = ""`
  (`<= 23` B stays inline SSO) or reuse `std.bytes.Bytes` (`.clear()` only resets `len`).
- **Prelude sweep shadowing:** when stripping redundant `std.` prefixes, skip namespaces that
  declare local `Vec`, `Box`, `Option`, or `Result` structs or types (they shadow `@prelude`).
- **Stale cached word in codecs and scanners:** after advancing `at` on a short match, reload the
  peeked word `w` at the new `at` instead of reading stale `w & 255`.
- **`extern service` flat record params:** for flat structs and tagged enums, bare `x: S` lowers to
  `const S *`, `mut x: S` to `S *`, and `move x: S` passes by value (`@repr(transparent)` wrappers
  pass by value unless `mut`).
- **Heap counters are cumulative, not live RSS:** `std.perf.heap_allocs()`,
  `std.perf.heap_bytes()`, and `std.perf.buffer_copies()` (backed by `STATE_HEAP_ALLOCS`,
  `STATE_HEAP_BYTES`, and `STATE_BUFFER_COPIES`) are monotonic per-thread counters that never
  decrement or reset on flush; always compare deltas across a window.
- **`@target` pruning is per function:** mismatched OS branches are pruned during LLVM emission,
  an `@export`/`@c_fn` outside the current target's mask is replaced with a trap, and a `@target`
  foreign call that remains reachable on the wrong OS is refused at emit (`BodyGap`).

## Other omissions

For the general summary of omitted features (no imports, no arithmetic operator overloading, no
`as` casts, `std.Binary` replaced by `@derive(bind.Pack)`, and `str`/`std.bytes.Bytes` instead of
`String`/`Substring`), see `blood guide traps`. Additional details not listed there:

- **No positional rest in variant patterns:** `..` works in braced patterns (`.Note { score, .. }`),
  not positional ones — `Pt(a, ..)` is refused
  (``a positional pattern names every field: write `_` for one you skip``). Write `Pt(a, _)`.
- **No `Vec.first()` or `Vec.last()` (and no `Vec.iter()` / `Map.iter()`):** use `v.get_view(0)` to
  borrow (`Option<view T>`) or `v.get(0)?` to clone (`fails { std.NotFound }`). For `Vec`, iterate
  with `for x in v`, `for x in mut v` (in-place mutation; no `.for_each_mut`), or `v.for_each(...)`.
  For `Map` / `OrderedMap`, use `m.for_each(...)` or `m.for_each_mut(...)` (`Map` has no `std.Iter`,
  so `for x in m` is rejected).
- **Bodiless op lender elision (`from { ... }`):** on bodiless `trait` or non-foreign `service`
  operations, a written `from` row on the result stays verbatim (writing an empty `from` clause on a
  `view` or slice return is rejected). When omitted, a reference-holding return borrows nothing if
  zero non-callable parameters can lend, the sole such parameter if one can, or the unique
  non-`move` `Self` parameter on a `trait` op if several can; otherwise it is ambiguous and requires
  `from { <param> }`.
