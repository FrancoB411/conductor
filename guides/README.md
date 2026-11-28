# About the guides

The guides explain Conductor's design: what each part is for, why it exists, and the rules between the parts. A reader should understand the whole design from the guides alone, without memorizing any code.

**What a guide holds.** The purpose of each part, the reason for each rule, and how the parts work together. A guide names a module when the reader needs to find it, and links to its docs.

**What a guide never holds.** How to call the code: function names, arguments, return values, signatures and options. Those live in each module's own docs (`@moduledoc`, `@doc` and `@spec`), which ExDoc shows. A guide that copies them goes out of date when the code changes, and then one of the two is wrong.

**One home for each fact.** A term is defined once, in the guide that owns it, and other guides link there. The [ubiquitous language](ubiquitous-language.md) lists the terms, and links each one to the guide that defines it.
