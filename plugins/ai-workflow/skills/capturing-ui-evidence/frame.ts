import type { Locator, Page } from '@playwright/test';

/**
 * Draw a red rectangle around `target`, in DOCUMENT coordinates so it survives a fullPage shot.
 *
 * Two things here are not obvious:
 *
 * 1. CLAMPING. An element flush with an edge (a navbar at y=0) would get a frame at `-pad`, and
 *    that side of the box is cropped away by the screenshot — you get a red box with a missing
 *    edge and no way to tell it apart from a region that ran past the viewport.
 *
 * 2. FIXED ANCESTORS. A `position: fixed` element does not move with scroll, so its frame must be
 *    `fixed` too and must NOT have scrollX/scrollY added, or the box drifts away from it.
 */
export async function frame(target: Locator, pad = 6): Promise<void> {
  // Fail fast and loud: a missing target otherwise hangs inside evaluate() until the test timeout,
  // and reports an unexplained timeout instead of "your locator matched nothing".
  await target.first().waitFor({ state: 'visible', timeout: 20_000 });

  await target.first().evaluate((el, p) => {
    const rect = el.getBoundingClientRect();

    let fixed = false;
    for (let n: Element | null = el; n; n = n.parentElement) {
      if (getComputedStyle(n).position === 'fixed') { fixed = true; break; }
    }

    const maxW = fixed ? window.innerWidth
                       : Math.max(document.documentElement.scrollWidth, window.innerWidth);
    const maxH = fixed ? window.innerHeight
                       : Math.max(document.documentElement.scrollHeight, window.innerHeight);

    const left   = Math.max(0,    rect.left   + (fixed ? 0 : window.scrollX) - p);
    const top    = Math.max(0,    rect.top    + (fixed ? 0 : window.scrollY) - p);
    const right  = Math.min(maxW, rect.right  + (fixed ? 0 : window.scrollX) + p);
    const bottom = Math.min(maxH, rect.bottom + (fixed ? 0 : window.scrollY) + p);

    const box = document.createElement('div');
    box.className = '__ev_frame';
    Object.assign(box.style, {
      position: fixed ? 'fixed' : 'absolute',
      left: `${left}px`,
      top: `${top}px`,
      width: `${Math.max(0, right - left)}px`,
      height: `${Math.max(0, bottom - top)}px`,
      border: '4px solid #e00000',
      boxSizing: 'border-box',
      zIndex: '2147483647',
      pointerEvents: 'none',
    } as Partial<CSSStyleDeclaration>);
    document.body.appendChild(box);
  }, pad);
}

export async function clearFrames(page: Page): Promise<void> {
  await page.evaluate(() => document.querySelectorAll('.__ev_frame').forEach((n) => n.remove()));
}

/** Wait until the target script actually rendered, so an i18n key-fallback page is never filed as it. */
export async function waitForScript(page: Page, re: RegExp): Promise<void> {
  await page
    .waitForFunction((src) => new RegExp(src).test(document.body.innerText), re.source, { timeout: 15_000 })
    .catch(() => console.warn('waitForScript: target script never appeared — check this shot by eye'));
}

/**
 * Frame the targets, screenshot, un-frame. `fullPage` whenever the framed region can exceed the
 * viewport, or the box loses its bottom edge.
 */
export async function frameShot(
  page: Page,
  file: string,
  targets: Locator | Locator[],
  opts: { fullPage?: boolean; script?: RegExp } = {},
): Promise<void> {
  if (opts.script) await waitForScript(page, opts.script);
  for (const t of Array.isArray(targets) ? targets : [targets]) await frame(t);
  await page.screenshot({ path: file, fullPage: opts.fullPage ?? false });
  await clearFrames(page);
}
