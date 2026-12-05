# The screen designs

The four screens of the open-source release share one design ([card 248](http://127.0.0.1:3000/dendral/conductor/issues/248)).
Each design is a whole page in fake data, at desktop and phone width, in each of its data states. The Owner approves
each screen in the side doc; the parts that repeat across the approved screens then become Phoenix function components,
each with its story page of states. Each screen Card builds its page and tests it against its design.

Side doc: https://claude.ai/artifact/ABfVFkt5BCQY2VSc5pwmzJ

## Screens

| Screen | Design | States | Card | Approved |
|---|---|---|---|---|
| Landing page | `landing.html` | page | conductor#46 | Waiting |
| Progress page | `progress.html` | empty, one, short, long, error | conductor#182 | Waiting |
| Public board | `board.html` | empty, one, short, long, error | conductor#182 | Waiting |
| Controls page | `controls.html` | empty, saved, invalid, error | conductor#203 | Waiting |

The data states ([dendral/guides `testing.md`, "The Data States"](http://127.0.0.1:3000/dendral/guides/src/branch/master/testing.md#the-data-states-zombies)):
`empty` is no data, `one` one item, `short` a few, `long` more than a screen holds, with long titles, and `error` a
source that does not answer. The landing page has no data. The Controls page is a form: `empty` is the start values
before the first save, `saved`, `invalid` a value out of range, and `error` a save that failed.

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
  switches the states. `mockup.js` holds the switches.
- `designs.css`: the theme of `assets/css/app.css`, and the few rules of the landing page that classes cannot hold.
  `mix tailwind designs` builds it into `out/designs.css` (not in git).
- `../shoot.mjs`: the pictures of each screen, state and width, into `test/visual/out/` (not in git):
  `mix tailwind designs && (cd test/visual && npm ci && node shoot.mjs)`; on a host without the libraries of
  Playwright's own browser (NixOS), `CHROMIUM=<path to chromium>` uses another.

`test/features/conductor_248_test.exs` checks this table, the states of each design and the theme;
`Conductor.DesignValues` finds a literal color or length outside the theme file, and
`test/architecture/theme_values_test.exs` proves that it finds each kind of literal.
