include(elune-fetch-acutest)

add_executable(luatest)
add_executable(elune::luatest ALIAS luatest)
elune_configure_target(luatest)

target_link_libraries(
  luatest
  PRIVATE
    elune::liblua
    $<BUILD_LOCAL_INTERFACE:mity::acutest>
)

target_sources(
  luatest
  PRIVATE
    luatest.c
)

elune_target_copy_file(
  luatest
  SOURCE luatest_scriptcases.lua
  OUTPUT luatest_scriptcases.lua
)

elune_target_copy_file(
  luatest
  SOURCE luatest_coroutine.lua
  OUTPUT luatest_coroutine.lua
)

elune_target_copy_file(
  luatest
  SOURCE luatest_profiling.lua
  OUTPUT luatest_profiling.lua
)

elune_target_copy_file(
  luatest
  SOURCE luatest_objectnames.lua
  OUTPUT luatest_objectnames.lua
)

elune_target_copy_file(
  luatest
  SOURCE luatest_secrets.lua
  OUTPUT luatest_secrets.lua
)

elune_target_copy_file(
  luatest
  SOURCE luatest_secrets_elune.lua
  OUTPUT luatest_secrets_elune.lua
)

if(BUILD_CXX)
  get_property(_luatest_sources TARGET luatest PROPERTY SOURCES)
  list(FILTER _luatest_sources INCLUDE REGEX "\\.c$")
  set_source_files_properties(${_luatest_sources} TARGET_DIRECTORY luatest PROPERTIES LANGUAGE CXX)
endif()
