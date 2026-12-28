# Signing

Every release and prerelease is signed with a Developer ID certificate and notarized by Apple ([ADR 0020](adr/0020-developer-id-and-notarization.md)). Until the setup below is done, builds are ad-hoc signed.

## Setup, once

Do this as the Account Holder of the Apple Developer team: [only they can create the certificate](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/). It needs `openssl`, and `gh` signed in as the repository's owner; Linux works too.

1. **Request.** Run `scripts/developer-id.sh request`. It writes a private key and `developer-id.certSigningRequest`.
2. **Certificate.** [Add a certificate](https://developer.apple.com/account/resources/certificates/add): choose **Developer ID Application**, then **G2 Sub-CA**, and upload the request. Download the `.cer`.
3. **API key.** In [App Store Connect → Users and Access → Integrations](https://appstoreconnect.apple.com/access/integrations/api), generate a **Team Key** with the **Developer** role. Download the `.p8`, which Apple offers once, and copy the Issuer ID above the list.
4. **Install.** From the folder that holds the private key:

   ```sh
   scripts/developer-id.sh install ~/Downloads/developerID_application.cer ~/Downloads/AuthKey_XXXXXXXXXX.p8 <issuer ID>
   ```

   It checks the files, creates the `publish` environment for `main` only, stores the secrets there, and sets the variable `APPLE_TEAM_ID`, which turns signing on.
5. **Keep** the private key and the `.p8` in a password manager, and delete the files.

The next push to `main` that publishes a prerelease is the first signed build.

| Name | Where | Value |
|---|---|---|
| `DEVELOPER_ID_CERTIFICATE` | `publish` secret | the `.cer`, in base64 |
| `DEVELOPER_ID_KEY` | `publish` secret | its private key, PEM |
| `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` | `publish` secrets | the API key |
| `APPLE_TEAM_ID` | repository variable | the team, read from the certificate |

## Renewal, every year

The release workflow warns from 45 days before the certificate expires. Repeat steps 1 and 2, then run `scripts/developer-id.sh install <new .cer>`; the API key stays. Don't revoke the old certificate: that stops every copy signed with it from opening. Letting it expire doesn't.

## When it fails

- **"Not notarized":** Apple's reasons are printed above the error.
- **HTTP 401 from notarytool:** the API key was revoked, or the issuer ID is wrong. **HTTP 403:** the Account Holder has an agreement to accept at [developer.apple.com/account](https://developer.apple.com/account).
- **No status, after an hour:** Apple's queue is slow ([system status](https://developer.apple.com/system-status/)). Re-run the failed job.
