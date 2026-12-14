# stdininject

> A pure-unsafe, blittable-only Lua C module that redirects the host process's
> standard input to a pipe and lets Lua scripts feed bytes into it.

Built with **.NET 11**, **NativeAOT**, [**DNNE**](https://github.com/aaronrobinsonmsft/dnne) and
[**NativeInvoke**](https://github.com/Cheatoid/NativeInvoke). Zero marshaling:
every interop signature is pointer-or-int only, and every callback is an
`UnmanagedCallersOnly` function pointer. No `Marshal.*`, no delegate allocations,
no GC lifetime concerns on the hot path.

The produced artifact is a standard Lua C module: `require("stdininject")` resolves
to `luaopen_stdininject` inside `stdininject.dll` (Windows), `stdininject.so`
(Linux), or `stdininject.dylib` (macOS).

---

## What It Does

`stdininject` gives a Lua script programmatic control over the process's own
standard input stream by swapping fd 0 onto one end of an anonymous pipe:

| Function                     | Purpose                                                                                                               |
| ---------------------------- | --------------------------------------------------------------------------------------------------------------------- |
| `stdininject.redirect()`     | Create a pipe, save the original stdin fd, `dup2` the read end onto fd 0. Returns `(true, saved_fd)` or `(nil, err)`. |
| `stdininject.write(data)`    | Write a Lua string directly into the pipe's write end - zero copies, straight through to the kernel.                  |
| `stdininject.close()`        | Close the write end, signalling EOF to any reader currently blocked on stdin.                                         |
| `stdininject.restore(saved)` | Restore the original stdin by `dup2`-ing the saved fd back onto fd 0 and closing the saved copy.                      |

Typical use cases: automated test harnesses that drive interactive programs,
sandboxed Lua hosts that need deterministic stdin, game/tool scripting where
input must be replayed or synthesized, or replacing TTY-driven prompts with
captured data.

> [!WARNING]
> This module mutates **process-wide** file descriptors (fd 0). Restoring stdin
> after every redirect is strongly recommended; otherwise anything else in the
> process reading from stdin - including the Lua REPL itself - will see the
> injected stream.

---

## Design Notes

### Pure-unsafe, blittable-only interop

All boundaries are declared as interfaces consumed by NativeInvoke's
source-generated function-pointer bindings:

```csharp
public interface ILuaAPI
{
  void lua_createtable(void* L, int narr, int nrec);
  byte* luaL_checklstring(void* L, int idx, nuint* len);
  // ...
}

internal static partial class NativeImports
{
  [NativeImport(LuaLib, CallingConvention = CallingConvention.Cdecl)]
  internal static partial ILuaAPI Lua { get; }
}
```

Because every parameter is a raw pointer or integer, `DisableRuntimeMarshalling`
is enabled in the csproj and no `Marshal.*` helper ever runs. Strings handed to
the OS come straight out of Lua's internal buffer via `luaL_checklstring`, so
`stdininject.write` performs **zero copies** between the Lua VM and the kernel.

### Platform-specific syscalls

| Platform | Library    | Pipe / dup / close / write APIs                                |
| -------- | ---------- | -------------------------------------------------------------- |
| Windows  | `ucrtbase` | `_pipe`, `_dup`, `_dup2`, `_close`, `_write` (with `O_BINARY`) |
| Linux    | `libc`     | `pipe`, `dup`, `dup2`, `close`, `write`                        |
| macOS    | `libc`     | Same POSIX API as Linux                                        |

On Windows the module deliberately uses the **UCRT** layer rather than
Win32 `CreatePipe` + `_open_osfhandle`, because Lua's `io.read` lives in the CRT
`FILE*` world and needs consistent fd semantics.

### C# 15 updated memory-safety rules

The project enables `<Features>strict;updated-memory-safety-rules</Features>`.
The sources follow these constraints strictly:

- No class-level `unsafe` modifier (which would trigger CS9377).
- Methods whose signature contains a pointer parameter are themselves marked
  `unsafe` (avoids CS9363).
- Every pointer dereference, `stackalloc`, `fixed`, address-of (`&`), and call
  into another `unsafe` method lives inside an explicit `unsafe { }` block
  (avoids CS9360 / CS9362).

Hot paths avoid `fixed` pinning entirely by taking pointers from `u8` literals
via `MemoryMarshal.GetReference` + `Unsafe.AsPointer`; the error-message path
falls back to UTF-8 encoding since it is cold.

---

## Quick Start

### Prerequisites

- **.NET 11 SDK** - pinned by [`global.json`](./global.json) to `11.0.101`
  (`rollForward: latestFeature`). Preview language features and the C# 15
  `updated-memory-safety-rules` feature require this SDK.
- **PowerShell 7+ (`pwsh`)** for the build script.
- A **Lua interpreter or host** exporting the standard C API (PUC-Rio Lua 5.x,
  LuaJIT, OpenResty, etc.). The module dynamically binds against:
  - `lua.dll` on Windows
  - `liblua.so` on Linux
  - `liblua.dylib` on macOS

  Adjust the `LuaLib` constant in [`StdinInject.cs`](./Lua.stdin-inject/StdinInject.cs)
  if your host ships under a different soname (e.g. `lua5.4.dll`).
- **Windows**: Visual Studio 2022/2026 with the *Desktop development with C++*
  workload. `build-module.ps1` auto-detects the MSVC toolset via `vswhere` and
  initializes `vcvars64.bat` itself, so a manual Developer Command Prompt is
  not required - including VS Insiders installs with preview-only toolsets.
- **Linux**: `clang`, `zlib1g-dev`, `libicu-dev`
  (`sudo apt install clang zlib1g-dev libicu-dev`).
- **macOS**: Xcode Command Line Tools (`xcode-select --install`).

> [!IMPORTANT]
> NuGet packages ([DNNE](https://www.nuget.org/packages/DNNE),
> [NativeInvoke](https://www.nuget.org/packages/NativeInvoke)) resolve from
> both `nuget.org` and the `dotnet-experimental` Azure feed configured in
> [`nuget.config`](./nuget.config). NativeInvoke **1.6.1+** is required for
> multi-value `Features` detection.

### Building

From the repository root:

```powershell
# Build both AOT and managed variants
./build-module.ps1

# AOT only (recommended - fully self-contained)
./build-module.ps1 -t aot

# Managed only (smaller compile loop, requires CoreCLR at runtime)
./build-module.ps1 -t managed

# Clean all artifacts (bin/, bin-aot/, bin-managed/, obj/)
./build-module.ps1 -c

# Clean then rebuild
./build-module.ps1 -t aot -c
```

Outputs land in:

| Variant           | Directory      | Contents                                                           |
| ----------------- | -------------- | ------------------------------------------------------------------ |
| NativeAOT         | `bin-aot/`     | Self-contained `stdininject.dll` / `.so` / `.dylib`                |
| Managed (CoreCLR) | `bin-managed/` | Shim `stdininject.dll` + `stdininject.managed.dll` + runtimeconfig |

> [!NOTE]
> Only the **NativeAOT** variant is truly drop-in. The managed variant is a
> small CoreCLR shim that additionally needs `stdininject.managed.runtimeconfig.json`
> and `stdininject.managed.deps.json` next to it. Copying just the shim without
> those files makes the Lua host crash on `require`.

### Using the Module

Drop the built binary somewhere on Lua's `package.cpath` and load it:

```lua
-- Windows: stdininject.dll, Linux: stdininject.so, macOS: stdininject.dylib
package.cpath = package.cpath .. ";./?.dll;./?.so;./?.dylib"

local ok, err = pcall(require, "stdininject")
if not ok then error(err) end
-- `stdininject` is also installed as a global by luaopen_stdininject.
```

### Example: Feeding a Program's stdin

```lua
local ok, saved_fd = stdininject.redirect()
assert(ok, saved_fd)  -- second return is the error message on failure

-- Push some lines into stdin, exactly as if typed by the user.
stdininject.write("hello\nworld\n")

-- Signal EOF so readers waiting on stdin finish cleanly.
stdininject.close()

-- Hand stdin back to whoever owned it before us.
local restored, err = stdininject.restore(saved_fd)
assert(restored, err)
```

Inside a Lua host, subsequent `io.read("*a")` / `io.lines()` calls will observe
the injected bytes followed by EOF.

---

## Project Structure

```
.
├── Lua.stdin-inject/
│   ├── Lua.stdin-inject.csproj   # MSBuild project (AssemblyName=stdininject)
│   ├── Main.cs                   # luaopen_stdininject entry point
│   ├── StdinInject.cs            # Module logic + Lua/libc/ucrt interop
│   └── GlobalUsings.cs           # Shared using directives
├── .github/workflows/            # CI: build.yml, pr-check.yml, release.yml, scheduled-build.yml
├── bin-aot/                      # NativeAOT output (checked in for convenience)
├── build-module.ps1              # Unified AOT + managed build script
├── global.json                   # Pins .NET SDK to 11.0.101
├── nuget.config                  # dotnet-experimental + nuget.org feeds
├── LICENSE                       # MIT © 2026 Cheatoid
├── Lua.stdin-inject.slnx         # Solution (x64 / x86 platforms)
└── README.md                     # you are here
```

There is **no separate native C library** in this project. Unlike the upstream
binary-module template, `stdininject` talks only to the Lua host and to the
platform C runtime, both resolved at load time through NativeInvoke bindings.

---

## Build System Details

### MSBuild Properties

Configurable in [`Lua.stdin-inject.csproj`](./Lua.stdin-inject/Lua.stdin-inject.csproj)
or via `/p:` on the command line:

| Property              | Default       | Description                                                     |
| --------------------- | ------------- | --------------------------------------------------------------- |
| `AssemblyName`        | `stdininject` | Module name; must match `luaopen_<name>` in `Main.cs`.          |
| `PublishAot`          | `false`       | Enable NativeAOT publishing (set by `build-module.ps1 -t aot`). |
| `DisableOptimization` | `false`       | Skip code optimization overrides.                               |
| `DisablePdb`          | `false`       | Skip PDB emission.                                              |

### Conditional Compilation Constants

Defined automatically based on target framework / RID:

| Constant                                               | When                |
| ------------------------------------------------------ | ------------------- |
| `NATIVE_AOT`                                           | `-t aot` publish    |
| `WINDOWS` / `LINUX` / `MACOS`                          | Per-target OS       |
| `PLATFORM_WINDOWS` / `PLATFORM_LINUX` / `PLATFORM_OSX` | Mirror of the above |
| `X64` / `X86` / `ARCH_X64` / `TARGET_X64` ...          | Per-architecture    |
| `_WIN64` / `_WIN32`                                    | Windows bitness     |
| `DISABLE_RUNTIME_MARSHALLING`                          | Always (see csproj) |

These gate the platform-specific syscall surface in `StdinInject.cs`.

### Output Naming

Lua loads `<module>.<ext>` where `<ext>` is `.dll` / `.so` / `.dylib`. The
csproj handles two quirks:

- **Managed builds** emit both a CoreCLR shim and the managed assembly; the
  latter is suffixed (`stdininject.managed.dll`) so the two do not collide.
- **NativeAOT on Linux/macOS** emits `lib<stdininject>.so/.dylib`; a post-publish
  MSBuild target strips the `lib` prefix so the filename matches what
  `require("stdininject")` expects.

---

## Continuous Integration

Workflows live in [`.github/workflows/`](./.github/workflows):

| Workflow              | Trigger                            | Coverage                                               |
| --------------------- | ---------------------------------- | ------------------------------------------------------ |
| `build.yml`           | push to main/master, PRs, dispatch | **Windows / Linux / macOS AOT** modules via `pwsh`     |
| `pr-check.yml`        | pull requests                      | Matrix validation for AOT builds on Ubuntu and Windows |
| `release.yml`         | git tag `v*`, dispatch             | Cross-OS AOT builds packaged into per-release archives |
| `scheduled-build.yml` | daily @ 02:00 UTC *(disabled)*     | Health check; re-enable from the Actions tab           |

All workflows use `shell: pwsh` to invoke `./build-module.ps1 -Type aot`.⁠
Linux requires `clang` and `libicu-dev`; macOS requires Xcode CLT; Windows
auto-detects MSVC via `vswhere` inside the script.

---

## Troubleshooting

### `require("stdininject")` crashes the host

- You copied the **managed** shim without its support files. Use the
  NativeAOT output in `bin-aot/` for a self-contained drop-in, or ship the
  whole `bin-managed/` directory alongside the .NET runtime.
- Bitness mismatch: build with the same platform (`x64` vs `x86`) as your Lua
  interpreter.
- Wrong soname: adjust `LuaLib` in `StdinInject.cs` if your host ships e.g.
  `lua5.4.dll` instead of `lua.dll`.

### AOT build fails on Windows

- Ensure the *Desktop development with C++* workload is installed.
- `build-module.ps1 -t aot` already handles preview-only MSVC toolsets by
  locating Visual Studio via `vswhere`, initializing `vcvars64.bat` inside the
  publish step, passing `/p:IlcUseEnvironmentalTools=true`, and shutting down
  stale MSBuild nodes first. If you invoke `dotnet publish` manually, replicate
  those steps or expect `"vswhere.exe failed to locate Visual Studio"` errors.

### NativeAOT does not support 32-bit Windows

.NET limitation. Use the managed variant (`-t managed`) for `win-x86`.

### Injected bytes never reach the reader

- Did you forget `stdininject.write("...\n")`? Most consumers wait for a newline.
- Is something still holding the write end open? Call `stdininject.close()` to
  signal EOF.
- Are you restoring stdin afterwards? Otherwise the redirection persists for
  the rest of the process's lifetime.

---

## Extending the Module

To add more Lua-visible functions:

1. Declare the additional C-API bindings you need on `ILuaAPI`.
2. Implement a new `[UnmanagedCallersOnly(CallConvs = [typeof(CallConvCdecl)])]`
   handler following the existing `Redirect` / `Write` pattern.
3. Register it in `StdinInject.Register` via `SetFn(L, "yourfn"u8, &YourFn)`.
4. Bump the field count passed to `lua.lua_createtable`.
5. Rebuild with `./build-module.ps1 -t aot`.

Keep every signature blittable (pointers and integers only) so
`DisableRuntimeMarshalling` remains valid and the zero-copy guarantee holds.

---

## License

[MIT License](./LICENSE)
