# The screen designs

The four screens of the open-source release share one design ([card 248](http://127.0.0.1:3000/dendral/conductor/issues/248)).
Each design is a whole page in fake data, at desktop and phone width, in each of its data states. The Owner approves
each screen in the side doc; the parts that repeat across the approved screens then become Phoenix function components,
each with its story page of states. Each screen Card builds its page and tests it against its design.

Side doc: https://claude.ai/artifact/ABfVFkt5BCQY2VSc5pwmzJ

## Screens

| Screen | Design | States | Card | Approved |
|---|---|---|---|---|
| Landing page | `landing.html` | page | conductor#46 | Approved 2026-12-05: "Okay, this looks great. It really looks fantastic. It's small, so I'm sure there's some details that I would notice if it was bigger, but I approve all these. Like I can always, make changes later. But this stuff looks great. And the whole idea of using components sounds great. So and I'm fine with read-only for this release." |
| Progress page | `progress.html` | empty, one, short, long, error | conductor#182 | Approved 2026-12-05: "Okay, this looks great. It really looks fantastic. It's small, so I'm sure there's some details that I would notice if it was bigger, but I approve all these. Like I can always, make changes later. But this stuff looks great. And the whole idea of using components sounds great. So and I'm fine with read-only for this release." |
| Public board | `board.html` | empty, one, short, long, error | conductor#182 | Approved 2026-12-05: "Okay, this looks great. It really looks fantastic. It's small, so I'm sure there's some details that I would notice if it was bigger, but I approve all these. Like I can always, make changes later. But this stuff looks great. And the whole idea of using components sounds great. So and I'm fine with read-only for this release." |
| Controls page | `controls.html` | empty, saved, invalid, error | conductor#203 | Approved 2026-12-05: "Okay, this looks great. It really looks fantastic. It's small, so I'm sure there's some details that I would notice if it was bigger, but I approve all these. Like I can always, make changes later. But this stuff looks great. And the whole idea of using components sounds great. So and I'm fine with read-only for this release." |

The data states ([dendral/guides `testing.md`, "The Data States"](http://127.0.0.1:3000/dendral/guides/src/branch/master/testing.md#the-data-states-zombies)):
`empty` is no data, `one` one item, `short` a few, `long` more than a screen holds, with long titles, and `error` a
source that does not answer. The landing page has no data. The Controls page is a form: `empty` is the start values
before the first save, `saved`, `invalid` a value out of range, and `error` a save that failed.

The Owner approved the four screens in chat with the TechLead on 2026-12-05 (the words in each row); the side doc
holds the same approval. The public board stays read only. The landing page takes the Owner's changes of the Card's
Design: "the only thing I want to do is I want to make sure that the 3JS animation is still in this design", the still
picture that fades into the motion, and no flash of unstyled content (below).

## The landing page's motion and first paint

- The hero runs the live site's canvas motion over `hero-threshold.webp`: `hero-motion.js` (the sculpture) and
  `anamorphic-lens.js` (the lens pass), unchanged from dendral/conductor-landing-site `public/`. The still picture
  fades into the motion once its first frame is drawn. `adapter-icons.js` turns the AI coding tool icon.
- Under reduced motion all of it stops and the still picture stays; the pictures of `../shoot.mjs` use reduced motion.
- No flash of unstyled content: the theme is set before the first paint, the critical rules sit in the head, Inter is
  preloaded and never swaps from a fallback face (`font-display: block` in the theme file), and the hero picture has
  its size. `landing-ready.js` shows only the centered wing mark until Inter and the hero picture are ready (3 s at
  most), then fades the page in. Card 46 builds the same on the real page.

## Where the design comes from

- The landing page: the approved design of Dendral-Platform PR 725 (`dendral-platform/test/visual/designs/`), moved from
  plain CSS onto the theme; its look stays.
- The app pages: the Dendral Dashboard's design language (`dendral-dashboard/docs/DESIGN.md`): the color rule, the
  header with the page title and the side-panel icon, short tiles, a line on a grey normal band, 44 px touch targets,
  motion that stops under reduced motion.
- daisyUI's components where they fit: `btn`, `badge`, `card`, `alert`, `input`, `fieldset`, `tooltip`.
- The one theme: the daisyUI theme pair `dark` and `light` of `assets/css/app.css`. The color rule is written there.

## Files

- `<screen>.html`: the design. `?state=<state>` shows one state, `?theme=light` the light theme; a bar at the foot
  switches the states. `mockup.js` holds the switches; `landing-ready.js`, `hero-motion.js`, `anamorphic-lens.js` and
  `adapter-icons.js` are the landing page's first paint and motion.
- `designs.css`: the theme of `assets/css/app.css`, and the few rules of the landing page that classes cannot hold.
  `mix tailwind designs` builds it into `out/designs.css` (not in git).
- `../shoot.mjs`: the pictures of each screen, state and width, into `test/visual/out/` (not in git):
  `mix tailwind designs && (cd test/visual && npm ci && node shoot.mjs)`; on a host without the libraries of
  Playwright's own browser (NixOS), `CHROMIUM=<path to chromium>` uses another.

`test/features/conductor_248_test.exs` checks this table, the states of each design and the theme;
`Conductor.DesignValues` finds a literal color or length outside the theme file, and
`test/architecture/theme_values_test.exs` proves that it finds each kind of literal.
