> **Current superseding decision — 2026-12-12:** Normal owner sign-in now uses the owner's real email address + password. Seller sign-in remains phone + password, and seller creation remains name + phone only without OTP. This supersedes earlier sections below that describe QR/store-locator-based owner login. The store UUID is an internal database identifier; after Auth sign-in, `get_my_account_context` binds the authenticated identity to its active owner profile and store. The manual provisioning SQL accepts the real owner email and stores it in `public.users.email`. The owner-bootstrap Edge Function remains disabled/test-only. Historical QR/locator work below is retained as history, not the current login contract.

# Owner Account, Authentication, Device Pairing and Recovery — Repair Record

**Branch:** `repair/verified-fixes`  
**Baseline commit:** `e9be65e` (Flutter scaffold upload)  
**Record status:** Historical repair record; current first-owner decision is manual provisioning
**Last reviewed:** 2026-12-02

> **Decision update (2026-12-02):** The first owner is created manually in Supabase
> Dashboard and linked to the store using
> `docs/OWNER_ACCOUNT_MANUAL_PROVISIONING.sql`. The authenticated
> `create_store_for_authenticated_user` RPC and the `owner-bootstrap` prototype
> are retired and must not be used. Sections below that describe those paths
> record earlier proposals and CI history; they are superseded by this decision.
> The hosted SQL execution and Dashboard behavior remain unapproved/unverified.

> This document is the working repair record for the owner account and device-access flow. It distinguishes verified repository facts, approved product decisions, proposed implementation work, and items that still require runtime verification. Recording a step does not mean it has been implemented or accepted.

## 1. Scope

Deliver one central owner account per store, usable across the owner's phone, tablet and Windows device, without asking the owner for a phone number or email address during normal sign-in. A newly added device identifies the store/account using a QR code or store code and authenticates with the owner's password. After successful pairing, daily sign-in on that device requires only the password. Password recovery must not depend on paid SMS/OTP.

The same work must preserve the existing owner/seller authorization boundaries, device credential lifecycle, synchronization rules, and the project's no-unapproved-persistent-database-change policy.

## 2. Approved product decisions

1. The owner uses one central account across the store's devices; it is not a separate local account on each device.
2. The login UI must not ask the owner for a phone number.
3. The owner must not need to supply an email address as a normal login identifier; any technical Auth identifier must be generated/managed internally if the selected Auth design supports it safely.
4. The owner authenticates with a password. No paid SMS or SMS OTP is to be introduced.
5. A new device uses a QR code or store code to identify the store/account, then the owner enters the password to authenticate and complete device registration.
6. Once paired, the device remembers the non-secret account locator and uses the password for subsequent sign-in. A device credential/token, if required by the synchronization contract, is stored only in platform-protected storage.
7. Password recovery is required and is intended to use a pre-generated recovery code, not SMS. The recovery mechanism must be designed so that the code is single-use/rotatable and cannot be used as a substitute for ordinary authentication.
8. `123456` is for initial testing only. It must not be hard-coded or accepted as the production owner password.
9. Prefer existing Supabase free-tier capabilities. Do not add a paid subscription, paid SMS provider, separate server, or other recurring paid service without the user's explicit approval.
10. Do not modify persistent local, staging, or production databases, Supabase Auth settings, or deploy migrations/functions without separate explicit approval.

## 3. Repository baseline and verified audit findings

### 3.1 Uploaded Flutter application

The Flutter scaffold is now present in this branch under `apps/atack_plus_app/`.

- `lib/main.dart` contains a visual login page only. Its current form still asks for **phone number + password**.
- The submit handler only displays a pending-authentication SnackBar; it does not authenticate.
- `test/widget_test.dart` contains four widget tests for the Arabic login UI, empty-field validation, pending-authentication feedback, and password visibility.
- `pubspec.yaml` currently depends on Flutter, `material_ui`, and `cupertino_icons`; it has no `supabase_flutter`, secure-storage, QR-scanning, or local-credential dependency.
- No Auth client, sign-in call, sign-up/provisioning call, recovery flow, QR pairing flow, or device-registration call is present in the uploaded Flutter source.
- The app's README is still the generated Flutter starter README; it does not document project-specific setup or Auth configuration.

**Evidence boundary:** the earlier local run reported four passing widget tests and a clean analyzer before this upload. This record has not independently rerun Flutter commands on the uploaded branch. The existing tests prove UI behavior only, not authentication or device pairing.

### 3.2 Existing SQL account model

In `docs/POSTGRES_SCHEMA_PHASE1_FIXED.sql`:

- `public.users.auth_user_id` is a unique link to Supabase Auth.
- `public.users.username` is NOT NULL and UNIQUE.
- `public.users.password_hash` is explicitly deprecated; credentials belong in Supabase Auth and must not be stored in this column.
- The first-store RPC `create_store_for_authenticated_user` requires an already authenticated `auth.uid()`, and requires store name, full name and username. It creates the store, application user and initial owner role in one database transaction. It does **not** create the Supabase Auth identity.
- Therefore the current first-store RPC is a post-Auth profile/store bootstrap step, not a complete owner account creation flow.

In `docs/ATACK_PLUS_PHASE3_USER_ACCOUNT_SECURITY.sql`:

- `create_store_user_profile` requires an authenticated caller with `users.manage`.
- It requires an existing Auth identity, username, full name and role.
- It inserts the application profile with `password_hash = NULL`, then delegates role assignment to `manage_store_user_role`.
- It does not create an Auth identity or set a password.

### 3.3 Existing authorization boundary

The Stage 7 report and Phase 1 repair plan state:

- The application role model is `owner` and `cashier` (the latter is the technical role key for seller).
- `manage_store_user_role` blocks owner-role delegation.
- The owner-created user profile path cannot create a second owner.
- First-store provisioning remains the special initial owner-creation path.
- These controls must remain intact. Device pairing must never create or grant an owner role by itself.

### 3.4 Existing Supabase configuration evidence

The repository's `supabase/config.toml` enables Auth and email Auth locally, with local email confirmations disabled. This is **local project configuration only**. It does not establish the effective settings of the user's hosted Supabase project. Hosted email confirmation, password policy, provider configuration, redirect settings, and deployed RPC/migration versions remain unverified.

### 3.5 Existing synchronization/device contract

Earlier Stage 4/Stage 8 project evidence describes server-side device registration, credential rotation and revocation, device-bound Pull/ACK, and the requirement to store raw device credentials only once and their hashes server-side. The Flutter client has not yet integrated that contract. Before implementation, the exact effective signatures, grants, actor checks, returned values and migration ordering must be re-read from the current branch migrations and tests; do not infer them from this summary alone.

## 4. Critical design constraints and unresolved technical decisions

### 4.1 Supabase Auth needs a technical identity

Supabase password sign-in is not a password-only lookup: it needs an Auth identity identifier as well as a password. The user's preference is that the identifier be hidden from the owner, not that the identity be absent.

A generated internal identifier (for example, a generated Auth email/username mapping) is a candidate, not yet an approved implementation. Before selecting it, verify the current Supabase Auth API behavior, uniqueness and lifecycle, hosted confirmation/provider settings, recovery limitations, and how the owner can sign in from a clean second device using only the store locator plus password. Do not assume that a synthetic email will work on the hosted project merely because local confirmations are disabled.

Never put a Supabase service-role key in Flutter, source control, build assets, logs, or local preferences.

### 4.2 QR/store code identifies; it does not authenticate

The QR/store code is an account/store locator, not proof of ownership and not a secret credential. The password must still be verified. The pairing operation must also register/approve the new device through the existing server-side device authorization contract. A copied QR/store code alone must never grant data access.

The exact QR payload must be minimal and versioned. Do not put passwords, recovery codes, raw device tokens, service-role keys, or other secrets in it.

### 4.3 Password recovery needs a trusted verification path

A recovery code cannot safely reset a Supabase Auth password by calling an administrative Auth API directly from Flutter. If the chosen flow requires privileged Auth Admin operations, they must run in a trusted server-side component (for example, an appropriately secured Supabase Edge Function) with secrets kept server-side, or use another supported recovery mechanism that is compatible with the user's no-SMS/no-email preference. Confirm free-tier/usage implications before adopting any new hosted component.

Recovery codes should be high-entropy, displayed once, stored server-side only as a verifier/hash, single-use, rate-limited, and rotated after successful recovery. The system must not store a plaintext password or a reusable recovery secret on the device.

### 4.4 Session and device credential are different

An Auth session proves the signed-in user. A device credential authorizes a registered device for synchronization. They are related but not interchangeable. Sign-out, password change, device revocation, credential rotation and account deactivation must have explicit, tested behavior.

## 5. Integrated execution sequence

This is one coordinated workstream, not a request for separate approvals for each file or test.

### A. Complete the readiness audit

1. Trace all Auth-related SQL/RPC definitions, migrations, grants, RLS policies and triggers on this branch.
2. Trace first-store provisioning and owner-role creation, including every caller and bootstrap restriction.
3. Trace seller creation, role assignment and deactivation to ensure no second-owner path is introduced.
4. Trace Stage 4 device registration, approval, rotation, revocation and credential storage contracts, including exact SQL function signatures and tests.
5. Inspect any Edge Functions or server-side code, repository secrets/config references, and CI workflows; identify whether a trusted Auth provisioning/recovery endpoint already exists.
6. Compare local Supabase config with the hosted configuration only through a safe, read-only review if access is available. Do not change hosted settings.
7. Check supported free-tier usage and dependencies before proposing any new service or recurring cost.
8. Produce one cross-layer contract map: Flutter screen/action → Auth operation → server RPC/function → database rows/authorization → device credential → expected error/retry behavior.

### B. Freeze the implementation contract

