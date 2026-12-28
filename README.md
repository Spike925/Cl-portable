# Redmi 9A (blossom) ROM CI — template

Staged, resumable GitHub Actions build for the Redmi 9A (`blossom`). **`main` is a ROM-neutral template.** Each ROM lives on its own branch created from it.

## Branches

| Branch | Purpose |
|---|---|
| `main` | this template (no ROM-specific settings) |
| `hsin` | HsinOS build config (separate branch; older layout) |
| `bliss-15` | BlissOS (Voyager) build config |

## Starting a new ROM branch

1. `git checkout -b <rom> main`
2. Edit the block marked **EDIT FOR YOUR ROM** in `scripts/env.sh`: ROM name, manifest URL and branch, product, lunch combo, make target, release prefix, vendor dir, optional roomservice and extra exports.
3. Put the device sources in `manifests/15.0/device.xml` (device tree, vendor blobs, kernel, sepolicy, HALs). Use `remove.xml` / `trim.list` only if you need them.
4. Add source fixups to `patches/15.0/fixups.sh` (or `*.patch` files per project, or files under `overrides/15.0/` copied over the tree). Record each fix in the ROM's ledger and never use `ALLOW_MISSING_DEPENDENCIES`.
5. Run **Check ROM configuration** (`m nothing`), fix what it reports, then run **Build ROM**.

Workflow inputs for manifest branch, lunch combo and make target are optional overrides; blank uses `scripts/env.sh`. Choose `vanilla`, `gapps` or `microg` before starting the build. The selected flavor is applied through `buildflags.txt` and the build-time product fixups. Keep the same flavor when resuming a run so the pinned manifest and product setup match.

## Workflows

- `build.yml`: full staged build, artifact and GitHub Release (title and tag come from `ROM_NAME` / `ROM_RELEASE_PREFIX`).
- `stage.yml`: reusable stage; restores `out/`, syncs the pinned revisions, builds until its time budget ends, hands `out/` to the next stage.
- `check.yml`: sync, patches, lunch, `m nothing` only.
- `diag.yml`: report source and `.repo` disk usage.

The **Build ROM** workflow also has a `pooled_storage` switch. When enabled, repo init and sync use the main runner's local workspace. After sync and source pruning, the main runner mounts its local `out/` plus up to 19 worker disks through a temporary SSHFS/mergerfs pool for compilation output. This needs the `TS_OAUTH_CLIENT_ID` and `TS_OAUTH_SECRET` repository secrets. If no worker disk can be mounted, the stage continues on local storage. The pool is temporary per stage, so later stages sync the pinned manifest again and restore the `out/` artifact as usual. Network storage can be slower than local storage, and a worker disconnect during a build can cause filesystem errors.

For Lineage builds, `device/xiaomi/blossom/lineage_blossom.mk` remains the source template. A build-time fixup writes the selected product makefile and `AndroidProducts.mk` into the runner's synced source tree. GApps selection uses the flags in `buildflags.txt`; microG adds its partner GMS source tree and product include.

Fixes to the CI itself (resume logic, keep-going builds, packing `out/` on failure) belong on `main`; merge `main` into the ROM branches afterwards.

## Remote build execution (RBE)

Add the BuildBuddy key as the `RBE_API_KEY` Actions secret. Build ROM enables RBE by default. If the ROM manifest did not sync `prebuilts/remoteexecution-client/live`, the stage fetches the matching AOSP reclient release for Android 13–17 into the source tree. Set the optional repository Actions variable `RBE_CLIENT_REF` only when you need to pin a specific AOSP tag. If version detection or the fetch fails, the build logs a warning and continues locally.

Each RBE-enabled build stage prints and uploads a filtered `rbe-summary-stage-N` artifact with aggregate action statuses and cache-hit counts. Raw reclient logs and flags are not included.

## AOSP Tracker

Each build stage runs the pinned AOSP Tracker daemon beside the local Soong build, so it can read `out/build_progress.pb`. It uses the `TELEGRAM_BOT_TOKEN` and `TELEGRAM_CHAT_ID` Actions secrets, and does not poll Telegram commands or install a systemd service. Stage timeouts are reported as resumable stage boundaries; the existing workflow handles release and upload messages.

## Why the stages work

Each GitHub-hosted runner is temporary. A later stage re-syncs the exact commits recorded in `pinned.xml`, restores the previous `out/`, sets source mtimes to a fixed old timestamp and continues the same make target. `out/` is compressed with zstd and split into 1.9 GB chunks for artifact upload (3-day retention). A failed or timed-out stage also uploads `out/`, so a resume run can continue from it (`resume_run_id`, `resume_from_stage`, `resume_manifest_run_id`).

## Telegram delivery (mybot)

When a build stage finishes the ROM, that same stage runner publishes the GitHub Release and then sends the ROM to Telegram. No permanent server or Tailscale connection is needed; the workflow uses the `mybot` token.

Add these repository Actions secrets:

| Secret | Value |
|---|---|
| `TELEGRAM_BOT_TOKEN` | The `mybot` token from BotFather |
| `TELEGRAM_CHAT_ID` | Numeric ID of the target Telegram group |
| `TELEGRAM_API_ID` | Your Telegram API ID from `my.telegram.org` |
| `TELEGRAM_API_HASH` | Your Telegram API hash from `my.telegram.org` |

The upload step starts a Local Bot API server temporarily on the build runner, sends the ROM with the build history, workflow URL, start/finish timestamps, and elapsed workflow runtime in the ROM message caption, then sends `boot.img`. (If a release has both a ROM zip and a byte-identical `*-ota.zip`, only the ROM zip is sent.) Encrypted `*-keys.7z` files are never sent. If a stage fails, available compiler/Soong/diagnostic logs are packaged as `error-stage-N.zip` and sent instead; if no log files exist, no error file is sent.

The uploader uses a conservative `1,950,000,000` byte per-part size. Larger files are split into numbered parts. The temporary Local Bot API logs the same bot out before the runner exits so a later workflow run can use the token from its own temporary runner.

**Before the first upload:** log `mybot` out of the hosted Bot API once: `curl https://api.telegram.org/bot<TOKEN>/logOut`. Do not do this on every build. Use a bot that nothing else is running on, because a program using the same token can be cut off.

The Local Bot API server is built from [tdlib/telegram-bot-api](https://github.com/tdlib/telegram-bot-api) at a pinned commit and cached. Run **Check Telegram** once on `main` to fill the cache and send a test message. Telegram upload failures do not fail the ROM compilation/release job; they are reported in the Actions log.

