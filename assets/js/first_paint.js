// The first paint of every page (conductor#46). The root layout loads this file in the head as a blocking script, before
// the first paint, so the content security policy allows no inline script (default-src 'self').
//
// - The theme: the theme the reader chose (localStorage "phx:theme"), else the dark theme of the approved designs, or
//   the system's when the reader chose "system". The theme buttons send "phx:set-theme"; another tab sends "storage".
// - The splash: a page whose root holds data-splash (the landing page) starts with data-loading, so it shows only the
//   centered wing mark until its fonts and its hero picture are ready (landing/ready.js). Without script the page shows
//   at once.
import "./theme.js"
import "./landing/ready.js"
