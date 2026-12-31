cmake_minimum_required(VERSION 3.15)
project(DocumentationGraph NONE)

include("${CMAKE_CURRENT_LIST_DIR}/../../cmake/UseDoxygen.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/../../cmake/ProjectLibrarySupport.cmake")

# Construct a diamond over the same metadata used by production module
# targets. The unrelated auxiliary checkout must never enter INPUT.
set(_root "${CMAKE_CURRENT_BINARY_DIR}/fixture")
foreach(_name utility left right top testing)
  file(MAKE_DIRECTORY "${_root}/${_name}/include" "${_root}/${_name}/src"
    "${_root}/${_name}/doc" "${_root}/${_name}/tests")
  file(WRITE "${_root}/${_name}/doc/${_name}.dox" "")
  file(WRITE "${_root}/${_name}/doc/design.md" "")
  file(WRITE "${_root}/${_name}/doc/references.bib" "@book{${_name},title={${_name}}}\n")
  add_library(${_name} INTERFACE)
  set_property(TARGET ${_name} PROPERTY
    ARIADNE_PROJECT_SOURCE_ROOT "${_root}/${_name}")
endforeach()
set_property(TARGET utility PROPERTY ARIADNE_PROJECT_MODULE_TARGETS utility)
set_property(TARGET left PROPERTY ARIADNE_PROJECT_MODULE_TARGETS "left;utility")
set_property(TARGET right PROPERTY ARIADNE_PROJECT_MODULE_TARGETS "right;utility")
set_property(TARGET top PROPERTY ARIADNE_PROJECT_MODULE_TARGETS "top;left;utility;right;utility")

# Create manual fixtures before the first CONFIGURE_DEPENDS glob.
foreach(_name utility left testing)
  file(MAKE_DIRECTORY "${_root}/${_name}/doc/manual")
  file(WRITE "${_root}/${_name}/doc/manual/arbitrary_filename.dox"
    "/** \\page ${_name}_background_page Manual for ${_name}\n */\n")
endforeach()

function(check_documentation TARGET_NAME)
  set(PROJECT_SOURCE_DIR "${_root}/${TARGET_NAME}")
  set_property(GLOBAL PROPERTY ARIADNE_PROJECT_MODULE_TARGET "${TARGET_NAME}")
  ariadne_collect_documentation_inputs(_inputs _images BIBLIOGRAPHIES _bibs)
  set(_expected_inputs)
  set(_expected_images)
  set(_expected_bibs)
  foreach(_module IN LISTS ARGN)
    list(APPEND _expected_inputs "${_root}/${_module}/include"
      "${_root}/${_module}/src" "${_root}/${_module}/doc/${_module}.dox")
    if(_module STREQUAL "utility" OR _module STREQUAL "left")
      list(APPEND _expected_inputs "${_root}/${_module}/doc/manual/arbitrary_filename.dox")
    endif()
    list(APPEND _expected_images "${_root}/${_module}/doc")
    list(APPEND _expected_bibs "${_root}/${_module}/doc/references.bib")
  endforeach()
  list(SORT _inputs)
  list(SORT _images)
  list(SORT _expected_inputs)
  list(SORT _expected_images)
  list(SORT _bibs)
  list(SORT _expected_bibs)
  if(NOT _inputs STREQUAL _expected_inputs OR NOT _images STREQUAL _expected_images
      OR NOT _bibs STREQUAL _expected_bibs)
    message(FATAL_ERROR "Unexpected documentation closure for ${TARGET_NAME}: ${_inputs}; ${_images}")
  endif()
endfunction()
check_documentation(utility utility)
check_documentation(left left utility)
check_documentation(top top left right utility)

