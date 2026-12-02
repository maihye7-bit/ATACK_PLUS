import { createClient } from "npm:@supabase/supabase-js@2";
import {
  deriveSellerProvisioningMaterial,
  parseSellerProvisioningRequest,
  SellerProvisioningRequestError,
} from "./provisioning.ts";
import type { SellerProvisioningInput } from "./provisioning.ts";

type Reservation = {
  idempotency_key: string;
  store_id: string;
  owner_user_id: string;
  full_name: string;
  phone_normalized: string;
  phone_hash: string;
  internal_email: string;
  generated_username: string;
  auth_user_id: string | null;
  app_user_id: string | null;
  status: "RESERVED" | "AUTH_CREATED" | "COMPLETED";
};

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "apikey, authorization, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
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
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") return json(405, { error: "method_not_allowed" });
  if (
    !req.headers.get("content-type")?.toLowerCase().startsWith(
      "application/json",
    )
  ) {
    return json(415, { error: "application_json_required" });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const passwordSecret = Deno.env.get("SELLER_TEMP_PASSWORD_SECRET");
  if (
    !supabaseUrl ||
    !anonKey ||
    !serviceRoleKey ||
    !passwordSecret ||
    passwordSecret.length < 32
  ) {
    return json(503, { error: "seller_provisioning_unavailable" });
  }

  if (req.headers.get("apikey") !== anonKey) {
    return json(401, { error: "unauthorized" });
  }
  const authorization = req.headers.get("authorization") ?? "";
  const bearer = /^Bearer ([^\s]+)$/i.exec(authorization)?.[1];
  if (!bearer) return json(401, { error: "unauthorized" });

  let input: SellerProvisioningInput;
  try {
    input = await parseSellerProvisioningRequest(req);
  } catch (error) {
    if (error instanceof SellerProvisioningRequestError) {
      return json(error.status, { error: error.code });
    }
    throw error;
  }

  const { idempotencyKey, fullName, phone } = input;
  const {
    phoneHash,
    internalEmail,
    requestHash,
    generatedUsername,
    temporaryPassword,
  } = await deriveSellerProvisioningMaterial(input, passwordSecret);

  const ownerClient = createClient(supabaseUrl, anonKey, {
    ...clientOptions(),
    global: { headers: { Authorization: `Bearer ${bearer}` } },
  });
  const serviceClient = createClient(
    supabaseUrl,
    serviceRoleKey,
    clientOptions(),
  );
  const authClient = createClient(supabaseUrl, anonKey, clientOptions());

  const { data: ownerData, error: ownerError } = await ownerClient.auth.getUser(
    bearer,
  );
  if (ownerError || !ownerData.user) {
    return json(401, { error: "unauthorized" });
  }

  const { data: reserved, error: reserveError } = await ownerClient.rpc(
    "reserve_seller_provisioning",
    {
      p_idempotency_key: idempotencyKey,
      p_full_name: fullName,
      p_phone_normalized: phone,
      p_phone_hash: phoneHash,
      p_internal_email: internalEmail,
      p_generated_username: generatedUsername,
      p_request_hash: requestHash,
    },
  );
  if (reserveError) {
    const message = reserveError.message ?? "";
    if (message.includes("SELLER_PHONE_IN_USE")) {
      return json(409, { error: "seller_phone_in_use" });
    }
    if (message.includes("Idempotency key")) {
      return json(409, { error: "idempotency_key_reused" });
    }
    if (message.includes("permission required")) {
      return json(403, { error: "owner_permission_required" });
    }
    return json(503, { error: "seller_provisioning_unavailable" });
  }

  if (!reserved || typeof reserved !== "object") {
    return json(503, { error: "seller_provisioning_unavailable" });
  }
  const reservation = reserved as Reservation;
  if (
    reservation.idempotency_key !== idempotencyKey ||
    reservation.internal_email !== internalEmail ||
    reservation.phone_normalized !== phone ||
    typeof reservation.generated_username !== "string" ||
    typeof reservation.store_id !== "string"
  ) {
    return json(503, { error: "seller_provisioning_unavailable" });
  }

  let authUserId = reservation.auth_user_id;
  if (!authUserId) {
    const { data: created, error: createError } = await serviceClient.auth.admin
      .createUser({
        email: reservation.internal_email,
        password: temporaryPassword,
        email_confirm: true,
      });
    if (created.user) {
      authUserId = created.user.id;
    } else if (createError) {
      if (
        createError.code !== "email_exists" &&
        createError.code !== "user_already_exists"
      ) {
        return json(503, { error: "seller_auth_creation_failed" });
      }
      const { data: existing, error: signInError } = await authClient.auth
        .signInWithPassword({
          email: reservation.internal_email,
          password: temporaryPassword,
        });
      if (signInError || !existing.user) {
        return json(409, { error: "auth_identity_conflict" });
      }
      authUserId = existing.user.id;
      await authClient.auth.signOut();
    }
  }
  if (!authUserId) {
    return json(503, { error: "seller_provisioning_unavailable" });
  }

  const { error: attachError } = await serviceClient.rpc(
    "attach_seller_auth_identity",
    {
      p_idempotency_key: idempotencyKey,
      p_auth_user_id: authUserId,
    },
  );
  if (attachError) {
    return json(503, { error: "seller_provisioning_unavailable" });
  }

  let appUserId = reservation.app_user_id;
  if (!appUserId) {
    const { data: createdProfile, error: profileError } = await ownerClient.rpc(
      "create_store_user_profile",
      {
        p_auth_user_id: authUserId,
        p_username: reservation.generated_username,
        p_full_name: reservation.full_name,
        p_role_id: "cashier",
        p_email: null,
        p_phone: reservation.phone_normalized,
      },
    );
    if (!profileError && typeof createdProfile === "string") {
      appUserId = createdProfile;
    } else {
      const { data: existingProfile, error: lookupError } = await serviceClient
        .from("users")
        .select("id, store_id, auth_user_id, phone_normalized")
        .eq("auth_user_id", authUserId)
        .eq("store_id", reservation.store_id)
        .maybeSingle();
      if (
        lookupError ||
        !existingProfile ||
        existingProfile.phone_normalized !== reservation.phone_normalized
      ) {
        return json(503, { error: "seller_profile_creation_failed" });
      }
      appUserId = existingProfile.id as string;
    }
  }

  const { error: completeError } = await serviceClient.rpc(
    "complete_seller_provisioning",
    {
      p_idempotency_key: idempotencyKey,
      p_app_user_id: appUserId,
    },
  );
  if (completeError) {
    return json(503, { error: "seller_provisioning_unavailable" });
  }

  return json(200, {
    user_id: appUserId,
    full_name: reservation.full_name,
    phone: reservation.phone_normalized,
    temporary_password: temporaryPassword,
  });
});
