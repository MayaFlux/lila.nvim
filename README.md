# lila.nvim

**Live C++ Coding for Neovim**

lila.nvim is a Neovim plugin that enables real-time, interactive evaluation of C++ code directly within your editor. It connects to the Lila REPL server—a high-performance incremental Clang/LLVM JIT compiler—allowing you to execute any valid C++20 code with near-zero latency (~1ms, designed for real-time systems).

## What is Lila?

**Lila** is MayaFlux's embedded live coding engine: an LLVM 21+ backed C++ JIT interpreter that compiles and executes arbitrary C++ code at runtime with sub-buffer latency. It's designed for exploratory development, algorithmic composition, DSP prototyping, and any workflow where rapid code iteration matters.

Lila is **bundled with MayaFlux** but is **language-agnostic**—it accepts any valid C++20 code, regardless of whether it uses MayaFlux libraries or not. Use it for standalone C++ experimentation, interactive algorithm development, or as a creative live coding environment.

## What is MayaFlux?

[MayaFlux](https://github.com/MayaFlux/MayaFlux) is a unified multimedia DSP architecture treating audio, video, and algorithmic composition as interchangeable computational material. Lila is its live coding interface, enabling real-time code modification within MayaFlux projects—or standalone for any C++ development.

## Features

- **Evaluate Line**: Execute a single line of C++ code (`<leader>le`)
- **Evaluate Selection**: Run highlighted code blocks (`<leader>le` in visual mode)
- **Evaluate Buffer**: Execute your entire C++ file (`<leader>lb`)
- **Evaluate Node**: Run semantic code blocks intelligently (treesitter-powered, `<leader>ln`)
- **Auto-Connect**: Automatically start and connect to the Lila server on plugin load
- **Live Output**: See compilation results, errors, and execution output in integrated buffer
- **Real-Time Status**: Monitor connection state and server status at a glance
- **Session Persistence**: State accumulates across evaluations within a session

## Installation

### Neovim Plugin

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

> **Note:** nvim-treesitter is required to install the C++ parser for semantic code evaluation (`evalNode`). If you're not using treesitter, lila.nvim will still work for `evalLine`, `evalSelection`, and `evalBuffer`.

### Lila Server

The Lila JIT compiler must be available on your system. Use **Weave** for easiest setup:

#### Option 1: Use Weave (Recommended)

Download and run [Weave](https://github.com/MayaFlux/Weave) for your platform:

- **macOS**: `Weave-X.X.X.pkg`
- **Windows**: `Weave-X.X.X.exe`
- **Linux**: `Weave-X.X.X` (GUI) or use CLI tools

Weave handles:

- Downloading MayaFlux and Lila
- Installing all dependencies
- Configuring environment variables
- Creating new projects

#### Option 2: Manual Installation from Release Artifacts

1. Download the latest MayaFlux release from [GitHub Releases](https://github.com/MayaFlux/MayaFlux/releases)
2. Extract the tarball:
   ```bash
   tar -xzf mayaflux-X.X.X-Linux-x86_64.tar.gz
   ```
3. Organize files into installation directory:
   ```bash
   mkdir -p ~/.local/mayaflux
   mv extracted/bin ~/.local/mayaflux/
   mv extracted/lib ~/.local/mayaflux/
   mv extracted/share ~/.local/mayaflux/
   ```
4. Add to `PATH`:
   ```bash
   export PATH="$HOME/.local/mayaflux/bin:$PATH"
   ```

#### Option 3: Build from Source

For development or if you need to customize the build:

```bash
git clone https://github.com/MayaFlux/MayaFlux.git
cd MayaFlux
./scripts/setup_*.sh  # Platform-specific setup
mkdir build && cd build
cmake .. -DCMAKE_BUILD_TYPE=Release
cmake --build . --parallel
sudo cmake --install build
```

## Quick Start

### Prerequisites

1. **Install Lila Server** using Weave or from release artifacts (see Installation section above)

2. **Verify Installation**
   ```bash
   lila_server --help
   ```

### Basic Workflow

**1. Open a C++ file**

```cpp
// test.cpp
int main() {
    int x = 10;
    int y = 20;
    return 0;
}
```

**2. Send code to Lila**

Evaluate line by line:

```cpp
int x = 10;  -- <leader>le
int y = 20;  -- <leader>le
int sum = x + y;  -- <leader>le
```

Or select multiple lines and press `<leader>le` in visual mode.

**3. See results in output buffer**

The "Lila Output" buffer shows:

- ✓ Successful evaluations
- ✗ Compilation errors with diagnostics
- Printed output (via `std::cout`, etc.)

### State Persistence

State persists across evaluations:

```cpp
int counter = 0;  -- Evaluate this
```

Later:

```cpp
counter++;  -- counter still exists
std::cout << counter << std::endl;  -- Prints: 1
```

## Configuration

Add to your Neovim config (init.lua):

```lua
require('lila').setup({
  host = "127.0.0.1",        -- Server hostname
  port = 9090,               -- Server port
  server_path = "lila_server", -- Path to server binary (use full path if not in PATH)
  auto_start_server = true,  -- Auto-start server on plugin load
  auto_connect = true,       -- Auto-connect after server starts
})
```

## Commands

| Command             | Binding               | Description              |
| ------------------- | --------------------- | ------------------------ |
| `LilaEvalLine`      | `<leader>le`          | Evaluate current line    |
| `LilaEvalSelection` | `<leader>le` (visual) | Evaluate selection       |
| `LilaEvalBuffer`    | `<leader>lb`          | Evaluate entire buffer   |
| `LilaStartServer`   | `<leader>ls`          | Start Lila server        |
| `LilaStopServer`    | `<leader>lS`          | Stop server              |
| `LilaRestartServer` | `<leader>\r`          | Restart server           |
| `LilaConnect`       | `<leader>lc`          | Manually connect         |
| `LilaDisconnect`    | `<leader>ld`          | Disconnect from server   |
| `LilaToggleOutput`  | `<leader>lo`          | Toggle output visibility |
| `LilaClearOutput`   | `<leader>lx`          | Clear output buffer      |
| `LilaStatus`        | `<leader>li`          | Show connection status   |

## Troubleshooting

### Server fails to start

1. Verify `lila_server` is installed:

   ```bash
   which lila_server
   ```

2. If not found, update `server_path` in config:

   ```lua
   require('lila').setup({
     server_path = "/path/to/lila_server"
   })
   ```

3. Run manually to check for errors:
   ```bash
   lila_server -v -l DEBUG
   ```

### Connection times out

1. Check server status: `:LilaStatus`
2. Verify localhost is available: `lila.host` should be `127.0.0.1`
3. Try different port if 9090 is in use
4. Restart: `:LilaRestartServer`

### Code doesn't evaluate

1. Check the "Lila Output" buffer for errors
2. Verify C++20 syntax is correct
3. Ensure required headers are available
4. Try a simple test: `int x = 42;`
5. Restart server if needed

## Philosophy

lila.nvim embodies the principle of **live coding as creative exploration**. Rather than the traditional edit-compile-run cycle, you think in code and execute in real-time, with full language semantics and access to all libraries you've linked to Lila.

This is fundamentally different from traditional C++ development—closer to interactive development in Lisp, SuperCollider, or Pure Data, but with C++'s power and performance guarantees.

## Use Cases

- **Algorithm Exploration**: Test DSP algorithms, mathematical functions, and transformations interactively
- **Audio/Visual Development**: Use with MayaFlux for live audio synthesis and visual processing
- **Interactive Learning**: Understand C++ semantics through immediate feedback
- **Prototyping**: Rapidly iterate on complex systems before committing to production code
- **Creative Coding**: Build algorithmic art, generative systems, and real-time audiovisual installations

## Contributing

Issues, feature requests, and contributions welcome on [GitHub](https://github.com/MayaFlux/lila.nvim).

## License

GNU General Public License v3.0 (GPLv3)

See [LICENSE](LICENSE) for full terms.

---

**lila.nvim**: Live C++ in Neovim. Think in code. Execute in real-time. Iterate without friction.