The integrated contract must define:

- First-store owner bootstrap and the trusted creation of the initial Auth identity.
- Internal Auth identifier generation and uniqueness.
- Owner sign-in on an already paired device.
- New-device store discovery via QR/store code followed by password authentication.
- Server-side device registration/approval and safe one-time delivery of any raw device token.
- Secure storage and restart behavior on Android and Windows.
- Password change, sign-out, account lock/rate limiting, device revocation and recovery-code rotation.
- Password recovery without SMS and without exposing privileged Auth operations to the client.
- Error handling for wrong store code, wrong password, disabled owner, unpaired/revoked device, offline state and expired/invalid recovery code.
- Data migration/backfill requirements, if any, with a fail-closed preflight.

### C. Implement in dependency order

1. Add automated contract tests for bootstrap, Auth identity mapping, owner uniqueness and authorization before changing the UI.
2. Implement the trusted initial-owner provisioning path without embedding privileged credentials in Flutter.
3. Implement password sign-in using the internal Auth identity mapping while keeping phone/email fields out of the owner UI.
4. Implement QR/store-code discovery and authenticated device pairing against the existing device lifecycle RPC contract.
5. Add platform-protected storage for session/device credentials and test app restart, sign-out and revocation on Android and Windows.
6. Implement recovery-code issuance, secure verifier storage, one-time recovery and rotation through a trusted server-side path.
7. Update Arabic UI and tests to cover the complete flow; keep seller account creation and owner-only role restrictions unchanged.
8. Add integration tests using disposable/local Supabase environments and real owner JWTs. Do not claim hosted/staging acceptance from local CI.

### D. Acceptance and closeout

The repair is not complete until evidence exists for:

- First owner can create the first store without entering phone/email/username in the UI.
- A second device can identify the correct store, authenticate with the owner password, and register exactly once.
- A QR/store code alone cannot authenticate or register a device.
- A paired device can sign in with the password without repeatedly entering the store code.
- Wrong password, wrong store, inactive account, revoked device and replayed pairing attempts fail safely.
- Owner role cannot be delegated or duplicated through seller creation or device pairing.
- Password and recovery secrets are never stored in plaintext or exposed in logs/client bundles.
- Recovery code works once, fails on reuse, and is rotated after use.
- Android and Windows secure storage survives restart and does not leak credentials.
- Auth session expiry, sign-out, password change and device revocation have defined and tested effects.
- Existing Stage 4 device credential and Stage 7 owner/seller security regressions remain green.
- Any required SQL migration is tested on disposable databases first; persistent DB/Auth changes remain separately gated by explicit approval.

## 6. Explicit non-goals and safety boundaries

- No paid SMS, paid OTP, or new recurring subscription.
- No service-role secret in Flutter or source control.
- No plaintext password or recovery code stored in the database/device.
- No second owner and no seller privilege escalation.
- No generic bypass of RLS or device registration checks.
- No persistent database migration, hosted Supabase Auth setting change, production deployment, merge to `main`, rebase, or force-push under this work record without the separate approvals already required by project policy.
- Do not mark Stage 8, Flutter, or hosted Auth acceptance complete based only on widget tests or disposable CI.

## 7. Work log

| Date | Step | Result |
|---|---|---|
| 2026-11-30 | Uploaded Flutter scaffold to `repair/verified-fixes` | Commit `e9be65e`; compare confirms branch is one commit ahead of `6e8b35e`, zero behind |
| 2026-11-30 | Read uploaded `main.dart`, `pubspec.yaml`, `widget_test.dart` | Login is UI-only; phone field remains; no Supabase/Auth/device/recovery integration or secure-storage dependency |
| 2026-11-30 | Read Phase 1 schema, Phase 3 account-security SQL, Stage 7 report and Phase 1 repair plan | Existing provisioning requires a pre-existing Auth identity; username remains required by current RPCs; owner-role delegation is blocked |
| 2026-11-30 | Read local Supabase config committed in repository | Local email Auth enabled and confirmations disabled; hosted settings not verified |
| 2026-11-30 | Implementation / database / hosted Auth changes | **NOT STARTED** |

## 8. Current status

**Audit status: PARTIAL — initial source and contract review recorded.**  
**Implementation status: NOT STARTED.**  
**Persistent database / hosted Auth changes: NOT PERFORMED.**

Next work: finish the readiness audit in Section 5A, especially the exact Stage 4 device RPC contract and any server-side Auth provisioning/recovery path, then update this document with the final contract and one integrated implementation checklist before editing application code.


## 9. Additional device-lifecycle audit — 2026-11-30

The exact current-branch device contract was inspected in:

- `docs/PHASE3_REPAIR_006_DEVICE_CREDENTIAL_BINDING.sql`
- `docs/PHASE3_REPAIR_007_SYNC_DELIVERY_ACK.sql`
- `docs/PHASE4_REPAIR_001_DEVICE_LIFECYCLE_CURSOR_INTEGRITY.sql`

Verified details:

1. `register_sync_device(UUID, TEXT, TEXT)` requires an authenticated caller and `sync.manage`; it verifies the target user is active and belongs to the caller's store.
2. It creates the device and its credential record, stores only the SHA-256 token hash, audits the registration, and returns the raw 64-hex device token once.
3. Device types are restricted to `PHONE`, `TABLET`, and `DESKTOP`. The registration call requires a device name and target application-user UUID.
4. `rotate_sync_device_credential(UUID)` requires `sync.manage`, rotates an active credential and returns the new raw token once. A revoked credential cannot be reactivated.
5. `revoke_sync_device(UUID)` requires `sync.manage`, revokes the token and records an audit event. Repeated revocation is idempotent.
6. Authenticated Pull and ACK are bound to both the signed-in Auth user and the registered device token. Pull returns a server-issued delivery ID; ACK must reference that delivery and device. The client must not use the retired tokenless authenticated RPC overloads.
7. Stage 4 adds same-store foreign-key checks between devices, users, credentials, cursors and delivery pages. The cursor is per-device and the online flag is telemetry only, not authorization.

**Important implication for first-device bootstrap:** the existing registration RPC is not an unauthenticated bootstrap endpoint. The initial owner must first have a valid Supabase Auth session and a provisioned owner profile with `sync.manage`, then register the first device through the same audited RPC. The bootstrap sequence must avoid a circular dependency and must never bypass Auth or the device lifecycle.

The repository directory listing shows `supabase/` currently contains only `config.toml`; no `supabase/functions/` or `supabase/migrations/` directory was present in the inspected branch. Therefore no existing in-repository Edge Function or migration deployment path was found in that directory. This does not rule out hosted functions/configuration outside the repository; hosted resources remain unverified.

### Updated work log

| Date | Step | Result |
|---|---|---|
| 2026-11-30 | Read D3.2 device credential and Pull/ACK SQL | Exact register/rotate/revoke signatures and authenticated device-bound Pull/ACK contract confirmed |
| 2026-11-30 | Read Stage 4 device lifecycle/cursor integrity migration | Same-store credential/user/device/cursor/delivery constraints confirmed; revocation is irreversible |
| 2026-11-30 | Enumerated `supabase/` on the branch | Only `config.toml` is present; no tracked Edge Functions or migrations directory found |

**Updated audit status: PARTIAL — account provisioning and device lifecycle contracts are now mapped at source level.** The remaining readiness work is to inspect the effective Auth provisioning/recovery options and the exact owner `sync.manage` grant path, then settle the bootstrap sequence without hosted changes.


## 10. Owner permission and first-device registration path — 2026-11-30

A targeted review of the Phase 1 role seed confirms that the `owner` role is assigned all permission rows inserted into `role_permissions`. The permission catalog includes `sync.manage`; the `cashier` seed is restricted to the listed seller permissions and does not receive `sync.manage`.

Combined with the inspected D3.2 RPC, the intended first-device sequence at the database-contract level is:

1. Create/authenticate the initial owner Auth identity through a trusted, still-to-be-designed bootstrap path.
2. Call `create_store_for_authenticated_user` with store name, full name and an internally generated unique username; this RPC creates the first store/profile and grants the initial `owner` role.
3. After that transaction succeeds and the owner has an authenticated session, call `register_sync_device(p_target_user_id, p_device_name, p_device_type)` with the new owner application-user UUID and the actual platform type.
4. Store the returned raw device token once in platform-protected storage. The database stores only its SHA-256 hash.
5. For a later device, authenticate the owner first, then register the new device using the same owner application-user UUID. The QR/store code is used only to resolve which account/store to authenticate against; it does not bypass the Auth session or `sync.manage` check.

**Remaining bootstrap concern:** the first owner Auth identity must be created before `create_store_for_authenticated_user` can run, but the repository currently has no tracked Supabase Edge Function or other in-repository Auth Admin provisioning endpoint. The client must not attempt to use the service-role key. A safe bootstrap mechanism therefore remains the main architecture decision to settle.

**Important qualification:** the owner permission seed is verified in the checked-in schema source. The exact permissions present in any already-hosted database still require read-only runtime verification before relying on them in deployment.

### Work log update

| Date | Step | Result |
|---|---|---|
| 2026-11-30 | Inspected Phase 1 owner/cashier permission seed | Source grants the owner all catalogued permissions including `sync.manage`; cashier receives a restricted subset |
| 2026-11-30 | Mapped first-store and first-device sequence | First Auth identity → first-store RPC → owner profile/role → authenticated device registration; Auth identity bootstrap remains unresolved |


## 11. Supabase Auth API and Free-plan feasibility review — 2026-11-30

Official Supabase documentation reviewed:

