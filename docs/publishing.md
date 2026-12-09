# Publishing — repo hygiene and the pre-public audit

This repository is intended to be public (AGPL-3.0, and the licence requires source availability
once the app is distributed). **Therefore everything is written as if it were already public.**
No environment details, ever.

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

## 2. The audit, before the repository flips to public

Run from the repo root. Every command must return nothing (or only the expected placeholder).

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

If a secret was **ever committed**, deleting the file is not enough: rotate the credential first,
then rewrite history (`git filter-repo`) before publishing. Rotation comes first because the old
value is already compromised.

## 3. Repository settings, once it is public

- Enable **secret scanning + push protection** (GitHub → Settings → Code security).
- Enable Dependabot/Renovate for npm/pnpm, Swift packages and Gradle.
- Add `SECURITY.md` with a reporting address (a dedicated alias, not a personal inbox if you can
  avoid it) and a response expectation.
- Require CI green on `main`; protect `main` from force-pushes.
- Keep Pages (privacy/ToS/status) on the public repo **only** after the audit, or host them in a
  separate small public repo.
- Add a licence note to the README: AGPL-3.0, and what "network use" means for anyone running the
  service.

## 4. Working privately until then

Nothing in the plan requires publishing early. Recommended sequence:

1. Develop in a **private** repo (current state: IOS0a/IOS0b committed, `.env` and
   `ios/Local.xcconfig` untracked).
2. At `v1.0.0`, run §2, then flip to public — the AGPL obligation at App Store distribution is
   the deadline anyway.
3. Keep the ops note private forever; it never merges into this repo, not even a summary.

If you need to show the work before the flip, a private repo with invited reviewers is better
than a redacted public one: redactions age badly and leak the shape of what was removed.

## 5. Ongoing habits

- `.env` mirrored only by `.env.example` with obvious placeholders.
- New docs use roles and classes: "the dev host", "2 vCPU class", "the tunnel".
- Screenshots: check the status bar, item names and any visible account/email before committing.
- Before every push that touches `docs/`, ask: *would I be comfortable if this were indexed
  tomorrow?*
