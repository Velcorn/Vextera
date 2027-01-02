# Vextera

See the [README](README.md) for an overview of Vextera.

The app ID is `de.devfin.vextera`, so it installs next to Extera on Android
and Linux with its own data folder and keyring entry.

## Branches

- `main`: exact mirror of upstream main, updated nightly by the *Sync
  upstream* workflow. Never commit to it.
- `dev` (default branch): everything of the fork, i.e. upstream plus our
  changes, branding, CI and packaging. Work goes here directly or on a
  short-lived branch that is deleted after merging.

Bringing upstream changes into `dev` after a sync:

```sh
git checkout dev
git pull
git merge origin/main
git push
```

Changes stay mostly in separate files and small additions so these merges
stay easy. To contribute something upstream, branch from `main` and
cherry-pick it there.

## CI

Tests and builds use the Matrix SDK revision in
[`checkout-matrix-sdk.sh`](scripts/vextera/checkout-matrix-sdk.sh). Run
`sh scripts/vextera/checkout-matrix-sdk.sh` from the repository root for a
fresh sibling checkout. Update the revision alongside SDK dependency changes.

- [Tests](.github/workflows/tests.yaml) checks pushes and pull requests to `dev` and publishes coverage on pushes.
- [`vextera.yaml`](.github/workflows/vextera.yaml) builds and releases the APK
  and Arch package on pushes to `dev`, except pushes that only change docs
  (`*.md` files and `docs/`).
- [`sync_upstream.yaml`](.github/workflows/sync_upstream.yaml) mirrors Extera's
  upstream branch into `main` nightly.
- Upstream's Forgejo Actions workflows, `integrate.yaml` and `release.yaml`,
  stay in the tree to simplify merges. They are disabled in the GitHub
  repository settings.

Vextera builds do not use `fastlane/`, `snap/`, `appimage/`, `fdroid/`,
`PRIVACY.md`, `CHANGELOG.md`, or `docs/`. These upstream files are left
untouched to simplify merges.

## Icons

`branding/` holds the icons, applied at build time by the rebrand script:

- `icon.svg`: `[V]` in Dracula colors, the default icon on Android and Arch
- `icon-line.svg`: white line version in the style of Arcticons, used as the
  Android themed icon and as the "Minimal app icon" option (Settings > Style)
- `android/drawable/notifications_icon.xml` (PNGs for older Android in
  `android/notifications_icon/`): the line icon with a thicker stroke, used as
  the notification icon

## Builds

Every push to `dev` that changes more than docs makes a release named by date (calendar versioning, Berlin
time): `v2026.12.10` for the first build of a day, then `v2026.12.10.1`,
`v2026.12.10.2` and so on. The release notes list the commits since the
previous release. The app shows the same version, and the Android version code
is the workflow run number, which only goes up.

- `vextera-arm64.apk`, signed with the `DEV_KEYSTORE_BASE64` /
  `DEV_KEYSTORE_PASSWORD` secrets (alias `dev`). Newest:
  `https://github.com/Velcorn/Vextera/releases/latest/download/vextera-arm64.apk`
- `vextera-<version>-1-x86_64.pkg.tar.zst`, built from source in an Arch Linux
  container

### Arch Linux

The `arch-repo` release is a pacman repository with the newest package. Add it
to `/etc/pacman.conf`:

```
[vextera]
SigLevel = Optional TrustAll
Server = https://github.com/Velcorn/Vextera/releases/download/arch-repo
```

Then `sudo pacman -Sy vextera` once; updates come with `sudo pacman -Syu`.
The packages are not signed: pacman trusts what this repo's CI uploads.

The Arch package pulls in `mpv` for inline video playback. Linux tarballs and
AppImages use the host's libmpv at runtime. For local builds, install `mpv` and
`libepoxy` on Arch or `libmpv-dev` and `libepoxy-dev` on Debian or Ubuntu.

The branding is applied at build time by `scripts/vextera/rebrand.sh`.
It sets the app id, name and icons, renames
the app in all translations including invites and points
the source, changelog, issues and update check links to this repo. Run it before building locally.
The [Vextera privacy notice](VEXTERA_PRIVACY.md) is linked in branded builds.

The Android activity names stay under `xyz.extera.next` to preserve launcher icons
and notification access across updates. Extera names in Matrix data and the downloads
folder keep existing data accessible. Upstream credits, SDK references and links to
Extera services still identify their original providers.

## Patches for dependencies

`patches/` holds fixes for third-party packages, prepared for upstream
pull requests. They are not applied to the builds. See
[patches/flutter_secure_storage_linux/README.md](patches/flutter_secure_storage_linux/README.md).

## Secrets

- `DEV_KEYSTORE_BASE64`, `DEV_KEYSTORE_PASSWORD`: APK signing
- `SYNC_TOKEN` (optional): fine-grained token with *Contents* and *Workflows*
  write access, needed when upstream changes workflow files
