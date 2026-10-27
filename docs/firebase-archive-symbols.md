# Google framework placeholder symbols in Xcode archives

Firebase's Swift Package Manager binaries are static libraries. Xcode can embed
small, empty dylib placeholders for their frameworks when archiving, then warn
that the archive has no separate dSYMs for those placeholder UUIDs. This is tracked
in [Firebase issue 13764](https://github.com/firebase/firebase-ios-sdk/issues/13764).

The shared app scheme runs `scripts/fill-firebase-placeholder-dsyms.sh` after an
archive. It uses Apple's `dsymutil` to create UUID-matched bundles for only these
empty placeholders: FirebaseFirestoreInternal, absl, grpc, grpcpp, openssl_grpc,
GoogleMobileAds, and UserMessagingPlatform. It leaves the app binary and existing app/widget dSYMs intact, and
symbol uploading remains enabled.

The placeholder bundles contain UUID metadata without source debug information:
these particular dylibs have zero executable code. They do not replace debug
symbols for an actual executable library. The script checks every architecture's
`__text` section and refuses to generate a bundle if any contains executable code.
It also verifies UUIDs and refuses to overwrite a mismatched existing dSYM.

To apply the same fix to an existing archive:

```sh
scripts/fill-firebase-placeholder-dsyms.sh "/absolute/path/App.xcarchive"
```

Running the script again is safe: matching bundles are retained. Future archives
through the shared app scheme run it automatically. An upload's historical
warnings are not changed by adding symbols to the local archive afterward.

When Firebase or Xcode changes its packaging, inspect the resulting archive
before extending this allowlist. Real dynamic frameworks need their original
vendor dSYMs; an empty bundle is not a substitute.

The 27 October 2026 archive also contains empty GoogleMobileAds and
UserMessagingPlatform placeholders from the resolved Google Mobile Ads 12.14.0
and UMP 3.1.0 packages. Both device binaries have a zero-sized `__text` section.
Their UUIDs are `5A6EC52E-3BA9-36B3-B91F-2FFE131BE3C4` and
`2C6A0936-4EAA-35DD-849C-C95B93702DC5`, respectively. These are covered by the
same guarded post-archive step; SDK upgrades must still pass the executable-code
check and UUID verification.
