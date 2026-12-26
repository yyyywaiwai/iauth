# Native Apple Account prerequisites on vphone

Settings is intentionally outside AuthCompat's filter in this fork. The stock
AuthKit, ADI, and verification services remain unchanged. These diagnostics do not
replace a device identity, copy another device's state, or bypass verification.

## Measured configuration issue

The tested guest is vphone 3.4.6 with iPadOS 27.0.1 (24A446), rootless bootstrap.
Its `trimmed` profile left `akd`, `appleaccountd`, and `amsaccountsd` running,
but disabled `com.apple.adid`. The installed native definition at
`/System/Library/LaunchDaemons/com.apple.adid.plist` launches `/usr/libexec/adid`
and publishes its original `com.apple.adid` Mach service.

That label is in vphone's
[base trimming list](https://github.com/Lakr233/vphone-cli/blob/97ab31508c0459eac1fa8fc67902be8fda889954/VPhoneDaemon/Daemon/GuestServiceProfile.swift#L88-L111),
not only its optional `accounts` group. Restoring this stopped native service is
a configuration repair, not a change to an authentication implementation:

```sh
vphone-launchpad-cli guest rpc MACHINE services.status '{"label":"com.apple.adid"}'
vphone-launchpad-cli guest rpc MACHINE services.enable '{"label":"com.apple.adid"}'
vphone-launchpad-cli guest rpc MACHINE services.load '{"paths":["/System/Library/LaunchDaemons/com.apple.adid.plist"]}'
```

Use the existing system plist; do not modify or replace its binary. The service
can be idle until a normal client connects. Reapplying a trimmed service profile
may disable it again; verify its status after profile changes.

## Status-only native API check

```sh
# Inside the guest, using the intended caller's normal account context:
/var/jb/usr/libexec/idroid-auth-selftest --native-auth-check
```

This invokes the existing `AKAnisetteProvisioningController` API through AuthKit.
It does not call the local compatibility servers, print authentication data,
or log error descriptions. A nonzero exit means that data was unavailable, an
error occurred, or the private API is absent. The caller UID is printed so root
and mobile tests are not confused. Data availability is not a full sign-in test.

On this guest, restoring adid changed the failure from underlying ADI `-45017`
to native `AKAnisetteError -8004` / `AKUnderlyingADIErrors -43004`. Root and
mobile callers both returned no data. The user's stock Settings sign-in attempt
also still failed. Its error capture additionally included ADI `-45059` and
`AKAnisetteError -8007`; these codes alone do not establish a complete cause.

## Other requirements checked

- Native securityd, mobileactivationd, apsd, trustd, and timed were running.
- The existing fairplayd.A2 service was already running; no service replacement
  was made. FairPlay and KeyStore registry entries were present. Presence does
  not prove that their authentication operations can complete.
- A mobile-context probe used default NSURLSession HTTPS validation, no cookies
  or credentials, and no trust override. gsa.apple.com and setup.icloud.com
  returned HTTP 404 at their root paths; idmsa.apple.com returned HTTP 200.
  These responses verify ordinary TLS connectivity, not account authentication.
- The guest clock was within one second of the host timestamp at probe launch.
- Activation state could not be established by the read-only probe; no state
  was forced or rewritten.

## Remaining platform limitation

The shipped vphone build explicitly says Apple Account sign-in is unavailable
regardless of using a template, and its
[New Machine configuration](https://github.com/Lakr233/vphone-cli/blob/97ab31508c0459eac1fa8fc67902be8fda889954/VPhoneLaunchpad/VPhoneLaunchpad/Machines/VPhoneLaunchpadTemplates.swift#L47-L54)
reflects that limitation. A
[maintainer response](https://github.com/Lakr233/vphone-cli/issues/393#issuecomment-5157278263)
identifies unresolved SEP issues.

Apple's public
[VM iCloud support documentation](https://developer.apple.com/documentation/virtualization/using-icloud-with-macos-virtual-machines)
describes supported macOS VMs and framework-provided identities. It does not
establish that an iPadOS/PCC guest meets those requirements. Do not treat a
fresh VM, an older VM's OS upgrade, or a changed identifier as a proven fix.

The adid repair removes one configuration problem, but does not complete the
sign-in goal. No identity, SEPStorage, NVRAM, keybag, authentication implementation,
or cryptographic verification has been changed. Keep existing account state and
machine storage intact while this platform prerequisite remains unresolved.
