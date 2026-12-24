# CI

- [Tests](workflows/tests.yaml) runs analysis and tests for `dev` and publishes the Vextera coverage badge on pushes.
- [Vextera builds](workflows/vextera.yaml) builds and publishes the Android APK
  and Arch Linux package on pushes to `dev`. It can also be run manually.
- [Sync upstream](workflows/sync_upstream.yaml) mirrors upstream into `main`
  nightly and can also be run manually.

The Vextera build uses public GitHub Actions directly and reads
`workflows/versions.env` for Android build setup.

## Upstream workflows

`workflows/integrate.yaml` and `workflows/release.yaml` come from upstream's
Forgejo Actions setup and are disabled in this GitHub repository's settings.
The workflows, their local composite actions, `scripts/ci/`, and
`workflows/versions.env` are kept unchanged to simplify upstream merges.
