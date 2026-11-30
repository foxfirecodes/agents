---
name: rust-cli-bootstrap
description: Manual invocation only. Scaffold a new Rust CLI with xtask, cargo-zigbuild, mise, and DevPlay.
disable-model-invocation: true
---

# Bootstrap a Rust CLI

Proceed only when the user explicitly invokes this skill by name.

Read the [runbook](references/RUNBOOK.md) and run [bootstrap.sh](scripts/bootstrap.sh) from this skill's directory with the requested new project path and optional binary name. The script defaults the binary name to the directory basename and pins tool versions when it generates the project. If the destination already exists, resolve the destination with the user before proceeding.

For a fresh scaffold, follow the runbook through the four-target release build, then verify the artifacts listed by the generated `devplay.toml`. The matrix covers x86-64 and ARM64 on GNU/Linux and macOS. Use the runbook's DevPlay smoke test when the user supplies an SSH-accessible builder and wants to verify the client workflow.
