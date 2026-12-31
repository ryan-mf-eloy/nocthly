# mediaremote-adapter

Reads what plays in any app and controls it. Since macOS 15.4 only programs of Apple may do that, so a Perl script, run by `/usr/bin/perl`, loads this framework and calls its functions.

- From: https://github.com/ungive/mediaremote-adapter
- Version: tag `v0.9.1`, commit `ca788dc4375c50433e64c7891a8002eda2018a3d`
- Licence: BSD-3-Clause, in `LICENSE`

Every file here but this one is the original, unchanged. Left out: the CMake build, the documentation, the tools of the repository and `src/adapter/speed.m`, which changes the speed of what plays and has no use here.

`project.yml` builds `src` (without `src/test/*.m`) as `MediaRemoteAdapter.framework`. The app carries it and the script but never loads it. `src/test` is a program that pretends to play something: `scripts/ci-media.sh` compiles it to try the adapter on the Mac of the CI, and it does not go in the app.

## Updating

1. Clone the new tag and read what changed since this commit, above all `bin/mediaremote-adapter.pl`, `src/adapter/keys.m` and `src/adapter/stream.m`. `NocthlyMedia/Adapter` depends on the arguments of the script and on the names and units it writes.
2. Copy `LICENSE`, `bin`, `include` and `src` over these, and take out `src/adapter/speed.m`.
3. Compare the frameworks and flags of its `CMakeLists.txt` with the target in `project.yml`, and run `xcodegen generate`.
4. Change the version and the commit above and in `docs/THIRD_PARTY.md`, and run `scripts/notices.sh`.
