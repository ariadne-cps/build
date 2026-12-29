"""Exercise bibliography merge policy without requiring Doxygen or TeX."""
import importlib.util
from pathlib import Path
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "merge_bibliographies.py"
spec = importlib.util.spec_from_file_location("merge_bibliographies", SCRIPT)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class BibliographyTests(unittest.TestCase):
    def merge(self, *texts):
        with tempfile.TemporaryDirectory() as tmp:
            paths = []
            for index, content in enumerate(texts):
                path = Path(tmp) / f"module {index}.bib"
                path.write_text(content, encoding="utf-8")
                paths.append(path)
            return module.merge(paths)

    def test_equivalent_entries(self):
        first = '@article{Key, title={A {TeX} title}, year=2020, doi={10.1/abc}}'
        second = '% comment\n@ARTICLE(Key, DOI="10.1/abc", YEAR={2020}, TITLE="A {TeX}\n title",)'
        result = self.merge(first, second, '@book{Other, title={Other}}')
        self.assertEqual(result.count("Key,"), 1)
        self.assertIn(first, result)
        self.assertIn("@book{Other", result)

    def test_conflicting_key(self):
        with self.assertRaisesRegex(module.BibliographyError, "conflicting citation key.*module 0.*module 1"):
            self.merge('@book{Key, title={A}}', '@book{Key, title={B}}')

    def test_case_collision(self):
        with self.assertRaisesRegex(module.BibliographyError, "conflicting citation key"):
            self.merge('@book{Key, title={A}}', '@book{key, title={A}}')

    def test_same_doi_different_key(self):
        with self.assertRaisesRegex(module.BibliographyError, "different keys"):
            self.merge('@book{A, doi={10.1/ABC}}', '@book{B, doi={https://doi.org/10.1/abc}}')

    def test_empty_doi_is_not_identity(self):
        result = self.merge('@book{A, doi={}}', '@book{B, doi={}}')
        self.assertIn("@book{A", result)
        self.assertIn("@book{B", result)

    def test_reject_unsupported_and_invalid(self):
        for entry in ('@string{x="value"}', '@book{A,title=x}', '@book{A,title={abc}',
                      '@book{A,title={abc},title={def}}', '@book{A,title={a} # {b}}'):
            with self.subTest(entry=entry), self.assertRaises(module.BibliographyError):
                self.merge(entry)

    def test_preserve_nested_braces_and_quoted_tex(self):
        entry = r'@article{A, title="{A {nested} title} with {\"o}", month=jan}'
        self.assertIn(entry, self.merge(entry))


if __name__ == "__main__":
    unittest.main()
