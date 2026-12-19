# About the guides

This folder holds the guides that apply only to Conductor.
For the guides that apply to every repo, see [dendral/guides](https://git.dendral.net/dendral/guides/src/branch/master/README.md).
For the Elixir and Phoenix guides, see `dendral/app-template`.

The guides help a reader understand Conductor and how it works. For the details of a module's API, read its docs.
The README links to each detail and never repeats it ([Push Detail Down to Its Last Responsible Layer](https://git.dendral.net/dendral/guides/src/branch/master/communication-style-guide.md#push-detail-down-to-its-last-responsible-layer)) (kept by `test/architecture/readme_repeats_no_guide_test.exs`).
A guide names only the parts that exist: each module, folder, Sensor and Check that it names is in the code. A part that no Card has built yet goes in the open Card that builds it, not in a guide (checked by review: no test reads module and folder paths from guide text).

## Write for any team

Conductor is open source, so any team can read and reuse its guides, docs and code comments.
Write guides, docs and code comments in generic words.
Name roles and things by their generic names: the Owner, a Card, an Engineer, the Git host.
Do not write team-specific names, hosts, people or private repos.

Links to the shared guides above are allowed for now.
The Owner decides later whether they stay or whether those guides ship with Conductor.
