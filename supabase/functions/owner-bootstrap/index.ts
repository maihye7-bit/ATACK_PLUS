import { createClient } from "npm:@supabase/supabase-js@2";

type Reservation = {
  state: "reserved" | "auth_created" | "completed";
  internal_email: string;
  generated_username: string;
  store_name: string;
  full_name: string;
  auth_user_id: string | null;
  store_id: string | null;
  app_user_id: string | null;
};

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "apikey, content-type, x-atack-test-failpoint",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

async function sha256(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

async function hmac256(secret: string, value: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(value));
  return Array.from(new Uint8Array(signature), (b) => b.toString(16).padStart(2, "0")).join("");
}

function requestIp(req: Request): string {
  // Only a keyed fingerprint is persisted; raw addresses are never logged/stored.
  const forwarded = req.headers.get("x-forwarded-for");
  if (forwarded) return forwarded.split(",")[0].trim().slice(0, 80);
  return req.headers.get("cf-connecting-ip")?.slice(0, 80) ?? "unknown";
}

function clientOptions() {
  return {
    auth: {
      persistSession: false,
      autoRefreshToken: false,
      detectSessionInUrl: false,
    },
  };
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  // This onboarding prototype is retained only for disposable CI regression.
  // It must remain unavailable in every normal/local/hosted runtime by default.
  if (Deno.env.get("ATACK_TEST_MODE") !== "true" ||
      Deno.env.get("ATACK_ENABLE_OWNER_BOOTSTRAP_PROTOTYPE") !== "true") {
    return json(410, { error: "not_available" });
  }
  if (req.method !== "POST") return json(405, { error: "method_not_allowed" });
  if (!req.headers.get("content-type")?.toLowerCase().startsWith("application/json")) {
    return json(415, { error: "application_json_required" });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const rateLimitSecret = Deno.env.get("OWNER_BOOTSTRAP_RATE_LIMIT_SECRET");
  if (!supabaseUrl || !anonKey || !serviceRoleKey || !rateLimitSecret || rateLimitSecret.length < 32) {
    return json(503, { error: "bootstrap_unavailable" });
  }
  if (req.headers.get("apikey") !== anonKey) return json(401, { error: "unauthorized" });

  const declaredLength = Number(req.headers.get("content-length") ?? "0");
  if (declaredLength > 8192) return json(413, { error: "request_too_large" });

  let input: Record<string, unknown>;
  try {
    input = await req.json();
  } catch {
    return json(400, { error: "invalid_request" });
  }
  if (!input || typeof input !== "object" || Array.isArray(input)) {
    return json(400, { error: "invalid_request" });
  }

  const idempotencyKey = typeof input.idempotency_key === "string" ? input.idempotency_key.toLowerCase() : "";
  const storeName = typeof input.store_name === "string" ? input.store_name.trim() : "";
  const fullName = typeof input.full_name === "string" ? input.full_name.trim() : "";
  const password = typeof input.password === "string" ? input.password : "";

  if (
    !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(idempotencyKey) ||
    storeName.length < 2 || storeName.length > 120 ||
    fullName.length < 2 || fullName.length > 120 ||
    password.length < 10 || password.length > 128
  ) {
    return json(400, { error: "invalid_request" });
  }

  const idempotencyHash = await sha256(idempotencyKey);
  // Password is deliberately excluded: retries must authenticate with the same
  // password, but it is never persisted in the idempotency ledger.
  const requestHash = await sha256(JSON.stringify({ store_name: storeName, full_name: fullName }));
  const internalEmail = `owner-${idempotencyHash}@auth.atack.invalid`;
  const generatedUsername = `owner_${crypto.randomUUID().replaceAll("-", "")}`;
  const ipFingerprint = await hmac256(rateLimitSecret, requestIp(req));

  const admin = createClient(supabaseUrl, serviceRoleKey, clientOptions());
  const anon = createClient(supabaseUrl, anonKey, clientOptions());

  try {
    const { data: reserved, error: reserveError } = await admin.rpc("reserve_owner_bootstrap", {
      p_idempotency_hash: idempotencyHash,
      p_request_hash: requestHash,
      p_internal_email: internalEmail,
      p_generated_username: generatedUsername,
      p_store_name: storeName,
      p_full_name: fullName,
      p_ip_fingerprint: ipFingerprint,
    });
    if (reserveError) {
      const message = reserveError.message ?? "";
      if (message.includes("OWNER_BOOTSTRAP_RATE_LIMITED")) return json(429, { error: "rate_limited" });
      if (message.includes("OWNER_BOOTSTRAP_IDEMPOTENCY_MISMATCH")) {
        return json(409, { error: "idempotency_key_reused_with_different_request" });
      }
      return json(503, { error: "bootstrap_unavailable" });
    }

    const reservationData = reserved as Partial<Reservation> | null;
    const requiredReservationStrings = [
      "internal_email",
      "generated_username",
      "store_name",
      "full_name",
    ] as const;
    const missingReservationFields = !reservationData
      ? [...requiredReservationStrings]
      : requiredReservationStrings.filter((field) =>
          typeof reservationData[field] !== "string" ||
          !(reservationData[field] as string).trim()
        );
    if (missingReservationFields.length > 0) {
      return json(503, {
        error: "bootstrap_unavailable",
        ...(Deno.env.get("ATACK_TEST_MODE") === "true"
          ? { diagnostic: "reservation_payload_incomplete", missing_fields: missingReservationFields }
          : {}),
      });
    }
    const reservation = reservationData as Reservation;
    let authUserId = reservation.auth_user_id;

    if (!authUserId) {
      const { data: created, error: createError } = await admin.auth.admin.createUser({
        email: reservation.internal_email,
        password,
        email_confirm: true,
      });

      if (created.user) {
        authUserId = created.user.id;
        if (
          Deno.env.get("ATACK_TEST_MODE") === "true" &&
          req.headers.get("x-atack-test-failpoint") === "after_auth_create"
        ) {
          return json(503, { error: "injected_retryable_failure" });
        }
      } else if (createError) {
        // Recover Auth-created / ledger-not-yet-updated crash window by deterministic email.
        const { data: recovered, error: lookupError } = await admin.rpc(
          "lookup_owner_bootstrap_auth_user",
          { p_internal_email: reservation.internal_email },
        );
        if (lookupError || !recovered) {
          if (Deno.env.get("ATACK_TEST_MODE") === "true") {
            return json(503, {
              error: "bootstrap_retry_required",
              diagnostic: lookupError ? "auth_lookup_rpc_error" : "auth_identity_not_found",
            });
          }
          return json(503, { error: "bootstrap_retry_required" });
        }
        authUserId = recovered as string;
      } else {
        return json(503, { error: "bootstrap_retry_required" });
      }

      const { data: attached, error: attachError } = await admin.rpc(
        "attach_owner_bootstrap_auth_user",
        { p_idempotency_hash: idempotencyHash, p_auth_user_id: authUserId },
      );
      if (attachError || attached !== true) {
        if (Deno.env.get("ATACK_TEST_MODE") === "true") {
          return json(503, {
            error: "bootstrap_retry_required",
            diagnostic: attachError ? "auth_ledger_attach_rpc_error" : "auth_ledger_attach_rejected",
          });
        }
        return json(503, { error: "bootstrap_retry_required" });
      }
    }

    if (
      Deno.env.get("ATACK_TEST_MODE") === "true" &&
      req.headers.get("x-atack-test-failpoint") === "after_auth"
    ) {
      return json(503, { error: "injected_retryable_failure" });
    }

    // A repeated request must prove possession of the same password before
    // receiving a session or learning the result of this onboarding operation.
    const { data: signedIn, error: signInError } = await anon.auth.signInWithPassword({
      email: reservation.internal_email,
      password,
    });
    if (signInError || !signedIn.session || signedIn.user.id !== authUserId) {
      return json(401, { error: "invalid_credentials_or_pending_bootstrap" });
    }

    const userClient = createClient(supabaseUrl, anonKey, {
      ...clientOptions(),
      global: { headers: { Authorization: `Bearer ${signedIn.session.access_token}` } },
    });

    let ownerResult: { auth_user_id: string; app_user_id: string; store_id: string } | null = null;
    const { data: existingResult, error: existingError } = await admin.rpc(
      "get_owner_bootstrap_result",
      { p_auth_user_id: authUserId },
    );
    if (existingError) return json(503, { error: "bootstrap_retry_required", ...(Deno.env.get("ATACK_TEST_MODE") === "true" ? { diagnostic: "owner_result_lookup_rpc_error" } : {}) });
    if (existingResult) ownerResult = existingResult as typeof ownerResult;

    if (!ownerResult) {
      const { data: rpcData, error: rpcError } = await userClient.rpc(
        "create_store_for_authenticated_user",
        {
          p_store_name: reservation.store_name,
          p_full_name: reservation.full_name,
          p_username: reservation.generated_username,
        },
      );

      // PostgREST can expose a single composite result as a one-row array
      // or as an object. Normalize both shapes, but reject empty/multi-row arrays.
      const provisionedRow = Array.isArray(rpcData)
        ? (rpcData.length === 1 ? rpcData[0] : null)
        : (rpcData && typeof rpcData === "object" ? rpcData : null);
      if (!rpcError && typeof provisionedRow?.app_user_id === "string" &&
          typeof provisionedRow?.store_id === "string") {
        ownerResult = {
          auth_user_id: authUserId,
          app_user_id: provisionedRow.app_user_id,
          store_id: provisionedRow.store_id,
        };
      } else {
        // Recover if SQL committed but the invocation lost its response.
        const { data: recoveredResult, error: recoveryError } = await admin.rpc(
          "get_owner_bootstrap_result",
          { p_auth_user_id: authUserId },
        );
        if (recoveryError || !recoveredResult) {
          if (Deno.env.get("ATACK_TEST_MODE") === "true") {
            const safeCode = typeof rpcError?.code === "string" && /^[A-Z0-9_]{1,16}$/.test(rpcError.code)
              ? rpcError.code
              : undefined;
            return json(503, {
              error: "bootstrap_retry_required",
              diagnostic: recoveryError
                ? "owner_result_recovery_rpc_error"
                : rpcError
                  ? "store_creation_rpc_error"
                  : "store_creation_response_shape_unexpected",
              ...(safeCode ? { diagnostic_code: safeCode } : {}),
              // Test-only PostgREST diagnostics. These fields never expose tokens,
              // passwords, service-role credentials, or raw request identifiers.
              ...(rpcError && Deno.env.get("ATACK_TEST_MODE") === "true"
                ? {
                    diagnostic_message: String(rpcError.message ?? "").slice(0, 400),
                    diagnostic_details: String(rpcError.details ?? "").slice(0, 400),
                    diagnostic_hint: String(rpcError.hint ?? "").slice(0, 400),
                  }
                : {}),
            });
          }
          return json(503, { error: "bootstrap_retry_required" });
        }
        ownerResult = recoveredResult as typeof ownerResult;
      }
    }

    if (
      Deno.env.get("ATACK_TEST_MODE") === "true" &&
      req.headers.get("x-atack-test-failpoint") === "after_store"
    ) {
      return json(503, { error: "injected_retryable_failure" });
    }

    const { data: completed, error: completeError } = await admin.rpc("complete_owner_bootstrap", {
      p_idempotency_hash: idempotencyHash,
      p_auth_user_id: authUserId,
      p_store_id: ownerResult.store_id,
      p_app_user_id: ownerResult.app_user_id,
    });
    if (completeError || completed !== true) return json(503, { error: "bootstrap_retry_required", ...(Deno.env.get("ATACK_TEST_MODE") === "true" ? { diagnostic: completeError ? "ledger_completion_rpc_error" : "ledger_completion_rejected" } : {}) });

    return json(200, {
      ok: true,
      store_id: ownerResult.store_id,
      app_user_id: ownerResult.app_user_id,
      session: {
        access_token: signedIn.session.access_token,
        refresh_token: signedIn.session.refresh_token,
        expires_in: signedIn.session.expires_in,
        token_type: signedIn.session.token_type,
      },
    });
  } catch {
    // Never emit SDK exceptions: they may contain request metadata.
    return json(503, { error: "bootstrap_retry_required", ...(Deno.env.get("ATACK_TEST_MODE") === "true" ? { diagnostic: "unclassified_handler_exception" } : {}) });
  }
});
