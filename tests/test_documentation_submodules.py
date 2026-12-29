"""Verify the document graph follows real local Git submodule changes.

Use a configure-only fixture, the production checkout and graph helpers, and
a mock FindDoxygen module (no document generation is claimed).
"""
import os
from pathlib import Path
import re
import subprocess
import tempfile

BUILD = Path(__file__).resolve().parents[1]
MODULES = ("utility", "left", "right", "testing", "top")

CMAKE = r'''
cmake_minimum_required(VERSION 3.15)
project(@NAME@ LANGUAGES CXX)
include("@BUILD@/cmake/DependencyChecks.cmake")
include("@BUILD@/cmake/MaterializationSupport.cmake")
include("@BUILD@/cmake/ModuleSupport.cmake")
include("@BUILD@/cmake/ProjectLibrarySupport.cmake")
list(PREPEND CMAKE_MODULE_PATH "@MOCK@")

# As in the production ss/CMakeLists.txt, materialize direct dependencies
# only when the target is not already provided by another branch.
foreach(name utility left right testing)
  _ariadne_resolve_submodule_path("${PROJECT_SOURCE_DIR}" "${name}" path OPTIONAL)
  if(path AND NOT TARGET ${name})
    ariadne_add_submodule("${name}")
  endif()
endforeach()
_ariadne_direct_cpp_dependencies(dependencies)
add_library(@NAME@ INTERFACE)
set_property(TARGET @NAME@ PROPERTY ARIADNE_MODULE_ROLE FUNCTIONAL)
if(dependencies)
  target_link_libraries(@NAME@ INTERFACE ${dependencies})
endif()
add_library(@NAME@_objects OBJECT src/code.cpp)
set(LIBRARY_KIND STATIC)
setup_project_library(TARGET ariadne-@NAME@ OBJECTS @NAME@_objects LINK_LIBRARIES @NAME@)
if(CMAKE_SOURCE_DIR STREQUAL PROJECT_SOURCE_DIR)
  if(CMAKE_DISABLE_FIND_PACKAGE_Doxygen)
    if(TARGET doxygen OR TARGET doc OR TARGET doc-html OR TARGET doc-markdown)
      message(FATAL_ERROR "Documentation targets created without Doxygen")
    endif()
    return()
  endif()
  ariadne_collect_documentation_inputs(inputs images BIBLIOGRAPHIES bibs)
  file(WRITE "${CMAKE_BINARY_DIR}/fixture-bibliographies.txt" "${bibs}")
  foreach(name doxygen doc doc-html doc-markdown)
    if(NOT TARGET ${name})
      message(FATAL_ERROR "Missing automatic documentation target ${name}")
    endif()
  endforeach()
  # Utility still invokes the old explicit entry point. This must not
  # create a second target set.
  ariadne_setup_documentation(INPUT "${PROJECT_SOURCE_DIR}/include" "${PROJECT_SOURCE_DIR}/src")
else()
  if(TARGET doxygen)
    message(FATAL_ERROR "Nested module created documentation targets")
  endif()
endif()
'''


def command(*args, env=None):
    result = subprocess.run(args, text=True, capture_output=True, env=env)
    if result.returncode:
        raise RuntimeError(f"{args}\n{result.stdout}\n{result.stderr}")
    return result.stdout.strip()


def git(path, *args):
    return command("git", "-C", str(path), *args)


def add(parent, child):
    # Use a portable Git URL rather than a native filesystem path. On Windows
    # str(child) contains backslashes, which are not repository URL separators.
    url = child.resolve().as_uri()
    git(parent, "-c", "protocol.file.allow=always", "submodule", "add",
        url, f"ss/{child.name}")
    assert git(parent, "config", "--file", ".gitmodules", "--get",
               f"submodule.ss/{child.name}.url") == url
    git(parent, "commit", "-m", f"Add {child.name}")


def create(root, name, mock):
    path = root / name
    path.mkdir()
    git(path, "init", "-q")
    git(path, "config", "user.name", "Ariadne fixture")
    git(path, "config", "user.email", "fixture@example.invalid")
    for directory in ("src", "include", "doc", "tests"):
        (path / directory).mkdir()
    (path / "src/code.cpp").write_text(f"int fixture_{name}() {{ return 0; }}\n")
    (path / f"include/{name}.hpp").write_text("#pragma once\n")
    (path / f"doc/{name}.dox").write_text(f"/** @page {name} {name} */\n")
    (path / "doc/references.bib").write_text(f"@book{{{name},title={{{name}}}}}\n")
    (path / f"tests/{name}_test.hpp").write_text("#pragma once\n")
    (path / "CMakeLists.txt").write_text(
        CMAKE.replace("@NAME@", name).replace("@BUILD@", BUILD.as_posix())
        .replace("@MOCK@", mock.as_posix())
    )
    git(path, "add", ".")
    git(path, "commit", "-qm", "Initial module")
    return path


def configure(top, build, expected):
    env = dict(os.environ, GIT_ALLOW_PROTOCOL="file")
    command("cmake", "-S", str(top), "-B", str(build),
            "-DDOXYFILE_LATEX=OFF", env=env)
    config = (build / "Doxyfile").read_text(encoding="utf-8")
    inputs = re.search(r"^INPUT = (.*)$", config, re.M).group(1)
    paths = re.findall(r'"([^"]+)"', inputs)
    pages = [Path(p).stem for p in paths if p.endswith(".dox")]
    assert sorted(pages) == sorted(expected), (pages, expected)
    assert len(paths) == len(set(paths)), paths
    assert len(paths) == 3 * len(expected), paths
    assert not any("/tests/" in p or "/ss/testing/" in p for p in paths), paths
    assert "CITE_BIB_FILES = " in config
    assert "ariadne-references.bib" in config
    bibs = (build / "fixture-bibliographies.txt").read_text().split(";")
    assert len(bibs) == len(set(bibs)), bibs
    assert sorted(Path(p).parent.parent.name for p in bibs) == sorted(expected), bibs


def main():
    with tempfile.TemporaryDirectory(prefix="ariadne-docgraph-") as tmp:
        root = Path(tmp)
        mock = root / "mock"
        mock.mkdir()
        (mock / "FindDoxygen.cmake").write_text(
            'set(DOXYGEN_FOUND TRUE)\nset(DOXYGEN_EXECUTABLE "${CMAKE_COMMAND}")\n'
        )
        modules = {name: create(root, name, mock) for name in MODULES}
        for name in ("left", "right"):
            add(modules[name], modules["utility"])
        top = modules["top"]
        add(top, modules["left"])
        add(top, modules["testing"])
        build = root / "build"
        configure(top, build, ("top", "left", "utility"))
        add(top, modules["right"])
        configure(top, build, ("top", "left", "right", "utility"))
        git(top, "rm", "-f", "ss/left")
        git(top, "commit", "-qm", "Remove left")
        configure(top, build, ("top", "right", "utility"))
        command("cmake", "-S", str(top), "-B", str(root / "no-docs"),
                "-DCMAKE_DISABLE_FIND_PACKAGE_Doxygen=TRUE",
                env=dict(os.environ, GIT_ALLOW_PROTOCOL="file"))
        print("PASS: real submodule addition, diamond, removal, auxiliary exclusion and optional Doxygen")


if __name__ == "__main__":
    main()
