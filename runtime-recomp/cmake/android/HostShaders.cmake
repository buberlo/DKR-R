# Plume is an RT64 child. Select the shader compiler for the BUILD HOST, not
# Android's CPU. The setting goes only to that RT64 parent directory.
if(ANDROID)
    include("${CMAKE_CURRENT_LIST_DIR}/../HostDxc.cmake")
    dkr_host_dxc_plume(DXC)
    set(DXC "${DXC}" PARENT_SCOPE)
endif()