# Ariadne Build

[![Tests](https://github.com/ariadne-cps/build/actions/workflows/tests.yml/badge.svg?branch=main)](https://github.com/ariadne-cps/build/actions/workflows/tests.yml?query=branch%3Amain)

Shared **CMake build infrastructure** for the [Ariadne repository structure](https://github.com/ariadne-cps/ariadne/blob/main/doc/structure.md).
Use this repository as a pinned Git submodule; it provides reusable build
functions and targets, not a C++ runtime library.

## Running the tests

The [Tests workflow](https://github.com/ariadne-cps/build/actions/workflows/tests.yml)
runs on pushes to `main`, pull requests and manual dispatch, on Ubuntu,
macOS and Windows. It covers two CMake Git-submodule regression scripts and
two Python checkout/documentation tests. No Ariadne C++ build or recursive
dependency checkout is necessary.

Run the same checks locally from the Build repository root (Git, CMake and
Python 3.11 or newer required):

```sh
cmake -P tests/test_submodule_paths.cmake
cmake -P tests/test_submodule_checkout.cmake
python3 tests/test_submodule_checkout.py
python3 -m unittest discover -s tests -p test_doc_markdown.py -v
```

## Modules and functions

| Module | Functions or macros | Purpose |
| --- | --- | --- |
| `ProjectOptions.cmake` | `setup_project`, `enable_project_options`, `check_project_compiler`, `configure_library_kind`, `report_python_configuration_once` | C++20 compiler options, warnings, shared/static library choices, common project targets and sanitizers. |
| `InitializeSccache.cmake` | Optional compiler-cache preflight | Checks the sccache daemon before compilation, with direct compiler fallback if startup fails. |
| `sccache.toml` | `server_startup_timeout_ms` | Configures sccache daemon startup timeout for GitHub Actions. |
| `DependencyChecks.cmake` | `ensure_submodule_initialized`, `ariadne_add_submodule`, `get_gitlink_commit`, `require_same_dependency_commit` | Resolve submodule paths and validate pinned dependency consistency along different repository chains. |
| `TestingSupport.cmake` | `ariadne_setup_testing` | Select root Testing only for standalone tests; verify its Build Gitlink. |
| `BenchmarkingSupport.cmake` | `ariadne_setup_benchmarking` | Select root Benchmarking; verify its Build and Logging pins; Benchmarking registers the aggregate `benchmarks` target and the root `benchmarks/` directory. |
| `ModuleSupport.cmake` | `ariadne_setup_module` | Derive functional C++ dependencies and configure the module's targets. |
| `DependencySnapshot.cmake` | Internal snapshot cache | Reuse exact-chain Gitlink verifications when the relevant pins are unchanged. |
| `ProjectLibrarySupport.cmake` | `setup_project_library` | Build the standalone library target from object targets and module dependencies. |
| `InstallBundleSupport.cmake` | `ariadne_register_public_headers`, `ariadne_install_dependency_bundle` | Register and install public header bundles, including reachable project dependencies. |
| `CoverageSupport.cmake` | `enable_project_coverage`, `setup_project_coverage`, `setup_project_tests`, `setup_standalone_project` | Standalone test/benchmark setup and code coverage, using GCC/lcov or LLVM tools. |
| `PythonBindingSupport.cmake` | `ariadne_add_python_module`, `ariadne_finalize_python_module` | Configure and finalize Python binding modules. |
| `UninstallSupport.cmake` | `setup_project_uninstall` | Create a project uninstall target. |
| `UseDoxygen.cmake` | `ariadne_setup_documentation` | Define `doc`, `doxygen`, `doc-html`, `doc-markdown`, and optionally `doc-pdf`. |

The `GCCCodeCoverage.cmake` and `LLVMCodeCoverage.cmake` modules provide
compiler-specific coverage implementations; `Uninstall.cmake.in` is the
template used for uninstalling a project.

`ss/bui` is the canonical checkout path for the `build` submodule.
Shared infrastructure targets also include `check-format` and `apply-format`.

## Inspecting active submodule materializations

After CMake configuration, inspect the exact checkout selected for each logical
dependency in the current build:

```sh
cmake --build <build-directory> --target list-materializations
```

Each line reports the logical repository name, absolute source checkout path,
and **current HEAD commit**. The list includes the Build submodule providing
the active CMake helpers, functional dependencies, and root-selected auxiliary
dependencies such as Testing or Benchmarking. It follows the submodules
actually added to the CMake build: a nested checkout initialized solely for
Gitlink consistency checking, or an unused duplicate under another dependency,
is not an active materialization and is not reported.

The target is read-only: it does not compile, initialize, update, or check out
submodules. Paths are captured during configuration; HEADs are inspected at
target execution time, so manual dependency commit selections are visible.
A changed dependency graph requires normal CMake regeneration before the list
is refreshed.

## C++ formatting

`check-format` verifies formatting without modifying files; `apply-format` applies
the shared style in-place. After configuring the project with CMake:

```sh
cmake --build <build-directory> --target check-format
cmake --build <build-directory> --target apply-format
```

These standalone-project targets check only the caller's Git-tracked `.cpp` and
`.hpp` files under `include/`, `src/`, `python/bindings/`, `tests/`,
`benchmarks/`, and `tutorial/`. The `.hpp` rule also covers `.tpl.hpp`
and `.inc.hpp`, and includes top-level umbrella headers.
Nested submodules and untracked files are not modified. The style is read from
the caller's pinned `ss/bui/.clang-format`. Install clang-format **23** before
running either target; by default it looks for `clang-format-23` or an unversioned
`clang-format` that reports version 23. To use a nonstandard executable path, set
`ARIADNE_CLANG_FORMAT_EXECUTABLE` when configuring with CMake.

## Auxiliary dependency isolation

Only direct functional submodules are linked by `ariadne_setup_module(NAME)`.
Build, Testing, Benchmarking and PythonCommon are excluded from production
link interfaces. `ariadne_setup_testing()` and
`ariadne_setup_benchmarking()` select auxiliary submodules only in the root
project and validate their Build pins; the latter also validates its Logging
pin against the active Logging module. A nested module must never initialize
its own auxiliary checkout. Tests and benchmark executables link their own
auxiliary support explicitly.

## Submodule synchronization during incremental builds

`setup_project()` watches the current project's Git index, including linked
Git worktrees. An ordinary `cmake --build <build-dir>` triggers reconfiguration
after a parent pull or checkout updates a registered Gitlink. Each dependency
checkout's Git HEAD is watched as well, so selecting another commit manually
reconfigures the build without silently resetting it.

`ariadne_add_submodule()` initializes a missing checkout at its recorded
Gitlink. For an initialized checkout, it remembers the last observed parent
Gitlink in **local, worktree-specific Git metadata** (independent of CMake's
build directory). When that Gitlink changes, it synchronizes the dependency
to the new recorded commit. Otherwise it preserves the current HEAD, including
an intentional checkout of another commit. On a first observation, if the checkout is still at the immediately previous
Gitlink of the parent (according to the parent's Git reflog), CMake recognizes
the pull/checkout and aligns it to the new Gitlink. This inference is used only
when the parent's current HEAD and staged Gitlink agree. If the parent history
is unavailable or the checkout differs from that previous Gitlink, CMake
preserves the checkout **without recording the ambiguous observation**. A
subsequent explicit `git submodule update --init` can establish alignment.
For an intentional override that must survive even this first-observation
inference, configure with
`-DARIADNE_PRESERVE_INITIAL_SUBMODULE_CHECKOUTS=ON`; this explicitly accepts
the selected checkout as an override. This option applies to all submodules
without a saved observation in that configuration.

Changes to a dependency may themselves change its nested Gitlinks; those
are handled in turn by the same rule.

If synchronization is necessary, tracked modifications and untracked files
in the dependency block checkout with an explicit error; they are never
overwritten. No remote branches are followed or pulled automatically.
Explicit `git submodule update` commands remain under Git's own semantics.
The `ss/bui` bootstrap of the Build helpers itself remains separately pinned.

Cross-branch `require_same_dependency_commit()` comparisons remain strict:
incompatible recorded commits along shared dependency chains still fail,
including chains introduced by a locally selected dependency version.
A host project embedding Ariadne can set `ARIADNE_DEPENDENCY_VALIDATION_ROOT`
to Ariadne's source directory before `add_subdirectory` so Ariadne performs
its root graph validation in an aggregate build. Other nested libraries
continue relying on the graph root's certified constraints.

The synchronization regression fixtures can be run with
`python3 tests/test_submodule_checkout.py` (requires Git and CMake).

## CMake use

Projects include `cmake/ProjectOptions.cmake` via their pinned
`ss/bui` gitlink and call `setup_project()`. Submodule directories use short
checkout codes such as `ss/mac` for `macro`, while CMake dependency checks use
full logical repository names. `ariadne_add_submodule(macro)` resolves the
checkout directory from `.gitmodules` and adds the dependency. Both the
original long paths and short paths are supported during migration.

To use the in-house Testing framework, register it only for standalone
test builds:

```cmake
setup_standalone_project(
  TARGET ariadne-utility
  TEST_DIRECTORY tests
  TEST_TARGET tests
  SOURCES "${PROJECT_SOURCE_DIR}/include" "${PROJECT_SOURCE_DIR}/src"
)
```

When the project declares a `testing` Git submodule, standalone test
configuration initializes its pinned gitlink automatically and exposes
the existing `ariadne-testing` static target. If a Testing target already
exists, it is reused. Projects without a Testing submodule continue
using their own CTest tests, without fetching Testing. Benchmarking is independent:
when the root declares `benchmarking` as a Git submodule, the standalone setup
loads it independently of Testing. The `benchmarking` repository creates the
`benchmarks` aggregate and registers the root project\x27s `benchmarks/`
subdirectory if present. Build no longer creates that target or registers
benchmarks itself; consumers that stay pinned to older Build commits are
unaffected. Individual tests can simply link it:

```cmake
target_link_libraries(test_example PRIVATE ariadne-utility utility ariadne-testing)
```

No duplicate library assembled from `TESTING_SRC` is necessary. Testing
never becomes an `INTERFACE` dependency of the production target and is
**never installed**. No `USE_ARIADNE_TESTING` flag is required: the submodule declaration is
sufficient. Projects embedding a library do not configure its standalone
tests.

For standalone functional C++ modules, `setup_project_library()` automatically
registers the documentation targets when Doxygen is available. Modules using
`ariadne_setup_module()` inherit this setup; they do not need a separate
`include(UseDoxygen.cmake)` or `ariadne_setup_documentation(INPUT ...)` call.

The documentation is generated in one Doxygen invocation for the root
project and its configured transitive functional module closure. Each module
contributes its `include/` and `src/` directories, authored `doc/*.dox` pages
(including nested pages), and its `doc/` image search path once. The collector
uses CMake module metadata rather than recursively traversing the physical
submodule tree. Testing, Benchmarking and other auxiliary dependencies,
tests, benchmark sources and arbitrary Markdown design journals are excluded.

From the consuming functional repository's root:

```sh
cmake -S . -B build-release -DDOXYFILE_LATEX=OFF
cmake --build build-release --target doc-html
```

Doxygen produces HTML and XML under `build-release/docs/` by default.

Modules can expose a manual by declaring a Doxygen page in `doc/manual/`
with identifier `<module>_background_page` (replace hyphens in the logical
module name with underscores). The filename is arbitrary; use `\subpage`
inside that page for its own chapters and `\ref` for cross-module links.
The shared collector registers each manual once from the configured functional
closure, generates a `Manuals by module` page in the build directory, and
adds a **Manuals** navigation tab using the installed Doxygen's default layout.
Modules without a registered manual do not add a catalogue entry. The root
main page, API reference and ordinary Related Pages remain unchanged.
The `doc` and `doxygen` targets also generate this documentation. If Doxygen
is unavailable during configuration, these targets are disabled.

Each module can own `doc/references.bib` and cite its entries using Doxygen's
`\cite` command. The shared target collects these bibliographies into
`ariadne-references.bib` in the build directory, deduplicates equivalent
entries and rejects conflicting keys or duplicate DOIs with different keys.
Bibliography generation requires Python 3, BibTeX and Perl; these are
documentation-only requirements. See [module bibliographies](doc/bibliography.md)
for the citation-key and BibTeX conventions.

For the optional Markdown conversion, install Moxygen and use the same
configured documentation target set:

```sh
npm install --global moxygen@2.1.19
cmake --build build-release --target doc-markdown
```

`doc-markdown` also requires Python 3; Moxygen 2.1.19 requires Node.js.
The converter produces Markdown under `build-release/docs/markdown/`.
It excludes private and protected nested compounds from the public reference
while keeping the original Doxygen output unchanged.

For PDF generation, configure with `-DDOXYFILE_LATEX=ON` and build
`doc-pdf`. This target requires `make` and `pdflatex`, with a working TeX
installation. The documentation targets are registered only for standalone
projects, not independently for every nested module.

## Optional sccache in GitHub Actions

The compiler cache is optional. After initializing the pinned `ss/bui`
submodule, CI workflows can set `SCCACHE_CONF` to
`$GITHUB_WORKSPACE/ss/bui/cmake/sccache.toml`, run
`cmake -P ss/bui/cmake/InitializeSccache.cmake`, and pass the exported
`SCCACHE_LAUNCHER` value to both C and C++ `CMAKE_*_COMPILER_LAUNCHER`
CMake options. The preflight attempts `sccache --zero-stats` up to three
times to verify daemon connectivity. On failure, it exports an empty
launcher and CMake compiles directly.

For resilient workflows, mark the `mozilla-actions/sccache-action`
setup step `continue-on-error: true` and set
`SCCACHE_IGNORE_SERVER_IO_ERROR=1` so sccache falls back to the local
compiler if the server becomes unreachable during compilation. The
compiler and test exit codes remain authoritative; only cache failures
are tolerated.
