export IDF_PATH=${W:-$HOME/work-qemu}/esp-idf
export IDF_TOOLS_PATH=${W:-$HOME/work-qemu}/idf-tools
# the build takes only what the steps in README.md have fetched
export IDF_PYTHON_CHECK_CONSTRAINTS=no
export IDF_COMPONENT_MANAGER=0
export ESP_IDF_VERSION=5.5
export IDF_PYTHON_ENV_PATH=$(echo $IDF_TOOLS_PATH/python_env/*)
export ESP_ROM_ELF_DIR=$IDF_TOOLS_PATH/tools/esp-rom-elfs/20241011/
export PATH=$IDF_PYTHON_ENV_PATH/bin:$IDF_TOOLS_PATH/tools/xtensa-esp-elf/esp-14.2.0_20260121/xtensa-esp-elf/bin:$IDF_TOOLS_PATH/tools/qemu-xtensa/esp_develop_9.2.2_20250817/qemu/bin:$IDF_PATH/tools:$PATH
export CMAKE_BUILD_PARALLEL_LEVEL=2
