# Local Daemon HTTP APIs, Runtime State & Diagnostics

`AuthCompat.dylib` talks to both local daemons over plain POSIX sockets so `NSURLSession` hooks never re-enter.

## vphone process limits and health checks

vphone's native iOS memory accounting applies a small default limit to unknown
LaunchDaemons. On the tested iPadOS 27.0.1 guest, `idroid-nacd` repeatedly exited
with `JETSAM_REASON_MEMORY_PERPROCESSLIMIT`; the kernel reported an 18 MiB limit.
Per-job `JetsamProperties` in its launchd plist did not change that limit.

The daemons now request bounded, process-local active/inactive task limits at
startup through XNU's `memorystatus_control`: 64 MiB for `idroid-anisetted`,
256 MiB for `idroid-nacd`. Failure is logged with errno; system-wide jetsam policy,
host settings, other processes, and authentication implementations are unchanged.
The effective kernel limit can differ on guests with a memory-limit multiplier;
use `memory.jetsam` to verify the actual value.

`idroid-auth-selftest --health-only` checks both loopback `/health` endpoints,
prints only HTTP status and network error codes, and exits nonzero on failure.
It does not log response bodies, invoke sign-in, or provision account state.
HTTP 200 verifies daemon responsiveness, not a completed Apple Account login.
The original no-argument selftest below remains an upstream diagnostic; its
output should not be published because it includes response bodies.

`idroid-auth-selftest --native-auth-check` calls the unchanged native
`AKAnisetteProvisioningController` API. It reports the caller UID, whether data
was returned, and at most eight underlying NSError domain/code pairs. It never
prints the returned data or error descriptions, and exits nonzero if data is
unavailable or an error is returned. No local compatibility endpoint is called
by this mode. Availability is a prerequisite check, not a completed account login.
See [native sign-in diagnostics](native-signin.md) for the standard `adid` service
and the measured vphone limitation.

## `idroid-anisetted` HTTP API (`127.0.0.1:6969`)

| Method & Path | Purpose |
| --- | --- |
| `GET /health` | Status, `apple_auth_version`, provisioning flags, persistent `device_id`, `hardware_hex` (40-hex), `store_guid` (12-hex), `routing_info`, and hit counters. |
| `GET /v1/anisette` (also `/`, `/anisette`, `/reprovision`) | Generates fresh GSA ADI `X-Apple-I-MD`, `X-Apple-I-MD-M`, `X-Apple-I-MD-RINFO`, `X-Apple-I-MD-LU`, timestamps, plus GSA-scoped `X-Idroid-GSA-Client-Info` and `X-Idroid-GSA-Device-Id`. Auto-provisions on first request. |
| `POST /v1/erase` | Clears persisted GSA ADI profile. |
| `GET /store` | Generates Store AMD (`X-Apple-AMD`, `X-Apple-AMD-M`, `X-Apple-AMD-RINFO`), auto-provisioning via `auth.itunes.apple.com/auth/v1/otp/1.5/finish` if needed. |
| `POST /store/start`, `POST /store/finish?session_id=...`, `POST /store/erase` | Client-driven Store AMD provisioning session (`spim` -> `cpim` -> `settingInfo` + `transportKey`) used by `AMSAnisetteProvisionTask`. |
| `GET /md?dsid=<dsid>`, `POST /md/start?dsid=...`, `POST /md/finish?dsid=...&session_id=...`, `DELETE /md?dsid=...` (or `/md/erase`) | Per-DSID Store V1 `X-Apple-MD` / `X-Apple-MD-M` provisioning and OTP generation. |
| `GET /v1/kbsync?dsid=<dsid>[&hw=<hex>]` | Generates FairPlay-compatible `kbsync` packet for `<dsid>` bound to the 12-hex `store_guid` (`hardware6`, or optional explicit `hw`). |
| `POST /v1/mescal-sign` (also `/sign`) | Signs raw request payload (or SHA-1 digest) with a live SAP-200 (`SapPlatform::macos`) session, returning raw binary signature bytes (`application/octet-stream`). |

