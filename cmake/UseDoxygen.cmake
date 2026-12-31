# Shared hierarchical C++ documentation support for Ariadne repositories.
include_guard(GLOBAL)
include(CMakeParseArguments)
include("${CMAKE_CURRENT_LIST_DIR}/ManualNavigation.cmake")

# Keep compatibility with the shared CMake 3.15 minimum: the function's
# definition-directory variable is only available from CMake 3.17.
get_filename_component(_documentation_root "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
set_property(GLOBAL PROPERTY ARIADNE_DOCUMENTATION_CONFIGURATION_ROOT "${_documentation_root}")
unset(_documentation_root)

# Collect the configured functional dependency closure, not the physical
# submodule tree. Each source root contributes its own documentation once.
function(ariadne_collect_documentation_inputs OUT_INPUT OUT_IMAGES)
  set(options)
  set(oneValueArgs BIBLIOGRAPHIES MANUALS)
  set(multiValueArgs INPUT IMAGE_PATH)
  cmake_parse_arguments(DOC "${options}" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})

  set(_inputs ${DOC_INPUT})
  set(_images ${DOC_IMAGE_PATH})
  set(_bibliographies)
  set(_manuals)
  set(_roots "${PROJECT_SOURCE_DIR}")
  get_property(_module GLOBAL PROPERTY ARIADNE_PROJECT_MODULE_TARGET)
  if(_module)
    get_target_property(_modules ${_module} ARIADNE_PROJECT_MODULE_TARGETS)
    if(NOT _modules)
      message(FATAL_ERROR "Missing documentation module closure for '${_module}'")
    endif()
    foreach(_target IN LISTS _modules)
      get_target_property(_root ${_target} ARIADNE_PROJECT_SOURCE_ROOT)
      if(NOT _root OR NOT IS_DIRECTORY "${_root}")
        message(FATAL_ERROR "Missing source root for documentation module '${_target}'")
      endif()
      list(APPEND _roots "${_root}")
    endforeach()
  endif()
  list(REMOVE_DUPLICATES _roots)

  foreach(_root IN LISTS _roots)
    # Preserve explicit root INPUT selections for existing callers.
    if(NOT _root STREQUAL PROJECT_SOURCE_DIR OR NOT DOC_INPUT)
      foreach(_directory include src)
        if(IS_DIRECTORY "${_root}/${_directory}")
          list(APPEND _inputs "${_root}/${_directory}")
        endif()
      endforeach()
    endif()
    # Watch even absent bibliography paths so newly added files are discovered.
    file(GLOB _bib CONFIGURE_DEPENDS "${_root}/doc/references.bib")
    list(APPEND _bibliographies ${_bib})
    if(IS_DIRECTORY "${_root}/doc")
      # Include authored Doxygen pages, not arbitrary design journals or
      # unrelated Markdown files. A separate phase handles legacy pages.
      file(GLOB_RECURSE _pages CONFIGURE_DEPENDS "${_root}/doc/*.dox")
      list(APPEND _inputs ${_pages})
      list(APPEND _images "${_root}/doc")
      if(DOC_MANUALS)
        # Obtain the logical module identity from the same CMake metadata.
        # The aggregate root may not itself be a functional module target.
        set(_name "${PROJECT_NAME}")
        foreach(_target IN LISTS _modules)
          get_target_property(_target_root ${_target} ARIADNE_PROJECT_SOURCE_ROOT)
          if(_target_root STREQUAL _root)
            set(_name "${_target}")
            break()
          endif()
        endforeach()
        ariadne_find_manual_page("${_root}" "${_name}" _manual)
        if(_manual)
          list(APPEND _manuals "${_name}|${_manual}")
        endif()
      endif()
    endif()
  endforeach()
  list(REMOVE_DUPLICATES _inputs)
  list(REMOVE_DUPLICATES _images)
  set(${OUT_INPUT} "${_inputs}" PARENT_SCOPE)
  set(${OUT_IMAGES} "${_images}" PARENT_SCOPE)
  if(DOC_BIBLIOGRAPHIES)
    list(REMOVE_DUPLICATES _bibliographies)
    set(${DOC_BIBLIOGRAPHIES} "${_bibliographies}" PARENT_SCOPE)
  endif()
  if(DOC_MANUALS)
    set(${DOC_MANUALS} "${_manuals}" PARENT_SCOPE)
  endif()
endfunction()

