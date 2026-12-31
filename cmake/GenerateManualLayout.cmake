# Generate the layout for the installed Doxygen version, retaining all default
# navigation and page sections. Only the documentation target invokes this.
if(NOT DEFINED DOXYGEN OR NOT DEFINED OUTPUT)
  message(FATAL_ERROR "DOXYGEN and OUTPUT are required")
endif()
file(REMOVE "${OUTPUT}")
execute_process(COMMAND "${DOXYGEN}" -l "${OUTPUT}"
  RESULT_VARIABLE _status OUTPUT_VARIABLE _stdout ERROR_VARIABLE _stderr)
if(NOT _status EQUAL 0 OR NOT EXISTS "${OUTPUT}")
  message(FATAL_ERROR "Cannot generate Doxygen layout: ${_stdout}
${_stderr}")
endif()
file(READ "${OUTPUT}" _layout)
string(REGEX MATCHALL "</navindex>" _nav_end "${_layout}")
list(LENGTH _nav_end _count)
if(NOT _count EQUAL 1)
  message(FATAL_ERROR "Unexpected Doxygen layout: expected one navindex")
endif()
string(REPLACE "</navindex>"
  "  <tab type=\"user\" url=\"@ref ariadne_manuals_page\" title=\"Manuals\"/>\n  </navindex>"
  _layout "${_layout}")
file(WRITE "${OUTPUT}" "${_layout}")
