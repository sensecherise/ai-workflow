// manual-shots.spec.ts — real screenshots for the <role> user manual · **NOT a system test**
// Run: ./run.sh <app-dir> [--grep "<area>"]   (skips unless MANUAL_SHOTS=1)
// Each test() logs in on its own and depends on no other test, so one area can be re-shot with --grep.
import { expect, test, type Page } from "@playwright/test";
import { shot } from "./shot";
// Reuse the project's own login helper — look in its e2e fixtures. If it types real names into pickers, copy it (traps.md).
// import { loginAs } from "../fixtures";

test.skip(!process.env.MANUAL_SHOTS, "manual screenshots — set MANUAL_SHOTS=1");
test.use({ viewport: { width: 1280, height: 900 }, locale: "th-TH" });

async function loginAs(page: Page, role: string) {
  // TODO: replace with the project's helper. Read credentials from env/fixtures, never hard-code them here.
  await page.goto("/login");
  await page.getByLabel(/อีเมล|email/i).fill(process.env[`MANUAL_${role}_USER`] ?? "");
  await page.getByLabel(/รหัสผ่าน|password/i).fill(process.env[`MANUAL_${role}_PASS`] ?? "");
  await page.getByRole("button", { name: /เข้าสู่ระบบ|log in|sign in/i }).click();
}

test("common — log in, dashboard, my account, log out", async ({ page }) => {
  test.setTimeout(180_000);
  await page.goto("/login");
  await expect(page.getByRole("button", { name: /เข้าสู่ระบบ|log in|sign in/i })).toBeVisible();
  await shot(page, "a01-login", { minH: 700 });

  await loginAs(page, "ADMIN");
  await expect(page.getByRole("heading", { level: 1 })).toBeVisible();
  await page.waitForLoadState("networkidle"); // dashboard cards load their numbers
  await shot(page, "a02-dashboard");

  // await page.getByRole("button", { name: /<display name>/ }).click();
  // await shot(page, "a03-user-menu", { minH: 700 });
});

test("<area> — <task>", async ({ page }) => {
  test.setTimeout(240_000);
  await loginAs(page, "ADMIN");
  // await page.getByRole("link", { name: "<menu>" }).click();
  // await expect(page.getByRole("heading", { name: "<screen title>", level: 1 })).toBeVisible();
  // await shot(page, "a10-<screen>");
  // Dialog: open → shot → Cancel. Never press the real Delete/Send/Save.
  // await page.getByRole("button", { name: "เพิ่ม" }).click();
  // await shot(page, "a11-<screen>-add-dialog");
  // await page.getByRole("button", { name: "ยกเลิก" }).click();
});
