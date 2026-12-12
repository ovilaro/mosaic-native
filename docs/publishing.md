# Publishing — repo hygiene and the release audit

This repository is public (AGPL-3.0, and the licence requires source availability once the app is
distributed). **Everything is written as if it were indexed tomorrow.** No environment details,
ever.

## 1. What must never enter the repo

| Never commit | Where it lives instead |
|---|---|
| `.env`, API keys, tokens, passwords | local `.env` (gitignored), CI secrets, or a password manager |
| Hostnames, domains, IPs, ports, SSH config, provider account ids, invoice/cost details | a **private** `mosaic-ops` repo or a local `~/.config/mosaic/` note |
| Hardware models, serial numbers, rack/topology diagrams with real gear | private ops note; docs speak in capacity classes ("2 vCPU / 4 GB class") |
| Real user data, exported collections, screenshots containing real emails | fixtures only, synthetic or anonymised |
| Backups, dumps, `*.pem`, `*.key`, keystores | object storage / secret manager |
| Apple team IDs and provisioning profiles | gitignored `ios/Local.xcconfig`; Xcode-managed |
| Absolute paths containing a username | relative paths (`../mosaic`, `./docs/…`) |

The docs already follow this: they describe classes and roles, not machines.

## 2. The audit

The repository is public from the first commit, so this is not a one-off gate: run it before a
release and whenever a change could have leaked something. Run from the repo root. Every command
must return nothing (or only the expected placeholder).

```bash
# 1. Secrets in the working tree
git grep -nIE '(client_secret|api[_-]?key|password|passwd|token|BEGIN [A-Z ]*PRIVATE KEY)' \
  -- ':!*.md' ':!docs/**' || true

# 2. Secrets in history (the only one that really matters)
git log --all --oneline -- .env
git log --all -p | grep -nIE 'IGDB_CLIENT_SECRET=[^ ]{8,}' | head

# 3. Personal paths and IPs
git grep -n '/Users/' || true
git grep -nE '\b([0-9]{1,3}\.){3}[0-9]{1,3}\b' || true

# 4. Machine, provider and signing specifics
git grep -niE 'nuc|celeron|xeon|raspberry|ddr[234]|ssh |homelab|duckdns|no-?ip' || true
git grep -nE 'DEVELOPMENT_TEAM *= *[A-Z0-9]{10}' -- ':!*.md' ':!docs/**' || true

# 5. Proper scanners (use both, they disagree)
brew install gitleaks trufflehog
gitleaks detect --no-git --verbose          # working tree
gitleaks detect --log-opts='--all' --verbose # history
trufflehog git file://. --only-verified
```

Loopback addresses (`127.0.0.1`, `0.0.0.0`) and the Android emulator alias `10.0.2.2` are the
expected hits in step 3 — anything else is a finding.

Because the repository is public, a secret that was **ever** committed is already compromised:
rotate the credential first, then rewrite history (`git filter-repo`) and force-push. Rotation
comes first because the old value is already out.

## 3. Repository settings

- Enable **secret scanning + push protection** (GitHub → Settings → Code security).
- Enable Dependabot/Renovate for npm/pnpm, Swift packages and Gradle.
- Add `SECURITY.md` with a reporting address (a dedicated alias, not a personal inbox if you can
  avoid it) and a response expectation.
- Require CI green on `main`; protect `main` from force-pushes.
- Keep Pages (privacy/ToS/status) on the public repo, or host them in a separate small public repo.
- Keep the README licence note current: AGPL-3.0, the copyright holder, what "network use" means
  for anyone running the service, and the section 7 permission in `LICENSE-EXCEPTION`.

## 4. Working in public

The repository is public from day 1, so there is no "flip it later" step to rely on.

1. `.env` and `ios/Local.xcconfig` are gitignored and were never tracked; `.machine/` is
   gitignored per machine; the ops note is private forever and never merges here, not even a
   summary.
2. History rewriting is damage control, not a workflow. Assume every push is permanent.
3. Screenshots, fixtures and examples use synthetic data. A real collection export is user data.

## 5. External TestFlight

External testing is distribution, so the AGPL applies: the source is public and iOS builds are
conveyed under the section 7 additional permission in `LICENSE-EXCEPTION` (ADR 0022).

Before the first external build:

- **Test Information** in App Store Connect: a short beta app description and a feedback address.
- A **hosted privacy-policy URL**:
  <https://ovilaro.github.io/mosaic-native/privacy/>. The page ships in `site/privacy/` and is
  deployed by `.github/workflows/pages.yml`; the app links to it from the privacy screen (round 2
  #3). Enabling Pages (Settings → Pages → Source: GitHub Actions) is a one-time repository
  setting, and the same URL goes in App Store Connect → App Information. Until it is enabled the
  Pages workflow fails on `site/**` pushes (`configure-pages` gets a 404 for the Pages site — QA
  round 3 #2); enabling it and re-running the job publishes the page.
- **App Privacy** answers that match the privacy manifest and the in-app statement: no account, no
  analytics, no tracking.
- The first external build goes through **Beta App Review**. Builds expire after 90 days, so a cut
  is a dated artefact, not a permanent link.

The About screen and its licence and acknowledgement texts ship in every build; a release that
hides them is a regression.

## 6. Ongoing habits

- `.env` mirrored only by `.env.example` with obvious placeholders.
- New docs use roles and classes: "the dev host", "2 vCPU class", "the tunnel".
- Screenshots: check the status bar, item names and any visible account/email before committing.
- Before every push that touches `docs/`, ask: *would I be comfortable if this were indexed
  tomorrow?*
