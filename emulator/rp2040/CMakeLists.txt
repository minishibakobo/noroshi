# build.sh calls this.
cmake_minimum_required(VERSION 3.13)
set(PICO_BOARD pico)
set(SKIP_PICO_MALLOC 1) # malloc goes to estalloc, as in R2P2 (heap_wrap.c)
include($ENV{PICO_SDK_PATH}/external/pico_sdk_import.cmake)
project(fw C CXX ASM)
pico_sdk_init()

set(BUILD ${MRUBY_BUILD}/rp2040-${VARIANT})
file(GLOB_RECURSE MRBC ${MRUBY_BUILD}/*/bin/mrbc)
set(MACHINE ${PICORUBY_ROOT}/mrbgems/picoruby-machine)
set(MRUBY ${PICORUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby)

add_custom_command(OUTPUT ${CMAKE_BINARY_DIR}/app.c
  COMMAND ${MRBC} -Bapp -o${CMAKE_BINARY_DIR}/app.c ${CMAKE_CURRENT_LIST_DIR}/app.rb
  DEPENDS ${CMAKE_CURRENT_LIST_DIR}/app.rb ${MRBC})

add_executable(fw main.c ${CMAKE_BINARY_DIR}/app.c
  ${MACHINE}/src/heap.c ${MACHINE}/src/estalloc.c ${MACHINE}/ports/rp2040/heap_wrap.c)
# app.c is #included by main.c, not compiled by itself.
set_source_files_properties(${CMAKE_BINARY_DIR}/app.c PROPERTIES HEADER_FILE_ONLY TRUE)

target_include_directories(fw PRIVATE ${CMAKE_BINARY_DIR} ${BUILD}/include ${MRUBY}/include
  ${MRUBY}/mrbgems/mruby-task/include ${MACHINE}/include
  ${PICORUBY_ROOT}/mrbgems/mruby-compiler/include)
target_compile_definitions(fw PRIVATE
  PICORB_PLATFORM_RP2 PICORB_VM_MRUBY PICORB_ALLOC_ESTALLOC PICORB_ALLOC_ALIGN=8 ESTALLOC_ALIGNMENT=8
  MRB_TICK_UNIT=1 MRB_TIMESLICE_TICK_COUNT=10 MRB_UTF8_STRING MRB_INT32 MRB_WORD_BOXING MRB_32BIT
  MRB_USE_CUSTOM_RO_DATA_P MRB_LINK_TIME_RO_DATA_P NO_CLOCK_GETTIME=1 MRB_USE_C_STACK_CHECK
  MRB_USE_TASK_SCHEDULER MRB_BASELINE_PROFILE=1 MRB_HEAP_PAGE_SIZE=128 KHASH_INITIAL_SIZE=16
  MRB_METHOD_CACHE_SIZE=64
  PICO_STACK_SIZE=0x1000 PICO_HEAP_SIZE=0)
target_link_libraries(fw PRIVATE pico_stdlib hardware_uart hardware_gpio
  -Wl,--whole-archive ${BUILD}/lib/libmruby.a -Wl,--no-whole-archive)
if(EXISTS ${BUILD}/lib/libspinel_newlib.a)
  target_link_libraries(fw PRIVATE ${BUILD}/lib/libspinel_newlib.a m)
endif()
target_link_options(fw PRIVATE -Wl,--gc-sections -Wl,--print-memory-usage -Wl,-Map=${CMAKE_BINARY_DIR}/fw.map
  -Wl,--wrap=malloc -Wl,--wrap=calloc -Wl,--wrap=realloc -Wl,--wrap=free -Wl,--wrap=malloc_usable_size)
if(COMPILER)
  target_compile_definitions(fw PRIVATE FW_COMPILER MRC_TARGET_MRUBY PRISM_XALLOCATOR PRISM_BUILD_MINIMAL
    PM_ARENA_INITIAL_SIZE=2048 PM_CONSTANT_POOL_MIN_CAPACITY=128)
  target_include_directories(fw PRIVATE ${PICORUBY_ROOT}/mrbgems/picoruby-mruby/include ${MRUBY_BUILD}/prism/include ${PICORUBY_ROOT}/mrbgems/mruby-compiler/vendor/prism/include)
endif()
pico_enable_stdio_uart(fw 1)
pico_enable_stdio_usb(fw 0)
