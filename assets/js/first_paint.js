// The first paint of every page (conductor#46). The root layout loads this file in the head as a blocking script, before
// the first paint, so the content security policy allows no inline script (default-src 'self').
//
// - The theme: the theme the reader chose (localStorage "phx:theme"), else the system's (conductor#364). The theme
//   switch sends "phx:set-theme"; another tab sends "storage".
// - The side menu: closed when the Owner left it closed on a wide screen (localStorage "phx:side-menu", conductor#698).
//   The side-panel icon sends "phx:set-side-menu".
// - The splash: a page whose root holds data-splash (the landing page) starts with data-loading, so it shows only the
//   centered wing mark until its fonts and its hero, the motion or its still picture, are ready (landing/ready.js). Without script the page shows
//   at once.
import "./theme.js"
import "./side_menu.js"
import "./landing/ready.js"
