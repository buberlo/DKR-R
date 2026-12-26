include_guard(GLOBAL)

function(dkr_host_dxc_triple out_binary out_lib_dir out_env_var)
    if(CMAKE_HOST_WIN32)
        set(${out_binary} "${DKR_RT64_SOURCE}/src/contrib/dxc/bin/x64/dxc.exe" PARENT_SCOPE)
        set(${out_lib_dir} "" PARENT_SCOPE)
        set(${out_env_var} "" PARENT_SCOPE)
        return()
    endif()
    if(CMAKE_HOST_APPLE)
        if(CMAKE_HOST_SYSTEM_PROCESSOR MATCHES "^(aarch64|arm64|ARM64)$")
            set(arch arm64)
        else()
            set(arch x64)
        endif()
        set(${out_binary} "${DKR_RT64_SOURCE}/src/contrib/dxc/bin/${arch}/dxc-macos" PARENT_SCOPE)
        set(${out_lib_dir} "${DKR_RT64_SOURCE}/src/contrib/dxc/lib/${arch}" PARENT_SCOPE)
        set(${out_env_var} DYLD_LIBRARY_PATH PARENT_SCOPE)
        return()
    endif()
    if(CMAKE_HOST_SYSTEM_PROCESSOR MATCHES "^(aarch64|arm64|ARM64)$")
        set(arch arm64)
    elseif(CMAKE_HOST_SYSTEM_PROCESSOR MATCHES "^(x86_64|amd64|AMD64)$")
        set(arch x64)
    else()
        message(FATAL_ERROR "Host DXC has not been qualified on this build machine.")
    endif()
    set(${out_binary} "${DKR_RT64_SOURCE}/src/contrib/dxc/bin/${arch}/dxc-linux" PARENT_SCOPE)
    set(${out_lib_dir} "${DKR_RT64_SOURCE}/src/contrib/dxc/lib/${arch}" PARENT_SCOPE)
    set(${out_env_var} LD_LIBRARY_PATH PARENT_SCOPE)
endfunction()

function(dkr_host_dxc_plume out_list)
    dkr_host_dxc_triple(bin lib env)
    if(CMAKE_HOST_WIN32)
        set(${out_list} "${bin}" PARENT_SCOPE)
    else()
        set(${out_list} "${env}=${lib}:$ENV{${env}}" "${bin}" PARENT_SCOPE)
    endif()
endfunction()

function(dkr_host_dxc_command out_list)
    dkr_host_dxc_triple(bin lib env)
    if(CMAKE_HOST_WIN32)
        set(${out_list} "${bin}" PARENT_SCOPE)
    else()
        set(
            ${out_list}
            "${CMAKE_COMMAND}"
            -E
            env
            "${env}=${lib}:$ENV{${env}}"
            "${bin}"
            PARENT_SCOPE
        )
    endif()
endfunction()