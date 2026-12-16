import { describe, it, expect } from "vitest";
import { passwordHash, passwordVerify, signToken, verifyToken, randomCode, bytesToBase64, base64ToBytes } from "./security";

describe("security helpers", () => {
  it("generates a six digit code", () => expect(randomCode()).toMatch(/^\d{6}$/));
  it("verifies PBKDF2 password hashes", async () => {
    const hash = await passwordHash("a-strong-test-password");
    expect(await passwordVerify("a-strong-test-password", hash)).toBe(true);
    expect(await passwordVerify("wrong-password", hash)).toBe(false);
  });
  it("rejects expired signed tokens", async () => {
    const token = await signToken({ sub:"x", aud:"admin", exp:1 }, "a-secret-that-is-long-enough");
    expect(await verifyToken(token, "a-secret-that-is-long-enough")).toBeNull();
  });
  it("round-trips chunked base64 encoding for large payloads", () => {
    const bytes = new Uint8Array(75000);
    for (let i = 0; i < bytes.length; i++) bytes[i] = i % 251;
    const encoded = bytesToBase64(bytes);
    const decoded = base64ToBytes(encoded);
    expect(decoded).toEqual(bytes);
  });
});
