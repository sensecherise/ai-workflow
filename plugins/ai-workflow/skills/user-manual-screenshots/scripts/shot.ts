// shot.ts — capture one manual screenshot · copied into the project by the user-manual-screenshots skill
// Apps that scroll inside a content panel (not the window) get cut off by fullPage: true, so this grows the
// viewport to the panel's full height instead, shoots, and puts the viewport back.
import path from "node:path";
import type { Page } from "@playwright/test";
import { maskIdentity } from "./mask-identity";

export const OUT = process.env.MANUAL_SHOTS_DIR ?? path.resolve("manual-shots");

export type ShotOpts = {
  /** smallest viewport height to use (default: current height) */
  minH?: number;
  /** cap for the grown viewport (default 2200) */
  maxH?: number;
  /** crop to the top clipH pixels — hide rows that should not be shown */
  clipH?: number;
  /** extra settle time in ms before masking (default 600) */
  settleMs?: number;
};

export async function shot(page: Page, name: string, opts: ShotOpts = {}) {
  await page.waitForTimeout(opts.settleMs ?? 600); // let transitions and data settle
  await maskIdentity(page, name);
  const extra = await page.evaluate(() => {
    let best = 0;
    for (const el of Array.from(document.querySelectorAll<HTMLElement>("*"))) {
      const oy = getComputedStyle(el).overflowY;
      if ((oy === "auto" || oy === "scroll") && el.scrollHeight > el.clientHeight) best = Math.max(best, el.scrollHeight - el.clientHeight);
    }
    return best;
  });
  const vp = page.viewportSize() ?? { width: 1280, height: 900 };
  const want = Math.max(opts.minH ?? vp.height, Math.min(vp.height + extra, opts.maxH ?? 2200));
  if (want !== vp.height) {
    await page.setViewportSize({ width: vp.width, height: want });
    await page.waitForTimeout(400);
    await maskIdentity(page, name); // a resize can re-render text
  }
  const w = (page.viewportSize() ?? vp).width;
  await page.screenshot({
    path: path.join(OUT, `${name}.png`),
    animations: "disabled",
    caret: "hide",
    ...(opts.clipH ? { clip: { x: 0, y: 0, width: w, height: opts.clipH } } : {}),
  });
  if (want !== vp.height) await page.setViewportSize(vp);
}
