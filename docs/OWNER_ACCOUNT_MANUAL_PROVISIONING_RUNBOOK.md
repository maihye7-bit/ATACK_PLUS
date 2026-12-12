# ATACK PLUS — Manual first-owner provisioning runbook

**Current contract:** owner email + password; seller phone + password. No SMS OTP is used for seller creation or login.

## 1. Identity and authorization model

- The owner signs in with the real email address registered in Supabase Auth and the owner's password.
- The same normalized email is stored on the linked row in `public.users.email`.
- The owner’s store is **not** supplied by the login form and is not derived from a QR code. After password sign-in, the app calls `get_my_account_context`; the server resolves the active application user, role and `store_id` from `auth.uid()`.
- A user is accepted by the owner UI only when the returned server context has the active `owner` role.
- Sellers continue to sign in with their phone number and password. The owner creates seller accounts by entering the seller's name and phone number only. Seller OTP is not part of this flow.

## 2. Create the first owner Auth identity

1. Generate a fresh random lowercase UUIDv4 for the new store's database `store_id`. This is an internal database identifier, not a login name, QR locator, password or authorization token.
2. In Supabase Dashboard → Authentication → Users, create a new user (not an invitation) using the owner's **real email address** and a strong initial password.
3. If the Dashboard offers **Auto Confirm User**, enable it for this controlled first-owner setup. The provisioning SQL requires `email_confirmed_at` to be non-NULL. Do not change hosted Auth confirmation settings to make the script pass.
4. Record the resulting Auth user UUID. Do not put the password in the SQL script, logs, repository or setup record.
5. If the Dashboard cannot create a confirmed user without sending an invitation or requiring an email/OTP interaction, stop and record the exact behavior. Do not substitute the old synthetic `.invalid` email or enable the test-only owner bootstrap function.

## 3. Run the provisioning transaction

Use `docs/OWNER_ACCOUNT_MANUAL_PROVISIONING.sql` in the Supabase SQL Editor as one batch. Replace the psql tokens with SQL-quoted values:

- `store_id`: the UUIDv4 generated in §2.
- `auth_user_id`: the Auth user UUID returned by the Dashboard.
- `owner_email`: the owner's real email address, normalized to lowercase.
- `store_name`: the store display name.
- `full_name`: the owner's display name.

The transaction verifies that the Auth identity exists, its email matches and is confirmed, the email is not linked to another application user, and the active owner role has `sync.manage`. It creates the store, owner profile and owner role atomically. An exact completed replay is a no-op; partial or conflicting state fails closed. Do not run concurrent provisioning batches for the same store.

## 4. First login and device registration

1. Open ATACK PLUS and choose **مالك**.
2. Enter the same real email and password used for the Auth identity.
3. The app signs in through Supabase password Auth, then calls `get_my_account_context`. The app must not send a client-selected `store_id` to establish ownership.
4. Confirm the returned `user_id`, `store_id` and `role_id = owner` before showing the owner dashboard.
5. Register the device only after the authenticated owner context exists, through the authenticated `register_sync_device` RPC. Store the returned raw device token only in platform-protected storage; never place it in SQLite, QR data, logs or ordinary preferences.
6. On another device, the owner uses the same email and password. The server again resolves the store from the authenticated user identity.

A QR/store locator alone is not part of owner login and must never create a session, reveal store data or register a device.

## 5. Seller account flow

- The owner creates a seller by entering the seller's name and phone number.
- The server creates the seller Auth identity and application profile through the authenticated `create-seller-account` Edge Function.
- The seller signs in with phone + password. The phone is normalized and mapped to the server-managed Auth identity.
- Do not add SMS OTP or require a seller email address.

## 6. Stop conditions and recovery limitations

Stop if the Auth email differs from the requested owner email, the Auth identity is unconfirmed, an email is already linked to another application profile, more than one owner profile exists for the store, `get_my_account_context` returns a different store/role, or device registration fails.

Password recovery is a separate unfinished feature. Do not assume that email login means recovery is implemented; do not add paid SMS/OTP as a workaround.

## 7. Verification and scope

Run `tests/owner-manual-provisioning-smoke.sh` against disposable local Supabase resources. It verifies actual-email password sign-in, server-side owner/store context, exact and conflicting provisioning replay, wrong-password/unknown-email rejection, anonymous device-registration denial, authenticated device registration, and the unchanged seller phone/password flow.

These tests do not prove the hosted Dashboard UI, hosted Auth configuration, hosted SQL execution, physical Android/Windows secure storage, or production readiness. This runbook is not authorization to execute SQL, change Auth settings, deploy functions, or modify Production.
