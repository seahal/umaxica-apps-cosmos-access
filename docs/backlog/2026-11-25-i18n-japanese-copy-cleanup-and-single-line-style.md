# Clean Up Japanese I18n Copy and Standardize on Single-Line Style

Status: proposed (blocked on region-free and browser-locale alignment across Access, Cockpit, and Press). Owner: Access.

## Problem

An audit of `config/locales/ja.yml` (1,651 leaf keys, matching `config/locales/en.yml`) found
widespread copy quality defects, inconsistent terminology, and multi-sentence prose where concise
UI copy is expected:

- **Trailing periods and multi-sentence prose**: 438 leaf keys end with a Japanese full stop
  (`。`), and 175 keys span two or more sentences (including 54 live keys with trailing `。` and
  30 live multi-sentence keys). Punctuation is inconsistent even across sibling namespaces
  (for example `sign.app.authentication.operation_unavailable` without `。` vs.
  `sign.org.authentication.operation_unavailable` with `。`).
- **Placeholder, casual, or all-hiragana strings** (original Japanese quoted from
  `config/locales/ja.yml` as localization evidence):
  - `hello`: `やぁ、せかい`
  - `sign.{app,org}.authentication.telephone.new.description`: `このきのうはまだじっそうされていません`
  - `views.sign.app.settings.outs.edit.confirm_label`: `ろぐあうとしますか？`
  - `views.sign.{app,org}.settings.secret_credentials.new.confirm_*saved_label`: `わたしはしーくれっとをほぞんしました`
  - `sign.{app,org}.in.bulletins.show.body`: `mfa をおんにしてください。重要な規約の変更があります、承諾しますか？`
  - `sign.{app,org}.in.bulletins.timeout`: `timeout しました`
  - `session_limit.totp_limit_reached` / `sign.app.settings.totps.limit_reached`: `2件以上は登録できないです`
- **Typos, awkward translations, and leaked internal identifiers** (original Japanese quoted as
  localization evidence):
  - Typo (`退下` instead of `退会`) in `privacy_erasure.withdrawal_separate` and
    `withdrawal_ceremony_reentry.generic_message`.
  - Unnatural or unclear phrasing such as `禁止された振る舞いです`
    (`sign.shared.sign_out.forbidden_description`), `ブリテン` (`sign.*.in.bulletins.show.title`),
    `サイン へようこそ` (`sign.org.root.title`), `セッション容量がまだいっぱいです`
    (`visa.app.sign.in.limitations.capacity_still_full`), `片付け状態参照`
    (`activerecord.attributes.client_sign_up_flow.cleanup_status`), and `セッションが昇格しました`
    (`session_limit.promoted`).
  - Internal implementation details exposed in user-facing copy: `SecureRandom::BASE32_ALPHABET`
    (`activerecord.errors.models.{operator,staff}.attributes.public_id.invalid_format`),
    `TRUSTED_ORIGINS` (`errors.{,messages.}webauthn.origin_not_trusted`), and
    `無効な認証インテントです` (`errors.social_auth.invalid_intent`).
- **Untranslated English and mixed-language strings**: table headers (`Expires`, `Method`,
  `Scope`, `Status`) under `sign.{app,org}.{step_up,verification}.index.table`, mixed labels such
  as `SecretでSign in`, `staff の ID を入力`, `email/passkey/totp を登録してください`, and
  `org の退会は self-service では実行できません`.
- **Terminology drift**: mixed use of `ログイン`/`サインイン`/`Sign in`, `もどる`/`戻る`,
  `削除`/`抹消`, `段階的認証`/`ステップアップ認証`/`追加認証`/`再認証`/`検証`, and
  `リカバリーコード`/`復旧コード`/`リカバリーパスコード`.
- **Leftover keys and parameters from split domains and retired surfaces**: both
  `config/locales/ja.yml` and `config/locales/en.yml` still carry namespaces and parameters
  belonging to other split applications or retired surfaces (for example `com` surface entries such
  as `controllers.sign.com_verification_base.*`, `seed.roles.*`, `privacy_erasure.*`,
  `reproduce_issue.*`, `test_data.*`, `scripts.*`, non-Access `activerecord.attributes.*` such as
  `agent`/`bureau`/`company`/`enterprise`/`individual`/`org_document_tagger`, and retired settings
  screens).
- **Harness, docs, and gem configuration drift**:
  - `AGENTS.md`, `docs/architecture/i18n.md`, `adr/i18n-explicit-translation-keys.md`, and relevant
    `.agents/harnesses/rules/` entries need to be reviewed and updated to reflect the region-free
    locale contract, the single-line Japanese copy standard, and removal of retired surface
    references (such as `com` and legacy regional bundles).
  - Gem and linter configuration in `Gemfile` (`rubocop-i18n`, `i18n-tasks`),
    `config/i18n-tasks.yml` (`base_locale`, `search.strict`, unused-key handling),
    `.rubocop.yml` (`I18n/*`, `Rails/I18n*`), and `config/initializers/locale.rb` (`default_locale`,
    `available_locales`, `fallbacks`) should be reviewed together with the cleanup.

## Desired Style

- Japanese UI messages must be concise, natural, single-line statements without a trailing full
  stop (`。`), for example `この振る舞いは禁止されています` (original Japanese example).
- Replace unclear, placeholder, casual, or internal-jargon copy with plain user-facing wording.
- Unify recurring terms (sign-in/sign-out, back/continue, recovery codes, step-up verification)
  across `app` and `org` surfaces.
- Remove leftover keys and unused parameters that belong to split-out domains or retired surfaces
  (coordinated with `docs/backlog/2026-10-25-i18n-unused-keys.md`).
- Keep `config/locales/ja.yml` and `config/locales/en.yml` in strict key parity and aligned in
  meaning.

## Dependency

Defer implementation until the region-free and browser-locale (`ja` / `en` via `Accept-Language`)
migration across Access, Cockpit, and Press is decided and completed, so copy cleanup, leftover-key
removal, harness updates, and gem/config review run once against the final locale contract.

## Acceptance

- All retained user-facing Japanese keys in `config/locales/ja.yml` follow the single-line,
  no-trailing-`。` convention (with explicit exceptions documented if long-form email/legal body
  copy requires punctuation).
- All placeholder, all-hiragana, typo, untranslated-English, and internal-identifier strings are
  corrected, and leftover keys/parameters from split-out domains or retired surfaces are removed
  from both `ja.yml` and `en.yml`.
- Terminology is consistent across `app` and `org` namespaces.
- `AGENTS.md`, `.agents/harnesses/rules/`, `docs/architecture/i18n.md`, `config/i18n-tasks.yml`,
  `.rubocop.yml`, `Gemfile` (i18n gems), and `config/initializers/locale.rb` are reviewed and
  aligned with the final i18n contract.
- Locale parity (`i18n-tasks missing`, locale bundle integrity tests), `bin/rubocop`, and affected
  view/controller tests pass.

## Related

- `docs/architecture/i18n.md`
- `adr/i18n-explicit-translation-keys.md`
- `docs/backlog/2026-10-25-i18n-unused-keys.md`