- Password sign-in accepts an email + password or phone + password; there is no password-only Auth sign-in input.
- `auth.admin.createUser()` and `auth.admin.updateUserById()` are server-only operations. Supabase explicitly warns never to expose the secret/service-role key in a browser/client.
- The Admin API supports creating a user with `email_confirm: true` and changing a user's password by Auth user UUID. These capabilities make a no-email-contact workflow technically possible, provided the internal Auth identity and trusted server boundary are designed correctly.
- Hosted projects default to requiring email confirmation unless configured otherwise; local config with confirmations disabled does not prove hosted behavior.
- Supabase currently lists 500,000 Edge Function invocations in the Free plan quota. The Free plan has no overage charge for this line item; this is a quota, not a promise of unlimited or permanent free usage. The Free project may also pause after one week of inactivity. Current pricing/limits must be rechecked at deployment time.

Official references:
- Password sign-in: https://supabase.com/docs/reference/javascript/auth-signinwithpassword
- Admin create user: https://supabase.com/docs/reference/javascript/auth-admin-createuser
- Admin update user: https://supabase.com/docs/reference/javascript/auth-admin-updateuserbyid
- Password guide and hosted email-confirmation behavior: https://supabase.com/docs/guides/auth/passwords
- Edge Function invocation quota: https://supabase.com/docs/guides/platform/manage-your-usage/edge-function-invocations
- Supabase billing / Free quotas: https://supabase.com/docs/guides/platform/billing-on-supabase

### Architecture recommendation for the implementation contract

**Recommended candidate, not yet deployed or runtime-validated:**

1. Generate an opaque, non-secret owner account locator during first-store setup. The QR/store code carries only a versioned locator (and, if needed, a checksum); it contains no password, recovery code, Auth secret, or device token.
2. Use a generated, non-contact internal email-shaped Auth identifier derived from a high-entropy account identifier. The owner never sees or enters it. The exact domain/format and Supabase acceptance must be verified in disposable Auth tests before adoption; do not assume arbitrary fake email domains are accepted.
3. A small Supabase Edge Function performs only privileged initial Auth user creation with `admin.createUser`, server-side secret storage, strict input validation, idempotency and abuse/rate controls. Set email confirmation explicitly through the Admin API rather than changing hosted Auth settings. The function must not create an owner profile or grant roles on arbitrary client claims.
4. Flutter signs in through the normal password Auth API using the internal identifier resolved from the QR/store locator. It then calls the existing authenticated first-store RPC to create the store/profile and initial owner role. The exact sequencing and cleanup behavior for partial failure must be covered by integration tests.
5. Additional devices scan the QR/store locator, resolve the same internal identifier, sign in with the owner password, then register through the existing `register_sync_device` RPC. The QR alone is never authentication.
6. Recovery uses a high-entropy one-time recovery code. A trusted Edge Function validates/reserves the code using a database transaction/RPC, calls `auth.admin.updateUserById` to set the new password, and finalizes consumption/rotation. It must prevent concurrent replay, rate-limit attempts, store only a verifier/hash, and never return or log the code after issuance.
7. Do not put the service-role/secret key in Flutter. Keep the server function small and inside the existing Supabase platform; no separate paid server is proposed. Stay within Free quotas and do not enable paid overages or upgrade the plan without explicit approval.

### Required proof before this candidate becomes the final contract

- Verify the synthetic internal email format is accepted by the current Supabase Auth version and does not trigger email delivery.
- Verify Admin-created confirmed users can sign in with password when hosted email confirmation is enabled, without changing hosted settings.
- Verify Edge Function secret availability and current project plan/quotas from the user's actual Supabase project; these account-specific facts are not accessible from the repository.
- Verify first-store RPC grants and the exact `p_store_name`, `p_full_name`, `p_username` signature in the target migration set.
- Test idempotency and rollback/cleanup if Auth user creation succeeds but store/profile bootstrap fails.
- Test recovery-code reservation, concurrent submissions, Auth password update failure, finalization retry and one-time rotation.
- Verify the user's existing Free project is active and that usage stays within quotas. No deployment or hosted setting change has been made.

### Updated status

The architecture now has a technically plausible low-cost candidate using the existing Supabase platform, but it is **not yet approved as a final implementation contract** and has not been tested against the hosted project. The unresolved hosted-plan/configuration checks and disposable Auth integration tests remain open. No code, SQL migration, Edge Function, hosted Auth setting, or persistent database has been changed by this review.


## 6. Deep audit update — 2026-11-30

This section records a second pass over the actual SQL definitions, regression scripts and CI workflow. It supersedes any earlier assumption that the device/Auth contract had already been fully traced.

### 6.1 Confirmed Supabase Auth API constraints

- Supabase password sign-in accepts an email + password or phone + password; there is no password-only sign-in identifier. The internal-identifier approach is therefore still a candidate, not a password-only Auth mode.
- Supabase documents `auth.admin.createUser` as server-only and supports explicitly confirming an email through the `email_confirm` attribute. This makes an internally generated email-shaped identifier technically plausible, but acceptance of the chosen synthetic domain, confirmation behavior and no-email-delivery behavior still require disposable integration tests against the selected Auth version.
- Edge Functions can read project secrets from the server environment. Secret keys bypass RLS and must never be placed in Flutter or client-visible files.
- Supabase Free currently lists 500,000 Edge Function invocations and project pausing after a week of low activity. Free is therefore a bounded option, not an uptime guarantee or a promise that all future use remains free. The actual project plan and usage remain unverified.

Official references reviewed:
- https://supabase.com/docs/reference/javascript/auth-signinwithpassword
- https://supabase.com/docs/reference/javascript/auth-admin-createuser
- https://supabase.com/docs/guides/functions/secrets
- https://supabase.com/docs/guides/functions/auth
- https://supabase.com/pricing
- https://supabase.com/docs/guides/platform/free-project-pausing

### 6.2 First-store bootstrap — important open ACL/test gap

The Phase 1 definition of `public.create_store_for_authenticated_user(p_store_name TEXT, p_full_name TEXT, p_username TEXT, p_email TEXT DEFAULT NULL, p_phone TEXT DEFAULT NULL)`:
- Requires `auth.uid()`.
- Rejects blank store name, full name or username.
- Rejects an Auth identity already linked to an application user.
- Creates the store, application user and initial `owner` role in one transaction.
- Does not create the Supabase Auth identity.
- Does not generate the internal username; the caller must supply it.

The Phase 3 security catalog hardening iterates over SECURITY DEFINER functions and revokes execution from PUBLIC and anon. In the directly inspected definition there is no adjacent explicit grant for `create_store_for_authenticated_user` to `authenticated`. The current Auth CI smoke script creates Auth users, then seeds store/user/role fixtures directly through privileged SQL; it does not call the first-store RPC. Therefore the current CI evidence does not prove that a normal authenticated client can execute first-store provisioning. **This is a release blocker until the final applied SQL catalog is queried in disposable Supabase and the intended ACL is explicitly tested.** Do not add a grant or alter SQL until the migration chain and effective ACL are fully reconciled.

The first-store path also needs a server-side-generated unique internal username so the owner never has to provide a username. Its generation must be collision-safe and transactional; do not derive it from a guessable sequential store number.

### 6.3 Existing user profile and owner boundary

- `create_store_user_profile(UUID,TEXT,TEXT,TEXT,TEXT,TEXT)` requires an authenticated caller with `users.manage`, an existing Auth user, a non-empty username/full name/role, and rejects an Auth identity already linked to an application profile.
- It creates a profile and delegates role assignment to `manage_store_user_role`; it is not an Auth user-creation API.
- `update_store_user_profile` updates safe profile fields and active status, not the linked Auth identity.
- Direct authenticated INSERT/UPDATE/DELETE/TRUNCATE on `public.users` is revoked.
- The regression test verifies a permitted owner can create a cashier profile, a seller cannot create users or alter the owner, direct user-table writes fail, and create/update operations are audited.
- The Stage 7 regression additionally checks that authenticated callers cannot grant owner role and that server-only security functions/tables have restricted ACLs.

### 6.4 Exact D3.2 device and delivery API contract

Verified in the SQL definitions and the D3.2 Auth smoke script:

- `register_sync_device(p_target_user_id UUID, p_device_name TEXT, p_device_type TEXT) RETURNS JSONB` requires an authenticated caller with `sync.manage`; target user must be active and in the same store; device type is one of `PHONE`, `TABLET`, `DESKTOP`. It returns a 64-hex device token once; only its SHA-256 hash is stored.
- `rotate_sync_device_credential(p_device_id UUID) RETURNS JSONB` requires `sync.manage`, rotates the credential version and returns the new raw token once. A revoked credential cannot be reactivated.
- `revoke_sync_device(p_device_id UUID) RETURNS BOOLEAN` requires `sync.manage` and is idempotent for an already revoked device.
- Pull is `get_unsynced_records_page(UUID, TEXT, TEXT, TEXT) RETURNS JSONB`; ACK is `acknowledge_sync_cursor(UUID, TEXT, TEXT, UUID, TEXT) RETURNS BOOLEAN`. Both require an authenticated session plus the registered device token. ACK uses the server-issued delivery UUID, not a client-invented cursor.
- The D3.2 smoke script exercises real Auth JWTs, device registration, Pull retry, fabricated/cross-device ACK rejection, credential rotation and revocation.
- Device credentials and Auth sessions remain separate secrets with different purposes; a QR code must not carry either.

### 6.5 CI coverage and missing server implementation

- `.github/workflows/supabase-auth-smoke.yml` starts a local Supabase stack and applies the SQL chain before running the Auth and D3.2 smoke scripts.
- The workflow explicitly excludes `edge-runtime` when starting Supabase. The repository tree contains `supabase/config.toml` but no `supabase/functions/` directory, and no existing Auth provisioning or recovery Edge Function was found in the inspected tree.
- The Auth smoke script currently signs up test users with ordinary email/password and seeds application owner/seller rows directly. It is not a test of generated internal identities, Admin API provisioning, first-store RPC execution, recovery codes, or new-device account discovery.
- The D3.2 smoke script proves the existing device RPC contract but not the end-to-end owner onboarding flow.

