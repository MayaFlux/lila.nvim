# lila.nvim

**Live C++ Coding for Neovim**

lila.nvim is a Neovim plugin for interactive evaluation of C++ code directly in your editor. It connects to MayaFlux's Lila interpreter through a local socket by default.

## What is Lila?

Lila is MayaFlux's embedded live coding engine: an LLVM 21+ backed C++ JIT interpreter that compiles and executes arbitrary C++ code at runtime with sub-buffer latency. It is designed for exploratory development, algorithmic composition, DSP prototyping, and any workflow where rapid iteration matters.

Lila ships with MayaFlux and uses C++23 for evaluated code.

## What is MayaFlux?

[MayaFlux](https://github.com/MayaFlux/MayaFlux) is a unified multimedia DSP architecture treating audio, video, and algorithmic composition as interchangeable computational material. Lila is its live coding interface, usable within MayaFlux projects or standalone for any C++ development.

## Features

- **Evaluate Line** : execute a single line (`<leader>le`)
- **Evaluate Selection** : run highlighted code (`<leader>le` in visual mode)
- **Evaluate Buffer** : execute your entire file (`<leader>lb`)
- **Evaluate Node** : run treesitter-powered semantic code blocks (`<leader>ln`)
- **Eval Highlight** : sent code flashes briefly so you always know what was dispatched
- **MayaFluxHost** : connect directly to a running host process (`<leader>lh`)
- **Auto-Connect** : connect to the local MayaFluxHost session on plugin load
- **Lila Output** : see evaluation acknowledgements, returned values, and errors in an integrated buffer
- **Real-Time Status** : monitor connection state at a glance
- **Session Persistence** : state accumulates across evaluations within a session

## Installation

### lila.nvim

Using lazy.nvim:

```lua
{
  'MayaFlux/lila.nvim',
  dependencies = { 'nvim-treesitter/nvim-treesitter' },
  config = function()
    require('lila').setup()
  end
}
```

nvim-treesitter is required for `evalNode`. The other eval commands work without it.

### MayaFlux and Lila

lila.nvim requires MayaFlux 0.6 or newer.

Lila ships as part of MayaFlux. The easiest way to install MayaFlux and get a project set up for live coding is [Weave](https://github.com/MayaFlux/Weave), the MayaFlux installer and project creator.

**Install MayaFlux:** download and launch Weave from [Releases](https://github.com/MayaFlux/Weave/releases) and choose **Install MayaFlux**. Weave handles the full installation including dependencies and environment setup.

**Create a project with live coding:** open Weave again, choose **Create Project**, and check **Enable Live Coding (Lila)** before creating. This configures your project's CMake to link `MayaFlux::MayaFluxHost`, enabling the Lila JIT in your process.

## Quick Start

### Basic Workflow

**1. Open a C++ file**

```cpp
int x = 10;
int y = 20;
```

**2. Send code to Lila**

Evaluate line by line with `<leader>le`, or select multiple lines and press `<leader>le` in visual mode.

**3. See results**

The "Lila Output" buffer shows successful evaluations and errors. Output printed by evaluated C++ code stays in the MayaFluxHost process; Lila does not send its stdout to the plugin.

The current MayaFlux listener treats a multiline request as one block when its read ends with a newline. Large blocks can split at its 16 KiB read boundary, and blocks over 1 MiB are dropped. Evaluate smaller selections until the upstream listener framing is revised.

### State Persistence

State persists across evaluations within a session:

```cpp
int counter = 0;  // evaluate once
```

```cpp
counter++;
std::cout << counter << std::endl;  // printed by the host process
```

## Connecting to MayaFluxHost

Projects created with live coding enabled link `MayaFlux::MayaFluxHost`, which embeds the Lila JIT directly in your running process. You can connect lila.nvim to that process instead of a separate `lila_server` binary.

The default `address = "auto"` connects to MayaFluxHost's `mayaflux-lila.sock` on every OS. It uses the first existing runtime directory: `$XDG_RUNTIME_DIR` then `/run/user/<effective uid>` on Linux, `$TMPDIR` on macOS, and `%TEMP%` then `%TMP%` on Windows. Windows uses native WinSock AF_UNIX sockets and Neovim's libuv socket poller. No additional address configuration is needed for the Host's default Windows session.

The separate `lila_server` executable serves TCP only. MayaFluxHost currently supports Unix sockets and explicitly selected TCP addresses; it does not serve Windows named pipes.

Press `<leader>lh` or run `:LilaConnectHost` to enter an address. Use `auto` or `unix:auto` for the Host's default socket, `unix:<absolute-path>` for a specific socket on any OS, or `tcp:host:port` when you explicitly want TCP. The plugin also accepts `pipe:name` for an explicitly selected Windows named-pipe endpoint. `:LilaConnect [address]` uses the configured address when no argument is given.

This lets you evaluate code against your live audio/visual state:

```cpp
#include "MayaFlux/MayaFlux.hpp"

auto sine = vega.Sine(200) | Audio[{0, 1}];
sine->set_frequency(300); // change pitch while the process is running
```

## Commands

| Command             | Binding               | Description                                     |
| ------------------- | --------------------- | ----------------------------------------------- |
| `LilaEvalLine`      | `<leader>le`          | Evaluate current line                           |
| `LilaEvalSelection` | `<leader>le` (visual) | Evaluate selection                              |
| `LilaEvalBuffer`    | `<leader>lb`          | Evaluate entire buffer                          |
| `LilaEvalNode`      | `<leader>ln`          | Evaluate semantic code block                    |
| `LilaConnectHost`   | `<leader>lh`          | Prompt for a MayaFluxHost Lila address          |
| `LilaStartServer`   | `<leader>ls`          | Start Lila server                               |
| `LilaStopServer`    | `<leader>lS`          | Stop server                                     |
| `LilaRestartServer` | `<leader>lr`          | Restart server                                  |
| `LilaConnect [address]` | `<leader>lc`       | Connect to configured or explicit address      |
| `LilaDisconnect`    | `<leader>ld`          | Disconnect from server                          |
| `LilaToggleOutput`  | `<leader>lo`          | Toggle output visibility                        |
| `LilaClearOutput`   | `<leader>lx`          | Clear output buffer                             |
| `LilaStatus`        | `<leader>li`          | Show connection status                          |

## Configuration

```lua
require('lila').setup({
  address = "auto",
  auto_connect = true,
  server = {
    enabled = false,
    path = "lila_server",
    args = {},
  },
})
```

Neovim 0.12 or newer is required. TCP is never an automatic fallback. To use the optional standalone `lila_server`, explicitly set a TCP address and enable the process:

```lua
require('lila').setup({
  address = 'tcp:127.0.0.1:9090',
  server = { enabled = true, path = 'lila_server', args = { '-l', 'INFO' } },
})
```

If `lila_server` is not in your PATH, set `server.path` to its full path. The managed server listens on `127.0.0.1`; the plugin supplies `-p` from the selected TCP address and rejects a conflicting port in `server.args`.

## Troubleshooting

### Standalone server fails to start

Verify `lila_server` is in your PATH:

```bash
which lila_server
```

If not, set `server.path` in your config or run the server manually to check for errors:

```bash
lila_server -v -l DEBUG
```

### Connection times out

1. Run `:LilaStatus`
2. Check the resolved address shown there
3. Confirm MayaFluxHost is listening on that local address, or select TCP explicitly
4. For a managed standalone server, run `:LilaRestartServer`

### Code does not evaluate

1. Check the Lila Output buffer for errors
2. Verify C++23 syntax (Clang reports diagnostics directly)
3. Ensure required headers are available
4. Try a minimal test: `int x = 42;`
5. Restart the server and reconnect

## Contributing

Issues, feature requests, and contributions welcome on [GitHub](https://github.com/MayaFlux/lila.nvim).

## License

GNU General Public License v3.0. See [LICENSE](LICENSE) for full terms.

---

**lila.nvim**: Live C++ in Neovim. Think in code. Execute in real-time.
