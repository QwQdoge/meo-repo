> 📚 [MeoArch 主文档 / Master Doc](https://github.com/QwQdoge/MeoArch-os-workspace/blob/main/docs/MEOARCH_MASTER.md)：全部仓库地图、操作手册、Cloudflare 清单、全部文档链接。<!-- meoarch-master -->

# MeoArch Package Repository

This repository is the MeoArch package-control worktree. It contains package
recipes, release manifests, validation helpers, keyring payload inputs, and the
tracked repository payload used by MeoArch package publication workflows.
Component implementation source stays in its owning project and must not be
vendored here as a shortcut.

## License

The original package recipes, manifests, validation helpers, and repository
automation in this repository are licensed under the MIT License; see
[LICENSE](LICENSE). This license does not relicense packaged components,
vendored upstream material, public keys, or generated package payloads. Those
retain their own licenses and terms.

## What is in this repository

| Path | Purpose |
| --- | --- |
| packages/ | Arch package recipes, channel packages, mirror/keyring inputs, and package-owned files. |
| manifests/ | Versioned package catalog and release-train inputs. |
| scripts/ | Manifest, overlay, and keyring validation helpers. |
| tests/ | Host-independent release-contract tests. |
| docs/ | Key-management and release-operation contracts. |
| x86_64/ | Deliberately retained, tracked repository database/files/package payload. It is not scratch output. |

README.md and AGENTS.md are the human/agent entry points. Root-level package
tool configuration remains when required. Do not add project plans, review
reports, architecture drafts, screenshots, or build logs to the root.

The single copyable cross-repository implementation and Arch release runbook is
[`docs/MEOARCH_IMPLEMENTATION_RUNBOOK.md`](docs/MEOARCH_IMPLEMENTATION_RUNBOOK.md).

## Meo Release Center

For normal manual releases, use the local graphical control panel instead of
copying workflow inputs by hand:

```bash
python tools/release_center.py
```

It opens a localhost-only browser UI that lists reviewed manifests, derives the
candidate list from the selected manifest, checks that the manifest is tracked
and clean, runs release preflight validation, and dispatches the existing
protected `release.yml` workflow through the authenticated GitHub CLI.

The Release Center never imports signing keys and never receives R2 or
Cloudflare credentials. Signing and repository publication remain inside the
GitHub `release` Environment. Install and authenticate `gh` first when needed:

```bash
gh auth login
```

See `manifests/stable/` and `manifests/beta/` for the current pinned release manifests (for example `manifests/stable/2026.12.1.json` and `manifests/beta/2026.12-beta.1.json`). Publish one candidate at a time via `python tools/release_center.py` -> `release.yml`, with `meoui-qml` and icons before desktop/applications, and `meo-account` / `meo-icon-studio` before `meo-settings`. After publication, dispatch `repository-smoke.yml` to verify installation in a disposable Arch container.

## Opt-in Dev Channel (`[meo-dev]` & Local Zero-Wait Build)

For fast iteration without manifest ceremony, full release-train smoke gates,
or waiting for cloud CI, `meo-repo` supports two opt-in dev flows (never
enabled by default):

### 1. Local Zero-Wait Build (`tools/meo-dev-local.sh`, recommended for immediate testing)

Right after merging or pushing to upstream `main`, run directly on your Arch /
MeoArch machine or VM with zero cloud wait:

```bash
bash tools/meo-dev-local.sh meo-desktop
# Or one-liner without cloning meo-repo first:
curl -fsSL https://raw.githubusercontent.com/QwQdoge/meo-repo/main/tools/meo-dev-local.sh | bash -s -- meo-desktop
```

It shallow-clones upstream `main`, compiles locally with `makepkg` using
`meo-repo`'s `PKGBUILD` recipes (monotonic version
`<base_pkgver>.dev.<commit_ts>.<short_sha>-1`), registers a local
`[meo-dev-local]` pacman repo (`/var/cache/meo-dev/os/x86_64`), and upgrades
via `pacman` immediately.

### 2. Signed Remote `[meo-dev]` Channel (optional)

- **Channel package**: `packages/meo-channel-dev` installs `/etc/pacman.d/meo-channel.conf`
  with `[meo-dev]` → `[meo-beta]` → `[meo]`.
- **Fast build & publish**: `.github/workflows/dev-publish.yml` (`ci/build-dev.sh`
  + `ci/publish-dev.sh`) shallow-clones upstream `main`, signs the package with
  the existing CI subkey, publishes to `meo-dev/os/x86_64/` on R2, and purges
  the Cloudflare DB cache.
- **Triggering**:
  - Manual: `gh workflow run dev-publish.yml -R QwQdoge/meo-repo -f component=meo-desktop`
  - Auto on `git push`: upstream repos (such as `QwQdoge/meo-kde`'s
    `dispatch-meo-dev.yml`) send a `repository_dispatch` (`meo-dev-build`) when
    `MEO_REPO_DISPATCH_TOKEN` is configured.
- **Testing in a VM/device**: install `meo-channel-dev` (or add `[meo-dev]`
  above `[meo-beta]` in `/etc/pacman.d/meo-channel.conf`) and run `sudo pacman -Syu`.
  Because `[meo-dev]` is completely isolated in R2 (`meo-dev/os/x86_64/`), Stable
  and Beta users are unaffected.

## Package-source boundary

Package recipes and their package-owned files are source. The x86_64 repository
payload is also retained source-of-record state for this worktree. Neither is a
cleanup target. Build candidates, temporary repository databases, and release
handoff files must first go to the shared outputs location until an explicit
release task approves publication.

The public keyring payload is intentionally reviewed rather than generated
blindly. Never place private keys, signing secrets, tokens, or storage
credentials in this repository or in a validation archive.

## Filing rule for new material

| Material | Required location |
| --- | --- |
| Package source, manifests, tests, and checked-in repository payload | Their existing owning directory in this repository. |
| Contract tied to package/release code | docs/. |
| Plans, audits, decisions, agent journals, and historical reports | $MEO_DOCS_ROOT/Projects/meo-repo/ |
| Reproducible build work | $MEO_OUTPUT_ROOT/meo-repo/build/ |
| Install/repository handoff material | $MEO_OUTPUT_ROOT/meo-repo/install/ |
| Validation evidence | $MEO_OUTPUT_ROOT/meo-repo/validation/<UTC-run-id>/ |
| Candidate packages and publication bundles | $MEO_OUTPUT_ROOT/meo-repo/packages/ |
| Disposable generated work | $MEO_OUTPUT_ROOT/meo-repo/tmp/ |

Use a UTC run identifier in the form YYYY-MM-DDTHHMMSSZ-short-label, such as
2026-08-26T143015Z-keyring-check. Use the
numbered folders in the Obsidian project directory for incoming material,
overview, decisions, work, validation, and archived history.

## Release safety

- Preserve packages/, manifests/, x86_64/, and the existing worktree. Do not
  remove package or repository state to make the checkout appear clean.
- Do not sign packages, rebuild/publish repository databases, upload packages,
  or change a package channel without explicit authorization.
- A local package build or contract test is not proof of a published or
  installable repository. Record the verified level and missing checks.
