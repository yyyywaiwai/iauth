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

### Reboot validation of 0.4.3+vphone3

A full guest reboot changed the boot session and retained the installed package
and Settings-native filter. Native adid remained enabled, loaded, and running;
the trimmed profile had not disabled it again. Both companion daemons retained
their effective 64/256 MiB limits and returned HTTP 200 after startup.

The installed status-only native check, run as mobile UID 501 after the reboot,
still returned no data with `AKAnisetteError -8004` and underlying ADI `-43004`
(exit 1). The health check exited 0; unknown arguments exited 64 without running
the old full diagnostic. These checks do not establish successful sign-in.
The user then retried the stock Settings flow after this reboot and reported
the same unknown-error dialog.

### Actual host backend and SEP wiring

The shipped 3.4.6 runtime is a
[Hypervisor.framework / libvphone_hv.a session](https://github.com/Lakr233/vphone-cli/blob/97ab31508c0459eac1fa8fc67902be8fda889954/VPhoneExecutable/VPhoneVirtualization/UI/VirtualMachine/VPhoneVirtualMachine.swift#L6-L14),
not a VZMacPlatformConfiguration-based implementation. The live VM host process
ran in the GUI user's context, not the separate privileged helper's root context.
Public VZ/macOS configuration examples therefore do not identify a missing
configuration property in this backend.

The backend explicitly passes
[NVRAM, SEP ROM, and SEP storage paths](https://github.com/Lakr233/vphone-cli/blob/97ab31508c0459eac1fa8fc67902be8fda889954/VPhoneExecutable/VPhoneVirtualization/UI/VirtualMachine/VPhoneHypervisorBackend.swift#L165-L219).
The existing NVRAM and SEP storage were regular files, readable/writable by the
VM user and open in the running host processes. Only metadata and open-file
names were inspected, not their contents. No missing-path or access-denied
failure was demonstrated.

The bundled [OpenSEP component](https://github.com/Lakr233/vphone-cli/blob/97ab31508c0459eac1fa8fc67902be8fda889954/VPhoneExecutable/VPhoneVirtualization/Resources/OpenSEP/README.md)
is the compatible SEP boot ROM used by this release. Its presence and ordinary
storage wiring do not establish support for Apple Account device authentication.
Both the bundled and per-machine OpenSEP images matched the published pinned
digest. This checks the public ROM artifact, not SEP storage or device identity.
The source includes adoption of 2.x ROM settings, so an older bootChainBundle
value alone is not evidence of a broken storage/ROM configuration.

The bounded VM log contained KeyStore operation errors whose public IOReturn
values correspond to BadArgument and UnsupportedMode. Their relationship to the
ADI failure was not established. The managed-VM API does not expose SEP-ready
state, and the inspected log did not provide worker health markers. Neither log
silence nor these errors justify an authentication, key, or mode substitution.

The shipped vphone build explicitly says Apple Account sign-in is unavailable
regardless of using a template, and its
[New Machine configuration](https://github.com/Lakr233/vphone-cli/blob/97ab31508c0459eac1fa8fc67902be8fda889954/VPhoneLaunchpad/VPhoneLaunchpad/Machines/VPhoneLaunchpadTemplates.swift#L47-L54)
reflects that limitation. A
[maintainer response](https://github.com/Lakr233/vphone-cli/issues/393#issuecomment-5157278263)
identifies unresolved SEP issues.

Apple's public
[VM iCloud support documentation](https://developer.apple.com/documentation/virtualization/using-icloud-with-macos-virtual-machines)
describes supported macOS VMs and framework-provided identities. It does not
establish that this Hypervisor-backed iPadOS/PCC guest meets those requirements. Do not treat a
fresh VM, an older VM's OS upgrade, or a changed identifier as a proven fix.

The adid repair removes one configuration problem, but does not complete the
sign-in goal. No identity, SEPStorage, NVRAM, keybag, authentication implementation,
or cryptographic verification has been changed. Keep existing account state and
machine storage intact while this platform prerequisite remains unresolved.