### 6.6 Updated implementation blockers and next order

1. Complete the full ACL/migration-chain inventory for `create_store_for_authenticated_user`; add a regression assertion for authenticated execution and denied anon execution only after the intended security model is confirmed.
2. Add a disposable local Auth integration test for server-created email-confirmed internal identities, password sign-in, duplicate/idempotent provisioning and cleanup after partial bootstrap failure.
3. Add the trusted Edge Function source and local function tests only after the bootstrap and recovery request contracts are fixed. The current CI excludes Edge Runtime, so CI must deliberately add a separate function-test step rather than silently assuming the current workflow covers it.
4. Implement recovery as a replay-safe state machine. A database reservation/consume transaction and Auth Admin password update cannot be assumed to be one atomic transaction; define retry and compensation behavior for failures between these operations.
5. Add tests for QR locator privacy, account enumeration, rate limits, disabled owner, wrong password, duplicate device pairing, lost response after one-time token issuance, and revoked/rotated credentials.
6. Only then integrate Flutter Auth, secure storage and QR pairing; keep the current UI behavior separate from the backend contract until those tests pass.

**Current status:** Audit remains PARTIAL. The exact D3.2 device contract is verified from source and regression coverage. First-owner Auth provisioning and recovery are NOT implemented. The first-store RPC ACL and its missing direct CI coverage are an explicit blocker. No SQL was executed on a persistent database; no hosted Auth setting or Edge Function was changed or deployed; no Flutter code was modified.


## 6.7 Correction after tracing the complete CI SQL application order

A follow-up read of the complete Phase 1 ACL block and the exact CI application sequence corrects the preliminary ACL concern in §6.2:

- Phase 1 explicitly executes:
  `REVOKE ALL ON FUNCTION public.create_store_for_authenticated_user(TEXT,TEXT,TEXT,TEXT,TEXT) FROM PUBLIC`
  followed by:
  `GRANT EXECUTE ON FUNCTION public.create_store_for_authenticated_user(TEXT,TEXT,TEXT,TEXT,TEXT) TO authenticated`.
- The later Phase 3 security-catalog hardening revokes from `PUBLIC, anon`, not from `authenticated`; therefore it preserves the explicit authenticated grant.
- The CI workflow applies Phase 1 before Phase 3 hardening, so the source migration order does not remove that grant.

**Corrected conclusion:** the repository's intended SQL ACL grants the first-store RPC to authenticated users. The earlier statement that the grant appeared missing was premature and is withdrawn. This is no longer identified as a source-level ACL blocker.

A separate coverage gap remains: the current Auth smoke workflow does not invoke `create_store_for_authenticated_user` using a real authenticated JWT and assert the resulting store/profile/owner role. The grant's effective behavior must be exercised by adding that call to the disposable local Supabase integration test. Do not change the grant itself unless the actual local test disproves the source-level contract.

No SQL or application code was changed as part of this correction.

## 11. CI verification after first-store bootstrap smoke coverage — 2026-11-30

The first-store provisioning regression was added to `tests/supabase-auth-smoke.sh`. It creates a disposable Supabase Auth identity, obtains its real access token, invokes `create_store_for_authenticated_user` through PostgREST, and verifies that the returned store and application-user profile are linked to that Auth identity, active, and assigned the initial owner role.

The first assertion implementation relied on psql variable interpolation inside a dollar-quoted PL/pgSQL body. That interpolation does not occur there. The test was corrected to pass values through session settings using `set_config()` and read them with `current_setting()` inside the assertion block.

**Verified CI evidence on commit `7f91a6bfc65c6df10791082189fa6065b0b74ef9`:**

- SQL migration smoke run [46397395617](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46397395617): completed / success. All migration and regression steps in the `postgres-migrations` job completed successfully, including Stage 7 owner/seller security and pricing regression, followed by the complete security-catalog regression.
- Supabase Auth integration smoke run [46397395650](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46397395650): completed / success. Local Supabase stack startup, SQL application, real Auth and PostgREST smoke test, D3.2 hardening application, and real-JWT D3.2 synchronization regression all completed successfully.
- The Auth smoke includes the authenticated first-store RPC call and verifies the created store/profile/owner-role linkage. This closes the specific CI coverage gap identified in §6.7.

**Evidence boundary:** these runs use disposable GitHub Actions Supabase infrastructure. They do not verify the user's hosted Supabase project, hosted Auth configuration, production data, or deployment behavior. No persistent database was modified, no hosted Auth setting or Edge Function was changed, and no Flutter Auth integration was performed.

### Updated status

- SQL migration and regression CI: **PASS** on the recorded commit.
- Existing Auth/PostgREST and D3.2 real-JWT integration CI: **PASS** on the recorded commit.
- First-store authenticated SQL bootstrap regression: **PASS** on the recorded commit.
- Internal Auth identifier provisioning, idempotent server-side bootstrap, recovery-code state machine, Edge Function runtime tests, and Flutter integration: **NOT IMPLEMENTED / NOT VERIFIED**.
- Hosted Supabase configuration and production acceptance: **NOT VERIFIED**.
- Overall owner account/device pairing work: **IN PROGRESS; not complete**.

### Next execution unit

Implement and test the trusted local owner-provisioning contract before Flutter integration. This must cover generated internal Auth identity creation, password sign-in from a clean client, idempotent retry behavior, and compensation/cleanup when profile/store bootstrap fails after Auth identity creation. Edge Runtime tests must run in a dedicated CI step because the current Auth workflow excludes `edge-runtime`. Recovery remains a separate tested state machine and must not be approximated by a direct client-side Auth Admin call.


## 12. Trusted owner bootstrap — second-pass design audit — 2026-11-30

### 12.1 Current branch and source facts

- Current inspected branch head: `a1e92054b6ae7e5245593f0eb4ad83c8d0066643`.
- The current Auth workflow still starts Supabase with `-x ... edge-runtime ...`; Edge Runtime is excluded.
- The current branch now contains `supabase/functions/owner-bootstrap/index.ts` and a corresponding [functions.owner-bootstrap] verify_jwt = false entry in supabase/config.toml; this is the prototype described in §12.6, not an approved production endpoint.
- `create_store_for_authenticated_user(TEXT,TEXT,TEXT,TEXT,TEXT)` is `SECURITY DEFINER`, uses `search_path = public, pg_temp`, requires `auth.uid()`, rejects an Auth UID already linked in `public.users`, inserts the store, inserts the owner profile with `password_hash = NULL`, and inserts the initial `owner` role in the same SQL transaction.
- The Phase 1 ACL explicitly revokes execution from PUBLIC and grants it to `authenticated`. The later security-catalog migration revokes PUBLIC and anon while preserving explicit authenticated/service-role grants.
- `public.users.auth_user_id` and `public.users.username` are independently UNIQUE. The first-store RPC has no idempotency key or result-replay contract. The `EXISTS` check is not a concurrency lock; the unique Auth UID constraint is the final duplicate guard, and a losing concurrent transaction rolls back its store/profile writes.
- The current smoke test proves the local Auth Admin API can create an email-confirmed internal identity, that the duplicate Auth identity is rejected, that password sign-in works, and that the authenticated first-store RPC works. It does not test the full operation through a trusted Edge Function, retry after a lost response, or compensation/reconciliation.

### 12.2 Selected first-owner provisioning contract

The first-owner operation is a public onboarding operation, not an authenticated owner action. It must therefore be implemented as a deliberately narrow Edge Function, not by placing an Admin key in Flutter.

Request fields:
- `idempotency_key`: client-generated UUID, generated once for the onboarding attempt and persisted locally until a definitive result.
- `store_name`: required, bounded length.
- `full_name`: required, bounded length.
- `password`: required, validated before any Auth operation.

The request must not accept a caller-supplied Auth email, phone number, application username, Auth UID, store ID, role, or device token. The backend generates the internal Auth email and unique application username.

The intended sequence is:

1. Validate method, content type, payload sizes and password policy. Reject malformed requests before calling Auth.
2. Hash the idempotency key and canonical non-secret request fields. Derive a deterministic internal email in the reserved `.invalid` domain from the idempotency hash. Generate a cryptographically random internal username.
3. Reserve the request in a server-only idempotency ledger. The ledger stores request hashes, internal identifier, generated username, non-secret store/profile fields, Auth UID, result IDs and state; it never stores the password, access/refresh tokens, or recovery code.
4. Create the Auth identity with the server-only Admin API and `email_confirm: true`. Supabase documents that Admin `createUser` is server-only and supports explicit email confirmation; this does not send a confirmation email. See the Supabase Auth Admin reference: https://supabase.com/docs/reference/javascript/auth-admin-createuser
5. Persist the Auth UID in the ledger. If the Admin request's response is lost, recover the identity by the deterministic internal email through a service-role-only database helper, rather than creating a second identity.
6. Sign in through the public/anon Auth client using the same password to obtain a real user session. The Edge Function keeps the password only in request memory and returns the resulting Auth session to the client only after successful provisioning.
7. Invoke the existing `create_store_for_authenticated_user` RPC with that user's access token. This preserves the existing `auth.uid()` and authenticated-role authorization path; do not replace it with an unrestricted service-role insert.
8. Verify the owner profile, owner role and store linkage. Persist the result and mark the ledger completed.
9. Return the store/app-user identifiers and Auth session. Do not return the internal email or username to the UI; do not log the session or credentials.

