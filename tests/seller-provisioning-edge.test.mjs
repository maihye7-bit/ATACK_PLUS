import assert from "node:assert/strict";
import test from "node:test";

import {
  deriveSellerProvisioningMaterial,
  parseSellerProvisioningRequest,
  SellerProvisioningRequestError,
} from "../supabase/functions/create-seller-account/provisioning.ts";

const requestId = "123e4567-e89b-42d3-a456-426614174003";
const encoder = new TextEncoder();

function makeRequest(body, headers = { "content-type": "application/json" }) {
  return new Request("http://localhost/functions/v1/create-seller-account", {
    method: "POST",
    headers,
    body,
  });
}

function assertRequestError(error, status, code) {
  return error instanceof SellerProvisioningRequestError &&
    error.status === status &&
    error.code === code;
}

test("parses and normalizes a valid seller-provisioning payload", async () => {
  const request = makeRequest(JSON.stringify({
    idempotency_key: requestId.toUpperCase(),
    full_name: "  Seller Name  ",
    phone: "0550 123 456",
  }));

  assert.deepEqual(await parseSellerProvisioningRequest(request), {
    idempotencyKey: requestId,
    fullName: "Seller Name",
    phone: "+213550123456",
  });
});

test("rejects payloads with fields outside the idempotency contract", async () => {
  const request = makeRequest(JSON.stringify({
    idempotency_key: requestId,
    full_name: "Seller Name",
    phone: "+213550123456",
    temporary_password: "must-not-be-client-controlled",
  }));

  await assert.rejects(
    parseSellerProvisioningRequest(request),
    (error) => assertRequestError(error, 400, "invalid_request"),
  );
});

test("rejects malformed JSON and invalid phone numbers", async () => {
  await assert.rejects(
    parseSellerProvisioningRequest(makeRequest("{")),
    (error) => assertRequestError(error, 400, "invalid_request"),
  );
  await assert.rejects(
    parseSellerProvisioningRequest(makeRequest(JSON.stringify({
      idempotency_key: requestId,
      full_name: "Seller Name",
      phone: "call me",
    }))),
    (error) => assertRequestError(error, 400, "invalid_request"),
  );
});

test("enforces the body limit from content length and streamed bytes", async () => {
  await assert.rejects(
    parseSellerProvisioningRequest(makeRequest(
      "{}",
      {
        "content-length": "8193",
        "content-type": "application/json",
      },
    )),
    (error) => assertRequestError(error, 413, "request_too_large"),
  );

  const stream = new ReadableStream({
    start(controller) {
      controller.enqueue(encoder.encode("x".repeat(8193)));
      controller.close();
    },
  });
  const request = new Request(
    "http://localhost/functions/v1/create-seller-account",
    {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: stream,
      duplex: "half",
    },
  );

  await assert.rejects(
    parseSellerProvisioningRequest(request),
    (error) => assertRequestError(error, 413, "request_too_large"),
  );
});

test("derives stable request identity and temporary credentials", async () => {
  const input = {
    idempotencyKey: requestId,
    fullName: "Seller Name",
    phone: "+213550123456",
  };
  const first = await deriveSellerProvisioningMaterial(input, "s".repeat(32));
  const retry = await deriveSellerProvisioningMaterial(input, "s".repeat(32));
  const changedRequest = await deriveSellerProvisioningMaterial({
    ...input,
    fullName: "Different Seller",
  }, "s".repeat(32));
  const changedKey = await deriveSellerProvisioningMaterial({
    ...input,
    idempotencyKey: "223e4567-e89b-42d3-a456-426614174003",
  }, "s".repeat(32));

  assert.deepEqual(retry, first);
  assert.notEqual(changedRequest.requestHash, first.requestHash);
  assert.notEqual(changedKey.generatedUsername, first.generatedUsername);
  assert.notEqual(changedKey.temporaryPassword, first.temporaryPassword);
  assert.equal(first.phoneHash.length, 64);
  assert.equal(
    first.internalEmail,
    `seller-${first.phoneHash}@auth.atack.invalid`,
  );
});
