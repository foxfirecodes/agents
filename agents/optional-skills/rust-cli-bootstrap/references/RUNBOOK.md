# Bootstrap a Rust CLI

Run `scripts/bootstrap.sh PROJECT_DIRECTORY [CLI_NAME]` on the build machine. It calls Cargo to create the CLI and its xtask crate, resolves stable Rust, Zig, and cargo-zigbuild versions through mise, and pins all three in the new project's `mise.toml`.

## Create and build

Use Bash and mise on Linux or macOS, with a native C linker available (`cc` on Linux, Xcode Command Line Tools on macOS). First setup needs network access for tool releases, Cargo dependencies, and Rust target libraries. DevPlay's `dp` executable belongs on the machine where you want to run the built CLI.

From the skill directory, set `project` to a new directory under an existing parent or to an existing empty directory. The basename becomes the binary name. Pass a second argument for a different name, for example `./scripts/bootstrap.sh "$project" weather`. You can also call the script by its absolute path with `.` from inside an empty project directory. The bootstrap treats hidden files as contents.

```sh
project=/tmp/weather-cli
./scripts/bootstrap.sh "$project" &&
  cd "$project" &&
  mise trust mise.toml &&
  mise install &&
  mise run dist
```

`mise run dist` first adds the four Rust standard libraries to the pinned toolchain, then runs `cargo xtask dist`. The xtask invokes `cargo zigbuild --locked --release` with all four targets. Run that same mise task after source changes or an interrupted build.

For native iteration, edit `cli/src/main.rs` and run Cargo in the pinned environment.

```sh
mise exec -- cargo run --locked
mise exec -- cargo test --locked --workspace
```

The untouched CLI prints `Hello, world!`. Cargo selects the CLI by default. `xtask/src/main.rs` owns the cross-build command.

## Verify the release

Substitute the actual binary name below if you supplied one. Each path listed in `devplay.toml` must point to an executable. The `file` output should match this matrix.

| DevPlay client | Cargo target directory under `target/` | File format |
| --- | --- | --- |
| `linux-x86_64` | `x86_64-unknown-linux-gnu` | ELF x86-64, dynamically linked |
| `linux-aarch64` | `aarch64-unknown-linux-gnu` | ELF AArch64, dynamically linked |
| `macos-x86_64` | `x86_64-apple-darwin` | Mach-O x86_64 |
| `macos-aarch64` | `aarch64-apple-darwin` | Mach-O arm64 |

```sh
name=weather-cli
for target in x86_64-unknown-linux-gnu aarch64-unknown-linux-gnu x86_64-apple-darwin aarch64-apple-darwin; do
  exe="target/$target/release/$name"
  test -x "$exe" && file "$exe" || exit 1
done
```

Both Linux builds request glibc 2.17. Zigbuild uses the version suffix when linking and Cargo uses the plain Rust triple for the output path. The macOS deployment target defaults to 11.0. To select another supported minimum, set `MACOSX_DEPLOYMENT_TARGET` when running `mise run dist`. The starter only uses Rust's standard library. If a later dependency links Apple frameworks, provide a matching macOS SDK on the builder, for example `SDKROOT=/opt/MacOSX.sdk mise run dist` on Linux. On macOS, check the installed SDK with `xcrun --sdk macosx --show-sdk-path`. [cargo-zigbuild target and SDK documentation](https://github.com/rust-cross/cargo-zigbuild)

## Run through DevPlay

Keep the generated project and its completed build outputs on the SSH-accessible builder. For a one-off smoke test, run this on a client with `dp`, substituting the builder's SSH host and absolute project path.

```sh
dp run builder:/tmp/weather-cli
```

DevPlay selects the recipe for the **client's** OS and CPU, fetches the file listed there, and executes it locally. A new or changed recipe needs approval in an interactive terminal on the client. Expect `Hello, world!` from the starter. For a persistent client command, keep the builder project at a durable path and install the alias on the client.

```sh
dp add weather-cli builder:/srv/projects/weather-cli
dp install weather-cli
weather-cli
```

After rebuilding on the builder, run `dp update weather-cli` on the client to refresh the installed command. For a CLI that accepts arguments, use `dp run weather-cli -- <arguments>` with the saved alias. `dp --help-config` prints the installed client's recipe format.

## Pins and recovery

- **New project.** By default each invocation resolves current stable releases. To reuse a known-good combination, set `RUST_VERSION`, `ZIG_VERSION`, and/or `CARGO_ZIGBUILD_VERSION` to exact `X.Y.Z` values before running the bootstrap. Rust must support edition 2024 and workspace resolver 3.
- **Existing project.** Keep `mise.toml`, `Cargo.lock`, and the generated source and config files in version control. To refresh the toolchain deliberately, run `mise use --pin rust@latest zig@latest cargo:cargo-zigbuild@latest`, then repeat the native and four-target checks before committing the new pins. [mise version pinning](https://mise.jdx.dev/dev-tools/versions.html)
- **Build failure.** Retry `mise install` for an incomplete tool download. Check `mise exec -- rustc -V`, `mise exec -- zig version`, and `mise exec -- cargo zigbuild --version` to see the selected tools. A missing Rust target can be restored with `mise run setup`.
- **DevPlay reports a missing file.** On the builder, finish `mise run dist` and check the literal path in the client's target table. The release task uses the project's `target/` directory even if your development shell sets `CARGO_TARGET_DIR`.