### 12.3 Retry and failure semantics

Auth Admin and PostgreSQL cannot participate in one atomic transaction. The ledger therefore acts as a recoverable state machine:

- `reserved`: request accepted; Auth identity may not exist yet.
- `auth_created`: Auth identity exists and its UID is attached to the ledger; store provisioning may be pending.
- `completed`: the linked active owner profile, store and owner role have been verified and their IDs recorded.

A retry with the same idempotency key and same non-secret request fields resumes the same request. Reusing the key with different store/profile fields is rejected. The owner must supply the same password for a retry while the Auth identity already exists; a different password must not silently overwrite it.

Crash-window handling:
- Auth creation succeeded but its response/UID persistence was lost: look up the deterministic internal Auth email, attach the existing Auth UID, then continue.
- Auth UID persisted but store RPC has not committed: sign in and invoke the existing RPC.
- Store RPC committed but ledger completion was lost: query by Auth UID and verify exactly the expected active owner mapping, then mark the ledger complete; do not create another store.
- Transient failure: retain the pending ledger state for retry. Do not delete an Auth identity automatically while the request may be recoverable.
- Permanent invalid request: reject before creating the Auth identity. Any future cleanup of abandoned pending identities must be a separately tested, auditable process; no unverified automatic deletion is allowed.

A unique Auth UID and unique generated username remain database backstops, not substitutes for the idempotency ledger. Rate limiting must apply to both new reservations and repeated attempts, use a keyed HMAC fingerprint rather than storing raw IP addresses, and avoid logging caller IPs or secrets. Supabase's Edge Function environment supports server-side secret variables; local and hosted secrets must be configured separately. See https://supabase.com/docs/guides/functions/secrets.

### 12.4 Local runtime and CI requirements

- The local Supabase stack must include Edge Runtime; the current `-x edge-runtime` exclusion must be removed for the dedicated owner-bootstrap integration job.
- Start the function using the Supabase CLI local function-serving path and a temporary environment file generated inside CI. Never commit local service-role values or the rate-limit HMAC secret.
- Test successful first-owner provisioning, same-key replay, mismatched-payload rejection, duplicate Auth prevention, retry after injected failure immediately after Auth creation, retry after store commit but before ledger completion, wrong password, malformed payload, and rate limiting.
- Assert that anon/authenticated roles cannot read or mutate the ledger or invoke its helper functions, while service_role can execute only the required helper API.
- Confirm the function returns no internal email/username and logs no password, raw session, service-role key, or recovery code.
- Supabase documents that `supabase start` includes the Edge Functions runtime and `supabase functions serve` serves the local function endpoint. See https://supabase.com/docs/guides/functions/development-environment.

### 12.5 Implementation status and safety boundary

The owner bootstrap ledger and SQL regression are committed and tested on disposable local PostgreSQL. The targeted ledger regression passed on commit `940677bf822b64f52f79a378649e8e92a5805f49`; the subsequent full SQL and Auth workflows also passed on commit `027ea3db772c7991c99cd193ebe45a878453a648`. The migration has not been applied to any persistent or hosted database. The Edge Function implementation and local runtime integration tests were added afterward; see §12.6 for the current pending CI state.

No hosted Supabase setting/function was changed or deployed. No Flutter Auth integration, recovery-code implementation, or device-pairing UI was started. The current branch remains `repair/verified-fixes`; no merge, rebase, or force-push was performed.

**Current status:** source-level design decision established; implementation remains incomplete. The next implementation gate is to review and test the draft ledger migration on disposable Supabase, implement the Edge Function and failure-injection tests, enable Edge Runtime in dedicated CI, and obtain green runs before moving to recovery or Flutter.


### 12.6 Edge Function implementation added — CI verification pending

The first implementation is now present at `supabase/functions/owner-bootstrap/index.ts` and configured in `supabase/config.toml` with JWT verification disabled because first-owner onboarding has no prior authenticated session. The function still requires the project's public anon API key and keeps the service-role key and HMAC rate-limit secret in its server environment only.

Implemented request/response behavior:
- POST JSON only; validates UUID idempotency key, store/full-name bounds and password length before any Auth call.
- Generates the reserved internal Auth email from the idempotency hash and a cryptographically random internal application username.
- Reserves/replays the request through the service-role-only ledger API; rejects a key reused with different store/profile data.
- Creates the Auth identity server-side with confirmed internal email; recovers the create-success/UID-not-attached crash window by looking up the deterministic email.
- Signs in through the anon Auth client with the submitted password, then calls the existing first-store RPC with the new owner's real JWT.
- Recovers the SQL-commit/ledger-completion crash window by looking up the existing owner mapping; completes the ledger only after verifying the owner role/profile/store mapping.
- Returns the Auth session and internal store/app-user IDs only after success. It does not return the internal email or generated username.
- No password, Auth session, service-role key, recovery code or raw IP is written to the ledger or logged. The password is only used in request memory and Auth calls.
- Uses a server-secret HMAC fingerprint for the IP-based rate-limit key. The limit is currently eight requests per fingerprint per rolling hour.
- Test-only failure injection is enabled only when `ATACK_TEST_MODE=true`; the dedicated CI job sets this, while production must leave it unset.

Added `tests/owner-bootstrap-edge-smoke.sh` and updated the Auth workflow to include Edge Runtime, serve this function locally with a temporary mode-0600 environment file, and test:
- Auth created but its UID not yet attached to the ledger, followed by retry/recovery.
- Successful provisioning and same-key replay with stable store/profile IDs.
- Different payload on the same idempotency key is rejected.
- Wrong password cannot retrieve a session.
- Store transaction committed but ledger completion interrupted, followed by retry/recovery.
- Exactly one Auth identity and one active owner-role profile remain for each tested request.

The function is not deployed to hosted Supabase. The workflow only uses disposable local Supabase resources and ephemeral CI secrets. CI for the current implementation is running on commit `026559dc447704105203020d894f1d71e8a1b0e1`; until both jobs finish successfully, this implementation is **draft / not accepted**.

Remaining acceptance checks after the first green run:
- Inspect the Edge Runtime logs and job output for compilation/runtime errors without exposing secrets.
- Verify the eight-per-hour limiter under concurrent requests and confirm the gateway-provided client-IP header behavior in the intended hosted deployment.
- Review whether public first-owner onboarding needs an additional owner-controlled enrollment gate before production exposure; IP throttling alone is not equivalent to proof of business ownership.
- Verify retry behavior and session issuance against the exact hosted Supabase Auth configuration in a separately approved staging acceptance step. No hosted deployment is authorized by this document.

## 13. User-approved first-owner creation decision — 2026-11-30

The user selected **Option 2: create the first owner account manually through the Supabase Dashboard**, rather than exposing a public first-owner enrollment endpoint.

This decision supersedes the public first-owner Edge Function proposal in §§11–12 as the selected product path. The owner-bootstrap Edge Function and its idempotency ledger remain repository artifacts from the tested prototype, but they are **not approved for deployment or public use**. A successful local CI run is not authorization to deploy them.

### Required manual provisioning contract (to be specified and tested before use)

1. An authorized project administrator creates the initial Supabase Auth identity manually in the Dashboard. No service-role key is placed in Flutter, source control, or user-facing configuration.
2. The Auth identity must be linked to exactly one ATACK PLUS store and one active application owner profile, with the initial `owner` role assigned only through the approved first-store provisioning path. The exact safe Dashboard/manual procedure, including how the owner can subsequently sign in without entering an email/phone and how the internal Auth identifier is resolved by the app, is **not yet finalized**.
3. The first device is registered only after the owner has a valid Auth session and owner profile, through the existing authenticated `register_sync_device` RPC. The QR/store locator is not an authentication factor.
4. The public `owner-bootstrap` endpoint must not be deployed or exposed. Before any future deployment of this repository's Supabase functions, the prototype must be explicitly disabled or removed through a separately reviewed code change; merely choosing manual provisioning does not automatically disable an already deployed function.
5. No hosted Auth settings, persistent database, or deployed function are changed by this decision. Any manual creation against the user's hosted project is a separate operation and requires the user's explicit instruction at the time.

### Open work before Flutter Auth integration

- Define a safe, repeatable administrator runbook for creating the Auth identity, store, owner profile and owner role without exposing privileged credentials.
- Resolve the no-email/no-phone daily login requirement: establish how a paired device maps its non-secret store/account locator to the correct internal Auth identity before password sign-in. The locator must not itself grant access.
- Decide how the internal Auth identifier is generated and recorded during manual setup, without making the owner type it during normal login.
- Add disposable-environment integration tests for the manual provisioning path, owner uniqueness, owner-role assignment, authenticated first-device registration and subsequent-device login.
- Explicitly disable the unused public bootstrap prototype in source before any deployment; do not silently leave a privileged public endpoint available.
- Keep recovery-code design and implementation separate; no recovery mechanism is implemented by this decision.

**Current status:** product choice approved; manual runbook and login-identifier mapping are not yet implemented or accepted. No hosted changes or Flutter Auth integration have been performed.


## 14. Manual owner provisioning — follow-up technical audit — 2026-11-30

This section advances the user-approved Dashboard option without authorizing any hosted action.

### 14.1 Verified constraints

