# Module bibliographies

Each functional module may own a UTF-8 `doc/references.bib`. Use a consistent,
case-sensitive citation key (for example `MatsumotoNishimura1998`) in every
module that cites a publication. Keep the corresponding entry self-contained,
so building the documentation from that module does not require its consumers.
Use Doxygen's `\cite` command at the documented method.

The shared documentation target reads bibliographies from the configured C++
module closure and generates `ariadne-references.bib` in the build directory.
Equivalent entries with the same key are emitted once, in first occurrence
order. Equivalence compares entry type and field names case-insensitively,
field order independently, and literal field values after whitespace
normalization. It retains letter case and TeX grouping in field values.
Different entries using the same key (including keys differing only in case)
are errors, as are different keys carrying the same nonempty DOI. Reconcile
the source bibliographies instead of silently choosing a conflicting entry.
No inference of publication identity is attempted for entries without a DOI.

Use ordinary literal BibTeX entries: braced or quoted values, integer
literals, and standard month abbreviations. Use percent-prefixed lines for
comments. Custom string macros, preambles, comment directives and value
concatenation are not supported by this merger. Brace TeX accents within
quoted fields. Preserve source metadata and spellings; do not merge papers
merely because their titles are similar.

When bibliographies are present, generation requires Python 3, BibTeX and
Perl in addition to Doxygen. These are documentation-only requirements:
ordinary C++ configuration and compilation do not require these tools.