# An aggregate root must include itself and the dependency graph without
# overwriting the existing source-root property of its reused module.
set(PROJECT_SOURCE_DIR "${_root}/aggregate")
file(MAKE_DIRECTORY "${PROJECT_SOURCE_DIR}/include" "${PROJECT_SOURCE_DIR}/doc")
file(WRITE "${PROJECT_SOURCE_DIR}/doc/aggregate.dox" "")
# Avoid creating a real library in this configure-only fixture.
setup_project_library(TARGET unused OBJECTS "" LINK_LIBRARIES top)
get_target_property(_top_root top ARIADNE_PROJECT_SOURCE_ROOT)
if(NOT _top_root STREQUAL "${_root}/top")
  message(FATAL_ERROR "Aggregate setup replaced its dependency's source root")
endif()
# setup_project_library reconstructs closure from actual direct links.
# Supply those links and rerun before checking aggregate collection.
target_link_libraries(top INTERFACE left right)
setup_project_library(TARGET unused OBJECTS "" LINK_LIBRARIES top)
set_property(GLOBAL PROPERTY ARIADNE_PROJECT_MODULE_TARGET top)
ariadne_collect_documentation_inputs(_inputs _images)
list(LENGTH _inputs _count)
if(NOT _count EQUAL 16 OR NOT "${PROJECT_SOURCE_DIR}/doc/aggregate.dox" IN_LIST _inputs
    OR NOT "${_root}/top/doc/top.dox" IN_LIST _inputs)
  message(FATAL_ERROR "Unexpected aggregate documentation inputs: ${_inputs}")
endif()

# Explicit root input remains honored.
ariadne_collect_documentation_inputs(_inputs _images INPUT "${PROJECT_SOURCE_DIR}/doc/aggregate.dox")
if("${PROJECT_SOURCE_DIR}/include" IN_LIST _inputs)
  message(FATAL_ERROR "Explicit root input selection was ignored")
endif()

# The manual catalogue follows the same closure and ignores auxiliary roots.
function(check_manuals TARGET_NAME)
  set(PROJECT_SOURCE_DIR "${_root}/${TARGET_NAME}")
  set_property(GLOBAL PROPERTY ARIADNE_PROJECT_MODULE_TARGET "${TARGET_NAME}")
  ariadne_collect_documentation_inputs(_inputs _images MANUALS _manuals)
  if(NOT _manuals STREQUAL ARGN)
    message(FATAL_ERROR "Unexpected manuals for ${TARGET_NAME}: ${_manuals}")
  endif()
  ariadne_write_manual_index(_index "${CMAKE_CURRENT_BINARY_DIR}" ${_manuals})
  file(READ "${_index}" _content)
  foreach(_entry IN LISTS _manuals)
    string(REPLACE "|" ";" _pair "${_entry}")
    list(GET _pair 0 _name)
    list(GET _pair 1 _id)
    string(REGEX MATCHALL "\\\\subpage ${_id} \"${_name}\"" _matches "${_content}")
    list(LENGTH _matches _count)
    if(NOT _count EQUAL 1)
      message(FATAL_ERROR "Missing or duplicate catalogue entry: ${_entry}")
    endif()
  endforeach()
  if(_content MATCHES "testing_background_page")
    message(FATAL_ERROR "Auxiliary manual was included")
  endif()
endfunction()
check_manuals(utility "utility|utility_background_page")
check_manuals(left "left|left_background_page" "utility|utility_background_page")
check_manuals(top "left|left_background_page" "utility|utility_background_page")
# Use an independent root without manuals. Never change a watched glob's
# contents within one CMake configure run.
set(PROJECT_SOURCE_DIR "${_root}/aggregate")
set_property(GLOBAL PROPERTY ARIADNE_PROJECT_MODULE_TARGET "")
ariadne_collect_documentation_inputs(_inputs _images MANUALS _manuals)
ariadne_write_manual_index(_index "${CMAKE_CURRENT_BINARY_DIR}" ${_manuals})
if(_index OR _manuals OR EXISTS "${CMAKE_CURRENT_BINARY_DIR}/ariadne-manuals.dox")
  message(FATAL_ERROR "Empty manual catalogue should not be registered")
endif()