- Supabase password sign-in requires an email/password or phone/password pair; there is no password-only Auth sign-in API. The owner-facing UI can hide the technical identifier, but the client must derive or resolve it before calling Auth.
- The existing three-argument create_store_for_authenticated_user(p_store_name, p_full_name, p_username) requires a real authenticated JWT. It creates the store, linked application user and initial owner role transactionally. Creating an Auth user in the Dashboard alone does not create these ATACK PLUS rows.
- The existing owner profile requires a unique non-null username, although the owner must not be asked to invent one. The provisioning process must generate it internally.
- The current local CI smoke already demonstrates that the local Supabase Auth version accepts an email-shaped identifier under auth.atack.invalid, explicitly confirmed by the Admin API, and permits password sign-in. This is local Admin API evidence only; it does not prove hosted Dashboard behavior or the user's hosted Auth configuration.
- Hosted Supabase email confirmation is enabled by default for new projects, and an unconfirmed email identity cannot sign in. The selected manual path must ensure the Dashboard-created identity is confirmed without sending an invitation or requiring the owner to receive email. Do not change hosted confirmation settings merely to make the flow work.
- The current branch still contains the public owner-bootstrap prototype and verify_jwt = false local function configuration. The user's manual-creation decision does not disable a previously deployed hosted function. No hosted deployment state has been checked.

### 14.2 Recommended locator-to-Auth mapping — candidate for disposable testing

To avoid a public account-lookup endpoint and prevent account enumeration, test this deterministic mapping:

- Generate a random UUIDv4 as the store's non-secret locator before creating the Auth identity.
- Internal Auth email candidate: owner-<lowercase-store-uuid>@auth.atack.invalid.
- Versioned QR payload contains only the store UUID (plus a format version/checksum if needed). It contains no Auth password, recovery code, session, device token or administrative secret.
- The Flutter client derives the internal email from the scanned/typed store UUID and calls the normal Supabase password sign-in API. It never displays or asks the owner to type the internal email.
- The UUID is only a locator. Knowing it must not grant a session, read access or device registration; the password and normal RLS/JWT checks remain mandatory.

This candidate removes the need for a public lookup function. It is not accepted until the exact email format is tested against the current local Auth stack and its hosted compatibility is separately verified. The reserved .invalid domain must not be assumed to work on every hosted configuration solely because local CI accepts it.

### 14.3 Proposed administrator runbook — not yet executable against hosted data

1. Generate and record a new random store UUIDv4. Treat it as a locator, not a password or credential.
2. Derive the internal Auth email using the exact format in §14.2.
3. In Supabase Dashboard > Authentication > Users, create a new user (not an invitation) with that internal email and an owner-selected strong initial password. Confirm that the user is marked as email-confirmed and that no email delivery is required. If the Dashboard cannot create and confirm such an identity without an invitation, stop; do not change hosted Auth settings or substitute a public bootstrap endpoint.
4. Record the resulting Auth UID. A separate, reviewed SQL Editor transaction must then create the store row using the preselected UUID, the linked public.users owner profile, an internally generated unique username, and the initial owner role. The transaction must verify the Auth UID/email/confirmation state, verify the owner role and sync.manage permission seed, reject any pre-existing or conflicting store/profile, and be safe to rerun only when the exact intended rows already exist.
5. The owner signs in using the store UUID/QR plus password. After the Auth session exists, the app verifies the linked active owner profile and registers the first device through register_sync_device; no direct client insert or device-token bypass is allowed.

The SQL Editor transaction is a privileged persistent-database write. It must first be authored and tested on disposable Supabase, and it must not be run against the user's hosted project without a separate explicit approval. Never use a fabricated auth.uid() claim in SQL Editor to impersonate the owner; either use the real authenticated RPC path or a deliberately reviewed admin-only transaction.

### 14.4 Required disposable tests before Flutter integration

- Create an internal identity with the proposed UUID-derived email, confirm it without email delivery, and sign in with password.
- Confirm a wrong password and a wrong/unknown locator produce no session and no profile/data access.
- Run the manual provisioning transaction and assert exactly one store, one linked active owner profile, one owner role, and sync.manage.
- Rerun the exact completed operation and assert no duplicate rows; alter one input and assert fail-closed behavior.
- Verify seller profile creation cannot create another owner and the owner role cannot be delegated.
- Register the first device using the real owner JWT; verify the token is returned once, only its hash is stored, and the same owner can authenticate on a second device using the same locator/password.
- Verify the QR/store locator alone cannot call protected RPCs or register a device.
- Keep all tests on disposable local Supabase. Do not run this procedure on hosted data as part of CI.

### 14.5 Prototype containment and current status

- owner-bootstrap remains a tested prototype artifact but is superseded by the user's manual first-owner decision. It must not be deployed or exposed. Before any future function deployment, make the source fail closed and remove/disable its public route through a separately reviewed code change; a source change does not disable a function already deployed to hosted Supabase.
- The local CI's successful prototype tests do not validate the manual Dashboard flow, the proposed UUID-derived mapping, the manual SQL transaction, or hosted Auth behavior.
- No SQL was executed on a persistent database. No hosted Auth setting was changed. No Edge Function was deployed or disabled remotely. No Flutter Auth integration was started.

**Status:** the manual approach is selected. The UUID-derived internal identifier and admin SQL provisioning transaction are recommended candidates awaiting disposable implementation tests, not yet accepted or deployed.


## 15. Manual owner provisioning implementation draft — 2026-11-30

The selected manual path now has a first executable SQL transaction and a disposable integration regression.

### 15.1 Added SQL runbook

New file: `docs/OWNER_ACCOUNT_MANUAL_PROVISIONING.sql`.

The transaction:
- Accepts the pre-generated store UUIDv4, corresponding internal Auth email, Auth UID, store name and owner full name.
- Requires the internal email to equal `owner-<store-uuid>@auth.atack.invalid`.
- Verifies that the Auth UID exists, its email matches, and `email_confirmed_at` is set.
- Verifies that the active `owner` role has the `sync.manage` permission.
- Creates the store, linked application owner profile, internally generated unique username and initial owner role atomically.
- Keeps `password_hash`, public email and phone fields NULL; credentials remain in Supabase Auth.
- Allows an exact rerun as a no-op and rejects conflicting/partial existing state for manual review.
- Does not call `auth.uid()`, impersonate a JWT, expose a service-role key, create Auth users, change Auth settings, or register devices.

The script uses transaction-local settings and must be executed as one complete batch in the Supabase SQL Editor. Before running there, replace each psql token (for example, `:'store_id'`) with the corresponding SQL-quoted literal; the unchanged file is intended for CI/psql. It is an administrative database write and is not approved for the hosted project yet.

### 15.2 Added disposable integration regression

New file: `tests/owner-manual-provisioning-smoke.sh`.

The Auth workflow now runs this test after applying the D3.2 device lifecycle SQL. It creates a disposable confirmed internal Auth identity through the local Admin API (Dashboard-equivalent Auth creation, not a test of the Dashboard UI), executes the exact SQL runbook, and checks:
- the expected Auth-to-store-to-owner-profile mapping and exactly one owner role;
- exact replay is a no-op and conflicting replay fails closed;
- password sign-in works using the locator-derived internal email;
- first-device registration succeeds only with the real owner JWT through `register_sync_device`;
- the returned device token matches the stored SHA-256 verifier, not a plaintext database value.

**Evidence boundary:** the new workflow run has not yet been inspected. A green local CI result will prove this script against disposable Supabase only. It will not prove that the hosted Dashboard's "Create new user" dialog confirms this synthetic address, nor will it authorize a hosted SQL run.

### 15.3 Remaining containment and acceptance work

- The old `owner-bootstrap` prototype remains in the repository and is still integration-tested only in disposable CI. Its handler now returns HTTP 410 unless both `ATACK_TEST_MODE=true` and `ATACK_ENABLE_OWNER_BOOTSTRAP_PROTOTYPE=true` are explicitly supplied; the CI workflow supplies both only through a temporary local env file. The local config still has `verify_jwt = false`, so the handler guard is the critical fail-closed control. This is not proof that a hosted function is deployed or disabled remotely; hosted deployment status remains unknown.
- After the new CI run, inspect the actual job result and any SQL/runtime failures before marking the manual SQL runbook accepted.
- The actual Dashboard "Create new user" action and its confirmed-email state remain unverified against the user's hosted project. Do not change hosted Auth settings to make it pass.
- No hosted SQL, Auth setting, function deployment, or Flutter Auth integration has been performed.

**Status:** manual SQL runbook and disposable regression added; acceptance pending CI. Hosted Dashboard behavior and all hosted configuration remain unverified.


## 16. Prototype fail-closed guard — 2026-11-30

The user-selected manual provisioning path is now reflected in the owner-bootstrap prototype source:

- `supabase/functions/owner-bootstrap/index.ts` returns HTTP 410 before reading credentials or invoking Auth/DB operations unless both `ATACK_TEST_MODE=true` and `ATACK_ENABLE_OWNER_BOOTSTRAP_PROTOTYPE=true` are present.
- The GitHub Actions workflow supplies both values only in its temporary local function environment so the legacy prototype regression can still run in disposable CI.
- The repository's local `verify_jwt = false` setting is retained for that test harness and is explicitly documented as prototype-only. The handler guard, not that setting, prevents normal runtime use.
- This source-level guard does not establish whether a function was previously deployed to the hosted Supabase project, and it cannot disable a hosted deployment. No hosted function was inspected, deployed, or changed.

**Status:** source default is fail-closed; prototype tests remain isolated to CI; hosted deployment state is unknown.


## 17. Owner locator enumeration guard and current acceptance evidence — 2026-11-30

The manual owner smoke test now verifies that a wrong password for a known owner and a correct-format locator for an unknown owner return the same public Auth error code/message. This prevents the client from distinguishing whether a store locator maps to an existing Auth identity. The test compares only the public error fields and never prints the response bodies.

### Verified CI evidence

