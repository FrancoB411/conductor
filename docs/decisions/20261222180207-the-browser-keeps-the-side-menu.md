# The Browser Keeps the Side Menu as the Owner Left It

**Status:** accepted. The TechLead picked this option in
[card 698: The browser keeps the side menu open or closed as Franco left it after a reload, instead of opening it again on each wide page](https://git.dendral.net/dendral/conductor/issues/698).
The Owner approved the Card with the move into Build.

## Context

[Card 383](https://git.dendral.net/dendral/conductor/issues/383) gave each page an icon that opens and closes the side
menu. Its rule was: "The page keeps no closed menu across page loads." So the menu opened again at each load of a wide
page, and the Owner closed it again and again.

## Decision

1. **The browser keeps the choice.** A press of the icon on Progress or Controls, at 1024 px or wider, saves the state
   in localStorage. This ends the rule of card 383.
2. **The page reads the choice before the first paint.** A script sets an attribute on the root element, and the CSS of
   the menu follows it. The theme already works this way.
3. **A phone and the start page save nothing.** There the menu lies over the page, and it still loads closed.
4. **A big card of the start page still opens its page with the menu open.** The first press of the icon removes
   `?menu=open` from the address, so a reload follows the saved choice.

## Alternatives

- **Save the choice on the server.** Rejected: each load needs a server read, and the phone and the desktop share one
  choice.
- **Let the hook close the menu after the load.** Rejected: the menu flashes and the page moves at each load.

## Consequences

- The Owner sets the menu once for each browser. A second browser, or cleared site data, starts with the menu open.
- A load makes no new request, and nothing moves.
- When the browser refuses the storage, the menu loads open and the page still connects.
