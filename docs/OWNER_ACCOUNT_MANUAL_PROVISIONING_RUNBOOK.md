# ATACK PLUS — Manual First-Owner Provisioning Runbook

**Status:** operational draft; disposable CI verified, hosted Dashboard behavior not yet verified  
**Branch:** `repair/verified-fixes`  
**Applies to:** the first owner of a new ATACK PLUS store only

> This document is a controlled procedure for a future approved setup. Do not execute its SQL against the hosted project until a separate explicit approval is given. Never paste service-role keys, passwords, recovery codes, or device tokens into GitHub, chat, source files, or logs.

## 1. What this procedure establishes

- One Supabase Auth identity for the store owner.
- One ATACK PLUS store linked to that Auth identity.
- One active application profile with the `owner` role.
- The owner permission set, including `sync.manage`.
- A non-secret store locator that can be encoded in a QR code.
- No phone number or real email address is required from the owner for normal sign-in.

The Supabase Auth email is a technical identifier only. The owner must never need to type or remember it.

## 2. Before creating the Auth user

1. Sign in to the correct Supabase project Dashboard using an authorized project-admin account.
2. Confirm the project reference and environment (never confuse production with a test project).
3. Generate a fresh random UUIDv4 for the store locator using a trusted local UUID generator. Do not use a sequential ID, a guessed value, or a UUID copied from another store.
4. Derive the internal Auth identifier exactly as:

   `owner-<lowercase-store-uuid>@auth.atack.invalid`

5. Record the locator and derived identifier in the controlled setup record for this store. The locator is not a password, but should not be published unnecessarily. Do not store the owner's password in that record.

## 3. Create the Auth identity in Dashboard

1. Open **Authentication → Users → Add user → Create new user**. Do not choose **Send invitation**.
2. Enter the derived internal Auth email.
3. Set a strong initial password chosen securely with the owner.
4. If the dialog offers **Auto Confirm User**, enable it. The manual SQL procedure requires `email_confirmed_at` to be non-NULL.
5. Create the user and record the resulting Auth user UUID (UID).
6. Verify in the user details that the identity is confirmed.

**Stop conditions:** If the Dashboard rejects the `.invalid` address, does not expose a way to create a confirmed user without an invitation, sends an email, or does not show the identity as confirmed, stop. Do not disable hosted email confirmation, invent another domain, or use the old public bootstrap prototype as a workaround. Record the exact behavior for review.

The current disposable CI proves the local Auth Admin API accepts the candidate address and a confirmed identity can sign in. It does not prove the hosted Dashboard dialog behaves identically.

## 4. Provision the ATACK PLUS store and owner profile

1. Open the reviewed file `docs/OWNER_ACCOUNT_MANUAL_PROVISIONING.sql`.
2. Prepare the five exact values:
   - `store_id`: the UUIDv4 locator generated in step 2.
   - `auth_user_id`: the Auth UID returned by Dashboard.
   - `internal_email`: the derived internal identifier.
   - `store_name`: the intended store name.
   - `full_name`: the owner's display name.
3. In a copy of the SQL script, replace each psql token (for example, `:'store_id'`) with the corresponding SQL-quoted literal. Do not alter the validation logic.
4. Have the complete batch reviewed against the intended project and values before execution.
5. Execute the entire transaction as one batch in SQL Editor only after separate explicit approval for this persistent database write.
6. Confirm the transaction completed and the expected store/profile/role were created. If it reports a conflict or partial state, stop for manual review; do not delete rows or retry with altered identifiers.

The script checks the Auth UID/email/confirmation, verifies the owner role and `sync.manage`, creates the store/profile/role atomically, and treats an exact completed replay as a no-op. Do not run two provisioning batches for the same store concurrently.

## 5. QR locator contract

The proposed QR payload is versioned and contains only the store locator:

```json
{"v":1,"store_id":"<lowercase-store-uuid>"}
```

- The QR code does not contain an email, password, recovery code, Auth session, device token, or administrative secret.
- The app derives the technical Auth email from the UUID using the fixed format in §2.
- The UUID only identifies the account. It does not authenticate the owner or authorize access.
- A copied QR code must never grant a session, read store data, register a device, or bypass RLS.
- The app must reject unsupported versions, malformed UUIDs, and non-v4 UUIDs before attempting sign-in.

The Flutter source parses this payload and accepts it in the owner login form. The widget test uses a fake authentication gateway; it does not verify a camera scan or a real Supabase sign-in.

## 6. First login and device registration

1. On a new device, the owner scans the store QR (or enters the store locator) and enters the password.
2. The app derives the internal Auth email and calls the ordinary Supabase password sign-in API. It must not use a service-role key.
3. After receiving a valid Auth session, the app must verify that the authenticated identity maps to exactly one active owner profile in the selected store and that the expected owner role is present.
4. The app registers the device through the existing authenticated `register_sync_device` RPC using the owner application-user UUID and the platform type (`PHONE`, `TABLET`, or `DESKTOP`).
5. Store the returned raw device token once in platform-protected storage. The server stores only its SHA-256 hash. Never put the token in QR, logs, analytics, or ordinary preferences.
6. On a previously paired device, retain the non-secret store locator and use the password for subsequent sign-in. Revoke a device server-side if it is lost.

A valid Auth session and owner profile are prerequisites to device registration. The QR locator alone is never sufficient.

## 7. Recovery and failure handling

Recovery-code issuance, verification, password reset and rotation are not implemented yet. Do not improvise a manual code format or store a plaintext recovery code in the database.

The implementation must use a trusted server-side operation for Supabase Auth password administration; it must not expose the service-role key to Flutter. The recovery code must be high entropy, shown once, stored only as a verifier/hash, single-use, rate-limited, and replaced after successful use. Concurrent replay and crashes between Auth password update and code consumption must be handled by an idempotent state machine. A lost recovery code must require a separately controlled project-admin recovery process.

## 8. Current verification boundary

The latest GitHub Actions runs verified on commit
`3cc7c07eee1fd7eb8aaaaaa640d6daaf03fdf836` passed:

- [SQL migration smoke test, run 47138087557](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/47138087557), including the canonical PostgreSQL migration chain, security/RBAC, business, device and Push/Outbox regressions.
- [Supabase Auth integration smoke test, run 47138087820](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/47138087820), including manual owner provisioning and owner-managed seller provisioning against disposable local Supabase.

These are disposable CI environments; they do not establish the hosted project's configuration or migration state.

- Owner-to-store/profile/role invariants, exact replay and conflicting replay rejection.
- Password sign-in derived from the locator on a simulated second device.
- Rejection of incorrect password and unknown locator.
- Authenticated first-device registration and one-time raw device token/hash storage assertion.
- The existing D3.2 Auth/PostgREST synchronization regression.

These tests use disposable local Supabase resources. They do not prove hosted Dashboard UI behavior, hosted Auth settings, hosted SQL execution, a real QR scan, recovery, Flutter sign-in, or production device storage.

## 9. Explicitly not authorized by this runbook

- Running `OWNER_ACCOUNT_MANUAL_PROVISIONING.sql` on the hosted project.
- Changing hosted Auth provider/confirmation settings.
- Deploying or enabling `owner-bootstrap`.
- Publishing or exposing the old public bootstrap prototype.
- Deploying any Edge Function or changing project secrets.
- Starting Flutter Auth integration before the recovery and device-pairing contracts pass their tests.