function(ariadne_setup_documentation)
  if(NOT CMAKE_SOURCE_DIR STREQUAL PROJECT_SOURCE_DIR)
    return()
  endif()
  # Older standalone modules (notably Utility) still call this helper
  # explicitly after setup_project_library. Avoid duplicate targets.
  get_property(_registered GLOBAL PROPERTY ARIADNE_DOCUMENTATION_REGISTERED)
  if(_registered)
    return()
  endif()
  set(options)
  set(oneValueArgs)
  set(multiValueArgs INPUT IMAGE_PATH)
  cmake_parse_arguments(DOC "${options}" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})
  find_package(Doxygen QUIET)
  if(NOT DOXYGEN_FOUND)
    message(STATUS "Doxygen not found: doc targets are disabled")
    return()
  endif()

  get_property(_configuration_root GLOBAL PROPERTY ARIADNE_DOCUMENTATION_CONFIGURATION_ROOT)
  set(DOXYFILE_OUTPUT_DIR "${CMAKE_CURRENT_BINARY_DIR}/docs" CACHE PATH "Doxygen output directory")
  option(DOXYFILE_LATEX "Generate LaTeX sources for PDF documentation" ON)
  if(DOXYFILE_LATEX)
    set(DOXYFILE_GENERATE_LATEX YES)
  else()
    set(DOXYFILE_GENERATE_LATEX NO)
  endif()
  ariadne_collect_documentation_inputs(DOC_INPUT DOC_IMAGE_PATH
    INPUT ${DOC_INPUT} IMAGE_PATH ${DOC_IMAGE_PATH} BIBLIOGRAPHIES _bibliographies
    MANUALS _manuals)
  ariadne_write_manual_index(_manual_index "${CMAKE_CURRENT_BINARY_DIR}" ${_manuals})
  set(DOXYFILE_LAYOUT_FILE "")
  set(_layout_command)
  if(_manual_index)
    list(APPEND DOC_INPUT "${_manual_index}")
    set(_layout "${CMAKE_CURRENT_BINARY_DIR}/ariadne-manual-layout.xml")
    set(DOXYFILE_LAYOUT_FILE "\"${_layout}\"")
    set(_layout_command COMMAND "${CMAKE_COMMAND}"
      "-DDOXYGEN=${DOXYGEN_EXECUTABLE}" "-DOUTPUT=${_layout}"
      -P "${_configuration_root}/cmake/GenerateManualLayout.cmake")
  endif()
  foreach(_source IN LISTS DOC_INPUT)
    if(NOT EXISTS "${_source}")
      message(FATAL_ERROR "Documentation input does not exist: ${_source}")
    endif()
  endforeach()
  set(DOXYFILE_INPUT "")
  foreach(_source IN LISTS DOC_INPUT)
    string(APPEND DOXYFILE_INPUT " \"${_source}\"")
  endforeach()
  set(DOXYFILE_IMAGE_PATH "")
  foreach(_source IN LISTS DOC_IMAGE_PATH)
    if(EXISTS "${_source}")
      string(APPEND DOXYFILE_IMAGE_PATH " \"${_source}\"")
    endif()
  endforeach()

  # Resolve tools only for documentation. Missing bibliography tooling
  # must not make an otherwise valid C++ configuration fail.
  find_package(Python3 COMPONENTS Interpreter QUIET)
  set(DOXYFILE_CITE_BIB_FILES "")
  set(_bibliography_command)
  if(_bibliographies)
    set(_merged_bib "${CMAKE_CURRENT_BINARY_DIR}/ariadne-references.bib")
    set(DOXYFILE_CITE_BIB_FILES "\"${_merged_bib}\"")
    if(Python3_Interpreter_FOUND)
      set(_bibliography_command
        COMMAND "${Python3_EXECUTABLE}" "${_configuration_root}/scripts/merge_bibliographies.py"
          --check-tools --output "${_merged_bib}" ${_bibliographies})
    else()
      set(_bibliography_command
        COMMAND "${CMAKE_COMMAND}" -E echo "Doxygen bibliography generation requires Python 3."
        COMMAND "${CMAKE_COMMAND}" -E false)
    endif()
  endif()

  set(_doxyfile "${CMAKE_CURRENT_BINARY_DIR}/Doxyfile")
  configure_file("${_configuration_root}/doc/Doxyfile.in" "${_doxyfile}" @ONLY)
  add_custom_target(doxygen
    ${_layout_command}
    ${_bibliography_command}
    COMMAND "${DOXYGEN_EXECUTABLE}" "${_doxyfile}"
    WORKING_DIRECTORY "${PROJECT_SOURCE_DIR}"
    COMMENT "Building Doxygen documentation for ${PROJECT_NAME}"
    VERBATIM)
  add_custom_target(doc DEPENDS doxygen)
  add_custom_target(doc-html DEPENDS doxygen)
  set_property(GLOBAL PROPERTY ARIADNE_DOCUMENTATION_REGISTERED TRUE)

  if(Python3_Interpreter_FOUND)
    add_custom_target(doc-markdown
      COMMAND "${Python3_EXECUTABLE}" "${_configuration_root}/scripts/build_doc_markdown.py"
        --xml "${DOXYFILE_OUTPUT_DIR}/xml" --output "${DOXYFILE_OUTPUT_DIR}/markdown"
      DEPENDS doxygen
      COMMENT "Converting Doxygen XML to public API Markdown"
      VERBATIM)
  endif()

  if(DOXYFILE_LATEX)
    find_program(_doc_make make)
    find_program(_doc_pdflatex pdflatex)
    if(_doc_make AND _doc_pdflatex)
      add_custom_target(doc-pdf
        COMMAND "${_doc_make}"
        WORKING_DIRECTORY "${DOXYFILE_OUTPUT_DIR}/latex"
        DEPENDS doxygen
        COMMENT "Compiling Doxygen PDF"
        VERBATIM)
    endif()
  endif()
endfunction()
