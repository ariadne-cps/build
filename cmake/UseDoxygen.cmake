# Shared hierarchical C++ documentation support for Ariadne repositories.
include_guard(GLOBAL)
include(CMakeParseArguments)

# Collect the configured functional dependency closure, not the physical
# submodule tree. Each source root contributes its own documentation once.
function(ariadne_collect_documentation_inputs OUT_INPUT OUT_IMAGES)
  set(options)
  set(oneValueArgs)
  set(multiValueArgs INPUT IMAGE_PATH)
  cmake_parse_arguments(DOC "${options}" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})

  set(_inputs ${DOC_INPUT})
  set(_images ${DOC_IMAGE_PATH})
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
    if(IS_DIRECTORY "${_root}/doc")
      # Include authored Doxygen pages, not arbitrary design journals or
      # unrelated Markdown files. A separate phase handles legacy pages.
      file(GLOB_RECURSE _pages CONFIGURE_DEPENDS "${_root}/doc/*.dox")
      list(APPEND _inputs ${_pages})
      list(APPEND _images "${_root}/doc")
    endif()
  endforeach()
  list(REMOVE_DUPLICATES _inputs)
  list(REMOVE_DUPLICATES _images)
  set(${OUT_INPUT} "${_inputs}" PARENT_SCOPE)
  set(${OUT_IMAGES} "${_images}" PARENT_SCOPE)
endfunction()

function(ariadne_setup_documentation)
  if(NOT CMAKE_SOURCE_DIR STREQUAL PROJECT_SOURCE_DIR)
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

  get_filename_component(_configuration_root "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/.." ABSOLUTE)
  set(DOXYFILE_OUTPUT_DIR "${CMAKE_CURRENT_BINARY_DIR}/docs" CACHE PATH "Doxygen output directory")
  option(DOXYFILE_LATEX "Generate LaTeX sources for PDF documentation" ON)
  if(DOXYFILE_LATEX)
    set(DOXYFILE_GENERATE_LATEX YES)
  else()
    set(DOXYFILE_GENERATE_LATEX NO)
  endif()
  ariadne_collect_documentation_inputs(DOC_INPUT DOC_IMAGE_PATH
    INPUT ${DOC_INPUT} IMAGE_PATH ${DOC_IMAGE_PATH})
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

  set(_doxyfile "${CMAKE_CURRENT_BINARY_DIR}/Doxyfile")
  configure_file("${_configuration_root}/doc/Doxyfile.in" "${_doxyfile}" @ONLY)
  add_custom_target(doxygen
    COMMAND "${DOXYGEN_EXECUTABLE}" "${_doxyfile}"
    WORKING_DIRECTORY "${PROJECT_SOURCE_DIR}"
    COMMENT "Building Doxygen documentation for ${PROJECT_NAME}"
    VERBATIM)
  add_custom_target(doc DEPENDS doxygen)
  add_custom_target(doc-html DEPENDS doxygen)

  find_package(Python3 COMPONENTS Interpreter QUIET)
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
