---
name: diagrams
description: Drawing any diagram (architecture, flowchart, sequence, ER, deployment, pipeline, timeline) or a grill comparison visual. Use whenever a stage or answer needs something drawn.
---

# diagrams

## Every diagram

1. Load `diagram-design:diagram-design` with the Skill tool and follow it.
2. Follow its style-guide gate: customise once per project, then reuse that profile.
3. Produce self-contained HTML/SVG, and export the PNG or SVG. The rendered image is the diagram.
4. Never hand-write ad-hoc SVG or Mermaid as the primary diagram. A Mermaid fence is acceptable only as a secondary copy where the host can render nothing else (a plain-markdown wiki page), with the rendered image attached beside it.

Save diagrams in the diagram folder named in the project's `CLAUDE.md`, else in the feature folder's `visuals/`.

## Grill comparison visual

Every grill question ships with a picture of what it is today and how each option differs. Render it before asking, and send it with the question, alongside the relevant screen or scan.

- One lane per option, with the as-is as its own lane.
- Columns are the stages the decision touches.
- The single conflict the question turns on is in coral.
- Draw counts as marks (boxes, dots, bars), not as numbers in prose.

Use one generator per grill and re-render it for each question. Keep the files in the scratchpad until the decision lands, then move them into the diagram folder above and link them from the decision.
