# Caution: `bundler-audit` blind spot and cooldown bypass on Git-pinned / pre-release gems

Status: open (caution note from 2026-11-22 security audit).
Baseline: `eda79a9a2e3899f47aab3b547fb4e4d00a38e496` plus working tree.
Related: [`2026-11-18-security-review-dependencies.md`](2026-11-18-security-review-dependencies.md).

## Context

`bundle exec bundler-audit check` reports zero vulnerabilities on the current lockfile, but that
result has a material blind spot because core gems are pinned to Git repositories and pre-release
versions:

- `Gemfile:12` and `Gemfile.lock:30-132`: `rails` (and all 13 Rails framework gems, including
  `actionpack`, `activerecord`, and `activesupport`) is pinned to commit
  `9ba8b1edeeacccb1ff5d2497432242eeddf48aed` with version `8.2.0.alpha`.
- `Gemfile:146-150` and `Gemfile.lock:1-19`: `flipper`, `flipper-active_record`, and `flipper-ui`
  track `github: "flippercloud/flipper", branch: "main"` (gemspec `1.4.2`).
- `Gemfile:14` and `Gemfile.lock:21-28`: `propshaft` tracks `github: "rails/propshaft"` without an
  explicit `ref:` or `branch:` pin (gemspec `1.3.2`).

## Risk

1. **False-negative CVE matching**: `bundler-audit` compares advisories against `Gem::Version`
   entries in `Gemfile.lock`, not Git commit ancestry. Because `8.2.0.alpha` sorts higher than
   `8.1.x`, any Rails CVE patched on `8.1.x` and on `main` *after* `9ba8b1ed` is silently treated
   as patched.
2. **Release cooldown bypass**: `Gemfile:3` configures `source "https://rubygems.org", cooldown: 3`,
   which does not apply to `github:` sources.
3. **Tooling note (`bin/brakeman`)**: `bin/brakeman:6` prepends `--ensure-latest`, which causes
   `bin/brakeman` to exit with code `5` before scanning whenever a newer Brakeman release is
   published (observed with 8.1.0 vs. 8.1.1).

## Recommended follow-up

- Move `rails`, `propshaft`, and `flipper*` back to released RubyGems versions as soon as upstream
  compatibility permits.
- Until then, pin `propshaft` and `flipper*` to explicit `ref:` commit SHAs, and track upstream
  Rails, Propshaft, and Flipper security advisories manually against each pinned commit date.