- Commit: `f9d734cafaf5e97662ba76a25ae99d16cb85d932`
- SQL migration smoke: run `46431765236` — completed successfully.
- Supabase Auth integration smoke: run `46431764988` — completed successfully.
- The Auth job completed the manual first-owner provisioning regression and the D3.2 real Auth/PostgREST synchronization regression. The manual regression log explicitly reports success for exact replay, conflicting replay rejection, first/second-device locator/password sign-in, invalid credential/locator rejection, anonymous device-registration denial, and authenticated first-device registration.
- The new indistinguishable-error assertion is part of that same successful manual provisioning step.

### What is accepted at source/CI level

1. The selected first-owner path is manual Auth identity creation followed by the guarded SQL transaction; no public first-owner endpoint is needed.
2. The deterministic identifier `owner-<lowercase-store-uuid>@auth.atack.invalid` works in disposable local Supabase Auth.
3. The SQL transaction creates exactly one store, linked active owner profile and owner role with `sync.manage`; exact replay is a no-op and conflicting replay is rejected.
4. Locator plus password authenticates the same owner identity on a simulated second device. Locator-only registration is rejected.
5. First-device registration uses the real owner JWT and `register_sync_device`; the raw device token is returned to the caller and only its SHA-256 verifier is stored in the database.

### Remaining work — not yet accepted

- The QR JSON contract `{"v":1,"store_id":"<lowercase-store-uuid>"}` is documented but no Flutter QR scanner/parser exists. No real QR scan has been tested.
- The app has no Supabase Auth client, no device-registration client, and no Android/Windows secure-storage integration. The current login screen still asks for phone + password and is UI-only.
- No test yet proves the exact same error message on every hosted Supabase Auth version/configuration; CI evidence is from disposable local Supabase only.
- The Dashboard manual "Create user" flow with the synthetic `.invalid` email and confirmed-email state remains unverified on the hosted project.
- Hosted SQL, Auth settings and Edge Function deployment state remain untouched/unverified. The source-level fail-closed guard does not prove a previously deployed hosted function is disabled.
- Password recovery remains deferred by the user's instruction; it is not implemented and is not to be started unless requested.

**Current decision:** the backend owner provisioning and device lifecycle contract has passed its disposable CI regressions. Do not start Flutter Auth integration yet. The next bounded work is to implement and test the pure locator/QR contract, then select platform QR and secure-storage dependencies and validate their Android/Windows behavior before wiring Auth and device registration. No hosted operation is authorized by these CI results.


## 18. Pure Flutter store-locator contract — 2026-11-30

Implemented without adding plugins or connecting Auth:

- Added `apps/atack_plus_app/lib/src/owner_store_locator.dart`.
- The parser accepts only a JSON object with exactly `v` and `store_id`, integer version `1`, and a canonical lowercase RFC UUIDv4 (including valid variant bits).
- It rejects malformed JSON, unsupported versions, missing/extra fields, incorrect JSON types, uppercase IDs, UUIDv1 and invalid UUID variant bits.
- It derives `owner-<store-uuid>@auth.atack.invalid` locally. The locator remains a non-secret identifier; this code performs no Auth call, store lookup, session creation, device registration, or authorization.
- Added focused unit tests in `apps/atack_plus_app/test/owner_store_locator_test.dart`.
- Added `.github/workflows/flutter-owner-locator.yml` to run Dart formatting, Flutter analysis and all Flutter tests on the repair branch using Flutter 3.50.1 stable.

**Not implemented:** QR camera scanning/decoding, UI integration, Supabase Auth, device registration, session persistence and Android/Windows secure storage. No new package dependency was added. These remain separate work after the pure contract is verified in CI.


## 19. Pure locator CI acceptance — 2026-11-30

The three validation workflows triggered by the locator formatting correction have now completed successfully:

- Flutter owner-locator workflow, run `46435217283`: dependency installation, strict Dart formatting check, Flutter analysis, and all Flutter tests passed.
- PostgreSQL migration/regression workflow, run `46435217122`: all migration, security, accounting, inventory, synchronization, conflict-resolution, device-lifecycle, owner/seller, and regression steps in the job completed successfully.
- Supabase Auth integration workflow, run `46435217229`: local Supabase startup, real Auth/PostgREST integration smoke, manual first-owner provisioning regression, and D3.2 Auth/synchronization regression completed successfully.

These results establish disposable CI acceptance for the current source and test suite. They do not establish hosted Supabase configuration or deployment acceptance, and they do not test camera-based QR scanning or platform secure storage.

**Updated status:** the pure Dart locator contract is CI-verified. The next bounded implementation is platform QR scanning/decoding and secure-storage feasibility/testing for Android and Windows. Auth integration remains deferred until those platform capabilities are validated. No hosted database, Auth settings, or deployed functions were changed.


## 20. Flutter QR scanner and secure-storage implementation — 2026-11-30

### Added source and dependencies

- Added `flutter_zxing: ^4.0.0` for QR-only camera scanning using the same ZXing C++ decoder across Android and Windows.
- Added `camera_desktop: ^2.0.0` to provide desktop camera support, including Windows Media Foundation.
- Added `flutter_secure_storage: ^11.2.0` for platform-protected storage.
- Added `lib/src/owner_store_qr_scanner.dart`. It opens a QR-only scanner, rejects malformed or non-ATACK store payloads while the scanner remains open, and returns only a validated `OwnerStoreLocator`. It does not authenticate, resolve accounts, or register devices.
- Added `lib/src/owner_device_secure_storage.dart`. It validates and stores the store UUID, device UUID and 64-character device token as one versioned record under one secure-storage key. It rejects malformed/corrupted data and clears only this app-specific entry.
- Added unit tests for credential round-trip, missing data, malformed tokens, corrupted storage, and scoped clearing. Tightened the QR parser to reject non-integer version values such as JSON `1.0`.
- Android manifest now declares camera permission and disables Android Auto Backup to avoid restoring encrypted preferences without the corresponding Keystore key.

### Security and platform boundaries

- The store QR remains a non-secret locator; it contains no password, Auth session, recovery code or device token.
- The raw device token is never written to SQLite, ordinary preferences, QR content or logs by this storage layer.
- Android's plugin default uses RSA-OAEP key wrapping and AES-GCM, with Android Keystore-backed protection. The plugin requires Android API 23 or newer.
- Windows support uses the plugin's Windows implementation and requires the C++ ATL components from Visual Studio Build Tools. The user's current Windows development environment was previously noted as lacking Visual Studio Build Tools, so a local Windows build will require that prerequisite.
- `flutter_zxing` 4.0 requires Flutter 3.41 or newer; the project's CI SDK is Flutter 3.50.1. Windows camera scanning uses the additional `camera_desktop` implementation. Package metadata and platform notes: https://pub.dev/packages/flutter_zxing, https://pub.dev/packages/camera_desktop, https://pub.dev/packages/flutter_secure_storage.

### CI acceptance still pending

The Flutter workflow now checks formatting, analysis and unit tests, and has separate Android debug APK and Windows debug application build jobs. These jobs have been queued for the current branch revision and must complete successfully before platform build compatibility is accepted.

**Not yet verified:** actual camera permission prompts and QR decoding on a physical Android device; Windows camera enumeration/preview/QR decoding on the user's PC; real Android Keystore and Windows DPAPI write/read across app restarts. Unit tests use the plugin's in-memory test implementation and do not prove native storage behavior.

**Not implemented:** login UI wiring, Supabase Auth, first/next-device registration, session persistence, or recovery. No hosted database/Auth/function changes were made.

## 11. Consolidated source audit — first owner, Auth, sellers, devices and recovery (2026-12-01)

**Audit outcome:** the manual Supabase Dashboard path is the selected candidate for creating the first owner. This is a source-level decision only. No hosted Auth user, SQL batch, setting, function, or database was changed. Implementation remains NOT STARTED.

### 11.1 Manual first-owner path — selected candidate

The current files `OWNER_ACCOUNT_MANUAL_PROVISIONING_RUNBOOK.md`, `OWNER_ACCOUNT_MANUAL_PROVISIONING.sql`, and `tests/owner-manual-provisioning-smoke.sh` describe one coherent sequence:

1. Generate a fresh lowercase UUIDv4 store locator.
2. Derive `owner-<store-uuid>@auth.atack.invalid`.
3. Create a new confirmed Auth user in Dashboard (not an invitation) with a strong password.
4. Record the Auth UID, then run the complete reviewed SQL transaction with the five matching values.
5. The SQL checks the UUIDv4 format, exact email-to-locator mapping, Auth identity existence and confirmation, active owner role and `sync.manage`; it creates store/profile/owner role in one transaction. Exact replay is a no-op; partial/conflicting state fails closed.
6. Authenticate with the derived internal email and password; only then register the first device through authenticated `register_sync_device`.

The disposable regression script exercises the equivalent Auth Admin API operation, SQL transaction, exact replay, conflict rejection, password sign-in from a second-device simulation, wrong-password/unknown-locator rejection, anonymous device-registration denial, and authenticated first-device registration. **It does not exercise the Supabase Dashboard UI.** Therefore the hosted Dashboard's acceptance of `.invalid`, ability to create a confirmed user without invitation, and actual `email_confirmed_at` result remain unverified. The runbook's stop conditions remain mandatory. Do not proceed to hosted SQL until those checks are confirmed and the persistent-write approval is given.

### 11.2 Automated bootstrap is not the selected production path

The alternate `supabase/functions/owner-bootstrap/index.ts` is explicitly guarded: it returns HTTP 410 unless both `ATACK_TEST_MODE=true` and `ATACK_ENABLE_OWNER_BOOTSTRAP_PROTOTYPE=true`. Its configuration sets `verify_jwt=false`, so those test-only gates are security-critical. The function uses the service-role key server-side, an idempotency ledger, a keyed IP fingerprint and rate limiting, and returns a password-authenticated session. The ledger functions are granted to `service_role`, not `anon` or `authenticated`.

