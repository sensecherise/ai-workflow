// mask-identity.ts — replace test identities on screen before a manual screenshot, then refuse to shoot if any leak remains
// Copied into the project by the user-manual-screenshots skill. Edit masks.ts, not this file.
// Changes only the rendered page (DOM text, input values, title/aria-label) — never the data in the system.
// Screenshots are raster: pdftotext cannot find a leaked name afterwards, so the check has to happen here, before the shot.
import fs from "node:fs";
import path from "node:path";
import type { Page } from "@playwright/test";
import { ALLOW, LEAK, MASKS } from "./masks";

export async function maskIdentity(page: Page, name?: string) {
  await page.evaluate((masks: [string, string, string][]) => {
    const rx = masks.map(([s, f, r]) => [new RegExp(s, f.includes("g") ? f : f + "g"), r] as const);
    const apply = (t: string) => rx.reduce((acc, [r, to]) => acc.replace(r, to), t);
    const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    for (let n = w.nextNode(); n; n = w.nextNode()) {
      const t = apply(n.nodeValue ?? "");
      if (t !== n.nodeValue) n.nodeValue = t;
    }
    for (const el of Array.from(document.querySelectorAll("input,textarea")) as HTMLInputElement[]) {
      const v = apply(el.value);
      if (v !== el.value) el.value = v;
    }
    for (const el of Array.from(document.querySelectorAll("[title],[aria-label],[placeholder]"))) {
      for (const a of ["title", "aria-label", "placeholder"]) {
        const v = el.getAttribute(a);
        if (v == null) continue;
        const t = apply(v);
        if (t !== v) el.setAttribute(a, t);
      }
    }
  }, MASKS.map(([r, to]) => [r.source, r.flags, to] as [string, string, string]));

  let text = await page.evaluate(() => {
    const vals = Array.from(document.querySelectorAll("input,textarea")).map((e) => (e as HTMLInputElement).value);
    return [document.body.innerText, ...vals].join("\n");
  });
  // optional: dump each shot's visible text for a later check against the real-people list (keep it out of the repo)
  const dir = process.env.MANUAL_SHOTS_TEXT_DIR;
  if (dir && name) {
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(path.join(dir, `${name}.txt`), text);
  }
  for (const ok of ALLOW) text = text.replace(new RegExp(ok.source, ok.flags.includes("g") ? ok.flags : ok.flags + "g"), "");
  const hit = text.match(LEAK);
  if (hit) throw new Error(`mask-identity: test text still on screen "${hit[0]}"${name ? ` (shot ${name})` : ""} — add a mask or an ALLOW entry`);
}