## `idroid-nacd` HTTP API (`127.0.0.1:19836`)

| Method & Path | Purpose |
| --- | --- |
| `GET /health` (also `/absinthe-healthz`) | Status, cached `AppleAccount_26A434` state, and session/signing counters. |
| `POST /absinthe-sign` (also `/absinthe`) | Signs raw iCloud login payload bytes using the on-device Unicorn ARM64 Absinthe/NAC session, returning raw binary `X-MMe-Nas-Qualify` signature bytes (`application/octet-stream`) or `503` with JSON error. |

CLI flags supported by `idroid-nacd`:
- `--port <port>` (default `19836`)
- `--state-dir <dir>` (default `/var/jb/var/db/idroid-auth`)
- `--fetch-only`: Pre-fetch and verify `AppleAccount_26A434` without starting the HTTP server (logs to stderr).
- `--test-once`: Run a one-shot NAC session/sign self-test and exit (logs to stderr).

## Runtime State, Configuration & Logs

| Path (inside iOS guest) | Purpose |
| --- | --- |
| `/var/jb/var/db/idroid-auth/identity.json` | Persistent device identity (`device_id`, `hardware_hex`, `local_user_hash`, `store_guid`, `routing_info`). |
| `/var/jb/var/db/idroid-auth/gsa_profile.bin` | Provisioned GSA ADI profile. |
| `/var/jb/var/db/idroid-auth/store_profile.bin` | Provisioned Store AMD profile. |
| `/var/jb/var/db/idroid-auth/md_<dsid>.bin` | Provisioned per-DSID Store V1 MD profile(s). |
| `/var/jb/var/db/idroid-auth/storefront.txt` | Optional storefront override when signed out (default: `143465-19,29`). |
| `/var/jb/var/db/idroid-auth/auth_native_mode.txt` | Optional `/auth/v1/native` rewrite mode override: `mac-fast` (default), `fast`, `itunes-ua`, or `off`. |
| `/var/jb/var/db/idroid-auth/AppleAccount_26A434` | On-demand extracted & SHA-256-verified macOS 27.0.1 (`26A434`) `AppleAccount` Mach-O (`4,771,992 B`, never bundled in `.deb`). |
| `/var/jb/tmp/anisetted.log` (rotates to `.log.1` at 512 KB) | `idroid-anisetted` operational log (zero PII). |
| `/var/jb/tmp/nacd.log` (rotates to `.log.1` at 512 KB) | `idroid-nacd` operational log (zero PII). |
| `/var/jb/tmp/auth-compat.log` (rotates to `.log.1` at 512 KB) | `AuthCompat.dylib` trace log across hooked processes (zero PII: never logs emails, passwords, raw cookies, or tokens). |
| `/var/jb/tmp/.run-auth-selftest` | Touching this file before boot triggers `idroid-auth-selftest` 12s after `idroid-anisetted` starts (writes `/var/jb/tmp/auth-selftest.log`). |

## Optional Fallback: macOS Loopback NAC Relay

Under normal operation, `idroid-nacd` handles `127.0.0.1:19836` completely on device. For debugging or comparison against a Mac's native `AppleAccount.framework` (`AAAbsintheSigner`), you can stop/unload `idroid-nacd` and forward `tools/macos_nac_relay.m` over USB (`AuthCompat.dylib` queries `POST http://127.0.0.1:19836/absinthe-sign` and fails fast with a 5s backoff when unreachable):

```sh
# 1. Build and run the loopback-only macOS NAC relay on your Mac
clang -O2 -fobjc-arc -framework Foundation \
  tools/macos_nac_relay.m \
  -o build/macos_nac_relay
./build/macos_nac_relay --port 19836

# 2. Forward loopback port 19836 to the phone over USB
adb -s <device-serial> reverse tcp:19836 tcp:19836
```

Once finished, stop the relay and remove the reverse forward:

```sh
adb -s <device-serial> reverse --remove tcp:19836
```