This alternate design uses a different identifier contract from the manual path: the Edge Function hashes a UUID idempotency key to a 64-hex suffix for the internal email, while the manual path uses the UUIDv4 locator directly as the email suffix. The bootstrap ledger enforces the 64-hex format. These are distinct contracts and must not be mixed. The Edge Function is retained for disposable CI only; do not deploy, enable, or expose it as part of the manual setup.

### 11.3 Flutter source correction and current state

The earlier §3.1 inventory is superseded where it stated that secure-storage and QR dependencies were absent. Current `pubspec.yaml` includes `flutter_secure_storage`, `flutter_zxing`, and `camera_desktop`; helper code exists for parsing/encoding a versioned UUIDv4 store locator and storing a validated device credential. Unit tests cover locator parsing and mocked secure-storage read/write behavior.

However, `supabase_flutter` is absent; `main.dart` still presents phone + password and its submit handler only displays a pending-auth message. There is no integrated Supabase Auth client, password sign-in, actual QR-to-login flow, device-registration call, or recovery UI. Mock storage tests do not prove Android Keystore or Windows native persistence. The Flutter app's successful initial emulator launch proves only build/install/startup, not authentication or data access.

### 11.4 Device registration contract

The current `PHASE3_REPAIR_006_DEVICE_CREDENTIAL_BINDING.sql` defines `register_sync_device(UUID,TEXT,TEXT)`. It requires a Supabase-authenticated caller with `sync.manage`, verifies that the target application user is active and in the caller's store, limits device type to PHONE/TABLET/DESKTOP, writes an audit record, stores only the SHA-256 token hash, and returns the raw token once. Rotation requires `sync.manage`; revocation is audited and irreversible. The Stage 4 migration makes device/user/store references explicit and states that `is_online` is telemetry, not authorization.

Consequently, the first device must be registered only after the owner Auth identity and owner profile exist and the owner has a valid session. A QR locator alone cannot register a device. The app must persist the raw device token only through platform-protected storage and must never log it.

### 11.5 Seller creation remains a separate missing server-side step

The existing `create_store_user_profile` RPC accepts an already-existing `auth.users` identity and then creates the application profile/role. It does not create a Supabase Auth identity or set a password. Therefore it cannot, by itself, implement the agreed owner workflow of creating a seller using only name and phone number. A trusted server-side Auth-user creation flow and a safe first-password/credential-delivery contract are still required; do not expose service-role credentials in Flutter and do not add paid SMS/OTP. The role-management SQL prevents a seller from granting the owner role; the technical role key `cashier` currently represents the seller role in the database.

**Status note (2026-12-02):** the local source now includes the `create-seller-account` Edge Function, seller-provisioning migration, and protected client-side pending-request storage. Client storage tests pass locally, but Auth/Edge integration has not yet been run in this environment. This does not establish hosted readiness.

### 11.6 Recovery and hosted configuration

Recovery-code issuance, verification, one-time consumption, rotation, and privileged Auth password reset are not implemented. The repository contains no completed recovery path. Local `supabase/config.toml` has email confirmations disabled, but this is not evidence of hosted project settings. Hosted provider/confirmation/password settings and the behavior of the Dashboard remain unverified.

### 11.7 Readiness decision and remaining sequence

- **Selected:** manual Dashboard creation for the first owner, followed by the guarded SQL transaction.
- **Not selected for production:** the test-only automated `owner-bootstrap` prototype.
- **Verified in source/tests:** manual SQL invariants and replay behavior; owner device-registration authorization contract; locator validation and secure-storage helper tests.
- **Not verified:** hosted Dashboard behavior, hosted Auth settings, hosted SQL execution, real QR scan, native secure-storage behavior on Android/Windows, actual Flutter Auth integration, seller Auth identity provisioning, and recovery.
- **Not performed:** no hosted account creation, no hosted SQL execution, no Auth-setting change, no function deployment, no persistent database mutation.

The next implementation package must remain one integrated boundary: (1) verify the hosted Dashboard preconditions read-only; (2) settle the seller Auth provisioning path; (3) design and test recovery without SMS; (4) wire Auth, owner login, QR pairing and device registration; (5) verify native secure storage on Android and Windows; and (6) run disposable-Supabase integration tests plus existing owner/seller and device regressions. Only after that package is reviewed should any hosted SQL or Auth changes be separately authorized.

## 12. Seller phone identity and temporary-password decisions — 2026-12-01

The owner has confirmed that a seller's phone number must be **globally unique across ATACK PLUS stores**, not merely unique within one store. The implementation must compare a canonical normalized phone value so formatting differences cannot create duplicate identities. The canonicalization/accepted-input contract must be specified and tested before schema or login changes; do not silently assume that raw display strings are unique.

The owner has also confirmed the agreed credential behavior:

- The owner creates a seller using the seller's name and phone number only; no SMS/OTP is sent.
- A trusted server-side function derives a strong temporary password using a server-only HMAC secret and creates the Supabase Auth identity. The deterministic derivation lets an exact retry recover the same credential; the service-role key must never be shipped to Flutter.
- The temporary password is returned to the authorized owner on creation and may be returned again only for an exact retry bound to that same owner, store and request. It must not be stored or logged in plaintext.
- Changing the temporary password is **optional**. A seller may sign in, sell, and synchronize without changing it. No forced-change flag, first-login gate, or sync restriction may be introduced.
- A later voluntary password-change path may be provided in account settings. Password recovery remains a separate unimplemented contract and must not be improvised.

Before sending a seller-provisioning request, the client stores the idempotency key and the original owner, store, name and normalized-phone values in platform-protected storage; it never stores the temporary password. An exact retry is allowed only for the same authenticated owner, store and original payload. A different payload using the same key is rejected, and another identity must not receive the original result. The client keeps the pending request until the owner confirms receipt, then removes it. These guarantees require local Auth/Edge integration tests before being treated as verified.

The local Edge request parser accepts only `idempotency_key`, `full_name` and `phone`, and enforces an 8 KiB body limit while reading the stream. Its service-independent tests run with `node --experimental-strip-types --test tests/seller-provisioning-edge.test.mjs`; they do not replace Auth/RPC integration tests.

This is an accepted product requirement, not evidence that seller provisioning or phone-based login has been implemented or tested. No hosted database, Auth configuration, or Edge Function was changed by recording this decision.

## 13. Canonical phone-number contract — 2026-12-01

The owner approved Algeria (+213) as the default country only when a number is entered in national format. The canonical representation is E.164:

- Algerian national form: exactly 10 digits beginning with 0; remove the leading 0 and prefix +213 (example: 0550 123 456 becomes +213550123456).
- International form: accept + followed by a valid E.164 digit sequence, or 00 followed by the same international sequence.
- Ignore common display separators (spaces, parentheses, hyphens, periods).
- Reject ambiguous national input without the leading 0, extensions, letters, and malformed/out-of-range E.164 values.
- Enforce uniqueness globally across all stores on the canonical value, not on the display phone string.

A source migration and regression script have been added:
- `docs/ATACK_PLUS_PHONE_IDENTITY_GLOBAL_UNIQUENESS.sql`
- `tests/phone-identity-global-uniqueness-regression.sql`

The migration performs a preflight and fails closed if existing non-empty phone values are invalid or if canonical duplicates already exist. It does not silently rewrite invalid numbers, delete accounts, or resolve collisions automatically. The user-facing display value remains in `users.phone`; `users.phone_normalized` is the canonical identity key. The migration and test have **not yet been executed** against a disposable database, so this is source work only. No hosted database was changed.

## 14. Hosted migrations applied; seller function remains undeployed — 2026-12-04

This status supersedes earlier statements in §§11 and 13 that no hosted SQL or
persistent database change had been performed. It does not supersede their
remaining Auth, account, recovery, client, or deployment gates.

- Supabase CLI 3.4.0 was authenticated and linked to `ATACK-PLUS`
  (`nstfwjvvdpzppkpnatfj`, `production`); the local linked reference matched.
- Before applying, `supabase migration list --linked` showed all 42 local
  migrations as absent from the remote migration history. After explicit
  approval, `supabase db push --linked --yes` applied all 42 in timestamp order.
  The post-push migration list confirmed **42/42** remote versions match the
  canonical local chain. The first push attempt was refused by the CLI consent
  guard and reported no migration changes; the retry used `--yes` only after
  separate confirmation.
- No Edge Function was deployed, no production secret or Auth setting was
  changed, and no owner or seller account was created.
- `create-seller-account` source, local JWT verification configuration, and
  disposable-CI integration coverage already exist. The prior successful Auth
  workflow is accepted evidence for that disposable environment; it is not
  hosted-function acceptance. No source change or repeat test was needed in
  this update.
- The §13 note about the phone-identity migration and regression not yet being
  tested is a 2026-12-01 snapshot. The canonical phone-identity migration and
  regression were subsequently covered by the successful disposable CI run;
  that does not mean the separate SQL document under `docs/` was run directly.
- Production backup and isolated restore remain **unverified**. The earlier
  Supabase CLI 3.4.0 `db dump --dry-run` was not an archive: its default schema
  export excluded Auth and Storage, and the separate `--data-only` mode was not
  executed. Do not mark backup readiness complete.

Before deploying `create-seller-account`, the remaining gates are: establish a
verified, appropriately scoped backup and isolated restore; securely configure
`SELLER_TEMP_PASSWORD_SECRET` (minimum 32 cryptographically random characters)
without putting it in the repository or client; and obtain separate approval
for configuring production secrets and deploying only this function. Do not
deploy `owner-bootstrap` or enable its prototype flags. Hosted Dashboard/Auth
behavior, production function behavior, account provisioning, recovery, and
native client acceptance remain open.
