import { describe, it, expect } from "vitest";
import { passwordHash, passwordVerify, signToken, verifyToken, randomCode } from "./security";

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
});
