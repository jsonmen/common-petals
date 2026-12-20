# common-petals

Example and starter petals for **Chryzantema**. Right now the repository focuses on Wasm petals, with dedicated Rust petal examples coming soon.

## Wasm Petals

See [`./showcase-petal`](./showcase-petal) for a reference petal covering host config, caching, HTTP, approvals, and streaming.

### Registering a Wasm Petal

* **Temporary (live session):** Load it into a running Chryzantema instance without restarting:
```bash
chryzantema send chryzantema-pm add <path-to-petal>
```

* **Persistent (across restarts):** Copy the compiled `.wasm` file into the plugin directory (default: `~/.local/share/chryzantema/wasm_petals`). If you cloned this repo, you can compile and install a petal (from this repo) in one step with:
```bash
petals install <petal-name>
```
> **Tip:** Combining both registers the petal immediately for the current session while ensuring it is still present on the next startup.

## Rust Petals

A polished Rust petal example is on the way. In the meantime, [`openai-api`](https://github.com/jsonmen/chryzantema/tree/main/petals/openai-api) is a useful reference for how Rust petals are structured.

### Registering a Rust Petal

1. Clone the `chryzantema` repository
2. Move the petal source into Chryzantema's `petals/` directory
3. Add the crate to the workspace in the root `Cargo.toml`
4. Declare it as a dependency in `crates/chryzantema/Cargo.toml`
5. Add `extern crate <package-name>;` in `crates/chryzantema/src/petals.rs`
6. Rebuild Chryzantema
