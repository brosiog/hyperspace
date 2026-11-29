# Contributing to HyperSpace

Thanks for helping improve HyperSpace. Bug reports, thoughtful feature ideas,
documentation fixes, and code contributions are welcome.

## Before you start

- Search existing issues to see whether the problem or idea is already being discussed.
- For a large change, open an issue first so we can agree on the approach.
- Keep changes focused, explain the user-facing reason, and update documentation when behavior changes.

## Build and check your changes

HyperSpace targets macOS 13 or later and requires Swift 6 or newer. From the project folder:

```sh
bash scripts/build.sh
bash scripts/test.sh
```

The build creates a local signing identity under `.local-signing/`; that directory is ignored by Git. Do not commit signing material, personal settings, or generated files from `.build/` and `dist/`.

For keyboard remapping work, pause HyperSpace before running the optional integration check:

```sh
bash scripts/test-remapping.sh
```

## Open a pull request

Describe what changed and why, note how you checked it, and include steps to reproduce or screenshots when they help explain a visible change. Keep unrelated cleanup in a separate change. A maintainer will review the proposal and may ask for adjustments before merging.

By submitting a contribution, you agree that it may be distributed under the project's MIT License.
