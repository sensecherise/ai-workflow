// masks.ts — this project's on-screen replacements for manual screenshots (used by mask-identity.ts)
// Fill these from the test accounts and seed data the capture logs in with. Order matters: specific patterns first.

/** [pattern, replacement] applied to every text node, input value, title, aria-label and placeholder */
export const MASKS: [RegExp, string][] = [
  [/@test\.local/g, "@example.co.th"],                 // test email domain → neutral domain
  [/e2e-[\w.-]+@[\w.-]+/g, "somchai.sample@example.co.th"],
  [/\s*\(mock\)/g, ""],                                 // "(mock)" suffix on test account names
  // [/<Real Firstname>\s+<Real Lastname>/g, "สมชาย ตัวอย่างดี"],   // full names only — see traps.md
  // [/EMP-TEST-001/g, "100001"],
];

/** If any of this is still visible after masking, the shot fails instead of being saved. */
export const LEAK = /\(mock\)|mock-sso|e2e-[\w.-]+@|@test\.local|localhost|\bdev fixture\b/i;

/** Visible text that matches LEAK but is legitimate UI copy or data (removed before the LEAK check). */
export const ALLOW: RegExp[] = [
  /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/gi, // UUIDs can contain "e2e"
  // /ส่งทดสอบถึงตัวเอง/g,   // a real button whose label contains "test"
];
