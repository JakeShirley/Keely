# CI, releases and TestFlight

All workflows live in `.github/workflows/`.

| Workflow | Trigger | What it does |
|---|---|---|
| **CI** (`ci.yml`) | pull requests, pushes to `main`, manual | **Build & test:** `swift test` for `Packages/KeyboardEngine`, the release tooling tests (`npm test`), version/changelog stamping + XcodeGen generate + scheme check, `build-for-testing`, then the hosted unit tests (`KeyboardExtensionTests`) on an iPhone 17 / iOS 27.2 simulator. Caches the SwiftPM build and the DerivedData module cache. **semantic-release** (pushes to `main` that pass Build & test): [semantic-release](https://semantic-release.gitbook.io/) (`.releaserc.json`) works out the next version from the commits since the last tag. If there is one, it tags `X.Y.Z` (no `v`) and creates the GitHub release. It never commits to `main` (no `@semantic-release/git` or `@semantic-release/changelog`); the version and changelog are generated from the tags at build time (see [Versions](#versions) and [Release notes](#release-notes)). **TestFlight:** uploads each new release tag (`testflight.yml`). Running CI manually with `testflight: true` uploads that commit without cutting a release. Pushes to `main` and manual runs share one concurrency group, so they run one at a time in run-number order (a waiting run is replaced by a newer one before it releases anything). |
| **Conventional Commits** (`conventional-commits.yml`) | pull requests, pushes to `main` | Lints the PR title (`amannn/action-semantic-pull-request`) and every commit subject (`Tools/ci/lint-commits.sh`). |
| **TestFlight upload** (`testflight.yml`) | called by CI | Stamps the version and the in-app changelog from the tag (`Tools/release/stamp-build.sh`, failing if the changelog doesn't start with the release), archives the Release configuration with a reusable Apple Development identity, exports with `Config/ExportOptions.plist` (`destination: upload`, so the export uploads to App Store Connect), and keeps the dSYMs as an artifact. For releases, a follow-up job (`Tools/release/testflight-whats-new.mjs`) waits for App Store Connect to process the build, failing if Apple rejects it, and sets its **What to Test** to the GitHub release notes as plain text. |
| **Dependabot** (`.github/dependabot.yml`) | weekly | Grouped GitHub Actions updates (`ci(deps): …`) and release-tooling npm updates (`build(deps): …`). |

UI tests (`KeyboardUITests`) aren't run in CI: they need the keyboard enabled in
the simulator and take several minutes. Run them locally with `make sim test-sim`.

## Toolchain

GitHub's `macos-26` image only has Xcode 26.x. The project uses the iOS 27 SDK
(Xcode 27.2 locally), so the macOS jobs use the `xcode-27` runner label
(GA since October 2026) and pin Xcode with `maxim-lobanov/setup-xcode`
(`XCODE_VERSION` in each workflow). XcodeGen isn't preinstalled; CI downloads
the pinned release (`XCODEGEN_VERSION`, matching the version used locally) with
`Tools/ci/install-xcodegen.sh`. To move to a newer Xcode, update
`XCODE_VERSION` (and the simulator OS in `ci.yml`) in both workflows.

## Release tooling

semantic-release runs on Node 24 with the exact versions in `package.json` /
`package-lock.json` (`npm ci`). It's pinned to the 25.x line because 26.x needs
Node 26 and beta plugins. Preview the next release locally with
`npm ci && GITHUB_TOKEN=$(gh auth token) npx semantic-release --dry-run --no-ci`
from a checkout of `main`.

## Versions

- **Marketing version** (`CFBundleShortVersionString` of the app and the
  keyboard): the release tag. semantic-release picks it from the commit types
  since the last tag. `Tools/release/stamp-build.sh` writes it as
  `MARKETING_VERSION` to the git-ignored `Config/Version.xcconfig` (the latest
  `X.Y.Z` tag reachable from `HEAD`, or the version passed by the CI
  workflow); `make project` and the workflows run it before `xcodegen generate`.
  Without it (or without tags) builds say `0.0.0`. While the version is below 1.0: `feat` → minor and `fix`/`perf` → patch;
  a breaking change (`!` or `BREAKING CHANGE`) would make 1.0.0. Tags have no `v`
  prefix. The baseline tag `0.0.1` sits on the root commit, so the first release
  is `0.1.0`. To ship 1.0.0, land a commit whose footer says `BREAKING CHANGE: …`, or
  push a `1.0.0` tag by hand.
- **Build number** (`CFBundleVersion`): the CI workflow's run number, passed
  to `xcodebuild` as `CURRENT_PROJECT_VERSION`. Every upload goes through that one
  workflow, so build numbers always increase.

## Release notes

The GitHub release notes are the published changelog; nothing is committed to
`main`. The app bundles the same history for offline reading under
**What's new** (with links to each GitHub release), and each release's TestFlight
build shows its notes under **What to Test**:
`Tools/release/changelog.mjs` rebuilds it from the release tags and their
commits (same grouping and `Tools/release/expand-commits.mjs` splitting as the
release notes) into the git-ignored `App/Resources/Changelog.json`. It needs
the tags, so CI checks out with `fetch-depth: 0`. Preview it with
`node Tools/release/changelog.mjs`.

## Commit messages

Use [Conventional Commits](https://www.conventionalcommits.org/):
`<type>(<scope>): <summary>`, e.g. `fix(keyboard): keep taps between keys`.

- Types: `feat`, `fix`, `perf`, `refactor`, `docs`, `test`, `build`, `ci`, `chore`, `style`, `revert`.
- Scopes in use: `engine`, `core`, `dictionary`, `keyboard`, `emoji`, `gif`, `theming`, `app`, `deps`.
- Only `feat`, `fix`, `perf` and `revert` appear in the changelog.
- Squash-merge PRs: the PR title becomes the commit subject, so it's linted too.
- A commit can add several changelog entries by ending its body with extra
  Conventional Commit headers, one per paragraph
  (`Tools/release/expand-commits.mjs` splits them for semantic-release and the
  in-app changelog).
- A commit reverted (`git revert`) before its release is left out of the
  release notes along with its revert, including every entry it would have added.
- A `BREAKING CHANGE:` footer can run over several paragraphs (e.g. migration
  steps); it ends at the next footer note, a line with an issue reference
  (`Closes #12`, `Refs: #12`, `Owner/Repo#12`) or the end of the message.

Check a branch locally with `Tools/ci/lint-commits.sh origin/main..HEAD`.

## Required secrets

Add these under **Settings › Secrets and variables › Actions**. The TestFlight
job fails on its first step, naming each missing secret.

| Secret | Used by | Value |
|---|---|---|
| `ASC_KEY_ID` | TestFlight | App Store Connect API key ID (Users and Access › Integrations › App Store Connect API). |
| `ASC_ISSUER_ID` | TestFlight | The issuer ID shown above the key list. |
| `ASC_KEY_P8_BASE64` | TestFlight | The downloaded key, base64-encoded: `base64 -i AuthKey_<KEYID>.p8 \| pbcopy`. |
| `DEVELOPMENT_P12_BASE64` | TestFlight archive | Base64 of one password-protected Apple Development identity (certificate and private key) for team `NV688MDJ78`. |
| `DEVELOPMENT_P12_PASSWORD` | TestFlight archive | Password chosen when exporting the `.p12`. |
| `GIPHY_API_KEY` | TestFlight | GIPHY production key (written into the build's `Config/Secrets.xcconfig`). |

Releases themselves need no extra secrets; semantic-release uses the workflow's
`GITHUB_TOKEN`. If the App Store Connect secrets are missing, only the TestFlight
job fails; the tag and GitHub release are already published.

The API key needs the **Admin** role (or App Manager with access to cloud-managed
distribution certificates) so `-allowProvisioningUpdates` can create the
distribution certificate and the App Store profiles for the app, the keyboard
extension and the App Group. Team ID `NV688MDJ78` is set in `testflight.yml`.

### Archive signing

In Keychain Access, open **My Certificates**, select the team's **Apple Development**
identity with its private key, and export it as a password-protected `.p12` outside
the repository. From the repository root, set the secrets without putting their
values in shell history:

```sh
base64 -i /path/to/development.p12 | gh secret set DEVELOPMENT_P12_BASE64
gh secret set DEVELOPMENT_P12_PASSWORD
```

CI imports the identity into a temporary keychain and deletes it after the job.
Replace both secrets before the certificate expires or if it is revoked. The
`.p8` authenticates provisioning and upload requests; it cannot sign the archive.
Distribution signing remains cloud-managed during export.

## One-time App Store Connect setup

1. Create the app record in App Store Connect with bundle ID `com.jakeshirley.keely`.
   The extension (`com.jakeshirley.keely.keyboard`) ships inside it.
2. Add the secrets above.
3. Run **CI** manually (`testflight: true`) to check signing; after that, every release uploads automatically.

## Branch protection

Not enabled: branch protection and rulesets on private repositories need
GitHub Pro (the API returns 403 on the Free plan). After upgrading or making
the repo public, require the **Build & test** and **Commit messages** checks on
`main`.

## Cost

The repo is private, so macOS minutes count 10× against the plan's Actions
minutes. CI cancels superseded PR runs and runs as a single job to limit setup
overhead.
