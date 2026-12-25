# Changelog

## [5.0.0](https://github.com/furedea/reusable-workflows/compare/v4.1.1...v5.0.0) (2026-12-25)


### ⚠ BREAKING CHANGES

* **review-gate:** publish block reason via commit status and step summary ([#63](https://github.com/furedea/reusable-workflows/issues/63))

### Features

* **review-gate:** publish block reason via commit status and step summary ([#63](https://github.com/furedea/reusable-workflows/issues/63)) ([fa1614e](https://github.com/furedea/reusable-workflows/commit/fa1614e23b04dc61d3fa860a5420b3cbf97cc5ec))

## [4.1.1](https://github.com/furedea/reusable-workflows/compare/v4.1.0...v4.1.1) (2026-12-22)


### Bug Fixes

* **review-gate:** sync pull_request checks, default approver, and pin CLI v0.7.1 ([#61](https://github.com/furedea/reusable-workflows/issues/61)) ([b5c598c](https://github.com/furedea/reusable-workflows/commit/b5c598c494dbc497f9aaf1ac67ed3233087027ae))

## [4.1.0](https://github.com/furedea/reusable-workflows/compare/v4.0.1...v4.1.0) (2026-12-22)


### Features

* **auto-merge:** download verified static gh-auto-merge release binary ([#58](https://github.com/furedea/reusable-workflows/issues/58)) ([25d20c2](https://github.com/furedea/reusable-workflows/commit/25d20c21b2add96a8f575658ec4e0ec5cc161e22))

## [4.0.1](https://github.com/furedea/reusable-workflows/compare/v4.0.0...v4.0.1) (2026-12-21)


### Bug Fixes

* **auto-merge:** restrict allowed PR types to docs, test, and renovate ([#56](https://github.com/furedea/reusable-workflows/issues/56)) ([9f80f75](https://github.com/furedea/reusable-workflows/commit/9f80f75e00154db87de547e316e3c335648d4841))

## [4.0.0](https://github.com/furedea/reusable-workflows/compare/v3.3.0...v4.0.0) (2026-12-20)


### ⚠ BREAKING CHANGES

* retire the base-test workflow ([#53](https://github.com/furedea/reusable-workflows/issues/53))

### Features

* add shared review-gate and auto-merge workflows ([#55](https://github.com/furedea/reusable-workflows/issues/55)) ([ec0790e](https://github.com/furedea/reusable-workflows/commit/ec0790ef0187b91f53c9980ef1bd219eb7d30a01))
* retire the base-test workflow ([#53](https://github.com/furedea/reusable-workflows/issues/53)) ([77f1e38](https://github.com/furedea/reusable-workflows/commit/77f1e38acea152b4f185dcbb748dabb2ccf3d598))

## [3.3.0](https://github.com/furedea/reusable-workflows/compare/v3.2.0...v3.3.0) (2026-12-19)


### Features

* **claude-review:** run review on Fable 5.2 at medium effort ([#51](https://github.com/furedea/reusable-workflows/issues/51)) ([6f47457](https://github.com/furedea/reusable-workflows/commit/6f47457f4de473b9575f4e7a65de9b475d1cc3c7))

## [3.2.0](https://github.com/furedea/reusable-workflows/compare/v3.1.0...v3.2.0) (2026-12-18)


### Features

* **base-tests:** run the tests of the base commit against a pull request ([#48](https://github.com/furedea/reusable-workflows/issues/48)) ([63cbbba](https://github.com/furedea/reusable-workflows/commit/63cbbba3556f028dec0e52b35006219b72eaab66))

## [3.1.0](https://github.com/furedea/reusable-workflows/compare/v3.0.0...v3.1.0) (2026-12-10)


### Features

* add mutation-full.yml and mutation-diff.yml for mutation testing ([#43](https://github.com/furedea/reusable-workflows/issues/43)) ([3f73231](https://github.com/furedea/reusable-workflows/commit/3f7323127e9ba32f6f0431f37471e7a79db1d435))

## [3.0.0](https://github.com/furedea/reusable-workflows/compare/v2.0.0...v3.0.0) (2026-12-09)


### ⚠ BREAKING CHANGES

* drop nix-lint.yml and narrow gha-lint.yml to gha-audit.yml ([#41](https://github.com/furedea/reusable-workflows/issues/41))

### Features

* drop nix-lint.yml and narrow gha-lint.yml to gha-audit.yml ([#41](https://github.com/furedea/reusable-workflows/issues/41)) ([88a305a](https://github.com/furedea/reusable-workflows/commit/88a305a9d61b85f586a9957d11f60a64c05fbf4c))

## [2.0.0](https://github.com/furedea/reusable-workflows/compare/v1.6.0...v2.0.0) (2026-12-02)


### ⚠ BREAKING CHANGES

* **adr-lint:** reject a non-canonical adr-dir instead of normalizing it ([#39](https://github.com/furedea/reusable-workflows/issues/39))
* **adr-lint:** check ADR files in shell instead of adr-check ([#37](https://github.com/furedea/reusable-workflows/issues/37))

### Features

* **adr-lint:** check ADR files in shell instead of adr-check ([#37](https://github.com/furedea/reusable-workflows/issues/37)) ([9dc6a04](https://github.com/furedea/reusable-workflows/commit/9dc6a04d65c0949462d22fefe944ee1a819a710e))


### Code Refactoring

* **adr-lint:** reject a non-canonical adr-dir instead of normalizing it ([#39](https://github.com/furedea/reusable-workflows/issues/39)) ([60f069a](https://github.com/furedea/reusable-workflows/commit/60f069ae79fc6a3b96f3bfa6277844bec0548a59))

## [1.6.0](https://github.com/furedea/reusable-workflows/compare/v1.5.0...v1.6.0) (2026-11-17)


### Features

* **adr-lint:** check MADR headings on new ADRs ([#35](https://github.com/furedea/reusable-workflows/issues/35)) ([de5695a](https://github.com/furedea/reusable-workflows/commit/de5695a8dad421257cde7fccb26739255732c241))

## [1.5.0](https://github.com/furedea/reusable-workflows/compare/v1.4.0...v1.5.0) (2026-11-17)


### Features

* add reusable ADR lint workflow ([#33](https://github.com/furedea/reusable-workflows/issues/33)) ([780a0d1](https://github.com/furedea/reusable-workflows/commit/780a0d15fbb726a47df9119cff9bd9f3b2a5d59b))
* add reusable ast-grep workflow ([#32](https://github.com/furedea/reusable-workflows/issues/32)) ([6cc24c4](https://github.com/furedea/reusable-workflows/commit/6cc24c420db49f814f67c8bcec91867d6816e4f4))
* **review:** leave Codex and Claude findings to required_review_thread_resolution ([#31](https://github.com/furedea/reusable-workflows/issues/31)) ([7e660f7](https://github.com/furedea/reusable-workflows/commit/7e660f751fff9bddc27e361f21d6c6e12f9b6b92))

## [1.4.0](https://github.com/furedea/reusable-workflows/compare/v1.3.0...v1.4.0) (2026-11-12)


### Features

* **claude-review:** run the review on Sonnet at high effort instead of Opus at medium effort ([#27](https://github.com/furedea/reusable-workflows/issues/27)) ([f34643e](https://github.com/furedea/reusable-workflows/commit/f34643e623f278e755ec41841320184a108da7a0))

## [1.3.0](https://github.com/furedea/reusable-workflows/compare/v1.2.0...v1.3.0) (2026-11-09)


### Features

* **nix-setup:** add a composite action that installs Nix and caches the store ([#24](https://github.com/furedea/reusable-workflows/issues/24)) ([f446f69](https://github.com/furedea/reusable-workflows/commit/f446f69befc8beb9b4883baf1431a0ca7152b27a))

## [1.2.0](https://github.com/furedea/reusable-workflows/compare/v1.1.0...v1.2.0) (2026-11-09)


### Features

* **release:** add shared release-pr and release-publish workflows ([#20](https://github.com/furedea/reusable-workflows/issues/20)) ([5f7ab9f](https://github.com/furedea/reusable-workflows/commit/5f7ab9fd5fd9d8789146de4a39338980ff94d39b))

## [1.1.0](https://github.com/furedea/reusable-workflows/compare/v1.0.0...v1.1.0) (2026-11-08)


### Features

* **gha-lint:** remove the workflow-template-dir input and pin every tool version ([ecff542](https://github.com/furedea/reusable-workflows/commit/ecff542d1b8e9a1fac1c2e81335ae42afbc6f2a6))

## 1.0.0 (2026-11-08)


### Bug Fixes

* **claude-review:** keep the caller job green when the review is skipped ([#5](https://github.com/furedea/reusable-workflows/issues/5)) ([fc0cba9](https://github.com/furedea/reusable-workflows/commit/fc0cba95e88e0cdad9837bf8212d324f3cad50a5))
