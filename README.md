# Apple Auth for vphone

A rootless **vphone** fork of [tiann/iauth](https://github.com/tiann/iauth).
Package ID: `dev.idroid.ext.appleauth`. Requires an existing `/var/jb`
bootstrap and **ElleKit**.

## Changes from upstream

- Keep ElleKit's `/var/jb/usr/lib/TweakInject.dylib`; do not ship the iDroid-only loader.
- Retain the AuthCompat library and its process filter at ElleKit's existing tweak path.
- Request bounded, process-local memory budgets at daemon startup: **64 MiB**
  for `idroid-anisetted`, **256 MiB** for `idroid-nacd`. Native iOS otherwise
  assigns these unknown daemons a small default quota, causing a repeated
  `JETSAM_REASON_MEMORY_PERPROCESSLIMIT` exit during initialization.
- Package the temporary directory and install/update/remove service lifecycle scripts.
- Add a response-body-free `--health-only` diagnostic and archive-level package tests.
- Handle long macOS build paths in the existing dependency build script.

The signing/provisioning implementations are unchanged. The upstream custom
loader's interpositions are not moved into ElleKit or into system libraries.
No Apple binaries, account data, profiles, or diagnostic logs are distributed.

## Build

Requires macOS, Xcode's iOS SDK, CMake, Git, curl, and Python 3:

```sh
./build.sh
```

`DEBIAN/control` is the version source. The generated package is
`out/dev.idroid.ext.appleauth_<Version>_iphoneos-arm64.deb`.
The build automatically checks its metadata, contents, ownership, permissions,
daemon paths, and maintainer scripts.

## Install or upgrade

1. Copy the built `.deb` into the **existing** vphone guest and open it in Irisin.
2. Install the local package. ElleKit remains installed and owns its loader.
3. Restart the guest so Settings and account processes reload AuthCompat.

See [building and deployment](docs/building-and-deploying.md#vphone-fork) for
`vphone-launchpad-cli` file-transfer commands. Do not erase
`/var/jb/var/db/idroid-auth`: upgrades preserve the existing identity and profiles.
Remove the package through Irisin or `dpkg -r dev.idroid.ext.appleauth`.

## Diagnostics

```sh
# Inside the guest; status/error codes only, no response bodies:
/var/jb/usr/libexec/idroid-auth-selftest --health-only

# From the Mac:
vphone-launchpad-cli guest rpc MACHINE services.status '{"label":"dev.idroid.ext.anisetted"}'
vphone-launchpad-cli guest rpc MACHINE services.status '{"label":"dev.idroid.ext.nacd"}'
vphone-launchpad-cli guest rpc MACHINE memory.jetsam
```

A running PID or HTTP 200 verifies service responsiveness, not a successful Apple
Account login. Validate the operation that failed in Settings after restarting.
Guest kernels may multiply the requested memory budget; inspect the actual
`limit_mb` rather than assuming it matches the request exactly.

The original no-argument upstream selftest prints response bodies; do not publish
its output or account-state files. Operational logs are not included in this repository.

## Technical documentation

- [Architecture and components](docs/architecture.md)
- [Upstream iDroid compatibility behavior](docs/compatibility.md)
- [Daemon APIs, process budgets, and health diagnostics](docs/daemons-and-runtime.md)
- [Build and deployment](docs/building-and-deploying.md)

The upstream compatibility document describes iDroid behavior; it is not a promise
that every iCloud or App Store operation behaves identically on vphone.

## License

[GPL-3.0-or-later](LICENSE). Original authorship and third-party license notices
are retained; see [dependency hygiene](docs/architecture.md#repository--license-hygiene).
