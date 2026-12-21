# Making a release

Building from source works for anyone. A download that opens without a warning has to be signed and notarized by Apple.

## Once

1. Join the Apple Developer Program (paid, yearly) and create a **Developer ID Application** certificate.
2. Save the notary credentials. It asks for your Apple ID, team and an app-specific password:

   ```bash
   xcrun notarytool store-credentials daybench
   ```

## Each time

1. Set the version in `Resources/Info.plist` and date it in [CHANGELOG.md](../CHANGELOG.md).
2. Check the prices and their date in `Sources/TokenCost.swift`.
3. Run `./release.sh`. It runs the tests, builds, signs, notarizes and makes a zip in `build/`. It doesn't publish anything; it prints the command that does.
4. Try the zip on a second Mac: first launch, permissions, and updating over an older version.

Never publish a build signed with the local certificate from `Tools/make-signing-identity.sh`. [SECURITY.md](../SECURITY.md) explains why.

## Known gaps

- Apple silicon and macOS 26 or later only
- English only
- Nothing visual is tested automatically
- Screen Time history comes from undocumented files that a macOS update can change
