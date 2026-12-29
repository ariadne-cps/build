"""Merge module-local BibTeX references without silently losing citations.

Use self-contained entries with literal fields (braced, quoted, integers or
standard month names). Macros, preambles and concatenation are deliberately
rejected: their meanings can depend on the originating bibliography.
"""
import argparse
from pathlib import Path
import re
import shutil
import sys


class BibliographyError(ValueError):
    pass


class Parser:
    def __init__(self, path):
        self.path = path
        self.text = path.read_text(encoding="utf-8-sig")
        self.pos = 0

    def fail(self, message):
        line = self.text.count("\n", 0, self.pos) + 1
        raise BibliographyError(f"{self.path}:{line}: {message}")

    def space(self):
        while self.pos < len(self.text):
            if self.text[self.pos].isspace():
                self.pos += 1
            elif self.text[self.pos] == "%":
                end = self.text.find("\n", self.pos)
                self.pos = len(self.text) if end < 0 else end + 1
            else:
                break

    def peek(self):
        self.space()
        return self.text[self.pos:self.pos + 1]

    def expect(self, char):
        if self.peek() != char:
            self.fail(f"expected {char!r}")
        self.pos += 1

    def token(self, pattern):
        self.space()
        match = re.match(pattern, self.text[self.pos:])
        if not match:
            self.fail("expected BibTeX identifier or literal")
        self.pos += len(match[0])
        return match[0]

    def value(self):
        opening = self.peek()
        if opening in ("{", '"'):
            self.pos += 1
            start = self.pos
            depth = 1 if opening == "{" else 0
            while self.pos < len(self.text):
                char = self.text[self.pos]
                self.pos += 1
                if char == "{":
                    depth += 1
                elif char == "}":
                    depth -= 1
                    if opening == "{" and depth == 0:
                        return self.text[start:self.pos - 1]
                    if depth < 0:
                        self.fail("unbalanced braces in quoted field")
                elif char == '"' and opening == '"' and depth == 0:
                    return self.text[start:self.pos - 1]
            self.fail("unterminated field")
        token = self.token(r"[A-Za-z0-9_]+")
        if token.isascii() and token.isdigit():
            return token
        if token.lower() in (
            "jan", "feb", "mar", "apr", "may", "jun",
            "jul", "aug", "sep", "oct", "nov", "dec",
        ):
            return ("month", token.lower())
        self.fail(f"unsupported nonliteral field value {token!r}")

    def entries(self):
        while self.peek():
            start = self.pos
            self.expect("@")
            kind = self.token(r"[A-Za-z]+").lower()
            if kind in ("string", "preamble", "comment"):
                self.fail(f"unsupported @{kind}; use self-contained entries and % comments")
            opening = self.peek()
            if opening not in ("{", "("):
                self.fail("expected entry delimiter")
            self.pos += 1
            closing = "}" if opening == "{" else ")"
            key = self.token(r"[A-Za-z0-9_:.+/-]+")
            self.expect(",")
            fields = {}
            while self.peek() != closing:
                name = self.token(r"[A-Za-z][A-Za-z0-9_-]*").lower()
                if name in fields:
                    self.fail(f"duplicate field {name!r} in {key}")
                self.expect("=")
                value = self.value()
                # Normalize layout whitespace only, retaining case and TeX
                # grouping. The original entry is emitted without rewriting.
                fields[name] = " ".join(value.split()) if isinstance(value, str) else value
                if self.peek() == closing:
                    break
                self.expect(",")
            self.expect(closing)
            yield key, kind, fields, self.text[start:self.pos]


def merge(paths):
    entries = {}
    dois = {}
    for path in paths:
        for key, kind, fields, raw in Parser(path).entries():
            folded = key.casefold()
            signature = (key, kind, fields)
            if folded in entries:
                previous, previous_path, _ = entries[folded]
                if previous != signature:
                    raise BibliographyError(
                        f"conflicting citation key {key!r}: {previous_path} and {path}"
                    )
                continue
            doi = fields.get("doi")
            if isinstance(doi, str) and doi:
                doi = re.sub(r"^(https?://(dx\.)?doi\.org/|doi:\s*)", "", doi, flags=re.I).lower()
                if doi in dois:
                    previous_key, previous_path = dois[doi]
                    raise BibliographyError(
                        f"DOI {doi!r} has different keys {previous_key!r} "
                        f"({previous_path}) and {key!r} ({path}); use one canonical key"
                    )
                dois[doi] = (key, path)
            entries[folded] = (signature, path, raw)
    return "\n\n".join(entry[2] for entry in entries.values()) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--check-tools", action="store_true")
    parser.add_argument("inputs", nargs="+", type=Path)
    args = parser.parse_args()
    try:
        if args.check_tools:
            missing = [tool for tool in ("bibtex", "perl") if not shutil.which(tool)]
            if missing:
                raise BibliographyError("Doxygen citations require on PATH: " + ", ".join(missing))
        result = merge(args.inputs)
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(result, encoding="utf-8")
    except (OSError, UnicodeError, BibliographyError) as error:
        print(f"Bibliography: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
