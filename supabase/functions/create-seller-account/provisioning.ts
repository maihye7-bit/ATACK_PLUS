export type SellerProvisioningInput = {
  idempotencyKey: string;
  fullName: string;
  phone: string;
};

export type SellerProvisioningMaterial = {
  phoneHash: string;
  internalEmail: string;
  requestHash: string;
  generatedUsername: string;
  temporaryPassword: string;
};

export class SellerProvisioningRequestError extends Error {
  readonly status: 400 | 413;
  readonly code: "invalid_request" | "request_too_large";

  constructor(
    status: 400 | 413,
    code: "invalid_request" | "request_too_large",
  ) {
    super(code);
    this.name = "SellerProvisioningRequestError";
    this.status = status;
    this.code = code;
  }
}

const maxRequestBytes = 8192;
const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const allowedRequestFields = new Set([
  "idempotency_key",
  "full_name",
  "phone",
]);

export function normalizePhone(input: string): string | null {
  if (!input.trim() || !/^[0-9+().\s-]+$/.test(input.trim())) return null;
  let value = input.trim().replace(/[\s().-]/g, "");
  if (value.startsWith("00")) {
    value = `+${value.slice(2)}`;
  } else if (!value.startsWith("+")) {
    if (!/^0[0-9]{9}$/.test(value)) return null;
    value = `+213${value.slice(1)}`;
  }
  return /^\+[1-9][0-9]{7,14}$/.test(value) ? value : null;
}

export async function parseSellerProvisioningRequest(
  request: Request,
): Promise<SellerProvisioningInput> {
  const contentLength = request.headers.get("content-length");
  if (contentLength !== null && Number(contentLength) > maxRequestBytes) {
    throw new SellerProvisioningRequestError(413, "request_too_large");
  }
  if (!request.body) {
    throw new SellerProvisioningRequestError(400, "invalid_request");
  }

  const reader = request.body.getReader();
  const chunks: Uint8Array[] = [];
  let byteLength = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      byteLength += value.byteLength;
      if (byteLength > maxRequestBytes) {
        throw new SellerProvisioningRequestError(413, "request_too_large");
      }
      chunks.push(value);
    }
  } catch (error) {
    if (error instanceof SellerProvisioningRequestError) throw error;
    throw new SellerProvisioningRequestError(400, "invalid_request");
  }

  const bytes = new Uint8Array(byteLength);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }

  let body: unknown;
  try {
    body = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
  } catch {
    throw new SellerProvisioningRequestError(400, "invalid_request");
  }
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    throw new SellerProvisioningRequestError(400, "invalid_request");
  }

  const fields = Object.keys(body);
  if (
    fields.length !== allowedRequestFields.size ||
    fields.some((field) => !allowedRequestFields.has(field))
  ) {
    throw new SellerProvisioningRequestError(400, "invalid_request");
  }

  const input = body as Record<string, unknown>;
  const idempotencyKey = typeof input.idempotency_key === "string"
    ? input.idempotency_key.toLowerCase()
    : "";
  const fullName = typeof input.full_name === "string"
    ? input.full_name.trim()
    : "";
  const phone = typeof input.phone === "string"
    ? normalizePhone(input.phone)
    : null;

  if (
    !uuidPattern.test(idempotencyKey) ||
    fullName.length < 2 ||
    fullName.length > 160 ||
    !phone
  ) {
    throw new SellerProvisioningRequestError(400, "invalid_request");
  }

  return { idempotencyKey, fullName, phone };
}

async function sha256(value: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(value),
  );
  return Array.from(
    new Uint8Array(digest),
    (byte) => byte.toString(16).padStart(2, "0"),
  ).join("");
}

async function hmac256(secret: string, value: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const digest = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(value),
  );
  return Array.from(
    new Uint8Array(digest),
    (byte) => byte.toString(16).padStart(2, "0"),
  ).join("");
}

export async function deriveSellerProvisioningMaterial(
  input: SellerProvisioningInput,
  passwordSecret: string,
): Promise<SellerProvisioningMaterial> {
  const phoneHash = await sha256(input.phone);
  return {
    phoneHash,
    internalEmail: `seller-${phoneHash}@auth.atack.invalid`,
    requestHash: await sha256(`${input.fullName}\n${input.phone}`),
    generatedUsername: `seller_${input.idempotencyKey.replaceAll("-", "")}`,
    temporaryPassword: `Atack-${await hmac256(
      passwordSecret,
      `seller-temp-password:v1:${input.idempotencyKey}:${phoneHash}`,
    )}!`,
  };
}
