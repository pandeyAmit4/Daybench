# Making a release

1. Set the version in `Resources/Info.plist` and date it in [CHANGELOG.md](../CHANGELOG.md).
2. Check the prices and their date in `Sources/TokenCost.swift`.
3. Commit, then push a tag with the same version:

   ```bash
   git tag v1.1 && git push origin v1.1
   ```

GitHub then tests, builds and publishes `Daybench.dmg` (see `.github/workflows/release.yml`). The README's download button always gives the latest one. Try it on a second Mac: first launch, permissions, and updating over an older version.

That download isn't notarized, so people have to click **Open Anyway** once per version, and macOS forgets their permissions with each update.

## Notarized, once there's a Developer ID

1. Join the Apple Developer Program (paid, yearly) and create a **Developer ID Application** certificate.
2. Save the notary credentials. It asks for your Apple ID, team and an app-specific password:

   ```bash
   xcrun notarytool store-credentials daybench
   ```

3. Run `./release.sh` instead of pushing a tag. It prints the command that publishes the result. Turn off the release workflow first, because that command creates the tag too.

Never publish a build signed with the local certificate from `Tools/make-signing-identity.sh`. [SECURITY.md](../SECURITY.md) explains why.

## Known gaps

- Apple silicon and macOS 26 or later only
- English only
- Nothing visual is tested automatically
- Screen Time history comes from undocumented files that a macOS update can change
