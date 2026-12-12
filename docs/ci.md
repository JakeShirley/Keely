# CI, releases and TestFlight

All workflows live in `.github/workflows/`.

| Workflow | Trigger | What it does |
|---|---|---|
| **CI** (`ci.yml`) | pull requests, pushes to `main`, manual | `swift test` for `Packages/KeyboardEngine`, XcodeGen generate + scheme check, `build-for-testing`, then the hosted unit tests (`KeyboardExtensionTests`) on an iPhone 17 / iOS 27.2 simulator. Caches the SwiftPM build and the DerivedData module cache. |
| **Conventional Commits** (`conventional-commits.yml`) | pull requests, pushes to `main` | Lints the PR title (`amannn/action-semantic-pull-request`) and every commit subject (`Tools/ci/lint-commits.sh`). |
| **Release** (`release.yml`) | pushes to `main`, manual | [release-please](https://github.com/googleapis/release-please) keeps a release PR open that updates `CHANGELOG.md` and `MARKETING_VERSION` in `project.yml`. Merging it tags `vX.Y.Z`, creates the GitHub release and uploads that build to TestFlight. Running the workflow manually uploads the current `main` to TestFlight without cutting a release. |
| **TestFlight upload** (`testflight.yml`) | called by Release | Archives the Release configuration with cloud signing (`-allowProvisioningUpdates` + App Store Connect API key), exports with `Config/ExportOptions.plist` (`destination: upload`, so the export uploads to App Store Connect), and keeps the dSYMs as an artifact. |
| **Dependabot** (`.github/dependabot.yml`) | weekly | Grouped GitHub Actions updates, committed as `ci(deps): …`. |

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

## Versions

- **Marketing version** (`CFBundleShortVersionString`): `MARKETING_VERSION` in
  `project.yml`, bumped by release-please from the commit types since the last
  release (`feat` → minor, `fix`/`perf` → patch, `!`/`BREAKING CHANGE` → major).
  The first release is `1.0.0` (`initial-version` in `release-please-config.json`).
- **Build number** (`CFBundleVersion`): the Release workflow's run number, passed
  to `xcodebuild` as `CURRENT_PROJECT_VERSION`. Every upload goes through that one
  workflow, so build numbers always increase.

## Commit messages

Use [Conventional Commits](https://www.conventionalcommits.org/):
`<type>(<scope>): <summary>`, e.g. `fix(keyboard): keep taps between keys`.

- Types: `feat`, `fix`, `perf`, `refactor`, `docs`, `test`, `build`, `ci`, `chore`, `style`, `revert`.
- Scopes in use: `engine`, `core`, `dictionary`, `keyboard`, `emoji`, `gif`, `theming`, `app`, `deps`.
- Only `feat`, `fix`, `perf` and `revert` appear in the changelog.
- Squash-merge PRs: the PR title becomes the commit subject, so it's linted too.
- A commit can add several changelog entries by listing extra
  conventional messages at the bottom of its body (see release-please's README).

Check a branch locally with `Tools/ci/lint-commits.sh origin/main..HEAD`.

## Required secrets

Add these under **Settings › Secrets and variables › Actions**. The TestFlight
job fails on its first step, naming each missing secret.

| Secret | Used by | Value |
|---|---|---|
| `ASC_KEY_ID` | TestFlight | App Store Connect API key ID (Users and Access › Integrations › App Store Connect API). |
| `ASC_ISSUER_ID` | TestFlight | The issuer ID shown above the key list. |
| `ASC_KEY_P8_BASE64` | TestFlight | The downloaded key, base64-encoded: `base64 -i AuthKey_<KEYID>.p8 \| pbcopy`. |
| `GIPHY_API_KEY` | TestFlight | GIPHY production key (written into the build's `Config/Secrets.xcconfig`). Use a fresh key, not one that has been shared in chat. |
| `RELEASE_PLEASE_TOKEN` | Release (optional) | Fine-grained PAT with Contents + Pull requests read/write on this repo. Without it, release PRs are opened with `GITHUB_TOKEN`, and their CI runs wait as "Action required" until you approve them in the PR's Checks tab. |

The API key needs the **Admin** role (or App Manager with access to cloud-managed
distribution certificates) so `-allowProvisioningUpdates` can create the
distribution certificate and the App Store profiles for the app, the keyboard
extension and the App Group. Team ID `NV688MDJ78` is set in `testflight.yml`.

## One-time App Store Connect setup

1. Create the app record in App Store Connect with bundle ID `com.jakeshirley.keely`.
   The extension (`com.jakeshirley.keely.keyboard`) ships inside it.
2. Add the secrets above.
3. Settings › Actions › General: allow GitHub Actions to create pull requests
   (needed by release-please; already enabled for this repo).
4. Run **Release** manually (`testflight: true`) to check signing before merging the first release PR.

## Branch protection

Not enabled: branch protection and rulesets on private repositories need
GitHub Pro (the API returns 403 on the Free plan). After upgrading or making
the repo public, require the **Build & test** and **Commit messages** checks on
`main`.

## Cost

The repo is private, so macOS minutes count 10× against the plan's Actions
minutes. CI cancels superseded PR runs and runs as a single job to limit setup
overhead.
