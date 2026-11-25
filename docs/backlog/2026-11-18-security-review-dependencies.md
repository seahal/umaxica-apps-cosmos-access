# Dependency reachability, build inputs and CI

Deferred for owner review at the [18 November audit baseline](2026-11-18-security-review.md).
The scans used the working-tree lockfiles. The JavaScript advisory, the coverage gap for Git
dependencies and the provenance of the build inputs can be decided independently.

## JavaScript glob matching

`bun audit` reported one high-severity advisory for the locked `picomatch 4.0.7`,
CVE-2026-112366 / GHSA-fc5q-39xc-vjpf. Excessive matching time requires a susceptible glob
pattern reaching the matcher. At the time of the audit the advisory listed no patched version.
[Lockfile](../../bun.lock#L706) and [advisory](https://github.com/advisories/GHSA-fc5q-39xc-vjpf).

`bun pm why picomatch` traced the package through Herb, Knip and tinyglobby, including the
Vite build path. Visa App and Org select Inertia pages with literal `import.meta.glob`
patterns. The review identified no application request that supplies a glob to the affected
matcher. CI and development tools process repository-controlled code and configuration, so
their exposure has a different input source from the public Rails application.
[Visa App entry point](../../src/entrypoints/inertia/visa_app.tsx),
[Visa Org entry point](../../src/entrypoints/inertia/visa_org.tsx) and [tool invocations](../../package.json).

On a dependency decision, recheck the advisory and the resolved dependency tree. If a tool
starts accepting patterns from user content, trace that input through to the matcher. Assess
build-time and serving-time impact separately.

## Ruby and runtime versions

- Brakeman 8.1.0 completed with zero warnings, zero scan errors and zero ignored warnings.
  `bin/bundler-audit check` reported zero findings using ruby-advisory-db revision
  `cad74bbe` dated 2026-11-17. The repository configures all Brakeman checks and lists no
  advisory exclusions. [Brakeman settings](../../config/brakeman.yml) and
  [Bundler Audit settings](../../config/bundler-audit.yml).
- Rails `8.2.0.alpha` was pinned at `9ba8b1edeeacccb1ff5d2497432242eeddf48aed`.
  Release-version scanning gives limited evidence for this commit and for Git-sourced
  Propshaft and Flipper. Two Action Pack cases received a separate check. The pinned
  content-negotiation and rendering sources contained the upstream changes to the `Vary`
  header. The session restoration advisory concerns CacheStore, while Access configures
  CookieStore. Other Git-sourced code paths did not receive an exhaustive advisory-to-commit
  comparison. [Active risk record](../risk-management/risks/git-sourced-dependency-advisories.md),
  [lockfile](../../Gemfile.lock#L30), [session configuration](../../config/initializers/session_store.rb),
  [content-negotiation advisory](https://github.com/rails/rails/security/advisories/GHSA-r9jg-fmfx-2gv6)
  and [session-store advisory](https://github.com/rails/rails/security/advisories/GHSA-2586-8ghr-69fj).
- The reviewed pins included Ruby 4.0.9, Node 26.13.1, Bun 1.4.0 and Rack 3.1.23. At review
  time Ruby 4.0 was in normal maintenance, Node 26 was LTS and Rack 3.1 received security
  fixes. These are branch support observations. Checking all installed OS packages, tool
  binaries and deployed images for end of life was outside this review.
  [Ruby maintenance](https://www.ruby-lang.org/en/downloads/branches/),
  [Node release lines](https://nodejs.org/en/about/previous-releases) and
  [Rack support](https://github.com/rack/rack#version-support).

## Build and CI observations

The container asset stage installs from the frozen Bun lockfile. The Ruby build uses frozen
Bundler resolution, and the production runtime selects a non-root user. Upstream image tags,
package-manager bootstrap updates and tagged GitHub Actions remain inputs outside those
application lockfiles. No compromised upstream input was observed. If reproducibility becomes
a decision criterion, compare the inputs recorded by the actual build with the reviewed
lockfiles and image revision. [Container stages](../../Containerfile).

The main CI workflow grants read-only repository contents by default and sets job-specific
permissions for security reporting. It includes Brakeman, Gitleaks, Ruby and JavaScript
dependency audits. Separate workflows perform CodeQL and dependency review. Failure logs and
screenshots have their own confidentiality question. The audit inspected workflow definitions
and ran the local scans above. It did not inspect stored CI artifacts or observe a production
release. [Main CI](../../.github/workflows/ci.yml), [CodeQL](../../.github/workflows/codeql.yml),
[dependency review](../../.github/workflows/dependencyreview.yml) and
[diagnostic retention](2026-11-18-security-review-diagnostics-and-secrets.md).
